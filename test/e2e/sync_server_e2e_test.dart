/// Phones syncing through the real Go server (server/), not the fake one.
///
/// Skipped unless OJAS_SERVER names a running server, for example:
///   cd server && go run ./cmd/server          (serves http://localhost:8080)
///   OJAS_SERVER=http://127.0.0.1:8080 flutter test test/e2e
///
/// Each run signs up a new account, so it can run against any server.
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/data/rows.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/body/body_repository.dart';
import 'package:ojastrack/features/sync/sync_api.dart';
import 'package:ojastrack/features/sync/sync_engine.dart';

import '../sync_engine_test.dart' show contents, edit, nowSeconds, waterCount;

final _server = Platform.environment['OJAS_SERVER'];
final Object _skip = _server == null ? 'Set OJAS_SERVER to a running server to run these' : false;

/// One phone: its own database and a sign-in to the real server.
class Phone {
  Phone._(this.db, this.api, this.engine);

  final OjasDatabase db;
  final SyncApi api;
  final SyncEngine engine;

  static Future<Phone> open(String email, String password, {bool register = false, int pageSize = 500}) async {
    final db = OjasDatabase(NativeDatabase.memory());
    final api = SyncApi(_server!);
    await _auth(() => register
        ? api.register(email, password, 'Test phone')
        : api.login(email, password, 'Test phone'));
    final phone = Phone._(db, api, SyncEngine(db, api, pageSize: pageSize));
    addTearDown(phone.close);
    return phone;
  }

  Future<SyncReport> sync() => engine.run();

  Future<void> close() async {
    api.close();
    await db.close();
  }
}

/// The server allows 10 sign-in calls a minute from one address; these
/// tests make a few more, so a refused one waits as the server asks.
Future<T> _auth<T>(Future<T> Function() call) async {
  for (var tries = 0;; tries++) {
    try {
      return await call();
    } on SyncRateLimited catch (e) {
      if (tries >= 2) rethrow;
      await Future<void>.delayed(e.retryAfter + const Duration(seconds: 1));
    }
  }
}

String _newEmail(String tag) => 'e2e-$tag-${DateTime.now().microsecondsSinceEpoch}@ojas.test';
const _password = 'correct horse battery';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('two phones and a new one end up the same through the server', () async {
    final email = _newEmail('sync');
    final a = await Phone.open(email, _password, register: true);
    final b = await Phone.open(email, _password);

    final water = WaterRepository(a.db);
    final w1 = await water.add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await water.add('2026-12-21', 500, DateTime(2026, 12, 21, 11));
    final meal = await MealRepository(a.db).add(
      '2026-12-21',
      DateTime(2026, 12, 21, 13),
      const MealValues(slot: 'Lunch', description: 'Dal, rice and curd', proteinG: 24),
    );
    await ScheduleRepository(a.db).add(ActivitiesCompanion.insert(
      title: 'Morning walk',
      category: KCategory.routine,
      startMin: 7 * 60,
      durationMin: 30,
      repeat: RepeatKind.days,
    ));
    await SettingsRepository(a.db).set(KSettings.keyPack, 'aurora');
    await SettingsRepository(a.db).set('sync_marker', 'stays on phone a');
    await BodyRepository(a.db).add(at: DateTime(2026, 12, 21, 7, 5), weightKg: 72.4);

    final sent = await a.sync();
    expect(sent.accepted, greaterThanOrEqualTo(6), reason: '$sent');
    expect(sent.ignored, 0);
    final got = await b.sync();
    expect(got.applied, sent.accepted, reason: '$got');
    expect(await contents(b.db), await contents(a.db));
    // Device-only settings never leave the phone.
    final marker = await (b.db.select(b.db.appSettings)..where((s) => s.key.equals('sync_marker'))).getSingleOrNull();
    expect(marker, isNull);

    // Each phone edits a different row: both edits arrive everywhere.
    final t = nowSeconds() + 60;
    await edit(b.db, 'water_logs', w1, {'ml': 300}, t);
    await edit(a.db, 'meal_logs', meal, {'protein_g': 30.0}, t + 1);
    await a.sync();
    await b.sync();
    await a.sync();
    expect(await contents(b.db), await contents(a.db));
    final w1OnA = await (a.db.select(a.db.waterLogs)..where((w) => w.id.equals(w1))).getSingle();
    expect(w1OnA.ml, 300);

    // Both edit the same row: the newer edit wins on both.
    await edit(a.db, 'water_logs', w1, {'ml': 350}, t + 5);
    await edit(b.db, 'water_logs', w1, {'ml': 400}, t + 9);
    await a.sync();
    await b.sync();
    await a.sync();
    expect(await contents(b.db), await contents(a.db));
    expect((await (a.db.select(a.db.waterLogs)..where((w) => w.id.equals(w1))).getSingle()).ml, 400);

    // A tie (the same second) ends with the server's copy on both.
    await edit(a.db, 'water_logs', w1, {'ml': 600}, t + 20);
    await edit(b.db, 'water_logs', w1, {'ml': 700}, t + 20);
    await a.sync();
    await b.sync();
    await a.sync();
    expect(await contents(b.db), await contents(a.db));
    expect((await (b.db.select(b.db.waterLogs)..where((w) => w.id.equals(w1))).getSingle()).ml, 600);

    // A soft delete travels like an edit.
    await edit(a.db, 'meal_logs', meal, {'deleted_at': t + 30}, t + 30);
    await a.sync();
    await b.sync();
    final mealOnB = await (b.db.select(b.db.mealLogs)..where((m) => m.id.equals(meal))).getSingle();
    expect(mealOnB.deletedAt, isNotNull);

    // Many rows: pushed in batches and pulled over several pages.
    final many = WaterRepository(b.db);
    for (var i = 0; i < 1200; i++) {
      await many.add('2026-11-${(i % 28 + 1).toString().padLeft(2, '0')}', 100 + i % 7, DateTime(2026, 11, i % 28 + 1, 8));
    }
    final big = await b.sync();
    expect(big.accepted, greaterThanOrEqualTo(1200), reason: '$big');
    final down = await a.sync();
    expect(down.pages, greaterThanOrEqualTo(3), reason: '$down');
    expect(await waterCount(a.db), await waterCount(b.db));
    expect(await contents(b.db), await contents(a.db));

    // A new phone gets everything on its first sync.
    final c = await Phone.open(email, _password, pageSize: 1000);
    await c.sync();
    expect(await contents(c.db), await contents(a.db));

    // The server counts every row once, and exports them all.
    final rows = (await contents(a.db)).length;
    final account = await a.api.me();
    expect(account.records, rows);
    final export = await a.api.export();
    expect(export.records.length, rows);
  }, skip: _skip, timeout: const Timeout(Duration(minutes: 3)));

  test('tokens rotate, a copied refresh token is caught, and the account can be deleted', () async {
    final email = _newEmail('tokens');
    final phone = await Phone.open(email, _password, register: true);
    final first = phone.api.refreshToken!;
    final session = await _auth(phone.api.refresh);
    expect(session.refreshToken, isNot(first));
    expect(phone.api.refreshToken, session.refreshToken);
    await phone.sync();

    // Someone replays the old refresh token: the whole family is revoked.
    final thief = SyncApi(_server!)..refreshToken = first;
    addTearDown(thief.close);
    await expectLater(_auth(thief.refresh), throwsA(isA<SyncUnauthorized>()));
    await expectLater(_auth(phone.api.refresh), throwsA(isA<SyncUnauthorized>()));

    // Signed in again, the phone can delete the account and its data.
    final again = await Phone.open(email, _password);
    await again.sync();
    await again.api.deleteMe();
    final gone = SyncApi(_server!);
    addTearDown(gone.close);
    await expectLater(_auth(() => gone.login(email, _password, 'Test phone')), throwsA(isA<SyncUnauthorized>()));
  }, skip: _skip, timeout: const Timeout(Duration(minutes: 4)));

  test('a restored backup wins on the server and the other phone', () async {
    final email = _newEmail('restore');
    final a = await Phone.open(email, _password, register: true);
    final b = await Phone.open(email, _password);
    final water = WaterRepository(a.db);
    final w1 = await water.add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await water.add('2026-12-21', 500, DateTime(2026, 12, 21, 11));
    await a.sync();
    await b.sync();
    final codec = RowCodec(a.db);
    final backup = await codec.read(a.db.waterLogs);

    final later = nowSeconds() + 5;
    await edit(b.db, 'water_logs', w1, {'ml': 999}, later);
    final w3 = await WaterRepository(b.db).add('2026-12-22', 750, DateTime(2026, 12, 22, 8));
    await b.sync();
    await a.sync();

    await a.db.customStatement('DELETE FROM water_logs');
    await codec.write(a.db.waterLogs, backup);
    await SyncEngine.claimRestore(a.db, now: fromUnixSeconds(later + 60));
    final restored = await a.sync();
    expect(restored.buried, 1, reason: '$restored');
    await b.sync();

    expect(await contents(b.db), await contents(a.db));
    final onB = {for (final w in await b.db.select(b.db.waterLogs).get()) w.id: w};
    expect(onB[w1]!.ml, 250);
    expect(onB[w3]!.deletedAt, isNotNull);
  }, skip: _skip, timeout: const Timeout(Duration(minutes: 4)));
}
