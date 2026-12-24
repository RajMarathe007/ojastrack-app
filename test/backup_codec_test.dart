import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/masters_repository.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/data/rows.dart';
import 'package:ojastrack/features/backup/backup_codec.dart';
import 'package:ojastrack/features/backup/export.dart';

import 'support/backup_fixtures.dart';

/// A backup of [db] as bytes.
Future<Uint8List> backupBytes(OjasDatabase db, {DateTime? now}) async {
  final out = OutputMemoryStream();
  await BackupCodec(db).write(out, now: now ?? DateTime(2026, 12, 23, 2, 15));
  return out.getBytes();
}

/// [bytes] (a zip) with some entries changed: [edit] gets each JSON entry's
/// name and text and returns the new text, or null to leave it out; other
/// entries (photos) stay unless [keep] says no.
Uint8List rezip(
  Uint8List bytes,
  String? Function(String name, String text) edit, {
  bool Function(String name)? keep,
}) {
  final out = Archive();
  for (final f in ZipDecoder().decodeBytes(bytes, verify: true)) {
    final data = f.readBytes()!;
    if (!f.name.endsWith('.json')) {
      if (keep?.call(f.name) ?? true) out.add(ArchiveFile.bytes(f.name, data));
      continue;
    }
    final text = edit(f.name, utf8.decode(data));
    if (text != null) out.add(ArchiveFile.string(f.name, text));
  }
  return ZipEncoder().encodeBytes(out);
}

/// [bytes] with the manifest's fields changed by [change].
Uint8List withManifest(Uint8List bytes, void Function(Map<String, Object?> m) change) => rezip(bytes, (name, text) {
      if (name != 'manifest.json') return text;
      final m = jsonDecode(text) as Map<String, Object?>;
      change(m);
      return jsonEncode(m);
    });

/// The tables schema 8 added for Masters, which older backups don't have.
const _mastersTables = {
  'foods',
  'saved_meal_parts',
  'custom_exercises',
  'activity_types',
  'routines',
  'routine_items',
  'water_presets',
};

/// The entry [name] of a backup, holding [text], as a backup from before
/// Masters has it: without the Masters tables (null leaves the entry out),
/// and with no pictures on saved meals.
String? _beforeMasters(String name, String text) {
  if (name == 'manifest.json') {
    final m = jsonDecode(text) as Map<String, Object?>;
    (m['tables'] as Map).removeWhere((k, _) => _mastersTables.contains(k));
    (m['live_rows'] as Map?)?.removeWhere((k, _) => _mastersTables.contains(k));
    return jsonEncode(m);
  }
  if (_mastersTables.any((t) => name == 'data/$t.json')) return null;
  if (name == 'data/saved_meals.json') {
    final rows = jsonDecode(text) as List;
    for (final r in rows) {
      (r as Map).remove('picture');
    }
    return jsonEncode(rows);
  }
  return text;
}

Future<BackupSummary> restoreInto(OjasDatabase db, Uint8List bytes) => BackupCodec(db).restore(InputMemoryStream(bytes));

void main() {
  late OjasDatabase phoneA;
  late OjasDatabase phoneB;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    phoneA = OjasDatabase(NativeDatabase.memory());
    phoneB = OjasDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await phoneA.close();
    await phoneB.close();
  });

  /// Phone B with a life of its own, so a half-done restore would show.
  Future<void> fillPhoneB() async {
    await WaterRepository(phoneB).add('2026-12-22', 500, DateTime(2026, 12, 22, 10));
    await phoneB.into(phoneB.savedMeals).insert(SavedMealsCompanion.insert(description: 'Poha', proteinG: 9));
    final settings = SettingsRepository(phoneB);
    await settings.set('theme_pack', 'paper');
    await settings.set('lock_on', 'false');
    await settings.set('sync_token', 'phone-b');
    await settings.set('backup_auto', 'true');
  }

  /// Masters of phone B's own, which a backup from before them clears.
  Future<void> addMastersToPhoneB() async {
    final masters = MastersRepository(phoneB);
    await masters.addFood(FoodItemsCompanion.insert(name: 'Sattu', protein: 20));
    await masters.saveRoutine(routine: RoutinesCompanion.insert(name: 'Travel day'), items: const []);
  }

  test('a backup holds every table and photo, and restores them exactly', () async {
    final photo = await fillEverything(phoneA);
    final rows = RowCodec(phoneA);
    for (final t in rows.backupTables) {
      expect(await rows.count(t), greaterThan(0), reason: '${t.actualTableName} should have rows');
    }
    final bytes = await backupBytes(phoneA);

    final zip = ZipDecoder().decodeBytes(bytes, verify: true);
    final names = {for (final f in zip) f.name};
    for (final t in rows.backupTables) {
      final name = 'data/${t.actualTableName}.json';
      expect(names.contains(name), t.actualTableName != 'photo_blobs', reason: name);
    }
    expect(names, containsAll(['manifest.json', 'photos/$photo.jpg', 'photos/$photo.thumb.jpg']));
    final manifest = jsonDecode(utf8.decode(zip.findFile('manifest.json')!.readBytes()!)) as Map<String, Object?>;
    expect(manifest['app'], 'OjasTrack');
    expect(manifest['format'], 1);
    expect(manifest['schema'], phoneA.schemaVersion);
    expect(manifest['app_version'], ojasAppVersion);
    expect(manifest['created_at'], matches(RegExp(r'^2026-12-23T02:15:00[+-]\d\d:\d\d$')));
    expect((manifest['tables'] as Map)['water_logs'], 2, reason: 'deleted rows travel too');
    expect((manifest['live_rows'] as Map)['water_logs'], 1);
    expect(manifest['photos'], 1);

    // Settings that belong to phone A stay out of the file.
    final settings = jsonDecode(utf8.decode(zip.findFile('data/app_settings.json')!.readBytes()!)) as List;
    expect([for (final s in settings) (s as Map)['key']], unorderedEquals(['theme_pack', 'steps_goal']));

    await fillPhoneB();
    final summary = await restoreInto(phoneB, bytes);
    expect(summary.photos, 1);
    expect((summary.tables['water_logs'], summary.count('water_logs')), (2, 1), reason: 'deleted rows don’t count');

    final before = await snapshot(phoneA, withDeviceSettings: false);
    final after = await snapshot(phoneB, withDeviceSettings: false);
    for (final table in before.keys) {
      expect(after[table], before[table], reason: table);
    }
    final blob = await (phoneB.select(phoneB.photoBlobs)..where((b) => b.photoId.equals(photo))).getSingle();
    final original = await (phoneA.select(phoneA.photoBlobs)..where((b) => b.photoId.equals(photo))).getSingle();
    expect(blob.image, original.image);
    expect(blob.thumb, original.thumb);
  });

  test('settings that belong to the phone keep this phone’s values', () async {
    await fillEverything(phoneA);
    final bytes = await backupBytes(phoneA);
    await fillPhoneB();
    await restoreInto(phoneB, bytes);

    final settings = {for (final s in await phoneB.select(phoneB.appSettings).get()) s.key: s.value};
    expect(settings, {
      'theme_pack': 'aurora', // yours: restored
      'steps_goal': '9000',
      'lock_on': 'false', // phone B's own
      'sync_token': 'phone-b',
      'backup_auto': 'true',
    });
  });

  test('peek says what a backup holds without changing anything', () async {
    await fillEverything(phoneA);
    final bytes = await backupBytes(phoneA, now: DateTime(2026, 12, 20, 21, 40));
    await fillPhoneB();
    final before = await snapshot(phoneB);

    final summary = BackupCodec(phoneB).peek(InputMemoryStream(bytes));
    expect(summary.createdAt, DateTime(2026, 12, 20, 21, 40));
    expect(summary.photos, 1);
    expect(summary.count('meal_logs'), 1);
    expect(summary.entries, greaterThan(20));
    expect(await snapshot(phoneB), before);
  });

  group('all or nothing', () {
    late Uint8List good;
    late Map<String, List<Map<String, Object?>>> before;

    setUp(() async {
      await fillEverything(phoneA);
      good = await backupBytes(phoneA);
      await fillPhoneB();
      before = await snapshot(phoneB);
    });

    Future<void> refused(Uint8List bytes, BackupException expected) async {
      await expectLater(restoreInto(phoneB, bytes), throwsA(same(expected)));
      expect(await snapshot(phoneB), before, reason: 'phone B must be exactly as it was');
    }

    test('a file cut short is damaged and changes nothing', () async {
      await refused(Uint8List.sublistView(good, 0, good.length ~/ 2), BackupException.damaged);
      await refused(Uint8List.sublistView(good, 0, good.length - 30), BackupException.damaged);
    });

    test('a photo that fails its checksum rolls the whole restore back', () async {
      // Photos are stored as they are, so the picture's bytes sit in the file.
      final blob = await phoneA.select(phoneA.photoBlobs).getSingle();
      final probe = blob.image.sublist(blob.image.length ~/ 2, blob.image.length ~/ 2 + 24);
      final at = _indexOf(good, probe);
      expect(at, greaterThan(0));
      final corrupt = Uint8List.fromList(good)..[at] ^= 0xff;
      // The tables are written before the photos, inside the transaction.
      await refused(corrupt, BackupException.damaged);
    });

    test('a wrong value in the last table rolls back the tables written before it', () async {
      final bad = rezip(good, (name, text) {
        if (name != 'data/water_presets.json') return text;
        final rows = jsonDecode(text) as List;
        (rows.first as Map)['ml'] = 'lots';
        return jsonEncode(rows);
      });
      await refused(bad, BackupException.damaged);
    });

    test('a row missing a value its table needs is damaged', () async {
      final bad = rezip(good, (name, text) {
        if (name != 'data/water_logs.json') return text;
        final rows = jsonDecode(text) as List;
        (rows.first as Map).remove('ml');
        return jsonEncode(rows);
      });
      await refused(bad, BackupException.damaged);
    });

    test('files that are not backups are turned away', () async {
      await refused(Uint8List.fromList(utf8.encode('just some notes')), BackupException.notABackup);
      await refused(rezip(good, (name, text) => name == 'manifest.json' ? null : text), BackupException.notABackup);
      await refused(withManifest(good, (m) => m['app'] = 'SomethingElse'), BackupException.notABackup);
      expect(
        () => BackupCodec(phoneB).peek(InputMemoryStream(ZipEncoder().encodeBytes(Archive()))),
        throwsA(same(BackupException.notABackup)),
      );
    });

    test('a backup from a newer version is refused, with a way forward', () async {
      final newer = withManifest(good, (m) => m['schema'] = phoneA.schemaVersion + 1);
      await refused(newer, BackupException.newer);
      expect(BackupException.newer.message,
          'This backup comes from a newer version of OjasTrack. Update the app first.');
      expect(() => BackupCodec(phoneB).peek(InputMemoryStream(newer)), throwsA(same(BackupException.newer)));
      await refused(withManifest(good, (m) => m['format'] = 2), BackupException.newer);
    });
  });

  test('an older backup restores: missing tables end up empty, unknown columns are skipped', () async {
    await fillEverything(phoneA);
    const v7 = {'body_logs', 'photos', 'health_days', 'job_applications', 'interview_rounds', 'weekly_reviews'};
    final old = rezip(await backupBytes(phoneA), (name, entry) {
      // Made before what versions 7 and 8 added.
      final text = _beforeMasters(name, entry);
      if (text == null) return null;
      if (name == 'manifest.json') {
        final m = jsonDecode(text) as Map<String, Object?>;
        m['schema'] = 6;
        m['photos'] = 0;
        m.remove('live_rows');
        (m['tables'] as Map).removeWhere((k, _) => v7.contains(k));
        return jsonEncode(m);
      }
      if (v7.any((t) => name == 'data/$t.json')) return null;
      if (name == 'data/activities.json') {
        final rows = jsonDecode(text) as List;
        for (final r in rows) {
          (r as Map)
            ..remove('alert_before')
            ..['from_a_later_idea'] = 'ignored';
        }
        return jsonEncode(rows);
      }
      return text;
    }, keep: (name) => !name.startsWith('photos/'));
    await fillPhoneB();
    await addTestPhoto(phoneB);
    await addMastersToPhoneB();
    final summary = await restoreInto(phoneB, old);
    expect(summary.count('water_logs'), 2, reason: 'with no counts of rows in use, every row counts');

    expect(await phoneB.select(phoneB.bodyLogs).get(), isEmpty);
    expect(await phoneB.select(phoneB.photoBlobs).get(), isEmpty);
    final rows = RowCodec(phoneB);
    for (final t in _mastersTables) {
      expect(await rows.count(rows.tableNamed(t)!), 0, reason: '$t ends up empty');
    }
    final meals = await phoneB.select(phoneB.savedMeals).get();
    expect([for (final m in meals) (m.description, m.picture)], [('Protein shake', null), ('Chilla plate', null)]);
    final walk = await phoneB.select(phoneB.activities).getSingle();
    expect((walk.title, walk.alertBefore), ('Morning walk', null));
    expect((await phoneB.select(phoneB.mealLogs).getSingle()).proteinG, 32);
  });

  test('a version 7 backup restores: the Masters tables end up empty, and saved meals have no picture', () async {
    await fillEverything(phoneA);
    final old = rezip(await backupBytes(phoneA), (name, entry) {
      final text = _beforeMasters(name, entry);
      if (text == null || name != 'manifest.json') return text;
      final m = jsonDecode(text) as Map<String, Object?>;
      m['schema'] = 7;
      return jsonEncode(m);
    });
    // Phone B has Masters of its own; the restore replaces everything.
    await fillPhoneB();
    await addMastersToPhoneB();
    final summary = await restoreInto(phoneB, old);
    expect(summary.schema, 7);

    final rows = RowCodec(phoneB);
    for (final t in _mastersTables) {
      expect(await rows.count(rows.tableNamed(t)!), 0, reason: '$t ends up empty');
    }
    final meals = await phoneB.select(phoneB.savedMeals).get();
    expect([for (final m in meals) (m.description, m.picture)], [('Protein shake', null), ('Chilla plate', null)]);
    final before = await snapshot(phoneA, withDeviceSettings: false);
    final after = await snapshot(phoneB, withDeviceSettings: false);
    for (final table in before.keys) {
      if (_mastersTables.contains(table) || table == 'saved_meals') continue;
      expect(after[table], before[table], reason: table);
    }
  });

  group('export', () {
    test('a spreadsheet per table: readable headers and values, quoted where needed', () async {
      await fillEverything(phoneA);
      final out = OutputMemoryStream();
      final counts = await DataExporter(phoneA).write(ExportFormat.csv, out, now: DateTime(2026, 12, 23, 9));
      expect(counts['water_logs'], 1, reason: 'the deleted glass is left out');
      expect(counts.keys, isNot(contains('app_settings')));
      expect(counts.keys, isNot(contains('photo_blobs')));
      expect(counts.keys, isNot(contains('photos')));

      final zip = ZipDecoder().decodeBytes(out.getBytes(), verify: true);
      String csv(String file) {
        final bytes = zip.findFile(file)!.readBytes()!;
        expect(bytes.take(3), [0xef, 0xbb, 0xbf], reason: 'Excel reads UTF-8 when the file starts with the mark');
        return utf8.decode(bytes.sublist(3));
      }

      final meals = csv('Meal logs.csv').split('\r\n');
      expect(meals[0], 'Day,Logged at,Meal,Description,Protein (g),Carbs (g),Fat (g),Calories (kcal),ID,Created at,Updated at');
      expect(meals[1], startsWith('2026-12-21,2026-12-21 13:10,Lunch,"Dal, rice and ""paneer"", extra salad",32,,,640,'));
      expect(meals[2], '', reason: 'every row ends with a line break');

      final water = csv('Water logs.csv').split('\r\n');
      expect(water[0], startsWith('Day,Logged at,Amount (ml),ID,'));
      expect(water, hasLength(3));

      final sets = csv('Set logs.csv').split('\r\n');
      expect(sets[0], startsWith('Session ID,Exercise,Kind,Order,Set,Reps,Weight (kg),Time (s),Rest (s),Done,Done at,ID,'));
      expect(sets[1], contains(',Bench press,Weight × reps,0,1,8,42.5,,90,yes,2026-12-21 18:06,'));

      final walk = csv('Activities.csv').split('\r\n');
      expect(walk[0], startsWith('Title,Category,Icon,Note,Start time,Duration (min),Repeat,Days,One-off date,Active,'));
      expect(walk[1], startsWith('Morning walk,Routine,,"Around the lake, then stretch",07:00,30,Days,Weekdays,,yes,'));

      final profile = csv('Profiles.csv').split('\r\n');
      expect(profile[1], startsWith('Asha,Female,1996,171,68.5,Build muscle,Moderately active,06:30,22:30,'));
      expect(csv('Prep lessons.csv'), contains(',"Learned, Practised",'));
      expect(zip.findFile('Photo blobs.csv'), isNull);
    });

    test('CSV fields are quoted only when they must be', () {
      expect(csvField('plain'), 'plain');
      expect(csvField('a,b'), '"a,b"');
      expect(csvField('say "hi"'), '"say ""hi"""');
      expect(csvField('two\nlines'), '"two\nlines"');
      expect(csvText([
        ['a', 'b,c'],
        ['', 'd'],
      ]), 'a,"b,c"\r\n,d\r\n');
      expect(columnTitle('body_logs', 'body_fat_pct'), 'Body fat (%)');
      expect(columnTitle('interview_rounds', 'application_id'), 'Application ID');
      expect(columnTitle('saved_meal_parts', 'saved_meal_id'), 'My meal ID');
      expect(tableTitle('job_applications'), 'Job applications');
      // Lists go by the names the app shows.
      expect(tableTitle('custom_exercises'), 'Exercises');
      expect(tableTitle('water_presets'), 'Water sizes');
      expect(tableTitle('saved_meals'), 'My meals');
      expect(tableTitle('saved_meal_parts'), 'My meal parts');
      // One file each: no two tables share a name, in any case.
      final names = [for (final t in DataExporter(phoneA).tables) tableTitle(t.actualTableName).toLowerCase()];
      expect(names.toSet(), hasLength(names.length), reason: names.join(', '));
    });

    test('entries of a removed workout, activity or lesson go with it', () async {
      await fillEverything(phoneA);
      final now = DateTime(2026, 12, 23, 9);
      final all = await DataExporter(phoneA).write(ExportFormat.json, OutputMemoryStream(), now: now);
      const owned = ['occurrences', 'plan_exercises', 'set_logs', 'prep_modules', 'prep_lessons', 'prep_cards'];
      for (final t in [...owned, 'interview_rounds']) {
        expect(all[t], isPositive, reason: '$t stay while what they belong to does');
      }

      // Each keeps its entries, so it can come back; the app no longer shows them.
      await TrainingRepository(phoneA).removeSession((await phoneA.select(phoneA.workoutSessions).getSingle()).id);
      await ScheduleRepository(phoneA).delete((await phoneA.select(phoneA.activities).getSingle()).id);
      await PrepRepository(phoneA).deleteLesson((await phoneA.select(phoneA.prepLessons).getSingle()).id);
      expect(await phoneA.select(phoneA.setLogs).get(), hasLength(1));
      expect((await phoneA.select(phoneA.prepCards).getSingle()).deletedAt, isNull);

      final out = OutputMemoryStream();
      final counts = await DataExporter(phoneA).write(ExportFormat.csv, out, now: now);
      for (final gone in ['workout_sessions', 'set_logs', 'activities', 'occurrences', 'prep_lessons', 'prep_cards']) {
        expect(counts.keys, isNot(contains(gone)), reason: gone);
      }
      expect((counts['prep_modules'], counts['workout_plans'], counts['plan_exercises']), (1, 1, 1));
      expect(ZipDecoder().decodeBytes(out.getBytes()).findFile('Set logs.csv'), isNull);
    });

    test('Masters lists export with readable headers and values', () async {
      await fillEverything(phoneA);
      final out = OutputMemoryStream();
      final counts = await DataExporter(phoneA).write(ExportFormat.csv, out, now: DateTime(2026, 12, 23, 9));
      expect((counts['foods'], counts['water_presets']), (2, 1), reason: 'the deleted size is left out');
      final zip = ZipDecoder().decodeBytes(out.getBytes(), verify: true);
      List<String> csv(String file) => utf8.decode(zip.findFile(file)!.readBytes()!.sublist(3)).split('\r\n');

      final foods = csv('Foods.csv');
      expect(foods[0], startsWith('Name,Other names,Category,Liquid (per 100 ml),Protein per 100 (g),Carbs per 100 (g),'
          'Fat per 100 (g),Calories per 100 (kcal),Serving (g or ml),Serving word,Piece (g),Piece word,Picture,Hidden,ID,'));
      // The food's group by the name the app shows; no group stays blank.
      expect(foods[1], startsWith('Moong dal chilla,"cheela, pesarattu",Dishes,no,9.5,22,4,170,120,,60,chilla,,no,'));
      expect(foods[2], startsWith('Paneer,,,no,20,,,,100,,,,,yes,builtin:paneer,'));
      // Read as the app reads it; a group this version doesn't know stays as stored.
      final f = phoneA.foodItems;
      expect(cellText(f, f.category, ' Legumes '), 'Dals & legumes');
      expect(cellText(f, f.category, 'sprouts'), 'sprouts');

      // Files go by the names the app gives these lists.
      final parts = csv('My meal parts.csv');
      expect(parts[0], startsWith('My meal ID,Order,Food ID,Food name,Amount,Unit,Weight (g or ml),Protein (g),Carbs (g),'
          'Fat (g),Calories (kcal),ID,'));
      final chilla = await (phoneA.select(phoneA.foodItems)..where((f) => f.name.equals('Moong dal chilla'))).getSingle();
      expect(parts[1], contains(',0,${chilla.id},Moong dal chilla,2,piece,120,11.4,,,204,'));
      expect(csv('My meals.csv')[0], startsWith('Description,Meal,Protein (g),Carbs (g),Fat (g),Calories (kcal),Picture,ID,'));

      final exercises = csv('Exercises.csv');
      expect(exercises[0], startsWith('Name,Other names,Kind,Muscle,Main muscles,Helping muscles,Equipment,Moves like,Sets,'
          'Reps,Time (s),Rest (s),Weight step (kg),Notes,Hidden,ID,'));
      // Muscles and equipment by the names the app shows.
      expect(exercises[1], startsWith('Landmine press,,Weight × reps,Shoulders,Front shoulders,"Triceps, Chest",Barbell,'
          'Overhead press,3,10,,90,2.5,,no,'));

      final types = csv('Activity types.csv');
      expect(types[0], startsWith('Name,Category,Icon,Picture,Duration (min),Alert before (min),Note,Title words,Order,Hidden,ID,'));
      expect(types[1], startsWith('Yoga class,Workout,yoga,,60,30,,"yoga, asana",0,no,'));

      expect(csv('Routines.csv')[1], startsWith('Weekday,,Weekdays,0,'));
      final items = csv('Routine items.csv');
      expect(items[0], startsWith('Routine ID,Order,Title,Category,Icon,Start time,Duration (min),Note,Alert before (min),ID,'));
      expect(items[1], contains(',0,Morning walk,Routine,walk,07:00,30,,,'));

      final sizes = csv('Water sizes.csv');
      expect(sizes[0], startsWith('Name,Amount (ml),Icon,Order,Hidden,One tap,Spoken words,ID,'));
      expect(sizes[1], startsWith('Steel bottle,900,,0,no,yes,steel bottle,'));
      expect(sizes, hasLength(3));
    });

    test('the parts of a removed meal and the items of a removed routine go with it', () async {
      await fillEverything(phoneA);
      final now = DateTime(2026, 12, 23, 9);
      final all = await DataExporter(phoneA).write(ExportFormat.json, OutputMemoryStream(), now: now);
      for (final t in ['saved_meal_parts', 'routine_items']) {
        expect(all[t], isPositive, reason: '$t stay while what they belong to does');
      }

      // Removed alone, as a phone that only deleted the meal and the routine
      // would send them: their rows are still there, but no longer shown.
      final plate = await (phoneA.select(phoneA.savedMeals)..where((s) => s.description.equals('Chilla plate'))).getSingle();
      await (phoneA.update(phoneA.savedMeals)..where((s) => s.id.equals(plate.id)))
          .write(SavedMealsCompanion(deletedAt: Value(now)));
      await phoneA.update(phoneA.routines).write(RoutinesCompanion(deletedAt: Value(now)));
      expect((await phoneA.select(phoneA.savedMealParts).getSingle()).deletedAt, isNull);
      expect((await phoneA.select(phoneA.routineItems).getSingle()).deletedAt, isNull);

      final out = OutputMemoryStream();
      final counts = await DataExporter(phoneA).write(ExportFormat.csv, out, now: now);
      for (final gone in ['saved_meal_parts', 'routines', 'routine_items']) {
        expect(counts.keys, isNot(contains(gone)), reason: gone);
      }
      expect(counts['saved_meals'], 1, reason: 'the protein shake stays');
      final zip = ZipDecoder().decodeBytes(out.getBytes());
      expect(zip.findFile('My meals.csv'), isNotNull);
      expect(zip.findFile('My meal parts.csv'), isNull);
      expect(zip.findFile('Routine items.csv'), isNull);
    });

    test('JSON holds the same tables as backup rows, deleted ones left out', () async {
      await fillEverything(phoneA);
      final out = OutputMemoryStream();
      await DataExporter(phoneA).write(ExportFormat.json, out, now: DateTime(2026, 12, 23, 9));
      final zip = ZipDecoder().decodeBytes(out.getBytes(), verify: true);
      final water = jsonDecode(utf8.decode(zip.findFile('data/water_logs.json')!.readBytes()!)) as List;
      expect(water.single, containsPair('ml', 300));
      expect(zip.findFile('data/app_settings.json'), isNull);
      expect(zip.findFile('data/weekly_reviews.json'), isNotNull);
    });
  });
}

int _indexOf(Uint8List haystack, List<int> needle) {
  outer:
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}
