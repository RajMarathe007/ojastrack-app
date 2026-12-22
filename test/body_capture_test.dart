/// Pictures of the body screens, cards and sheets in the day and night
/// looks, to check them by eye; nothing is compared. Run with OJAS_SHOTS
/// set to the folder for the pictures (or to 1 for one in the temp folder).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/ambient_background.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/features/body/body_cards.dart';
import 'package:ojastrack/features/body/body_charts.dart';
import 'package:ojastrack/features/body/body_screen.dart';
import 'package:ojastrack/features/body/photo_compare.dart';
import 'package:ojastrack/features/body/progress_photos.dart';
import 'package:ojastrack/features/body/weigh_in_sheet.dart';
import 'package:ojastrack/features/body/weigh_ins_screen.dart';

import 'support/body_rig.dart';
import 'support/capture.dart';

final _skip = !Platform.environment.containsKey('OJAS_SHOTS');
final _dir = () {
  final folder = Platform.environment['OJAS_SHOTS'] ?? '';
  return folder.length > 1 ? folder : '${Directory.systemTemp.path}/ojas_shots/body';
}();

Future<void> _shot(WidgetTester tester, String name) => savePng(tester, '$_dir/$name.png');

/// Scrolls the screen so the section keyed [key] sits near the top.
Future<void> _scrollTo(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.scrollUntilVisible(finder, 300, scrollable: find.byType(Scrollable).first);
  await tester.pump();
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.02);
  await settle(tester, 4);
}

/// The navigator the body screen sits in (found once: a page pushed on top
/// takes the screen offstage, out of the finders' reach).
NavigatorState _nav(WidgetTester tester) =>
    Navigator.of(tester.element(find.byType(BodyScreen, skipOffstage: false)));

Future<void> _push(WidgetTester tester, Route<void> route) async {
  _nav(tester).push(route);
  await settle(tester, 10);
  await loadImages(tester);
}

Future<void> _pop(WidgetTester tester) async {
  _nav(tester).pop();
  await settle(tester, 8);
}

/// Today and Progress cards on the app's background.
Widget _cards() => const Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [WeighInNudgeCard(), SizedBox(height: 16), BodyCard()],
            ),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final (look, minute) in [('day', 12 * 60), ('night', 22 * 60)]) {
    testWidgets('body screen and its pages, $look', (tester) async {
      usePhoneSize(tester);
      final rig = await BodyRig.open(tester, minute: minute, seed: seedDemo);
      await tester.pumpWidget(capturable(rig.wrap(const BodyScreen())));
      await settle(tester, 14);
      await loadImages(tester);
      await _shot(tester, 'screen_top_$look');

      await _scrollTo(tester, 'range');
      final chart = find.byType(WeightChart);
      final gesture = await tester.startGesture(tester.getCenter(chart) + const Offset(90, 0));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(-60, 0));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 200));
      await _shot(tester, 'screen_chart_$look');
      await gesture.up();
      await tester.pump(const Duration(seconds: 3));

      await tester.tap(find.text('All').first); // the range, above the photo filter
      await settle(tester, 6);
      await _shot(tester, 'screen_all_$look');
      await tester.tap(find.text('1M'));
      await settle(tester, 6);

      await _scrollTo(tester, 'photos');
      await loadImages(tester);
      await _shot(tester, 'screen_photos_$look');

      await _scrollTo(tester, 'history');
      await _shot(tester, 'screen_history_$look');

      final context = tester.element(find.byType(BodyScreen));
      showWeighInSheet(context);
      await settle(tester, 10);
      await _shot(tester, 'sheet_new_$look');
      await _pop(tester);

      showWeighInSheet(context, entry: rig.body.todayWeight!.log);
      await settle(tester, 10);
      await loadImages(tester);
      await _shot(tester, 'sheet_edit_$look');
      await _pop(tester);

      pickPose(context);
      await settle(tester, 10);
      await _shot(tester, 'pose_picker_$look');
      await _pop(tester);

      await _push(tester, WeighInsScreen.route());
      await _shot(tester, 'weigh_ins_$look');
      await _pop(tester);

      await _push(tester, ProgressPhotosScreen.route());
      await _shot(tester, 'photos_$look');
      await _pop(tester);

      await _push(tester, PhotoCompareScreen.route(pose: BodyPose.front));
      await _shot(tester, 'compare_$look');
      final slider = find.byType(BeforeAfterSlider);
      await tester.dragFrom(tester.getCenter(slider), const Offset(-90, 0));
      await settle(tester, 4);
      await _shot(tester, 'compare_drag_$look');
      await _pop(tester);

      await rig.close(tester);
    }, skip: _skip);

    testWidgets('cards for Today and Progress, $look', (tester) async {
      usePhoneSize(tester);
      final rig = await BodyRig.open(
        tester,
        minute: minute,
        seed: (db, now) => seedDemo(db, now, today: false, photos: false),
      );
      await tester.pumpWidget(capturable(rig.wrap(_cards())));
      await settle(tester, 10);
      await _shot(tester, 'cards_$look');
      await rig.close(tester);
    }, skip: _skip);

    testWidgets('before the first weigh-in, $look', (tester) async {
      usePhoneSize(tester);
      final rig = await BodyRig.open(tester, minute: minute);
      await tester.pumpWidget(capturable(rig.wrap(const BodyScreen())));
      await settle(tester, 14);
      await _shot(tester, 'screen_empty_$look');

      showWeighInSheet(tester.element(find.byType(BodyScreen)));
      await settle(tester, 10);
      await _shot(tester, 'sheet_first_$look');
      await _pop(tester);

      await tester.pumpWidget(capturable(rig.wrap(_cards())));
      await settle(tester, 10);
      await _shot(tester, 'cards_empty_$look');
      await rig.close(tester);
    }, skip: _skip);
  }
}
