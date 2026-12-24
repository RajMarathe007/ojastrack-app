import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/photo_store.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/data/rows.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/interview_types.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/training_types.dart';

void main() {
  test('a version 6 database (Phase 7) gains the new tables and keeps its data', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('ojas');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/v6.db');
    var d = OjasDatabase(NativeDatabase(file));
    await WaterRepository(d).add('2026-12-20', 300, DateTime(2026, 12, 20, 9));
    for (final t in [
      'body_logs',
      'photos',
      'photo_blobs',
      'health_days',
      'job_applications',
      'interview_rounds',
      'weekly_reviews',
      // and the Masters tables of version 8
      'foods',
      'saved_meal_parts',
      'custom_exercises',
      'activity_types',
      'routines',
      'routine_items',
      'water_presets',
    ]) {
      await d.customStatement('DROP TABLE $t');
    }
    // saved_meals as version 6 had it, without a picture.
    await d.customStatement('ALTER TABLE saved_meals DROP COLUMN picture');
    await d.customStatement('PRAGMA user_version = 6');
    await d.close();

    d = OjasDatabase(NativeDatabase(file)); // migrates 6 → 7 → 8
    addTearDown(d.close);
    expect((await d.select(d.waterLogs).getSingle()).ml, 300);
    final app = await d.into(d.jobApplications).insertReturning(
          JobApplicationsCompanion.insert(company: 'Acme', role: 'Backend engineer', stage: AppStage.applied),
        );
    await d.into(d.interviewRounds).insert(InterviewRoundsCompanion.insert(
          applicationId: app.id,
          kind: RoundKind.technical,
          result: RoundResult.upcoming,
          at: Value(DateTime(2026, 12, 28, 15)),
        ));
    await d.into(d.bodyLogs).insert(
          BodyLogsCompanion.insert(day: '2026-12-21', loggedAt: DateTime(2026, 12, 21, 7), weightKg: 72.4),
        );
    await d.into(d.healthDays).insert(
          HealthDaysCompanion.insert(day: '2026-12-21', readAt: DateTime(2026, 12, 21, 8), steps: const Value(6400)),
        );
    await d.into(d.weeklyReviews).insert(WeeklyReviewsCompanion.insert(weekStart: '2026-12-14'));
    expect(await d.select(d.interviewRounds).get(), hasLength(1));
    expect((await d.select(d.bodyLogs).getSingle()).source, BodySource.manual);
  });

  group('RowCodec', () {
    late OjasDatabase db;
    late RowCodec codec;

    setUp(() {
      db = OjasDatabase(NativeDatabase.memory());
      codec = RowCodec(db);
    });
    tearDown(() => db.close());

    test('rows go out as plain JSON and come back the same', () async {
      final session = await db.into(db.workoutSessions).insertReturning(WorkoutSessionsCompanion.insert(
            day: '2026-12-21',
            title: 'Push day',
            startedAt: DateTime(2026, 12, 21, 18, 5),
          ));
      await db.into(db.setLogs).insert(SetLogsCompanion.insert(
            sessionId: session.id,
            exercise: 'Bench press',
            kind: ExerciseKind.weighted,
            position: 0,
            setIndex: 1,
            restSec: 90,
            reps: const Value(8),
            weightKg: const Value(62.5),
            done: const Value(true),
            doneAt: Value(DateTime(2026, 12, 21, 18, 12)),
          ));
      await db.into(db.photoBlobs).insert(PhotoBlobsCompanion.insert(
            photoId: 'p1',
            image: Uint8List.fromList([1, 2, 3]),
            thumb: Uint8List.fromList([4, 5]),
          ));

      final sets = await codec.read(db.setLogs);
      final blobs = await codec.read(db.photoBlobs);
      final sessions = await codec.read(db.workoutSessions);
      expect(sets.single['weight_kg'], 62.5);
      expect(sets.single['done'], 1);
      expect(sets.single['done_at'], isA<int>());
      expect(blobs.single['image'], 'AQID');

      await codec.wipe([db.setLogs, db.photoBlobs, db.workoutSessions]);
      expect(await codec.count(db.setLogs), 0);
      await codec.write(db.workoutSessions, sessions);
      await codec.write(db.setLogs, sets);
      await codec.write(db.photoBlobs, blobs);

      final set = await db.select(db.setLogs).getSingle();
      expect((set.exercise, set.weightKg, set.done, set.doneAt), ('Bench press', 62.5, true, DateTime(2026, 12, 21, 18, 12)));
      expect((await db.select(db.photoBlobs).getSingle()).image, [1, 2, 3]);
      expect((await db.select(db.workoutSessions).getSingle()).title, 'Push day');
    });

    test('rows from another version fit: unknown columns are skipped, missing ones get defaults', () async {
      await codec.write(db.activities, [
        {
          'id': 'a1',
          'title': 'Morning walk',
          'category': 'routine',
          'start_min': 420,
          'duration_min': 30,
          'repeat': 'days',
          'created_at': 1766300000,
          'updated_at': 1766300000,
          'from_a_newer_app': 'ignored',
        },
      ]);
      final a = await db.select(db.activities).getSingle();
      expect((a.title, a.daysMask, a.active, a.alertBefore), ('Morning walk', DayMask.everyDay, true, null));
    });

    test('a wrong value type is refused and nothing is written', () async {
      await expectLater(
        codec.write(db.waterLogs, [
          {'id': 'w1', 'day': '2026-12-21', 'logged_at': 1766300000, 'ml': 250},
          {'id': 'w2', 'day': '2026-12-21', 'logged_at': 'noon', 'ml': 'lots'},
        ]),
        throwsFormatException,
      );
      expect(await codec.count(db.waterLogs), 0);
    });

    test('changedSince keeps rows edited at or after that moment', () async {
      final repo = WaterRepository(db);
      final early = await repo.add('2026-12-20', 250, DateTime(2026, 12, 20, 9));
      await (db.update(db.waterLogs)..where((w) => w.id.equals(early)))
          .write(WaterLogsCompanion(updatedAt: Value(DateTime(2026, 12, 20, 9))));
      await repo.add('2026-12-21', 500, DateTime(2026, 12, 21, 9));
      final since = DateTime(2026, 12, 21).millisecondsSinceEpoch ~/ 1000;
      final rows = await codec.read(db.waterLogs, changedSince: since);
      expect(rows.map((r) => r['ml']), [500]);
    });

    test('photos are backed up but not synced', () {
      final backup = codec.backupTables.map((t) => t.actualTableName);
      final sync = codec.syncTables.map((t) => t.actualTableName);
      expect(backup, containsAll(['photos', 'photo_blobs', 'app_settings', 'water_logs']));
      expect(sync, isNot(contains('photos')));
      expect(sync, isNot(contains('photo_blobs')));
      expect(sync, containsAll(['app_settings', 'water_logs', 'job_applications']));
      expect(codec.keyColumn(db.appSettings), 'key');
      expect(codec.keyColumn(db.photoBlobs), 'photo_id');
      expect(codec.tableNamed('meal_logs'), isNotNull);
    });
  });

  group('PhotoStore', () {
    late OjasDatabase db;
    late PhotoStore store;

    setUp(() {
      db = OjasDatabase(NativeDatabase.memory());
      store = PhotoStore(db);
    });
    tearDown(() => db.close());

    test('a picture is shrunk to 1600 px with a small copy for lists', () async {
      final wide = img.encodeJpg(img.Image(width: 3200, height: 1800));
      final p = await preparePhoto(wide);
      expect((p.width, p.height), (1600, 900));
      final thumb = img.decodeJpg(p.thumb)!;
      expect((thumb.width, thumb.height), (360, 203));
      await expectLater(preparePhoto(Uint8List.fromList([1, 2, 3])), throwsFormatException);
    });

    test('photos are kept, listed by kind and thing, removed and purged', () async {
      final p = await preparePhoto(img.encodeJpg(img.Image(width: 400, height: 300)));
      final meal = await store.add(p, kind: PhotoKind.meal, refId: 'meal-1', at: DateTime(2026, 12, 21, 13));
      await store.add(p, kind: PhotoKind.progress, pose: BodyPose.front, at: DateTime(2026, 12, 21, 7));

      expect((await store.list(kind: PhotoKind.meal, refId: 'meal-1')).single.id, meal);
      expect((await store.list(kind: PhotoKind.progress)).single.pose, BodyPose.front);
      expect(await store.thumb(meal), isNotEmpty);
      expect(img.decodeJpg((await store.image(meal))!)!.width, 400);

      await store.remove(meal);
      expect(await store.list(kind: PhotoKind.meal), isEmpty);
      await store.restore(meal);
      expect(await store.list(kind: PhotoKind.meal), hasLength(1));

      await store.remove(meal);
      expect(await store.purgeRemoved(after: Duration.zero, now: DateTime.now().add(const Duration(seconds: 2))), 1);
      expect(await store.image(meal), isNull);
      expect(await store.list(), hasLength(1));
    });
  });

  test('settings keep every stored value for features that read their own', () {
    final s = KSettings.fromMap({'backup_auto': 'true', 'steps_goal': '9000', 'theme_pack': 'aurora'});
    expect(s.flag('backup_auto'), isTrue);
    expect(s.flag('lock_on'), isFalse);
    expect(s.flag('lock_on', fallback: true), isTrue);
    expect(s.number('steps_goal', 8000), 9000);
    expect(s.number('missing', 8000, min: 1000, max: 5000), 5000);
    expect(s.pack, ThemePack.aurora);
  });
}
