import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/masters_repository.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/data/rows.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/sync/sync_api.dart';
import 'package:ojastrack/features/sync/sync_engine.dart';

import 'support/fake_sync_server.dart';

const email = 'me@ojas.test';
const password = 'correct horse';

/// One phone: its own database, signed in to the fake server.
class Phone {
  Phone._(this.db, this.api, this.engine);

  final OjasDatabase db;
  final SyncApi api;
  final SyncEngine engine;

  static Future<Phone> signIn(FakeSyncServer server, {int batchRows = 200, int pageSize = 500}) async {
    final db = OjasDatabase(NativeDatabase.memory());
    final api = SyncApi('https://sync.test', client: server.client);
    await api.login(email, password, 'Test phone');
    final phone = Phone._(db, api, SyncEngine(db, api, batchRows: batchRows, pageSize: pageSize));
    addTearDown(phone.close);
    return phone;
  }

  Future<SyncReport> sync() => engine.run();

  Future<void> close() async {
    api.close();
    await db.close();
  }
}

int nowSeconds() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// Everything that syncs, by "table/id", without device-only settings.
Future<Map<String, Map<String, Object?>>> contents(OjasDatabase db) async {
  final codec = RowCodec(db);
  final out = <String, Map<String, Object?>>{};
  for (final t in codec.syncTables) {
    final key = codec.keyColumn(t);
    for (final row in await codec.read(t)) {
      final id = row[key] as String;
      if (t.actualTableName == 'app_settings' && isDeviceOnlySetting(id)) continue;
      out['${t.actualTableName}/$id'] = row;
    }
  }
  return out;
}

/// An edit made at second [at]: sets [values] and updated_at.
Future<void> edit(OjasDatabase db, String table, String id, Map<String, Object?> values, int at) =>
    db.customStatement(
      'UPDATE "$table" SET ${[for (final k in values.keys) '"$k" = ?', 'updated_at = ?'].join(', ')} WHERE id = ?',
      [...values.values, at, id],
    );

Future<String?> setting(OjasDatabase db, String key) async =>
    (await (db.select(db.appSettings)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

Future<int> waterCount(OjasDatabase db) async => (await db.select(db.waterLogs).get()).length;

Map<String, Object?> waterRow(String id, int ml, int at) => {
      'id': id,
      'day': '2026-12-21',
      'logged_at': at,
      'ml': ml,
      'created_at': at,
      'updated_at': at,
      'deleted_at': null,
    };

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late FakeSyncServer server;
  setUp(() => server = FakeSyncServer()..addUser(email, password));

  test('two phones end up the same after adds, edits, deletes and conflicting edits', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);

    final water = WaterRepository(a.db);
    final w1 = await water.add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    final w2 = await water.add('2026-12-21', 500, DateTime(2026, 12, 21, 11));
    final meal = await MealRepository(a.db).add(
      '2026-12-21',
      DateTime(2026, 12, 21, 13),
      const MealValues(slot: 'Lunch', description: 'Dal, rice and curd', proteinG: 24),
    );
    final walk = await ScheduleRepository(a.db).add(ActivitiesCompanion.insert(
      title: 'Morning walk',
      category: KCategory.routine,
      startMin: 7 * 60,
      durationMin: 30,
      repeat: RepeatKind.days,
    ));
    await SettingsRepository(a.db).set(KSettings.keyPack, 'aurora');

    final sent = await a.sync();
    expect((sent.sent, sent.accepted), (5, 5));
    final received = await b.sync();
    expect((received.pulled, received.applied), (5, 5));
    expect(await contents(b.db), await contents(a.db));

    // Both phones edit; the newer edit of each row wins on both.
    final t = nowSeconds() + 100;
    await edit(b.db, 'water_logs', w1, {'ml': 300}, t + 10);
    await edit(a.db, 'water_logs', w1, {'ml': 280}, t + 5);
    await edit(a.db, 'water_logs', w2, {'ml': 750}, t + 20);
    await edit(b.db, 'water_logs', w2, {'ml': 600}, t + 15);
    await edit(b.db, 'meal_logs', meal, {'deleted_at': t + 10}, t + 10);
    await edit(a.db, 'activities', walk, {'title': 'Evening walk'}, t + 12);
    final w3 = await WaterRepository(b.db).add('2026-12-22', 400, DateTime(2026, 12, 22, 8));

    await a.sync();
    await b.sync();
    await a.sync();
    final onA = await contents(a.db);
    expect(await contents(b.db), onA);
    expect(onA['water_logs/$w1']!['ml'], 300);
    expect(onA['water_logs/$w2']!['ml'], 750);
    expect(onA['water_logs/$w3']!['ml'], 400);
    expect(onA['meal_logs/$meal']!['deleted_at'], t + 10);
    expect(onA['activities/$walk']!['title'], 'Evening walk');
    // A soft delete arrives as a row the app's lists leave out.
    expect(await MealRepository(a.db).watchSince('2026-12-01').first, isEmpty);
    expect(server.recordsOf(email)['meal_logs/$meal']!.deleted, isTrue);
  });

  test('device-only settings never leave the phone and a pull never overwrites them', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    final settings = SettingsRepository(a.db);
    await settings.set(KSettings.keyPack, 'aurora');
    for (final key in ['lock_on', 'sync_server', 'backup_auto', 'health_steps', AlertPrefs.keyAsked]) {
      await settings.set(key, 'true');
    }
    await a.sync();
    expect(
      server.recordsOf(email).keys.where((k) => k.startsWith('app_settings/')).toSet(),
      {'app_settings/${KSettings.keyPack}'},
    );

    // Even when a server holds such keys, phone B keeps its own.
    await SettingsRepository(b.db).set('lock_on', 'false');
    final later = nowSeconds() + 3600;
    server
      ..put(email, 'app_settings', 'lock_on', {'key': 'lock_on', 'value': 'true', 'updated_at': later}, updatedAt: later)
      ..put(email, 'app_settings', SyncKeys.cursor, {'key': SyncKeys.cursor, 'value': '999', 'updated_at': later},
          updatedAt: later);
    await b.sync();
    expect(await setting(b.db, 'lock_on'), 'false');
    expect(await setting(b.db, KSettings.keyPack), 'aurora');
    expect(await setting(b.db, SyncKeys.cursor), '3');
    expect(await setting(b.db, 'backup_auto'), isNull);
  });

  test('changes go up in batches and come down in pages, leaving out the phone’s own', () async {
    final a = await Phone.signIn(server, batchRows: 5);
    final b = await Phone.signIn(server, pageSize: 4);
    for (var i = 0; i < 23; i++) {
      await WaterRepository(a.db).add('2026-12-21', 100 + i, DateTime(2026, 12, 21, 8, i));
    }

    final up = await a.sync();
    final pushes = [for (final body in server.syncBodies) if (body['limit'] == 0) body];
    expect([for (final p in pushes) (p['changes'] as List).length], [5, 5, 5, 5, 3]);
    expect(up.accepted, 23);
    // Its own records come back to it as nothing, but the cursor moves on.
    expect((up.pulled, up.pages), (0, 1));
    expect(await setting(a.db, SyncKeys.cursor), '23');

    final down = await b.sync();
    expect((down.pulled, down.applied, down.pages), (23, 23, 6));
    expect(await waterCount(b.db), 23);
    expect(await setting(b.db, SyncKeys.cursor), '23');
    expect(await contents(b.db), await contents(a.db));
  });

  test('rows pulled from another phone are not sent back', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    final old = nowSeconds() - 3600;
    for (var i = 0; i < 3; i++) {
      final id = await WaterRepository(a.db).add('2026-12-21', 200, DateTime(2026, 12, 21, 9, i));
      await edit(a.db, 'water_logs', id, {}, old);
    }
    await a.sync();
    await b.sync();
    final again = await b.sync();
    expect(again.sent, 0);
  });

  test('an expired access token is refreshed once and the request tried again', () async {
    final a = await Phone.signIn(server);
    final saved = <SyncSession>[];
    a.api.onSession = (s) async => saved.add(s);
    final first = a.api.refreshToken!;
    await WaterRepository(a.db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));

    server.expireAccessTokens();
    final report = await a.sync();
    expect(report.accepted, 1);
    expect(server.log.where((l) => l == 'POST /v1/auth/refresh'), hasLength(1));
    expect(saved.single.refreshToken, a.api.refreshToken);
    expect(server.refreshWorks(first), isFalse);
    expect(server.refreshWorks(a.api.refreshToken!), isTrue);

    // A refresh token used twice ends that sign-in everywhere.
    final copy = SyncApi('https://sync.test', client: server.client)..refreshToken = first;
    await expectLater(copy.refresh(), throwsA(isA<SyncUnauthorized>().having((e) => e.code, 'code', 'token_reused')));
    expect(server.refreshWorks(a.api.refreshToken!), isFalse);
    server.expireAccessTokens();
    await expectLater(a.sync(), throwsA(isA<SyncUnauthorized>()));
  });

  test('a run cut short while sending keeps what went up, and the next one goes on from there', () async {
    final a = await Phone.signIn(server, batchRows: 3);
    final old = nowSeconds() - 3600;
    for (var i = 0; i < 10; i++) {
      final id = await WaterRepository(a.db).add('2026-12-21', 100 + i, DateTime(2026, 12, 21, 8, i));
      // Changed a minute apart, newest first in the table.
      await edit(a.db, 'water_logs', id, {}, old + (9 - i) * 60);
    }
    var calls = 0;
    server.intercept = (req) async {
      if (req.url.path == '/v1/sync' && ++calls == 3) throw http.ClientException('Connection reset');
      return null;
    };
    await expectLater(a.sync(), throwsA(isA<SyncOffline>()));
    // The six oldest went up, and the watermark stands at the last of them.
    expect(server.recordsOf(email), hasLength(6));
    expect(await setting(a.db, SyncKeys.pushedAt), '${old + 5 * 60}');
    expect(await setting(a.db, SyncKeys.lastOk), isNull);

    server.intercept = null;
    final report = await a.sync();
    // Only the rows from that minute on go again; the server already has the first.
    expect((report.sent, report.accepted, report.ignored), (5, 4, 1));
    expect(server.recordsOf(email), hasLength(10));
    expect(await setting(a.db, SyncKeys.lastOk), isNotNull);
  });

  test('a big push that the server keeps cutting short still gets there over a few runs', () async {
    final a = await Phone.signIn(server, batchRows: 4);
    final old = nowSeconds() - 3600;
    for (var i = 0; i < 20; i++) {
      final id = await WaterRepository(a.db).add('2026-12-21', 100 + i, DateTime(2026, 12, 21, 8, i));
      await edit(a.db, 'water_logs', id, {}, old + i * 60);
    }
    // The server takes three requests a run and then asks for a break, as
    // its limit on requests a minute would for a push of thousands of rows.
    var allowed = 0;
    server.intercept = (req) async {
      if (req.url.path != '/v1/sync' || allowed-- > 0) return null;
      return FakeSyncServer.error(429, 'rate_limited', 'Slow down.', headers: {'retry-after': '1'});
    };
    var runs = 0;
    while (true) {
      allowed = 3;
      runs++;
      try {
        await a.sync();
        break;
      } on SyncRateLimited {
        if (runs == 6) fail('The push never got past the limit');
      }
    }
    expect(runs, 3);
    expect(server.recordsOf(email), hasLength(20));
  });

  test('a run cut short while receiving keeps the pages it applied and carries on from there', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server, pageSize: 3);
    for (var i = 0; i < 10; i++) {
      await WaterRepository(a.db).add('2026-12-21', 100 + i, DateTime(2026, 12, 21, 8, i));
    }
    await a.sync();

    var pulls = 0;
    server.intercept = (req) async {
      if (req.url.path != '/v1/sync') return null;
      final body = jsonDecode(req.body) as Map<String, Object?>;
      if (body['limit'] != 0 && ++pulls == 3) return FakeSyncServer.error(503, 'unavailable', 'Try again later.');
      return null;
    };
    await expectLater(b.sync(), throwsA(isA<SyncServerError>()));
    expect(await waterCount(b.db), 6);
    expect(await setting(b.db, SyncKeys.cursor), '6');
    expect(await setting(b.db, SyncKeys.lastOk), isNull);

    server.intercept = null;
    final before = server.syncBodies.length;
    await b.sync();
    // The run may send first what it stored (limit 0); its pull goes on.
    expect(server.syncBodies.skip(before).firstWhere((body) => body['limit'] != 0)['cursor'], 6);
    expect(await waterCount(b.db), 10);
    expect(await contents(b.db), await contents(a.db));
  });

  test('after an update, a run reads everything again once, so what the older version skipped arrives', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    // Phone A, on this version, adds a food and gives a meal a picture.
    final at = nowSeconds() - 60;
    final food = await MastersRepository(a.db, now: () => fromUnixSeconds(at))
        .addFood(FoodItemsCompanion.insert(name: 'Sattu', protein: 20));
    final meal = await a.db.into(a.db.savedMeals).insertReturning(SavedMealsCompanion.insert(
          description: 'Poha',
          proteinG: 6,
          picture: const Value('poha'),
          createdAt: Value(fromUnixSeconds(at)),
          updatedAt: Value(fromUnixSeconds(at)),
        ));
    await a.sync();
    // Phone B, on a version without foods or meal pictures, kept the meal
    // without its picture, skipped the food, and its cursor went past both.
    final row = (await RowCodec(a.db).readOne(a.db.savedMeals, meal.id))!;
    await RowCodec(b.db).write(b.db.savedMeals, [
      {...row, 'picture': null},
    ]);
    final top = server.recordsOf(email).values.fold(0, (n, r) => r.seq > n ? r.seq : n);
    await SettingsRepository(b.db).set(SyncKeys.cursor, '$top');

    final report = await b.sync();
    expect((report.pulled, report.applied), (2, 2));
    expect((await b.db.select(b.db.foodItems).getSingle()).id, food);
    expect((await b.db.select(b.db.savedMeals).getSingle()).picture, 'poha');
    expect(await setting(b.db, SyncKeys.schema), '${b.db.schemaVersion}');
    expect(await contents(b.db), await contents(a.db));

    // Only once: the next run goes on from the cursor it saved.
    final before = server.syncBodies.length;
    final next = await b.sync();
    expect(server.syncBodies.skip(before).firstWhere((body) => body['limit'] != 0)['cursor'], top);
    expect(next.pulled, 0);
  });

  test('reading everything again, cut short, carries on from where it stopped', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server, pageSize: 3);
    for (var i = 0; i < 10; i++) {
      await WaterRepository(a.db).add('2026-12-21', 100 + i, DateTime(2026, 12, 21, 8, i));
    }
    await a.sync();
    await b.sync();
    expect(await setting(b.db, SyncKeys.cursor), '10');
    // As if B had just been updated: it hasn't read everything again since.
    await (b.db.delete(b.db.appSettings)..where((s) => s.key.equals(SyncKeys.schema))).go();

    var pulls = 0;
    server.intercept = (req) async {
      if (req.url.path != '/v1/sync') return null;
      final body = jsonDecode(req.body) as Map<String, Object?>;
      if (body['limit'] != 0 && ++pulls == 3) return FakeSyncServer.error(503, 'unavailable', 'Try again later.');
      return null;
    };
    await expectLater(b.sync(), throwsA(isA<SyncServerError>()));
    expect(await setting(b.db, SyncKeys.cursor), '6');

    server.intercept = null;
    final before = server.syncBodies.length;
    await b.sync();
    expect(server.syncBodies.skip(before).firstWhere((body) => body['limit'] != 0)['cursor'], 6,
        reason: 'it goes on, rather than starting from 0 again');
    expect(await setting(b.db, SyncKeys.cursor), '10');
    expect(await contents(b.db), await contents(a.db));
  });

  test('a row from a phone on an older version keeps the columns it doesn’t know, such as a meal’s picture', () async {
    final a = await Phone.signIn(server);
    final at = nowSeconds() - 120;
    final meal = await a.db.into(a.db.savedMeals).insertReturning(SavedMealsCompanion.insert(
          description: 'Poha',
          proteinG: 6,
          picture: const Value('poha'),
          createdAt: Value(fromUnixSeconds(at)),
          updatedAt: Value(fromUnixSeconds(at)),
        ));
    await a.sync();
    // That phone saves the meal again, with other numbers and no picture key.
    final row = (await RowCodec(a.db).readOne(a.db.savedMeals, meal.id))!..remove('picture');
    server.put(email, 'saved_meals', meal.id, {...row, 'protein_g': 8, 'updated_at': at + 60}, updatedAt: at + 60);
    final report = await a.sync();
    expect((report.pulled, report.applied), (1, 1));
    final mine = await a.db.select(a.db.savedMeals).getSingle();
    expect((mine.proteinG, mine.picture, mine.updatedAt), (8, 'poha', fromUnixSeconds(at + 60)));
  });

  test('two phones that record the same day’s outcome keep the same one', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    final gym = await ScheduleRepository(a.db).add(ActivitiesCompanion.insert(
      title: 'Gym',
      category: KCategory.workout,
      startMin: 18 * 60,
      durationMin: 60,
      repeat: RepeatKind.days,
    ));
    await a.sync();
    await b.sync();

    Future<String> outcome(Phone p, String day, OccurrenceStatus status, int at) async {
      await ScheduleRepository(p.db).setOutcome(gym, day, status: status);
      final row = await (p.db.select(p.db.occurrences)..where((o) => o.day.equals(day))).getSingle();
      await edit(p.db, 'occurrences', row.id, {}, at);
      return row.id;
    }

    // The newer outcome wins.
    final t = nowSeconds() + 100;
    final done = await outcome(a, '2026-12-22', OccurrenceStatus.done, t + 1);
    await outcome(b, '2026-12-22', OccurrenceStatus.missed, t);
    // A tie goes to the larger id.
    final x = await outcome(a, '2026-12-23', OccurrenceStatus.done, t + 5);
    final y = await outcome(b, '2026-12-23', OccurrenceStatus.missed, t + 5);

    await a.sync();
    await b.sync();
    await a.sync();
    for (final p in [a, b]) {
      final rows = await p.db.select(p.db.occurrences).get();
      expect(rows, hasLength(2));
      final first = rows.singleWhere((o) => o.day == '2026-12-22');
      expect((first.id, first.status), (done, OccurrenceStatus.done));
      expect(rows.singleWhere((o) => o.day == '2026-12-23').id, x.compareTo(y) > 0 ? x : y);
    }
    expect(await contents(b.db), await contents(a.db));
  });

  test('a tie in the same second goes to the copy the server kept', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    final w = await WaterRepository(a.db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await a.sync();
    await b.sync();
    final t = nowSeconds() + 100;
    await edit(a.db, 'water_logs', w, {'ml': 333}, t);
    await edit(b.db, 'water_logs', w, {'ml': 444}, t);
    await a.sync();
    await b.sync();
    await a.sync();
    expect((await a.db.select(a.db.waterLogs).getSingle()).ml, 333);
    expect((await b.db.select(b.db.waterLogs).getSingle()).ml, 333);
  });

  test('two phones that change the same built-in food keep one row, the newest, also when a reset crosses a change',
      () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    final t = nowSeconds() + 100;
    DateTime at(int seconds) => DateTime.fromMillisecondsSinceEpoch(seconds * 1000);

    // Each phone changes Paneer before it hears of the other's change.
    final id = await MastersRepository(a.db, now: () => at(t))
        .saveBuiltinFood('Paneer', FoodItemsCompanion.insert(name: 'Paneer', protein: 18));
    final sameId = await MastersRepository(b.db, now: () => at(t + 10))
        .saveBuiltinFood('paneer', FoodItemsCompanion.insert(name: 'Paneer', protein: 20, hidden: const Value(true)));
    expect(sameId, id);
    await a.sync();
    await b.sync();
    await a.sync();
    for (final p in [a, b]) {
      final rows = await p.db.select(p.db.foodItems).get();
      expect(rows, hasLength(1), reason: 'one row for the change, not one per phone');
      expect((rows.single.id, rows.single.protein, rows.single.hidden), (id, 20.0, true), reason: 'the newer change wins');
    }
    expect(await contents(b.db), await contents(a.db));
    expect([for (final k in server.recordsOf(email).keys) if (k.startsWith('foods/')) k], ['foods/$id']);

    // Reset on phone A, while phone B, offline, changes it once more just
    // before: the reset is newer, so the change is deleted on both phones.
    await MastersRepository(b.db, now: () => at(t + 15))
        .saveBuiltinFood('Paneer', FoodItemsCompanion.insert(name: 'Paneer', protein: 19));
    await MastersRepository(a.db, now: () => at(t + 20)).resetBuiltinFood('Paneer');
    await a.sync();
    await b.sync();
    await a.sync();
    for (final p in [a, b]) {
      expect(await MastersRepository(p.db).watchFoods().first, isEmpty);
      expect([for (final f in await p.db.select(p.db.foodItems).get()) (f.id, f.deletedAt)], [(id, at(t + 20))]);
    }
    expect(await contents(b.db), await contents(a.db));
    expect(server.recordsOf(email)['foods/$id']!.deleted, isTrue);

    // A new change on phone B brings the same row back on both.
    await MastersRepository(b.db, now: () => at(t + 30))
        .saveBuiltinFood('Paneer', FoodItemsCompanion.insert(name: 'Paneer', protein: 21));
    await b.sync();
    await a.sync();
    final back = await MastersRepository(a.db).watchFoods().first;
    expect([for (final f in back) (f.id, f.protein, f.hidden)], [(id, 21.0, false)]);
    expect(await a.db.select(a.db.foodItems).get(), hasLength(1));
    expect(await contents(b.db), await contents(a.db));

    // Phone A resets it again, and phone B, before it hears of that,
    // changes it later still: the change is newer and lives on both.
    await MastersRepository(a.db, now: () => at(t + 40)).resetBuiltinFood('Paneer');
    await a.sync();
    await MastersRepository(b.db, now: () => at(t + 45)).saveBuiltinFood(
        'Paneer', FoodItemsCompanion.insert(name: 'Paneer', protein: 22, servingLabel: const Value('cube')));
    await b.sync();
    await a.sync();
    for (final p in [a, b]) {
      final rows = await p.db.select(p.db.foodItems).get();
      expect([for (final f in rows) (f.id, f.protein, f.servingLabel, f.deletedAt)], [(id, 22.0, 'cube', null)]);
    }
    expect(await contents(b.db), await contents(a.db));
    expect(server.recordsOf(email)['foods/$id']!.deleted, isFalse);
  });

  test('unknown tables, photos and broken rows are skipped without holding back the rest', () async {
    final b = await Phone.signIn(server);
    final at = nowSeconds() - 60;
    server
      ..put(email, 'from_a_newer_app', 'x1', {'id': 'x1'})
      ..put(email, 'photos', 'p1', {'id': 'p1', 'kind': 'meal', 'day': '2026-12-21', 'taken_at': at})
      ..put(email, 'water_logs', 'missing', {'id': 'missing', 'day': '2026-12-21'})
      ..put(email, 'water_logs', 'typed', {...waterRow('typed', 0, at), 'ml': 'lots'})
      ..put(email, 'water_logs', 'fine', waterRow('fine', 300, at), updatedAt: at);
    final report = await b.sync();
    expect((report.pulled, report.applied, report.skipped), (5, 1, 4));
    expect((await b.db.select(b.db.waterLogs).getSingle()).id, 'fine');
    expect(await b.db.select(b.db.photos).get(), isEmpty);
    expect(await setting(b.db, SyncKeys.cursor), '5');
  });

  test('a row of a kind this version doesn’t know stays on the server, and lists still load', () async {
    final b = await Phone.signIn(server);
    final at = nowSeconds() - 60;
    Map<String, Object?> activity(String id, String category) => {
          'id': id,
          'created_at': at,
          'updated_at': at,
          'deleted_at': null,
          'title': 'Swim',
          'category': category,
          'start_min': 7 * 60,
          'duration_min': 30,
          'repeat': RepeatKind.days.name,
          'days_mask': 127,
          'active': 1,
        };
    // A newer version of the app on another phone has a category this one lacks.
    server
      ..put(email, 'activities', 'new-kind', activity('new-kind', 'aquatics'), updatedAt: at)
      ..put(email, 'activities', 'known', activity('known', KCategory.workout.name), updatedAt: at);
    final report = await b.sync();
    expect((report.pulled, report.applied, report.skipped), (2, 1, 1));
    final rows = await ScheduleRepository(b.db).watchActivities().first;
    expect([for (final r in rows) r.id], ['known']);
    expect(await setting(b.db, SyncKeys.cursor), '2');
  });

  test('a row from a phone whose clock runs ahead doesn’t stop later edits from going up', () async {
    final a = await Phone.signIn(server);
    final ahead = nowSeconds() + 3600;
    server.put(email, 'water_logs', 'ahead', waterRow('ahead', 500, ahead), updatedAt: ahead);
    await a.sync();
    expect(await waterCount(a.db), 1);
    final first = await WaterRepository(a.db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await a.sync();
    final second = await WaterRepository(a.db).add('2026-12-21', 350, DateTime(2026, 12, 21, 10));
    await a.sync();
    expect(server.recordsOf(email).keys, containsAll(['water_logs/$first', 'water_logs/$second']));
  });

  test('a row too big for the server stays on the phone and the rest still go', () async {
    final a = await Phone.signIn(server);
    final big = await ScheduleRepository(a.db).add(ActivitiesCompanion.insert(
      title: 'Reading',
      category: KCategory.focus,
      startMin: 21 * 60,
      durationMin: 30,
      repeat: RepeatKind.days,
      note: Value('x' * 1100000),
    ));
    final w = await WaterRepository(a.db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    final report = await a.sync();
    expect((report.sent, report.skipped), (1, 1));
    expect(server.recordsOf(email).keys, ['water_logs/$w']);
    expect(server.recordsOf(email).containsKey('activities/$big'), isFalse);
  });

  test('a server whose cursor stops moving does not keep the phone pulling', () async {
    final b = await Phone.signIn(server);
    server.intercept = (req) async => req.url.path == '/v1/sync'
        ? http.Response(jsonEncode({'accepted': 0, 'ignored': 0, 'changes': [], 'cursor': 0, 'more': true}), 200,
            headers: {'content-type': 'application/json'})
        : null;
    final report = await b.sync();
    expect(report.pages, 1);
  });

  test('changes since a moment leave out device-only settings and what the last run sent or stored', () async {
    final a = await Phone.signIn(server);
    final since = nowSeconds();
    await SettingsRepository(a.db).set('sync_server', 'https://sync.test');
    await SettingsRepository(a.db).set('lock_on', 'true');
    expect(await a.engine.hasChangesSince(since), isFalse);
    await SettingsRepository(a.db).set(KSettings.keyPack, 'paper');
    expect(await a.engine.hasChangesSince(since), isTrue);
    expect(await a.engine.hasChangesSince(since, until: since - 1), isFalse);

    server.put(email, 'water_logs', 'w-from-b', waterRow('w-from-b', 300, since), updatedAt: since);
    await a.sync();
    expect(await waterCount(a.db), 1);
    expect(await a.engine.hasChangesSince(since), isFalse);
    await edit(a.db, 'water_logs', 'w-from-b', {'ml': 350}, since + 1);
    expect(await a.engine.hasChangesSince(since), isTrue);
  });

  test('saving a setting marks it changed, so sync sends it', () async {
    final db = OjasDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = SettingsRepository(db);
    await repo.set(KSettings.keyPack, 'aurora');
    await db.customStatement("UPDATE app_settings SET updated_at = 1000 WHERE key = 'theme_pack'");
    await repo.set(KSettings.keyPack, 'paper');
    final row = await (db.select(db.appSettings)..where((s) => s.key.equals(KSettings.keyPack))).getSingle();
    expect(row.value, 'paper');
    expect(DateTime.now().difference(row.updatedAt).inSeconds.abs(), lessThan(5));
  });

  test('forgetting starts over: no cursor or watermark, and with a new device a new id', () async {
    final a = await Phone.signIn(server);
    await WaterRepository(a.db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await a.sync();
    final id = await setting(a.db, SyncKeys.deviceId);
    expect([await setting(a.db, SyncKeys.cursor), await setting(a.db, SyncKeys.pushedAt)], everyElement(isNotNull));

    await SyncEngine.forget(a.db);
    expect([await setting(a.db, SyncKeys.cursor), await setting(a.db, SyncKeys.pushedAt)], everyElement(isNull));
    expect(await setting(a.db, SyncKeys.deviceId), id);
    final again = await a.sync();
    expect((again.sent, again.ignored), (1, 1));

    await SyncEngine.forget(a.db, newDevice: true);
    expect(await setting(a.db, SyncKeys.lastOk), isNull);
    expect(await SyncEngine.deviceIdOf(a.db), isNot(id));
  });
  test('a restore wins: newer edits and rows made after the backup give way to it everywhere', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    final water = WaterRepository(a.db);
    final w1 = await water.add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    final w2 = await water.add('2026-12-21', 500, DateTime(2026, 12, 21, 11));
    await a.sync();
    await b.sync();

    // The backup: phone A's water as it is now.
    final codec = RowCodec(a.db);
    final backup = await codec.read(a.db.waterLogs);

    // Later, on phone B: an edit and a new entry, which reach A too.
    final later = nowSeconds() + 5;
    await edit(b.db, 'water_logs', w1, {'ml': 999}, later);
    final w3 = await WaterRepository(b.db).add('2026-12-22', 750, DateTime(2026, 12, 22, 8));
    await b.sync();
    await a.sync();
    expect(await waterCount(a.db), 3);

    // A restores the backup: its rows come back as they were, w3 is gone.
    await a.db.customStatement('DELETE FROM water_logs');
    await codec.write(a.db.waterLogs, backup);
    await SyncEngine.claimRestore(a.db, now: fromUnixSeconds(later + 60));
    expect(await setting(a.db, SyncKeys.restore), isNotNull);

    final restored = await a.sync();
    expect(restored.buried, 1, reason: '$restored');
    expect(await setting(a.db, SyncKeys.restore), isNull, reason: 'a finished run ends the restore');
    await b.sync();

    expect(await contents(b.db), await contents(a.db));
    final onB = {for (final w in await b.db.select(b.db.waterLogs).get()) w.id: w};
    expect(onB[w1]!.ml, 250);
    expect(onB[w2]!.deletedAt, isNull);
    expect(onB[w3]!.deletedAt, isNotNull, reason: 'the entry made after the backup is deleted, not brought back');

    // Nothing left to bury next time, and edits sync as usual again.
    final next = await a.sync();
    expect(next.buried, 0);
    await edit(b.db, 'water_logs', w1, {'ml': 300}, later + 120);
    await b.sync();
    await a.sync();
    expect((await (a.db.select(a.db.waterLogs)..where((w) => w.id.equals(w1))).getSingle()).ml, 300);
  });

  test('a restore never replaces a restored row with a deleted copy that shares its unique key', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    final walk = await ScheduleRepository(a.db).add(ActivitiesCompanion.insert(
      title: 'Morning walk',
      category: KCategory.routine,
      startMin: 7 * 60,
      durationMin: 30,
      repeat: RepeatKind.days,
    ));
    await a.sync();
    await b.sync();

    // Both phones mark the same day before syncing: two outcomes, one key.
    await ScheduleRepository(a.db).setOutcome(walk, '2026-12-21', status: OccurrenceStatus.done);
    await ScheduleRepository(b.db).setOutcome(walk, '2026-12-21', status: OccurrenceStatus.missed);
    await b.sync();

    // A restores a backup that holds its own outcome for that day.
    await SyncEngine.claimRestore(a.db, now: fromUnixSeconds(nowSeconds() + 60));
    final restored = await a.sync();
    expect(restored.buried, 0);
    final mine = await a.db.select(a.db.occurrences).get();
    expect(mine.single.status, OccurrenceStatus.done, reason: 'the restored outcome is still here');

    await b.sync();
    expect(await contents(b.db), await contents(a.db));
    expect((await b.db.select(b.db.occurrences).get()).single.status, OccurrenceStatus.done);
  });

  test('a restore keeps what another phone does after it, before its first run', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    final walk = await ScheduleRepository(a.db).add(ActivitiesCompanion.insert(
      title: 'Morning walk',
      category: KCategory.routine,
      startMin: 7 * 60,
      durationMin: 30,
      repeat: RepeatKind.days,
    ));
    await a.sync();
    await b.sync();

    // A restores a backup that marks the walk done on the 21st.
    await ScheduleRepository(a.db).setOutcome(walk, '2026-12-21', status: OccurrenceStatus.done);
    final at = nowSeconds() + 60;
    await SyncEngine.claimRestore(a.db, now: fromUnixSeconds(at));

    // Before A's first run, B logs water and marks that day missed.
    final w = await WaterRepository(b.db).add('2026-12-22', 500, DateTime(2026, 12, 22, 8));
    await edit(b.db, 'water_logs', w, {}, at + 30);
    await ScheduleRepository(b.db).setOutcome(walk, '2026-12-21', status: OccurrenceStatus.missed);
    await b.db.customStatement('UPDATE occurrences SET updated_at = ?', [at + 30]);
    await b.sync();

    final restored = await a.sync();
    expect(restored.buried, 0, reason: 'nothing here was taken away by the restore');
    await b.sync();

    expect(await contents(b.db), await contents(a.db));
    final water = await a.db.select(a.db.waterLogs).get();
    expect(water.single.deletedAt, isNull, reason: 'the water logged after the restore stays');
    expect((await a.db.select(a.db.occurrences).get()).single.status, OccurrenceStatus.missed);
  });

  test('a restore leaves what Samsung Health read since the backup', () async {
    final a = await Phone.signIn(server);
    final b = await Phone.signIn(server);
    // Since A's backup, B read a day and a weigh-in, and logged water.
    await b.db.into(b.db.healthDays).insert(HealthDaysCompanion.insert(
          day: '2026-12-22',
          readAt: DateTime(2026, 12, 22, 21),
          steps: const Value(8400),
        ));
    await b.db.into(b.db.bodyLogs).insert(BodyLogsCompanion.insert(
          day: '2026-12-22',
          loggedAt: DateTime(2026, 12, 22, 7),
          weightKg: 72.3,
          source: const Value(BodySource.health),
          externalId: const Value('hc-1'),
        ));
    final w = await WaterRepository(b.db).add('2026-12-22', 500, DateTime(2026, 12, 22, 8));
    await b.sync();

    // A restores a backup that has none of them.
    await SyncEngine.claimRestore(a.db, now: fromUnixSeconds(nowSeconds() + 60));
    final restored = await a.sync();
    expect(restored.buried, 1, reason: 'only the water goes');
    await b.sync();

    expect(await contents(b.db), await contents(a.db));
    expect((await a.db.select(a.db.healthDays).get()).single.deletedAt, isNull);
    expect((await a.db.select(a.db.bodyLogs).get()).single.deletedAt, isNull);
    expect((await (b.db.select(b.db.waterLogs)..where((x) => x.id.equals(w))).getSingle()).deletedAt, isNotNull);
  });

  test('signing in again forgets an unfinished restore', () async {
    final a = await Phone.signIn(server);
    await WaterRepository(a.db).add('2026-12-21', 250, DateTime(2026, 12, 21, 9));
    await SyncEngine.claimRestore(a.db);
    expect(await setting(a.db, SyncKeys.restore), isNotNull);
    await SyncEngine.forget(a.db, newDevice: true);
    expect(await setting(a.db, SyncKeys.restore), isNull);
  });
}
