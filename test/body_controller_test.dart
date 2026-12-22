import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/photo_store.dart';
import 'package:ojastrack/domain/body.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/body/body_controller.dart';
import 'package:ojastrack/features/body/body_repository.dart';
import 'package:ojastrack/state/app_state.dart';

Future<void> until(Listenable l, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  l.addListener(check);
  try {
    await done.future.timeout(const Duration(seconds: 5));
  } finally {
    l.removeListener(check);
  }
}

/// Lets database streams and follow-up writes settle.
Future<void> pause() => Future<void>.delayed(const Duration(milliseconds: 150));

Future<AppState> openApp({double weightKg = 80, Goal goal = Goal.maintain}) async {
  final app = AppState(OjasDatabase(NativeDatabase.memory()));
  await until(app, () => app.loaded);
  await app.createProfile(ProfilesCompanion.insert(
    name: 'Test',
    weightKg: weightKg,
    heightCm: const Value(178),
    goal: goal,
    activityLevel: ActivityLevel.light,
  ));
  await until(app, () => app.profile != null);
  return app;
}

/// [hour]:[minute] on the day [daysAgo] days before today.
DateTime at(int daysAgo, int hour, [int minute = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - daysAgo, hour, minute);
}

Future<void> backdate(OjasDatabase db, String id, DateTime when) =>
    (db.update(db.bodyLogs)..where((b) => b.id.equals(id))).write(BodyLogsCompanion(updatedAt: Value(when)));

Future<BodyLogRow> raw(OjasDatabase db, String id) =>
    (db.select(db.bodyLogs)..where((b) => b.id.equals(id))).getSingle();

/// A tiny made-up picture; the store does not look inside it.
final tinyPhoto = PreparedPhoto(
  image: Uint8List.fromList(const [1, 2, 3]),
  thumb: Uint8List.fromList(const [1]),
  width: 3,
  height: 4,
);

/// A controller whose photo writes fail, like a full disk would.
class PhotoWriteFails extends BodyController {
  PhotoWriteFails(super.app, super.clock);

  @override
  Future<String> addPhoto(PreparedPhoto photo, {required BodyPose pose, DateTime? at, String? refId}) =>
      Future.error(StateError('disk full'));
}

void main() {
  group('repository', () {
    late OjasDatabase db;
    late BodyRepository repo;
    setUp(() {
      db = OjasDatabase(NativeDatabase.memory());
      repo = BodyRepository(db);
    });
    tearDown(() => db.close());

    test('keeps a weigh-in on the day it was taken', () async {
      final id = await repo.add(at: DateTime(2026, 12, 20, 7, 15), weightKg: 72.4, waistCm: 82, note: 'after travel');
      final row = (await repo.all()).single;
      expect(row.id, id);
      expect(row.day, '2026-12-20');
      expect(row.source, BodySource.manual);
      expect(row.waistCm, 82);
      expect(row.note, 'after travel');

      final health = await repo.add(
          at: DateTime(2026, 12, 21, 6), weightKg: 72.1, source: BodySource.health, externalId: 'hc-1');
      expect((await raw(db, health)).externalId, 'hc-1');
    });

    test('knows the Samsung Health records already read, deleted ones too', () async {
      expect(await repo.knownExternalIds(), isEmpty);
      await repo.add(at: DateTime(2026, 12, 20, 7), weightKg: 72.4);
      await repo.add(at: DateTime(2026, 12, 21, 6), weightKg: 72.1, source: BodySource.health, externalId: 'hc-1');
      final gone = await repo.add(
          at: DateTime(2026, 12, 22, 6), weightKg: 71.9, source: BodySource.health, externalId: 'hc-2');
      await repo.remove(gone);
      expect(await repo.knownExternalIds(), {'hc-1', 'hc-2'});
    });

    test('deletes softly, restores, and stamps every change', () async {
      final id = await repo.add(at: DateTime(2026, 12, 20, 7), weightKg: 72.4);
      final old = DateTime(2026, 1, 1);

      await backdate(db, id, old);
      await repo.remove(id);
      expect(await repo.all(), isEmpty);
      var row = await raw(db, id);
      expect(row.deletedAt, isNotNull);
      expect(row.updatedAt.isAfter(old), isTrue);

      await backdate(db, id, old);
      await repo.restore(id);
      row = (await repo.all()).single;
      expect(row.deletedAt, isNull);
      expect(row.updatedAt.isAfter(old), isTrue);

      await backdate(db, id, old);
      await repo.update(id, at: DateTime(2026, 12, 21, 6, 50), weightKg: 72.1, bodyFatPct: 18.5);
      row = (await repo.all()).single;
      expect(row.day, '2026-12-21');
      expect(row.weightKg, 72.1);
      expect(row.bodyFatPct, 18.5);
      expect(row.updatedAt.isAfter(old), isTrue);
    });
  });

  group('controller', () {
    late AppState app;
    late OjasClock clock;
    BodyController? body;

    Future<BodyController> start() async {
      final b = body = BodyController(app, clock);
      await until(b, () => b.loaded);
      return b;
    }

    setUp(() => clock = OjasClock());
    tearDown(() async {
      body?.dispose();
      body = null;
      clock.dispose();
      app.dispose();
    });

    test('the profile weight follows the newest weigh-in', () async {
      app = await openApp(weightKg: 80);
      final body = await start();

      await body.add(78.4, at: at(0, 6));
      await until(app, () => app.profile!.weightKg == 78.4);

      // Within 0.1 kg of it: left alone.
      await body.add(78.42, at: at(0, 6, 1));
      await until(body, () => body.latest?.weightKg == 78.42);
      await pause();
      expect(app.profile!.weightKg, 78.4);

      // A clear change is followed.
      final newest = await body.add(77.9, at: at(0, 6, 2));
      await until(app, () => app.profile!.weightKg == 77.9);

      // Filling in an older day does not move it.
      await body.add(90, at: at(3, 7));
      await until(body, () => body.days.length == 2);
      await pause();
      expect(app.profile!.weightKg, 77.9);

      // A reading from Samsung Health later the same day does not beat a typed one.
      await body.repo.add(at: at(0, 6, 3), weightKg: 76, source: BodySource.health);
      await until(body, () => body.logs.length == 5);
      await pause();
      expect(body.latest!.weightKg, 77.9);
      expect(app.profile!.weightKg, 77.9);

      // Deleting the newest goes back to the one before; undo comes back.
      await body.remove(newest);
      await until(app, () => app.profile!.weightKg == 78.4);
      await body.restore(newest);
      await until(app, () => app.profile!.weightKg == 77.9);
    });

    test('opening the app keeps a weight set by hand after the last weigh-in', () async {
      app = await openApp(weightKg: 80);
      final id = await BodyRepository(app.db).add(at: at(1, 7), weightKg: 78);
      await backdate(app.db, id, DateTime.now().subtract(const Duration(days: 1)));
      final body = await start();
      await pause();
      expect(body.latest!.weightKg, 78);
      expect(app.profile!.weightKg, 80);

      // The next weigh-in is followed as usual.
      await body.add(77.6, at: at(0, 7));
      await until(app, () => app.profile!.weightKg == 77.6);
    });

    test('opening the app follows a weigh-in newer than the profile', () async {
      app = await openApp(weightKg: 80);
      final id = await BodyRepository(app.db).add(at: at(0, 6), weightKg: 78.3);
      await backdate(app.db, id, DateTime.now().add(const Duration(hours: 1)));
      await start();
      await until(app, () => app.profile!.weightKg == 78.3);
    });

    test('trend, pace, status and the nudge come from the weigh-ins', () async {
      app = await openApp(weightKg: 84, goal: Goal.loseFat);
      final repo = BodyRepository(app.db);
      for (var i = 28; i >= 1; i--) {
        await repo.add(at: at(i, 7), weightKg: 80 + 0.08 * i, waistCm: i == 1 ? 84 : null);
      }
      final body = await start();
      expect(body.days.length, 28);
      expect(body.trendKg, greaterThan(body.latest!.weightKg)); // the trend lags a steady loss
      expect(body.weeklyRateKg, inInclusiveRange(-0.6, -0.3));
      expect(body.status.kind, PaceKind.onTrack);
      expect(body.change(7), lessThan(0));
      expect(body.bmi, closeTo(body.trendKg! / (1.78 * 1.78), 1e-9));
      expect(body.shouldNudge, isTrue);
      expect(body.todayWeight, isNull);
      expect(body.startWeight, closeTo(80.08, 1e-9));
      expect(body.lastWaist!.waistCm, 84);
      expect(body.lastBodyFat, isNull);
      expect(body.changeFromDayBefore(body.latest!.log.id), closeTo(-0.08, 1e-9));

      final id = await body.add(79.95, at: at(0, 7, 5), note: '  ');
      await until(body, () => body.todayWeight != null);
      expect(body.shouldNudge, isFalse);
      expect(body.todayWeight!.log.id, id);
      expect(body.todayWeight!.log.note, isNull);
      expect(body.counts(body.todayWeight!.log), isTrue);
      expect(body.on(dayOf(at(2, 0)))!.weightKg, closeTo(80.16, 1e-9));
    });

    test('a new goal or height reaches the status and BMI without a new weigh-in', () async {
      app = await openApp(weightKg: 84, goal: Goal.loseFat);
      final repo = BodyRepository(app.db);
      for (var i = 28; i >= 1; i--) {
        await repo.add(at: at(i, 7), weightKg: 80 + 0.08 * i);
      }
      final body = await start();
      expect(body.status.kind, PaceKind.onTrack);

      // Listeners hear about it, so cards showing the status redraw.
      await app.updateProfile(const ProfilesCompanion(goal: Value(Goal.buildMuscle)));
      await until(body, () => body.status.kind == PaceKind.away);
      expect(body.status.title, 'Trending down');

      final bmi = body.bmi!;
      await app.updateProfile(const ProfilesCompanion(heightCm: Value(160)));
      await until(body, () => body.bmi != bmi);
      expect(body.bmi, closeTo(body.trendKg! / (1.6 * 1.6), 1e-9));
    });

    test('a weigh-in and its photos are saved together', () async {
      app = await openApp();
      final body = await start();
      final (id, photoIds) = await body.save(
        weightKg: 72.4,
        at: at(0, 7),
        note: ' morning ',
        photos: [(BodyPose.front, tinyPhoto), (BodyPose.side, tinyPhoto)],
      );
      await until(body, () => body.photos.length == 2 && body.logs.length == 1);
      expect(body.logs.single.id, id);
      expect(body.logs.single.note, 'morning');
      expect(body.photosFor(id).map((p) => p.id), unorderedEquals(photoIds));
      expect(body.photosFor(id).map((p) => p.pose), unorderedEquals([BodyPose.front, BodyPose.side]));

      // Saving an edit with another photo keeps the same weigh-in.
      final (same, more) = await body.save(
        entry: body.logs.single,
        weightKg: 72.1,
        at: at(0, 7),
        photos: [(BodyPose.back, tinyPhoto)],
      );
      expect(same, id);
      await until(body, () => body.photos.length == 3 && body.logs.single.weightKg == 72.1);
      expect(body.photosFor(id).map((p) => p.id), contains(more.single));
    });

    test('a failed photo keeps nothing, so saving again does not double a weigh-in', () async {
      app = await openApp();
      final failing = PhotoWriteFails(app, clock);
      body = failing;
      await until(failing, () => failing.loaded);
      await expectLater(
        failing.save(weightKg: 72.4, at: at(0, 7), photos: [(BodyPose.front, tinyPhoto)]),
        throwsStateError,
      );
      await pause();
      expect(await failing.repo.all(), isEmpty);
      expect(failing.logs, isEmpty);
    });

    test('progress photos link to a weigh-in and delete softly', () async {
      app = await openApp();
      final body = await start();
      final id = await body.add(72.4, at: at(0, 7));
      final photo = PreparedPhoto(
        image: Uint8List.fromList(const [1, 2, 3]),
        thumb: Uint8List.fromList(const [1]),
        width: 3,
        height: 4,
      );
      final photoId = await body.addPhoto(photo, pose: BodyPose.side, at: at(0, 7, 1), refId: id);
      await until(body, () => body.photos.isNotEmpty);
      expect(body.photosFor(id).single.id, photoId);
      expect(body.photos.single.pose, BodyPose.side);
      expect(body.photos.single.kind, PhotoKind.progress);

      await body.removePhoto(photoId);
      await until(body, () => body.photos.isEmpty);
      await body.restorePhoto(photoId);
      await until(body, () => body.photos.length == 1);
    });
  });
}
