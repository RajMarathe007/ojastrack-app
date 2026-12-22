import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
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
