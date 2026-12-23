import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/features/sync/sync_api.dart';
import 'package:ojastrack/features/sync/sync_engine.dart';
import 'package:ojastrack/features/sync/sync_service.dart';
import 'package:ojastrack/features/sync/token_store.dart';

import 'support/fake_sync_server.dart';

const email = 'me@ojas.test';
const password = 'correct horse';

/// Waits for [test] to hold, checking as the service changes and every
/// 20 ms (database work has no listener).
Future<void> waitUntil(String what, bool Function() test, {Duration limit = const Duration(seconds: 5)}) async {
  final watch = Stopwatch()..start();
  while (!test()) {
    if (watch.elapsed > limit) fail('Timed out waiting for: $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<String?> setting(OjasDatabase db, String key) async =>
    (await (db.select(db.appSettings)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late FakeSyncServer server;
  late OjasDatabase db;
  late MemoryTokenStore store;
  setUp(() {
    server = FakeSyncServer()..addUser(email, password);
    db = OjasDatabase(NativeDatabase.memory());
    store = MemoryTokenStore();
  });
  tearDown(() => db.close());

  SyncService open({
    Duration changeDelay = const Duration(milliseconds: 100),
    Duration minGap = Duration.zero,
    TokenStore? tokens,
  }) {
    final sync = SyncService(
      db: db,
      tokens: tokens ?? store,
      client: server.client,
      deviceName: 'Test phone',
      changeDelay: changeDelay,
      minGap: minGap,
      watchLifecycle: false,
    );
    addTearDown(sync.dispose);
    return sync;
  }

  Future<SyncService> signedIn({Duration changeDelay = const Duration(milliseconds: 100), Duration minGap = Duration.zero}) async {
    final sync = open(changeDelay: changeDelay, minGap: minGap);
    await sync.start();
    expect(await sync.signIn(server: 'sync.test', email: email, password: password), isNull);
    await waitUntil('first sync', () => sync.status == SyncStatus.idle && sync.lastOk != null);
    return sync;
  }

  test('signing in saves the sign-in, remembers the server and starts a first sync', () async {
    final sync = open();
    await sync.start();
    expect((sync.status, sync.summary), (SyncStatus.signedOut, 'Off'));
    final water = await WaterRepository(db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));

    final states = <SyncStatus>[];
    sync.addListener(() => states.add(sync.status));
    expect(await sync.signIn(server: 'sync.test', email: ' ME@ojas.test ', password: password), isNull);
    expect((sync.signedIn, sync.email, sync.serverUrl), (true, email, 'https://sync.test'));
    await waitUntil('first sync', () => sync.status == SyncStatus.idle && sync.lastOk != null);

    expect(states, containsAllInOrder([SyncStatus.syncing, SyncStatus.idle]));
    expect(sync.summary, 'On');
    expect(server.recordsOf(email).keys, ['water_logs/$water']);
    final saved = (await store.read())!;
    expect((saved.serverUrl, saved.email), ('https://sync.test', email));
    expect(await setting(db, SyncKeys.server), 'https://sync.test');
    expect(await setting(db, SyncKeys.email), email);
    expect(await setting(db, SyncKeys.deviceId), isNotNull);
  });

  test('sign-in problems come back in plain words', () async {
    final sync = open();
    await sync.start();
    expect(await sync.signIn(server: ' ', email: email, password: password), startsWith('Enter your server’s address'));
    expect(await sync.signIn(server: 'sync.test', email: 'me at ojas', password: password), 'Enter your email address.');
    expect(await sync.register(server: 'sync.test', email: email, password: 'short'), 'Passwords have at least 8 characters.');
    expect(await sync.register(server: 'sync.test', email: email, password: password),
        'That email already has an account. Sign in instead.');
    expect(await sync.signIn(server: 'sync.test', email: email, password: 'not the password'),
        'That email and password don’t match.');
    server.intercept = (_) async => throw http.ClientException('Failed host lookup');
    expect(await sync.signIn(server: 'sync.test', email: email, password: password),
        'Can’t reach the server. Check your connection and the address.');
    expect((sync.signedIn, sync.busy), (false, false));
    expect(await store.read(), isNull);
  });

  test('creating an account signs in to it', () async {
    final sync = open();
    await sync.start();
    expect(await sync.register(server: 'https://sync.test/', email: 'new@ojas.test', password: password), isNull);
    expect(server.hasUser('new@ojas.test'), isTrue);
    await waitUntil('first sync', () => sync.lastOk != null);
  });

  test('a local change syncs shortly after, and the run’s own writes start nothing more', () async {
    final sync = await signedIn();
    final before = server.syncCalls;
    final water = await WaterRepository(db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await waitUntil('change seen', () => sync.pending);
    await waitUntil('change sent', () => server.recordsOf(email).containsKey('water_logs/$water'));
    await waitUntil('run done', () => sync.status == SyncStatus.idle);
    expect(sync.pending, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    // One push and one pull, then quiet: saving the cursor is not a change.
    expect(server.syncCalls - before, 2);
  });

  test('changes made while a run is going are synced after it', () async {
    final sync = await signedIn();
    // Hold the next pull until a change has been made during the run.
    final gate = Completer<void>();
    server.intercept = (req) async {
      if (req.url.path == '/v1/sync' && !gate.isCompleted) await gate.future;
      return null;
    };
    final run = sync.syncNow();
    await waitUntil('running', () => server.syncCalls > 0 && sync.status == SyncStatus.syncing);
    final water = await WaterRepository(db).add('2026-12-21', 300, DateTime(2026, 12, 21, 10));
    gate.complete();
    await run;
    server.intercept = null;
    await waitUntil('late change sent', () => server.recordsOf(email).containsKey('water_logs/$water'));
  });

  test('automatic runs wait at least the minimum gap', () async {
    final sync = await signedIn(changeDelay: const Duration(milliseconds: 20), minGap: const Duration(milliseconds: 900));
    final before = server.syncCalls;
    await WaterRepository(db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(server.syncCalls, before);
    await waitUntil('gap over', () => server.syncCalls > before, limit: const Duration(seconds: 3));
    expect(sync.signedIn, isTrue);
  });

  test('signing out ends the sign-in on the server and keeps the data', () async {
    final sync = await signedIn();
    await WaterRepository(db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    final refresh = (await store.read())!.refreshToken;
    await sync.signOut();
    expect((sync.status, sync.signedIn), (SyncStatus.signedOut, false));
    expect(await store.read(), isNull);
    await waitUntil('server told', () => !server.refreshWorks(refresh));
    expect(await db.select(db.waterLogs).get(), hasLength(1));
  });

  test('signing out in the middle of a slow run doesn’t wait for the server', () async {
    final sync = await signedIn();
    server.intercept = (req) async {
      if (req.url.path == '/v1/sync') await Completer<void>().future;
      return null;
    };
    unawaited(sync.syncNow());
    await waitUntil('running', () => sync.status == SyncStatus.syncing);
    await sync.signOut().timeout(const Duration(seconds: 2));
    expect(sync.status, SyncStatus.signedOut);
    await waitUntil('server told', () => server.log.last == 'POST /v1/auth/logout');
  });

  test('signing out is done on the phone before a sleeping server answers', () async {
    final sync = await signedIn();
    final refresh = (await store.read())!.refreshToken;
    // Erasing data straight after must not wait for the server to wake up.
    server.delay = const Duration(seconds: 2);
    final watch = Stopwatch()..start();
    await sync.signOut();
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    expect((sync.signedIn, sync.waking), (false, false));
    expect(await store.read(), isNull);
    await waitUntil('server told', () => !server.refreshWorks(refresh));
  });

  test('deleting the cloud copy removes the account and signs out', () async {
    final sync = await signedIn();
    await sync.refreshAccount();
    expect(sync.account?.records, 0);
    expect(await sync.deleteCloudCopy(), isNull);
    expect(server.hasUser(email), isFalse);
    expect(sync.status, SyncStatus.signedOut);
    expect(sync.message, 'Cloud copy deleted. Everything is still on this phone.');
    expect(await store.read(), isNull);
    expect(await setting(db, SyncKeys.deviceId), isNull);
    expect(sync.lastOk, isNull);
  });

  test('no run starts while the cloud copy is being deleted', () async {
    final sync = await signedIn();
    final gate = Completer<void>();
    server.intercept = (req) async {
      if (req.method == 'DELETE') await gate.future;
      return null;
    };
    final before = server.syncCalls;
    final deleting = sync.deleteCloudCopy();
    await waitUntil('deleting', () => server.log.last == 'DELETE /v1/me');
    // A change and a tap on Sync now while the server works on it.
    await WaterRepository(db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await sync.syncNow();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(server.syncCalls, before);
    gate.complete();
    expect(await deleting, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((sync.signedIn, server.syncCalls), (false, before));
  });

  test('when the cloud copy can’t be deleted, changes made meanwhile still go up', () async {
    final sync = await signedIn();
    final gate = Completer<void>();
    server.intercept = (req) async {
      if (req.method != 'DELETE') return null;
      await gate.future;
      throw http.ClientException('Connection reset');
    };
    final deleting = sync.deleteCloudCopy();
    await waitUntil('deleting', () => server.log.last == 'DELETE /v1/me');
    final water = await WaterRepository(db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await waitUntil('change seen', () => sync.pending);
    gate.complete();
    expect(await deleting, 'Can’t reach the server. Check your connection and the address.');
    expect(sync.signedIn, isTrue);
    await waitUntil('change sent', () => server.recordsOf(email).containsKey('water_logs/$water'));
  });

  test('a sign-in turned away for now asks to try again instead of promising a retry', () async {
    final sync = open();
    await sync.start();
    server.intercept = (_) async =>
        FakeSyncServer.error(429, 'rate_limited', 'Slow down.', headers: {'retry-after': '20'});
    expect(await sync.signIn(server: 'sync.test', email: email, password: password),
        'The server asked for a short break. Try again in 20 seconds.');
    server.intercept = (_) async => FakeSyncServer.error(503, 'unavailable', 'Try later.');
    expect(await sync.signIn(server: 'sync.test', email: email, password: password),
        'The server ran into a problem. Try again in a few minutes.');
    expect(sync.signedIn, isFalse);
  });

  test('when the server ends the sign-in, the phone signs out and says so', () async {
    final sync = await signedIn();
    // A copy of the refresh token was used elsewhere: the whole sign-in ends.
    final copy = SyncApi('https://sync.test', client: server.client)..refreshToken = (await store.read())!.refreshToken;
    await copy.refresh();
    server.expireAccessTokens();
    await sync.syncNow();
    expect(sync.status, SyncStatus.signedOut);
    expect(sync.message, 'Your sign-in has ended. Sign in again to keep syncing.');
    expect(await store.read(), isNull);
  });

  test('refreshed tokens are saved, so the next launch is still signed in', () async {
    final sync = await signedIn();
    final first = (await store.read())!.refreshToken;
    server.expireAccessTokens();
    await sync.syncNow();
    final next = (await store.read())!.refreshToken;
    expect(next, isNot(first));
    expect(server.refreshWorks(next), isTrue);
    expect(sync.status, SyncStatus.idle);
  });

  test('offline: the error says so, the last success stays, and the next try works', () async {
    final sync = await signedIn();
    final last = sync.lastOk;
    server.intercept = (_) async => throw http.ClientException('No route to host');
    await sync.syncNow();
    expect((sync.status, sync.summary), (SyncStatus.error, 'Paused'));
    expect(sync.message, 'Can’t reach the server. Check your connection and the address.');
    expect(sync.lastOk, last);
    server.intercept = null;
    await sync.syncNow();
    expect((sync.status, sync.message), (SyncStatus.idle, null));
  });

  test('a saved sign-in is picked up at start and syncs', () async {
    final api = SyncApi('https://sync.test', client: server.client);
    final session = await api.login(email, password, 'Test phone');
    final saved = MemoryTokenStore(SyncCredentials(
      serverUrl: 'https://sync.test',
      email: email,
      userId: session.user.id,
      accessToken: session.accessToken,
      refreshToken: session.refreshToken,
    ));
    final sync = open(tokens: saved);
    await sync.start();
    expect(sync.signedIn, isTrue);
    await waitUntil('synced at start', () => sync.lastOk != null);
  });

  test('after a restore, sync starts over from the beginning', () async {
    final sync = await signedIn(changeDelay: const Duration(minutes: 5));
    await WaterRepository(db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await sync.syncNow();
    expect(await setting(db, SyncKeys.cursor), isNot('0'));
    final device = await setting(db, SyncKeys.deviceId);
    final before = server.syncBodies.length;
    await sync.resetAfterRestore();
    await waitUntil('ran again', () => server.syncBodies.length > before && sync.lastOk != null);
    expect(server.syncBodies[before]['cursor'], 0);
    expect(server.syncBodies[before]['changes'], hasLength(1));
    expect(server.syncBodies[before]['device_id'], isNot(device));
  });

  test('a restore holds sync: a run going stops first, none starts during it, one runs after', () async {
    final sync = await signedIn(changeDelay: const Duration(minutes: 5));
    final slow = Completer<void>();
    server.intercept = (req) async {
      if (req.url.path == '/v1/sync' && !slow.isCompleted) await slow.future;
      return null;
    };
    await WaterRepository(db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    final going = sync.syncNow();
    await waitUntil('a run going', () => sync.status == SyncStatus.syncing);

    final began = Completer<void>();
    final gate = Completer<void>();
    final restore = sync.pausedFor(() async {
      began.complete();
      await gate.future;
      return 7;
    });
    await began.future;
    expect(sync.status, isNot(SyncStatus.syncing), reason: 'the run going was stopped first');
    await going;
    server.intercept = null;
    final calls = server.syncCalls;

    // A tap on Sync now and a change while the restore runs start nothing.
    await sync.syncNow();
    await WaterRepository(db).add('2026-12-21', 300, DateTime(2026, 12, 21, 10));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(server.syncCalls, calls);

    gate.complete();
    expect(await restore, 7);
    await waitUntil('ran after', () => server.syncCalls > calls && sync.status == SyncStatus.idle);

    // A restore that fails lets go of sync too.
    await expectLater(sync.pausedFor<void>(() async => throw StateError('no')), throwsStateError);
    final after = server.syncCalls;
    await sync.syncNow();
    expect(server.syncCalls, greaterThan(after));
  });

  test('a server check tells awake, asleep, wrong and unreachable apart', () async {
    final sync = open();
    await sync.start();
    expect(await sync.checkServer('sync.test'), ServerCheck.awake);
    expect(await sync.checkServer('not a server'), ServerCheck.invalid);
    server.intercept = (_) async => http.Response('<html>Hello</html>', 200);
    expect(await sync.checkServer('sync.test'), ServerCheck.notOjas);
    server.intercept = (_) async => throw http.ClientException('Failed host lookup');
    expect(await sync.checkServer('sync.test'), ServerCheck.unreachable);
    expect(sync.checking, isFalse);
  });
}
