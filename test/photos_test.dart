import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/core/widgets/bits.dart';
import 'package:ojastrack/data/db/database.dart' show PhotoRow;
import 'package:ojastrack/data/photo_store.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/fuel/fuel_screen.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/photos/photo_widgets.dart';
import 'package:ojastrack/features/photos/profile_avatar.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

import 'alert_service_test.dart' show Rig;
import 'revision_screen_test.dart' show settle, waitFor;

/// A tiny real JPEG, kept as is (no resizing needed in tests).
PreparedPhoto tinyPhoto() {
  final jpg = img.encodeJpg(img.Image(width: 8, height: 8));
  return PreparedPhoto(image: jpg, thumb: jpg, width: 8, height: 8);
}

Widget wrapAll(Rig r, Widget home) => ClockScope(
      clock: r.clock,
      child: AppScope(
        state: r.app,
        child: WaterScope(
          controller: r.water,
          child: MealScope(
            controller: r.meals,
            child: TrainingScope(
              controller: r.training,
              child: PrepScope(
                controller: r.prep,
                child: TodayScope(
                  controller: r.today,
                  child: MaterialApp(
                    theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
                    home: Scaffold(body: home),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the profile picture shows, and can be removed and brought back', (tester) async {
    late Rig r;
    await tester.runAsync(() async => r = await Rig.open());
    final store = PhotoStore(r.app.db);
    await tester.pumpWidget(wrapAll(
      r,
      Builder(
        builder: (context) => Column(
          children: [
            const ProfileAvatar(name: 'raj', size: 64),
            TextButton(onPressed: () => editProfilePicture(context), child: const Text('Edit')),
          ],
        ),
      ),
    ));
    await settle(tester);
    expect(find.text('R'), findsOneWidget);
    expect(find.byType(PhotoThumb), findsNothing);

    await tester.runAsync(() => store.add(tinyPhoto(), kind: PhotoKind.profile, at: DateTime.now()));
    await waitFor(tester, () => find.byType(PhotoThumb).evaluate().isNotEmpty);
    await settle(tester);
    expect(find.text('R'), findsNothing);

    await tester.tap(find.text('Edit'));
    await waitFor(tester, () => find.text('New picture').evaluate().isNotEmpty);
    await settle(tester);
    await tester.tap(find.text('Remove picture'));
    await waitFor(tester, () => find.text('R').evaluate().isNotEmpty);
    await settle(tester);
    expect(find.byType(PhotoThumb), findsNothing);
    expect(await tester.runAsync(() => store.list(kind: PhotoKind.profile)), isEmpty);

    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => find.byType(PhotoThumb).evaluate().isNotEmpty);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    // Drift lets go of closed streams on a zero-length timer, set while the
    // frame's microtasks run: give it a few frames.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.runAsync(r.close);
  });

  testWidgets('the profile picture can be cropped again, and Undo brings the old crop back', (tester) async {
    late Rig r;
    await tester.runAsync(() async => r = await Rig.open());
    final store = PhotoStore(r.app.db);
    await tester.pumpWidget(wrapAll(
      r,
      Builder(
        builder: (context) => Column(
          children: [
            const ProfileAvatar(name: 'Asha', size: 64),
            TextButton(onPressed: () => editProfilePicture(context), child: const Text('Edit')),
          ],
        ),
      ),
    ));
    await settle(tester);
    final whole = img.encodeJpg(img.fill(img.Image(width: 300, height: 200), color: img.ColorRgb8(40, 120, 200)));
    final taken = DateTime(2026, 12, 20, 9);
    late String first;
    await tester.runAsync(() async => first = await store.add(
          PreparedPhoto(image: whole, thumb: whole, width: 300, height: 200),
          kind: PhotoKind.profile,
          at: taken,
        ));
    await waitFor(tester, () => find.byType(PhotoThumb).evaluate().isNotEmpty);
    await settle(tester);

    await tester.tap(find.text('Edit'));
    await waitFor(tester, () => find.text('Crop or rotate').evaluate().isNotEmpty);
    await settle(tester);
    await tester.tap(find.text('Crop or rotate'));
    await waitFor(tester, () => find.text('Crop picture').evaluate().isNotEmpty);
    await settle(tester);
    await tester.tap(find.text('Rotate'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('Crop picture'), findsNothing);

    // While the picture is still being saved, another change waits for it.
    await tester.tap(find.text('Edit'));
    await settle(tester);
    expect(find.text('Crop or rotate'), findsNothing);

    // Waits for the one profile picture to be [want], or not [first].
    Future<PhotoRow> only({String? want}) async {
      var rows = <PhotoRow>[];
      for (var i = 0; i < 200; i++) {
        rows = (await tester.runAsync(() => store.list(kind: PhotoKind.profile)))!;
        if (rows.length == 1 && (want == null ? rows.single.id != first : rows.single.id == want)) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      return rows.single;
    }

    // A new picture in place of the old one: cut from the same whole photo,
    // turned, and as large as the photo allows.
    final cropped = await only();
    expect(cropped.id, isNot(first));
    expect(cropped.note, startsWith('crop:1,'));
    expect(cropped.takenAt, taken);
    expect((cropped.width, cropped.height), (300, 200));
    expect(await tester.runAsync(() => store.image(cropped.id)), whole);
    final small = await tester.runAsync(() async => await store.thumb(cropped.id));
    final square = img.decodeJpg(small!)!;
    expect((square.width, square.height), (200, 200));
    await waitFor(tester, () => find.text('Picture cropped').evaluate().isNotEmpty);
    await settle(tester);

    await tester.tap(find.text('Undo'));
    final back = await only(want: first);
    expect(back.note, isNull);
    await waitFor(tester, () => find.byType(PhotoThumb).evaluate().isNotEmpty);

    // Opening the choices and backing out keeps the last Undo: only a
    // change made takes it away.
    showKSnack(tester.element(find.text('Edit')), 'Picture cropped', onAction: () {});
    await settle(tester);
    expect(find.text('Picture cropped'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await waitFor(tester, () => find.text('Crop or rotate').evaluate().isNotEmpty);
    await settle(tester);
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);
    expect(find.text('Crop or rotate'), findsNothing);
    expect(find.text('Picture cropped'), findsOneWidget);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.runAsync(r.close);
  });

  testWidgets('a choice acts on the picture there is when it is picked', (tester) async {
    late Rig r;
    await tester.runAsync(() async => r = await Rig.open());
    final store = PhotoStore(r.app.db);
    await tester.pumpWidget(wrapAll(
      r,
      Builder(
        builder: (context) => Column(
          children: [
            const ProfileAvatar(name: 'Asha', size: 64),
            TextButton(onPressed: () => editProfilePicture(context), child: const Text('Edit')),
          ],
        ),
      ),
    ));
    await settle(tester);
    final at = DateTime(2026, 12, 20, 9);
    await tester.runAsync(() => store.add(tinyPhoto(), kind: PhotoKind.profile, at: at));
    await waitFor(tester, () => find.byType(PhotoThumb).evaluate().isNotEmpty);
    await settle(tester);

    // Waits for [count] live pictures; returns their ids.
    Future<List<String>> live(int count) async {
      var ids = <String>[];
      for (var i = 0; i < 200; i++) {
        ids = [for (final p in (await tester.runAsync(() => store.list(kind: PhotoKind.profile)))!) p.id];
        if (ids.length == count) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      return ids;
    }

    await tester.tap(find.text('Edit'));
    await waitFor(tester, () => find.text('Remove picture').evaluate().isNotEmpty);
    await settle(tester);
    // A second change started meanwhile waits for this one: one set of
    // choices only.
    unawaited(editProfilePicture(tester.element(find.text('Edit'))));
    await settle(tester);
    expect(find.text('Remove picture'), findsOneWidget);
    // A picture saved while the choices are open, as a framing finishing.
    late String newer;
    await tester.runAsync(() async {
      (newer, _) = await store.replace(tinyPhoto(), kind: PhotoKind.profile, at: at, note: 'crop:1,0.5000,0.5000,1.0000');
    });
    await tester.tap(find.text('Remove picture'));
    expect(await live(0), isEmpty);
    await waitFor(tester, () => find.text('Picture removed').evaluate().isNotEmpty);
    await settle(tester);
    // Undo brings back the picture that was removed: the newer one.
    await tester.tap(find.text('Undo'));
    expect(await live(1), [newer]);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.runAsync(r.close);
  });

  test('one profile picture stays, whatever order saves and undos come in', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    final store = PhotoStore(r.app.db);
    final at = DateTime(2026, 12, 20, 9);
    Future<List<String>> live() async => [for (final p in await store.list(kind: PhotoKind.profile)) p.id];
    final a = await store.add(tinyPhoto(), kind: PhotoKind.profile, at: at);

    // Two saves at once: the last one stays, the one before is hidden by it.
    final [(b, hiddenByB), (c, hiddenByC)] = await Future.wait([
      store.replace(tinyPhoto(), kind: PhotoKind.profile, at: at, note: 'crop:0,0.5000,0.5000,1.0000'),
      store.replace(tinyPhoto(), kind: PhotoKind.profile, at: at, note: 'crop:1,0.5000,0.5000,1.0000'),
    ]);
    expect(await live(), [c]);
    expect(hiddenByB, [a]);
    expect(hiddenByC, [b]);

    // Undo of the earlier save would leave two: it does nothing.
    expect(await store.undoReplace(b, hiddenByB, kind: PhotoKind.profile), isFalse);
    expect(await live(), [c]);
    expect(await store.undoReplace(c, hiddenByC, kind: PhotoKind.profile), isTrue);
    expect(await live(), [b]);

    // A removed picture comes back only while there is none.
    await store.remove(b);
    final d = await store.add(tinyPhoto(), kind: PhotoKind.profile, at: at);
    expect(await store.restoreIfNone([b], kind: PhotoKind.profile), isFalse);
    expect(await live(), [d]);
    await store.remove(d);
    expect(await store.restoreIfNone([b], kind: PhotoKind.profile), isTrue);
    expect(await live(), [b]);

    // Taken at the same moment, the one added last comes first.
    final e = await store.add(tinyPhoto(), kind: PhotoKind.profile, at: at);
    expect(await live(), [e, b]);

    // Remove takes every live one away in one write, and says which.
    expect(await store.removeAll(kind: PhotoKind.profile), unorderedEquals([b, e]));
    expect(await live(), isEmpty);
    expect(await store.removeAll(kind: PhotoKind.profile), isEmpty);
  });

  testWidgets('a meal with a photo shows it in the list', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FuelScreen.view.value = FuelView.meals;
    addTearDown(() => FuelScreen.view.value = FuelView.water);

    late Rig r;
    await tester.runAsync(() async {
      r = await Rig.open();
      final id = await r.today.addMeal(MealValues(slot: 'Lunch', description: 'Paneer and roti', proteinG: 30));
      await PhotoStore(r.app.db).add(tinyPhoto(), kind: PhotoKind.meal, refId: id, at: DateTime.now());
      await r.meals.add(MealValues(slot: 'Dinner', description: 'Dal and rice', proteinG: 18));
    });
    await tester.pumpWidget(wrapAll(r, const FuelScreen()));
    await settle(tester);
    await waitFor(tester, () => find.byType(PhotoThumb).evaluate().length == 1);
    // The photo sits in the Paneer row of today's meals, not the Dal one.
    final row = find.ancestor(of: find.byType(PhotoThumb), matching: find.byType(Row)).first;
    expect(find.descendant(of: row, matching: find.text('Paneer and roti')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('Dal and rice')), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    // Drift lets go of closed streams on a zero-length timer, set while the
    // frame's microtasks run: give it a few frames.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.runAsync(r.close);
  });
}
