import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ojastrack/features/sync/sync_api.dart';
import 'package:ojastrack/features/sync/token_store.dart';

import 'support/fake_sync_server.dart';

const email = 'me@ojas.test';
const password = 'correct horse';
const _json = {'content-type': 'application/json'};

void main() {
  test('server addresses are tidied up, and what can’t be one is refused', () {
    expect(normalizeServerUrl('ojastrack.onrender.com'), 'https://ojastrack.onrender.com');
    expect(normalizeServerUrl(' https://ojastrack.onrender.com/ '), 'https://ojastrack.onrender.com');
    expect(normalizeServerUrl('http://192.168.1.20:8080/api/'), 'http://192.168.1.20:8080/api');
    expect(normalizeServerUrl('https://sync.test/?a=1#top'), 'https://sync.test');
    expect(normalizeServerUrl(''), isNull);
    expect(normalizeServerUrl('my server'), isNull);
    expect(normalizeServerUrl('ftp://sync.test'), isNull);
  });

  test('problems come back as kinds the app can act on', () async {
    late http.Response answer;
    Object? thrown;
    final api = SyncApi('https://sync.test', client: MockClient((_) async {
      final error = thrown;
      if (error != null) throw error;
      return answer;
    }))
      ..accessToken = 'token';
    addTearDown(api.close);
    Future<Object?> failure(Future<Object?> Function() call) async {
      try {
        await call();
      } on SyncException catch (e) {
        return e;
      }
      return null;
    }

    answer = FakeSyncServer.error(400, 'invalid_email', 'That email address is not valid.');
    expect(
      await failure(api.health),
      isA<SyncRejected>()
          .having((e) => e.status, 'status', 400)
          .having((e) => e.code, 'code', 'invalid_email')
          .having((e) => e.message, 'message', 'That email address is not valid.'),
    );
    answer = FakeSyncServer.error(409, 'email_taken', 'Taken.');
    expect(await failure(api.health), isA<SyncRejected>().having((e) => e.code, 'code', 'email_taken'));
    answer = FakeSyncServer.error(401, 'unauthorized', 'Sign in first.');
    expect(await failure(api.health), isA<SyncUnauthorized>().having((e) => e.code, 'code', 'unauthorized'));
    answer = FakeSyncServer.error(429, 'rate_limited', 'Slow down.', headers: {'retry-after': '7'});
    expect(
      await failure(api.health),
      isA<SyncRateLimited>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 7)),
    );
    answer = http.Response('<html>Bad gateway</html>', 502);
    expect(await failure(api.health), isA<SyncServerError>().having((e) => e.status, 'status', 502));
    answer = http.Response('<html>A captive portal</html>', 200);
    expect(await failure(api.health), isA<SyncServerError>());
    answer = http.Response('{"id": 5}', 200, headers: _json);
    expect(await failure(api.me), isA<SyncServerError>());
    thrown = http.ClientException('Failed host lookup');
    expect(await failure(api.health), isA<SyncOffline>().having((e) => e.timedOut, 'timedOut', isFalse));
  });

  test('the first request of a run may wait longer, and a slow one says the server is waking', () async {
    final api = SyncApi(
      'https://sync.test',
      client: MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        return http.Response('{"status": "ok", "time": 1766455200}', 200, headers: _json);
      }),
      coldTimeout: const Duration(seconds: 2),
      warmTimeout: const Duration(milliseconds: 40),
      slowAfter: const Duration(milliseconds: 30),
    );
    addTearDown(api.close);
    final waking = <bool>[];
    api.waking.addListener(() => waking.add(api.waking.value));

    final health = await api.health();
    expect((health.ok, health.time), (true, fromUnixSeconds(1766455200)));
    expect(waking, [true, false]);
    await expectLater(api.health(), throwsA(isA<SyncOffline>().having((e) => e.timedOut, 'timedOut', isTrue)));
    api.startRun();
    expect((await api.health()).ok, isTrue);
  });

  test('closing the client stops a request that is waiting for an answer', () async {
    final api = SyncApi('https://sync.test', client: MockClient((_) => Completer<http.Response>().future));
    final call = api.health();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    api.close();
    await expectLater(call.timeout(const Duration(seconds: 1)), throwsA(isA<SyncOffline>()));
    await expectLater(api.health(), throwsA(isA<SyncOffline>()));
  });

  test('calls that meet an expired token share one refresh and try again', () async {
    final server = FakeSyncServer()..addUser(email, password);
    final api = SyncApi('https://sync.test', client: server.client);
    addTearDown(api.close);
    final sessions = <SyncSession>[];
    api.onSession = (s) async => sessions.add(s);
    await api.login(email, password, 'Test phone');
    server.expireAccessTokens();

    final both = await Future.wait([api.me(), api.me()]);
    expect([for (final a in both) a.email], [email, email]);
    expect(server.log.where((l) => l == 'POST /v1/auth/refresh'), hasLength(1));
    expect(sessions, hasLength(2));
    expect(sessions.last.refreshToken, api.refreshToken);
  });

  test('accounts, the summary, export, sign-out and deletion follow the contract', () async {
    final server = FakeSyncServer();
    final api = SyncApi('https://sync.test/', client: server.client);
    addTearDown(api.close);

    final session = await api.register(email, password, 'Galaxy S24 Ultra');
    expect((session.user.email, session.expiresIn), (email, const Duration(minutes: 15)));
    await expectLater(
      api.register(email, password, 'Galaxy S24 Ultra'),
      throwsA(isA<SyncRejected>().having((e) => e.code, 'code', 'email_taken')),
    );
    await expectLater(
      SyncApi('https://sync.test', client: server.client).login(email, 'not the password', 'Phone'),
      throwsA(isA<SyncUnauthorized>().having((e) => e.code, 'code', 'invalid_credentials')),
    );

    final change = SyncChange(
      table: 'water_logs',
      id: 'w1',
      updatedAt: 1766455200,
      deleted: false,
      data: const {'id': 'w1', 'ml': 250, 'note': 'Chai ’n’ water'},
    );
    final page = await api.sync(deviceId: 'phone-1', cursor: 0, changes: [change]);
    expect((page.accepted, page.ignored, page.cursor, page.more), (1, 0, 1, false));
    expect(page.changes, isEmpty);
    final again = await api.sync(deviceId: 'phone-1', cursor: 1, limit: 0, changes: [change]);
    expect((again.accepted, again.ignored), (0, 1));

    final other = SyncApi('https://sync.test', client: server.client);
    addTearDown(other.close);
    await other.login(email, password, 'Tablet');
    final pulled = await other.sync(deviceId: 'phone-2', cursor: 0);
    expect(pulled.changes.single.data, change.data);
    expect((pulled.changes.single.seq, pulled.changes.single.updatedAt), (1, 1766455200));

    final me = await api.me();
    expect((me.email, me.records), (email, 1));
    expect(me.lastSyncAt, isNotNull);
    expect((await api.export()).records.single.id, 'w1');

    final refresh = api.refreshToken!;
    await api.logout();
    expect(server.refreshWorks(refresh), isFalse);
    expect((api.accessToken, api.refreshToken), (null, null));

    await api.login(email, password, 'Galaxy S24 Ultra');
    await api.deleteMe();
    expect(server.hasUser(email), isFalse);
  });

  test('a saved sign-in reads back the same, and memory storage forgets on clear', () async {
    const creds = SyncCredentials(
      serverUrl: 'https://sync.test',
      email: email,
      userId: 'user-1',
      accessToken: 'a',
      refreshToken: 'r',
    );
    final again = SyncCredentials.fromJson(creds.toJson());
    expect((again.serverUrl, again.email, again.userId, again.accessToken, again.refreshToken),
        ('https://sync.test', email, 'user-1', 'a', 'r'));
    expect(creds.withTokens('a2', 'r2').refreshToken, 'r2');
    expect(() => SyncCredentials.fromJson(const {'email': email}), throwsFormatException);

    final store = MemoryTokenStore();
    await store.write(creds);
    expect((await store.read())?.email, email);
    await store.clear();
    expect(await store.read(), isNull);
  });
}
