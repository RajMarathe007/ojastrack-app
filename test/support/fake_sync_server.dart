/// An OjasTrack sync server (API version 1) in memory, behind a MockClient:
/// accounts, rotating refresh tokens with reuse detection, last-write-wins
/// records with a running number per account, and cursor paging that leaves
/// out each phone's own records. Tests can make requests fail or wait.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// One stored record, as the server keeps it.
class FakeRecord {
  FakeRecord({
    required this.table,
    required this.id,
    required this.updatedAt,
    required this.deleted,
    required this.data,
    required this.seq,
    required this.device,
  });

  final String table;
  final String id;
  final int updatedAt;
  final bool deleted;
  final Map<String, Object?> data;
  final int seq;
  final String device;

  Map<String, Object?> toJson() => {
        'table': table,
        'id': id,
        'updated_at': updatedAt,
        'deleted': deleted,
        'data': data,
        'seq': seq,
      };
}

class _User {
  _User(this.id, this.email, this.password, this.createdAt);

  final String id;
  final String email;
  final String password;
  final int createdAt;
  int seq = 0;
  int? lastSyncAt;
  final records = <String, FakeRecord>{};
}

class _Refresh {
  _Refresh(this.userId, this.family);

  final String userId;
  final String family;
  bool rotated = false;
  bool revoked = false;
}

class FakeSyncServer {
  FakeSyncServer();

  late final MockClient client = MockClient(_handle);

  final _users = <String, _User>{};
  final _access = <String, String>{};
  final _refresh = <String, _Refresh>{};
  var _n = 0;

  /// Every request, as "METHOD /path".
  final log = <String>[];

  /// The body of every POST /v1/sync, in order.
  final syncBodies = <Map<String, Object?>>[];

  /// Answers in place of the server when it returns a response; may throw
  /// (an http.ClientException is "offline") or wait.
  Future<http.Response?> Function(http.Request request)? intercept;

  /// Waits this long before answering every request.
  Duration delay = Duration.zero;

  int get now => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  /// Requests to POST /v1/sync so far.
  int get syncCalls => log.where((l) => l == 'POST /v1/sync').length;

  /// Creates an account directly.
  void addUser(String email, String password) {
    final e = email.trim().toLowerCase();
    _users[e] = _User('user-${++_n}', e, password, now);
  }

  bool hasUser(String email) => _users.containsKey(email.trim().toLowerCase());

  /// The records of an account, by "table/id".
  Map<String, FakeRecord> recordsOf(String email) => _users[email.trim().toLowerCase()]!.records;

  /// Stores a record as if some phone had sent it.
  void put(String email, String table, String id, Map<String, Object?> data,
      {int? updatedAt, bool deleted = false, String device = 'elsewhere'}) {
    final user = _users[email.trim().toLowerCase()]!;
    user.records['$table/$id'] = FakeRecord(
      table: table,
      id: id,
      updatedAt: updatedAt ?? now,
      deleted: deleted,
      data: data,
      seq: ++user.seq,
      device: device,
    );
  }

  /// Every access token stops working, as if 15 minutes went by.
  void expireAccessTokens() => _access.clear();

  /// Whether this refresh token still works.
  bool refreshWorks(String token) {
    final r = _refresh[token];
    return r != null && !r.rotated && !r.revoked;
  }

  Future<http.Response> _handle(http.Request req) async {
    final path = req.url.path;
    log.add('${req.method} $path');
    final hook = intercept;
    if (hook != null) {
      final answer = await hook(req);
      if (answer != null) return answer;
    }
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return switch ((req.method, path)) {
      ('GET', '/healthz') => _json(200, {'status': 'ok', 'time': now}),
      ('POST', '/v1/auth/register') => _register(_body(req)),
      ('POST', '/v1/auth/login') => _login(_body(req)),
      ('POST', '/v1/auth/refresh') => _refreshTokens(_body(req)),
      ('POST', '/v1/auth/logout') => _logout(_body(req)),
      ('GET', '/v1/me') => _authed(req, _me),
      ('DELETE', '/v1/me') => _authed(req, _deleteMe),
      ('GET', '/v1/export') => _authed(req, _export),
      ('POST', '/v1/sync') => _authed(req, (user) => _sync(user, _body(req))),
      _ => error(404, 'not_found', 'There is nothing here.'),
    };
  }

  http.Response _register(Map<String, Object?> body) {
    final email = '${body['email'] ?? ''}'.trim().toLowerCase();
    final password = '${body['password'] ?? ''}';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return error(400, 'invalid_email', 'That email address is not valid.');
    }
    final bytes = utf8.encode(password).length;
    if (bytes < 8 || bytes > 72) return error(400, 'weak_password', 'Passwords must be 8 to 72 bytes.');
    if (_users.containsKey(email)) return error(409, 'email_taken', 'That email already has an account.');
    addUser(email, password);
    return _json(201, _session(_users[email]!));
  }

  http.Response _login(Map<String, Object?> body) {
    final user = _users['${body['email'] ?? ''}'.trim().toLowerCase()];
    if (user == null || user.password != body['password']) {
      return error(401, 'invalid_credentials', 'The email or password is wrong.');
    }
    return _json(200, _session(user));
  }

  http.Response _refreshTokens(Map<String, Object?> body) {
    final r = _refresh[body['refresh_token']];
    if (r == null || r.revoked) return error(401, 'invalid_token', 'The refresh token is not valid.');
    if (r.rotated) {
      for (final other in _refresh.values) {
        if (other.family == r.family) other.revoked = true;
      }
      return error(401, 'token_reused', 'That refresh token was already used; the sign-in has ended.');
    }
    r.rotated = true;
    final user = _users.values.where((u) => u.id == r.userId).firstOrNull;
    if (user == null) return error(401, 'invalid_token', 'The refresh token is not valid.');
    return _json(200, _session(user, family: r.family));
  }

  http.Response _logout(Map<String, Object?> body) {
    _refresh[body['refresh_token']]?.revoked = true;
    return http.Response('', 204);
  }

  http.Response _me(_User user) => _json(200, {
        'id': user.id,
        'email': user.email,
        'created_at': user.createdAt,
        'records': user.records.length,
        'last_sync_at': user.lastSyncAt,
      });

  http.Response _deleteMe(_User user) {
    _users.remove(user.email);
    _access.removeWhere((_, id) => id == user.id);
    _refresh.removeWhere((_, r) => r.userId == user.id);
    return http.Response('', 204);
  }

  http.Response _export(_User user) => _json(200, {
        'exported_at': now,
        'records': [for (final r in user.records.values) r.toJson()],
      });

  http.Response _sync(_User user, Map<String, Object?> body) {
    syncBodies.add(body);
    final device = body['device_id'];
    if (device is! String || device.isEmpty) return error(400, 'invalid_device', 'device_id is required.');
    final cursor = (body['cursor'] as num?)?.toInt() ?? 0;
    final limit = body.containsKey('limit') ? (body['limit'] as num).toInt() : 500;
    if (limit < 0 || limit > 1000) return error(400, 'invalid_limit', 'limit must be 0 to 1000.');
    final changes = (body['changes'] as List?) ?? const [];
    if (changes.length > 500) return error(400, 'too_many_changes', 'At most 500 changes at a time.');
    final table = RegExp(r'^[a-z][a-z0-9_]{0,63}$');
    for (final c in changes) {
      if (c is! Map ||
          c['table'] is! String ||
          !table.hasMatch(c['table'] as String) ||
          c['id'] is! String ||
          (c['id'] as String).isEmpty ||
          (c['id'] as String).length > 128 ||
          c['updated_at'] is! int ||
          c['data'] is! Map) {
        return error(400, 'invalid_change', 'A change is missing something.');
      }
      if (utf8.encode(jsonEncode(c['data'])).length > 1000000) {
        return error(413, 'too_large', 'A row is bigger than 1 MB.');
      }
    }

    var accepted = 0;
    var ignored = 0;
    for (final c in changes.cast<Map<String, Object?>>()) {
      final key = '${c['table']}/${c['id']}';
      final stored = user.records[key];
      final updatedAt = c['updated_at'] as int;
      if (stored != null && updatedAt <= stored.updatedAt) {
        ignored++;
        continue;
      }
      user.records[key] = FakeRecord(
        table: c['table'] as String,
        id: c['id'] as String,
        updatedAt: updatedAt,
        deleted: c['deleted'] == true,
        data: (c['data'] as Map).cast<String, Object?>(),
        seq: ++user.seq,
        device: device,
      );
      accepted++;
    }

    final after = user.records.values.where((r) => r.seq > cursor).toList()..sort((a, b) => a.seq - b.seq);
    final out = <FakeRecord>[];
    var next = cursor;
    for (final r in after.take(limit)) {
      next = r.seq;
      if (r.device != device) out.add(r);
    }
    user.lastSyncAt = now;
    return _json(200, {
      'accepted': accepted,
      'ignored': ignored,
      'changes': [for (final r in out) r.toJson()],
      'cursor': next,
      'more': user.records.values.any((r) => r.seq > next),
    });
  }

  http.Response _authed(http.Request req, http.Response Function(_User user) answer) {
    final header = req.headers['authorization'] ?? req.headers['Authorization'] ?? '';
    final userId = header.startsWith('Bearer ') ? _access[header.substring(7)] : null;
    final user = userId == null ? null : _users.values.where((u) => u.id == userId).firstOrNull;
    if (user == null) return error(401, 'unauthorized', 'Sign in first.');
    return answer(user);
  }

  Map<String, Object?> _session(_User user, {String? family}) {
    final access = 'access-${++_n}';
    final refresh = 'refresh-${++_n}';
    _access[access] = user.id;
    _refresh[refresh] = _Refresh(user.id, family ?? 'family-${++_n}');
    return {
      'user': {'id': user.id, 'email': user.email, 'created_at': user.createdAt},
      'access_token': access,
      'refresh_token': refresh,
      'expires_in': 900,
    };
  }

  Map<String, Object?> _body(http.Request req) {
    final decoded = req.body.isEmpty ? null : jsonDecode(req.body);
    return decoded is Map<String, Object?> ? decoded : const {};
  }

  /// An error answer in the API's shape.
  static http.Response error(int status, String code, String message, {Map<String, String>? headers}) =>
      http.Response(
        jsonEncode({
          'error': {'code': code, 'message': message},
        }),
        status,
        headers: {'content-type': 'application/json', ...?headers},
      );

  static http.Response _json(int status, Object body) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
}
