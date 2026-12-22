import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// The address as the API wants it: https:// added when no scheme is typed,
/// no trailing slash, no query. Null when it can't be a server address.
String? normalizeServerUrl(String input) {
  var s = input.trim();
  if (s.isEmpty || s.contains(RegExp(r'\s'))) return null;
  if (!s.contains('://')) s = 'https://$s';
  final uri = Uri.tryParse(s);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http') || uri.host.isEmpty) return null;
  var path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null, path: path).toString();
}

/// Something went wrong talking to the sync server. Each kind tells the app
/// what to do next: wait and try again, sign in again, or show the reason.
sealed class SyncException implements Exception {
  const SyncException(this.code, this.message);

  /// The server's snake_case code ("email_taken"), or empty when it gave none.
  final String code;

  /// The server's sentence, or a short note on what happened.
  final String message;

  @override
  String toString() => '$runtimeType($code): $message';
}

/// No answer: no connection, an address that doesn't resolve, or the time
/// ran out (free servers can take a minute to wake up).
final class SyncOffline extends SyncException {
  const SyncOffline({this.timedOut = false, String detail = ''})
      : super(timedOut ? 'timeout' : 'offline', detail);

  final bool timedOut;
}

/// The server didn't accept who we are (401): a wrong password, or a sign-in
/// that has ended ("invalid_token", "token_reused").
final class SyncUnauthorized extends SyncException {
  const SyncUnauthorized(super.code, super.message);
}

/// The server turned the request down (a 4xx other than 401 and 429), with
/// its reason.
final class SyncRejected extends SyncException {
  const SyncRejected(this.status, super.code, super.message);

  final int status;
}

/// The server failed (5xx) or answered with something that isn't the API.
final class SyncServerError extends SyncException {
  const SyncServerError(this.status, String message) : super('server_error', message);

  final int status;
}

/// Too many requests (429): wait [retryAfter] before the next one.
final class SyncRateLimited extends SyncException {
  const SyncRateLimited(this.retryAfter, String message) : super('rate_limited', message);

  final Duration retryAfter;
}

/// A Unix time in seconds as a local DateTime.
DateTime fromUnixSeconds(int seconds) => DateTime.fromMillisecondsSinceEpoch(seconds * 1000);

/// A DateTime as Unix seconds, the way the database and the server keep time.
int toUnixSeconds(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// The account a session belongs to.
@immutable
class SyncUser {
  const SyncUser({required this.id, required this.email, required this.createdAt});

  factory SyncUser.fromJson(Map<String, Object?> j) =>
      SyncUser(id: _str(j, 'id'), email: _str(j, 'email'), createdAt: fromUnixSeconds(_int(j, 'created_at')));

  final String id;
  final String email;
  final DateTime createdAt;
}

/// What sign-in, sign-up and refresh return: the account and a fresh pair of
/// tokens (the access token lasts [expiresIn], the refresh token 60 days).
@immutable
class SyncSession {
  const SyncSession({
    required this.user,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
  });

  factory SyncSession.fromJson(Map<String, Object?> j) => SyncSession(
        user: SyncUser.fromJson(_map(j, 'user')),
        accessToken: _str(j, 'access_token'),
        refreshToken: _str(j, 'refresh_token'),
        expiresIn: Duration(seconds: _int(j, 'expires_in')),
      );

  final SyncUser user;
  final String accessToken;
  final String refreshToken;
  final Duration expiresIn;
}

/// The account as the server sees it (GET /v1/me): how many entries it holds
/// and when any phone last synced.
@immutable
class SyncAccount {
  const SyncAccount({
    required this.id,
    required this.email,
    required this.createdAt,
    required this.records,
    this.lastSyncAt,
  });

  factory SyncAccount.fromJson(Map<String, Object?> j) => SyncAccount(
        id: _str(j, 'id'),
        email: _str(j, 'email'),
        createdAt: fromUnixSeconds(_int(j, 'created_at')),
        records: _int(j, 'records'),
        lastSyncAt: j['last_sync_at'] == null ? null : fromUnixSeconds(_int(j, 'last_sync_at')),
      );

  final String id;
  final String email;
  final DateTime createdAt;
  final int records;
  final DateTime? lastSyncAt;
}

/// One row on its way to or from the server: its table, its key, when it
/// last changed (Unix seconds), whether it is soft-deleted, and the whole row.
/// The server keeps rows as they are, without knowing the app's tables.
@immutable
class SyncChange {
  const SyncChange({
    required this.table,
    required this.id,
    required this.updatedAt,
    required this.deleted,
    required this.data,
    this.seq,
  });

  factory SyncChange.fromJson(Map<String, Object?> j) => SyncChange(
        table: _str(j, 'table'),
        id: _str(j, 'id'),
        updatedAt: _int(j, 'updated_at'),
        deleted: j['deleted'] == true,
        data: _map(j, 'data'),
        seq: j['seq'] == null ? null : _int(j, 'seq'),
      );

  final String table;
  final String id;
  final int updatedAt;
  final bool deleted;
  final Map<String, Object?> data;

  /// The server's running number for this record (pulled changes only).
  final int? seq;

  /// The change as POST /v1/sync takes it (without [seq]).
  Map<String, Object?> toJson() => {
        'table': table,
        'id': id,
        'updated_at': updatedAt,
        'deleted': deleted,
        'data': data,
      };
}

/// The answer to one POST /v1/sync: what the push did, the changes pulled,
/// the cursor to send next time and whether more are waiting.
@immutable
class SyncPage {
  const SyncPage({
    required this.accepted,
    required this.ignored,
    required this.changes,
    required this.cursor,
    required this.more,
  });

  factory SyncPage.fromJson(Map<String, Object?> j) => SyncPage(
        accepted: _int(j, 'accepted'),
        ignored: _int(j, 'ignored'),
        changes: [for (final c in _list(j, 'changes')) SyncChange.fromJson(_asMap(c, 'changes'))],
        cursor: _int(j, 'cursor'),
        more: j['more'] == true,
      );

  final int accepted;
  final int ignored;
  final List<SyncChange> changes;
  final int cursor;
  final bool more;
}

/// Everything the server holds for the account (GET /v1/export).
@immutable
class SyncExport {
  const SyncExport({required this.exportedAt, required this.records});

  factory SyncExport.fromJson(Map<String, Object?> j) => SyncExport(
        exportedAt: fromUnixSeconds(_int(j, 'exported_at')),
        records: [for (final c in _list(j, 'records')) SyncChange.fromJson(_asMap(c, 'records'))],
      );

  final DateTime exportedAt;
  final List<SyncChange> records;
}

/// The server's answer to GET /healthz.
@immutable
class SyncHealth {
  const SyncHealth({required this.ok, required this.time});

  factory SyncHealth.fromJson(Map<String, Object?> j) => SyncHealth(
        ok: j['status'] == 'ok',
        time: j['time'] is num ? fromUnixSeconds(_int(j, 'time')) : null,
      );

  final bool ok;
  final DateTime? time;
}

/// Talks to the owner's OjasTrack server (sync API version 1).
///
/// Free servers sleep when idle and need up to a minute to wake, so the
/// first request of a run waits [coldTimeout] and later ones [warmTimeout];
/// [waking] turns true while a first request is slow. Requests that need a
/// sign-in send [accessToken]; when one comes back 401 the client trades
/// [refreshToken] for new tokens once and tries again, and hands every new
/// session to [onSession] so it can be saved before anything else happens.
class SyncApi {
  SyncApi(
    String baseUrl, {
    http.Client? client,
    this.coldTimeout = const Duration(seconds: 75),
    this.warmTimeout = const Duration(seconds: 30),
    this.slowAfter = const Duration(seconds: 4),
  })  : base = Uri.parse(normalizeServerUrl(baseUrl) ?? baseUrl),
        _client = client ?? http.Client(),
        _ownsClient = client == null;

  /// The server's address, without a trailing slash.
  final Uri base;
  final Duration coldTimeout;
  final Duration warmTimeout;

  /// How long a first request may take before [waking] turns true.
  final Duration slowAfter;

  final http.Client _client;
  final bool _ownsClient;

  String? accessToken;
  String? refreshToken;

  /// Called with each new session (sign-in, sign-up, refresh) and awaited
  /// before the request that needed it goes on.
  Future<void> Function(SyncSession session)? onSession;

  /// True while the first request of a run is taking a while: the server is
  /// probably waking up.
  final ValueNotifier<bool> waking = ValueNotifier(false);

  bool _warm = false;
  bool _closed = false;
  Future<SyncSession>? _refreshing;

  /// Stops the requests on their way, when the client is closed.
  final _aborts = <Completer<void>>{};

  /// The next request is the first of a run and gets the long timeout.
  void startRun() => _warm = false;

  /// GET /healthz: whether the server is up. Needs no sign-in.
  Future<SyncHealth> health() async => _parse(SyncHealth.fromJson, await _call('GET', '/healthz'));

  /// Creates an account and signs this phone in.
  Future<SyncSession> register(String email, String password, String deviceName) => _signIn(
        '/v1/auth/register',
        {'email': email, 'password': password, 'device_name': deviceName},
      );

  /// Signs this phone in to an existing account.
  Future<SyncSession> login(String email, String password, String deviceName) => _signIn(
        '/v1/auth/login',
        {'email': email, 'password': password, 'device_name': deviceName},
      );

  /// Trades the refresh token for a new pair. Calls made at the same time
  /// share one refresh: sending a used refresh token twice would end the
  /// sign-in on every phone.
  Future<SyncSession> refresh() => _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<SyncSession> _refresh() async {
    final token = refreshToken;
    if (token == null) throw const SyncUnauthorized('invalid_token', 'Not signed in.');
    return _adopt(_parse(SyncSession.fromJson, await _call('POST', '/v1/auth/refresh', body: {'refresh_token': token})));
  }

  /// Ends this phone's sign-in on the server (its refresh token stops
  /// working) and forgets the tokens here.
  Future<void> logout() async {
    final token = refreshToken;
    accessToken = null;
    refreshToken = null;
    if (token != null) await _call('POST', '/v1/auth/logout', body: {'refresh_token': token});
  }

  /// The account and how much the server holds for it.
  Future<SyncAccount> me() async => _parse(SyncAccount.fromJson, await _authed('GET', '/v1/me'));

  /// Deletes the account, its sign-ins and everything stored for it.
  Future<void> deleteMe() async {
    await _authed('DELETE', '/v1/me');
    accessToken = null;
    refreshToken = null;
  }

  /// Every record the server holds for the account.
  Future<SyncExport> export() async => _parse(SyncExport.fromJson, await _authed('GET', '/v1/export'));

  /// One exchange: sends [changes] (at most 500) and pulls up to [limit]
  /// changes after [cursor] that other phones made (0 sends only).
  Future<SyncPage> sync({
    required String deviceId,
    required int cursor,
    int limit = 500,
    List<SyncChange> changes = const [],
  }) async =>
      _parse(SyncPage.fromJson, await _authed('POST', '/v1/sync', body: {
        'device_id': deviceId,
        'cursor': cursor,
        'limit': limit,
        'changes': [for (final c in changes) c.toJson()],
      }));

  /// Stops the requests on their way (they fail as [SyncOffline]) and the
  /// waking signal, and closes the connection if this client made it.
  void close() {
    if (_closed) return;
    _closed = true;
    for (final abort in _aborts) {
      if (!abort.isCompleted) abort.complete();
    }
    _aborts.clear();
    waking.dispose();
    if (_ownsClient) _client.close();
  }

  Future<SyncSession> _signIn(String path, Map<String, Object?> body) async =>
      _adopt(_parse(SyncSession.fromJson, await _call('POST', path, body: body)));

  /// Reads an answer into a model; an answer of the wrong shape is the
  /// server's fault, not the connection's.
  T _parse<T>(T Function(Map<String, Object?>) read, Map<String, Object?> json) {
    try {
      return read(json);
    } on FormatException catch (e) {
      throw SyncServerError(200, 'The server’s answer was missing something: ${e.message}');
    } on TypeError {
      throw const SyncServerError(200, 'The server’s answer had an unexpected shape.');
    }
  }

  Future<SyncSession> _adopt(SyncSession session) async {
    accessToken = session.accessToken;
    refreshToken = session.refreshToken;
    await onSession?.call(session);
    return session;
  }

  /// A request that needs the sign-in. On a 401 it refreshes the tokens once
  /// (unless another call already did) and tries again.
  Future<Map<String, Object?>> _authed(String method, String path, {Object? body}) async {
    final token = accessToken;
    if (token == null) throw const SyncUnauthorized('unauthorized', 'Not signed in.');
    try {
      return await _call(method, path, body: body, token: token);
    } on SyncUnauthorized {
      if (refreshToken == null) rethrow;
      if (accessToken == token) await refresh();
      return _call(method, path, body: body, token: accessToken);
    }
  }

  Future<Map<String, Object?>> _call(String method, String path, {Object? body, String? token}) async =>
      _decode(await _send(method, path, body: body, token: token));

  Future<http.Response> _send(String method, String path, {Object? body, String? token}) async {
    if (_closed) throw const SyncOffline(detail: 'closed');
    final timeout = _warm ? warmTimeout : coldTimeout;
    final abort = Completer<void>();
    _aborts.add(abort);
    final request = http.AbortableRequest(method, base.replace(path: '${base.path}$path'), abortTrigger: abort.future)
      ..headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final slow = _warm ? null : Timer(slowAfter, () => _setWaking(true));
    try {
      // Raced against the abort as well: not every client honours it.
      final response = await Future.any([
        _exchange(request),
        abort.future.then<http.Response>((_) => throw const SyncOffline(detail: 'Stopped.')),
      ]).timeout(timeout);
      _warm = true;
      return response;
    } on TimeoutException {
      if (!abort.isCompleted) abort.complete();
      throw const SyncOffline(timedOut: true, detail: 'No answer in time.');
    } on SyncException {
      rethrow;
    } on Exception catch (e) {
      // Lookups, sockets, TLS and closed connections all mean "no answer".
      throw SyncOffline(detail: '$e');
    } on ArgumentError catch (e) {
      throw SyncOffline(detail: '$e');
    } finally {
      _aborts.remove(abort);
      slow?.cancel();
      _setWaking(false);
    }
  }

  Future<http.Response> _exchange(http.BaseRequest request) async =>
      http.Response.fromStream(await _client.send(request));

  void _setWaking(bool value) {
    if (!_closed && waking.value != value) waking.value = value;
  }

  Map<String, Object?> _decode(http.Response res) {
    final status = res.statusCode;
    // JSON is always UTF-8, whatever the content type says.
    final text = utf8.decode(res.bodyBytes, allowMalformed: true);
    Object? json;
    try {
      json = text.isEmpty ? null : jsonDecode(text);
    } on FormatException {
      json = null;
    }
    if (status >= 200 && status < 300) {
      if (status == 204 || text.isEmpty) return const {};
      if (json is Map<String, Object?>) return json;
      throw SyncServerError(status, 'The server answered with something that isn’t the sync API.');
    }
    final error = json is Map<String, Object?> ? json['error'] : null;
    final code = error is Map<String, Object?> && error['code'] is String ? error['code'] as String : '';
    final message = error is Map<String, Object?> && error['message'] is String ? error['message'] as String : '';
    if (status == 401) throw SyncUnauthorized(code.isEmpty ? 'unauthorized' : code, message);
    if (status == 429) {
      final seconds = int.tryParse(res.headers['retry-after']?.trim() ?? '');
      throw SyncRateLimited(Duration(seconds: (seconds ?? 60).clamp(1, 3600)), message);
    }
    if (status >= 500) throw SyncServerError(status, message);
    throw SyncRejected(status, code, message);
  }
}

String _str(Map<String, Object?> j, String key) {
  final v = j[key];
  if (v is String) return v;
  throw FormatException('Expected text for $key');
}

int _int(Map<String, Object?> j, String key) {
  final v = j[key];
  if (v is int) return v;
  if (v is double && v == v.truncateToDouble()) return v.toInt();
  throw FormatException('Expected a whole number for $key');
}

Map<String, Object?> _map(Map<String, Object?> j, String key) => _asMap(j[key], key);

Map<String, Object?> _asMap(Object? v, String key) {
  if (v is Map<String, Object?>) return v;
  if (v is Map) return v.cast<String, Object?>();
  throw FormatException('Expected an object for $key');
}

List<Object?> _list(Map<String, Object?> j, String key) {
  final v = j[key];
  if (v is List) return v;
  if (v == null) return const [];
  throw FormatException('Expected a list for $key');
}
