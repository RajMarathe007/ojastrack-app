/// A small app for the body tests and captures: an in-memory database with
/// a profile, the clock, the body controller and made-up weigh-ins.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/photo_store.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/settings.dart';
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

typedef Seed = Future<void> Function(OjasDatabase db, DateTime now);

/// The app's state, clock and body controller over an in-memory database.
class BodyRig {
  BodyRig._(this.app, this.clock, this.body);

  final AppState app;
  final OjasClock clock;
  final BodyController body;

  /// Opens a rig with a profile; [minute] pretends it is that time today.
  static Future<BodyRig> open(
    WidgetTester tester, {
    int? minute,
    Goal goal = Goal.loseFat,
    double weightKg = 82,
    Seed? seed,
  }) async {
    late BodyRig rig;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true; // one per test, never shared
    await tester.runAsync(() async {
      final app = AppState(OjasDatabase(NativeDatabase.memory()));
      final clock = OjasClock();
      if (minute != null) clock.previewAt(minute);
      await until(app, () => app.loaded);
      await app.createProfile(ProfilesCompanion.insert(
        name: 'Test',
        weightKg: weightKg,
        heightCm: const Value(170),
        goal: goal,
        activityLevel: ActivityLevel.light,
      ));
      await until(app, () => app.profile != null);
      if (seed != null) await seed(app.db, clock.now);
      final body = BodyController(app, clock);
      await until(body, () => body.loaded);
      rig = BodyRig._(app, clock, body);
    });
    return rig;
  }

  /// [home] inside the scopes the body screens need, themed for the clock.
  Widget wrap(Widget home, {double textScale = 1}) => ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: BodyScope(
            controller: body,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ojasTheme(ThemePack.livingSky, clock.phase.value),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
              home: home,
            ),
          ),
        ),
      );

  /// Unmounts the app and closes everything.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      body.dispose();
      clock.dispose();
      app.dispose();
    });
  }
}

/// The background drifts for ever, so pump past transitions instead of settling.
Future<void> settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Gives database reads and writes started by widgets real time to finish.
Future<void> settleDb(WidgetTester tester, [int turns = 8]) async {
  for (var i = 0; i < turns; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Waits until [test] holds, letting writes started by a tap finish.
Future<void> waitFor(WidgetTester tester, bool Function() test) async {
  for (var i = 0; i < 150 && !test(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(test(), isTrue);
}

/// Decodes every picture on screen, which only happens in real time.
Future<void> loadImages(WidgetTester tester) async {
  await settleDb(tester);
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await settle(tester, 4);
}

/// A weigh-in [daysAgo] days before [now] at [hour]:[minute].
DateTime ago(DateTime now, int daysAgo, [int hour = 7, int minute = 0]) =>
    DateTime(now.year, now.month, now.day - daysAgo, hour, minute);

/// Four months of made-up weigh-ins losing about 0.45 kg a week, with daily
/// swings, missed days, a week away, some readings from Samsung Health and
/// a waist or body fat measurement now and then. With [photos], front, side
/// and back pictures on a few days.
Future<void> seedDemo(OjasDatabase db, DateTime now, {bool today = true, bool photos = true}) async {
  final repo = BodyRepository(db);
  final rnd = math.Random(7);
  final ids = <int, String>{};
  for (var i = 120; i >= (today ? 0 : 1); i--) {
    final skip = rnd.nextDouble() < 0.25;
    if (i > 0 && (skip || (i >= 52 && i <= 60))) continue;
    final base = 84.6 - (120 - i) * 0.065;
    final swing = (rnd.nextDouble() - 0.5) + (i == 51 ? 0.9 : 0);
    final health = i % 9 == 4;
    final id = await repo.add(
      at: ago(now, i, health ? 6 : 7, health ? 32 : 5 + rnd.nextInt(25)),
      weightKg: double.parse((base + swing).toStringAsFixed(1)),
      waistCm: !health && i % 7 == 0 ? double.parse((92 - (120 - i) * 0.03).toStringAsFixed(1)) : null,
      bodyFatPct: !health && i % 14 == 0 ? double.parse((24.5 - (120 - i) * 0.022).toStringAsFixed(1)) : null,
      note: switch (i) { 51 => 'Back from travel', 13 => 'Late dinner', _ => null },
      source: health ? BodySource.health : BodySource.manual,
      externalId: health ? 'hc-$i' : null,
    );
    ids[i] = id;
  }
  if (!photos) return;
  final store = PhotoStore(db);
  final shots = {
    112: BodyPose.values,
    56: [BodyPose.front],
    28: [BodyPose.front, BodyPose.side],
    0: BodyPose.values,
  };
  for (final MapEntry(key: i, value: poses) in shots.entries) {
    if (i == 0 && !today) continue;
    for (final (n, pose) in poses.indexed) {
      await store.add(
        fakePhoto(pose, 1 - (112 - i) / 112 * 0.12),
        kind: PhotoKind.progress,
        at: ago(now, i, 7, 20 + n),
        refId: ids[i],
        pose: pose,
      );
    }
  }
}

final _photoCache = <String, PreparedPhoto>{};

/// A plain made-up picture: a figure against a wall, narrower as [build]
/// drops, seen from the front, side or back.
PreparedPhoto fakePhoto(BodyPose pose, double build) => _photoCache.putIfAbsent('$pose $build', () {
      const w = 360, h = 480;
      final image = img.Image(width: w, height: h);
      for (var y = 0; y < h; y++) {
        final t = y / h;
        img.drawLine(image,
            x1: 0,
            y1: y,
            x2: w - 1,
            y2: y,
            color: img.ColorRgb8((226 - 26 * t).round(), (222 - 30 * t).round(), (214 - 36 * t).round()));
      }
      img.fillRect(image, x1: 0, y1: 410, x2: w - 1, y2: h - 1, color: img.ColorRgb8(164, 142, 120));
      final skin = img.ColorRgb8(150, 112, 92);
      final shirt = switch (pose) {
        BodyPose.front => img.ColorRgb8(70, 92, 128),
        BodyPose.side => img.ColorRgb8(64, 110, 104),
        BodyPose.back => img.ColorRgb8(96, 80, 120),
      };
      final cx = w ~/ 2;
      final half = ((pose == BodyPose.side ? 40 : 62) * build).round();
      img.fillCircle(image, x: cx, y: 92, radius: 30, color: skin, antialias: true);
      img.fillRect(image, x1: cx - 12, y1: 118, x2: cx + 12, y2: 140, color: skin);
      img.fillRect(image, x1: cx - half, y1: 136, x2: cx + half, y2: 300, color: shirt, radius: 22);
      if (pose != BodyPose.side) {
        img.fillRect(image, x1: cx - half - 22, y1: 146, x2: cx - half - 4, y2: 286, color: skin, radius: 9);
        img.fillRect(image, x1: cx + half + 4, y1: 146, x2: cx + half + 22, y2: 286, color: skin, radius: 9);
      } else {
        img.fillRect(image, x1: cx - 9, y1: 150, x2: cx + 9, y2: 290, color: skin, radius: 9);
      }
      final legs = img.ColorRgb8(52, 52, 60);
      img.fillRect(image, x1: cx - half + 6, y1: 290, x2: cx - 4, y2: 430, color: legs, radius: 8);
      img.fillRect(image, x1: cx + 4, y1: 290, x2: cx + half - 6, y2: 430, color: legs, radius: 8);
      return PreparedPhoto(
        image: img.encodeJpg(image, quality: 82),
        thumb: img.encodeJpg(img.copyResize(image, width: 180), quality: 80),
        width: w,
        height: h,
      );
    });
