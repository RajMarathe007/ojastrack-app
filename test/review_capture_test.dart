/// Screenshots of the weekly review in the day and night looks, to look at
/// while building it. Skipped unless OJAS_SHOTS is set; the PNGs go to the
/// folder it names, or to the git-ignored build/shots/review when it is just
/// a flag such as 1: `OJAS_SHOTS=1 flutter test test/review_capture_test.dart`.
/// They never go into the repository.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/ambient_background.dart';
import 'package:ojastrack/domain/progress.dart';
import 'package:ojastrack/domain/week_review.dart';
import 'package:ojastrack/features/review/review_cards.dart';
import 'package:ojastrack/features/review/review_flow_screen.dart';
import 'package:ojastrack/features/review/review_widgets.dart';

import 'revision_screen_test.dart' show settle, until, waitFor;
import 'support/capture.dart';
import 'support/review_rig.dart';

/// The folder the PNGs go to: the one OJAS_SHOTS names, or build/shots/review.
String get _dir {
  final value = Platform.environment['OJAS_SHOTS'] ?? '';
  return value.contains('/') || value.contains(r'\') ? value : 'build/shots/review';
}

final _skip = !Platform.environment.containsKey('OJAS_SHOTS');

/// Monday 14 December 2026: the week reviewed.
final _week = DateTime(2026, 12, 14);

/// Today's cards and Progress's history, as they'd sit in their tabs.
Widget _cards(List<Widget> children) => Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: Builder(
          builder: (context) => ListView(
            padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 24, 20, 40),
            children: [
              for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 16), child: c),
            ],
          ),
        ),
      ),
    );

Future<void> _shot(WidgetTester tester, String name) async {
  await settle(tester);
  await tester.pump(const Duration(seconds: 1));
  await savePng(tester, '$_dir/$name.png');
}

Future<void> _flow(WidgetTester tester, ReviewRig rig, String look, {double textScale = 1}) async {
  await tester.pumpWidget(capturable(rig.wrap(ReviewFlowScreen(week: _week), textScale: textScale)));
  await _shot(tester, 'flow_1_numbers_$look');
  await tester.drag(find.byType(Scrollable).at(1), const Offset(0, -700));
  await _shot(tester, 'flow_1_numbers_more_$look');
  await tester.drag(find.byType(Scrollable).at(1), const Offset(0, -900));
  await _shot(tester, 'flow_1_numbers_end_$look');

  await tester.tap(find.text('Next'));
  await settle(tester);
  await tester.tap(find.text('Good'));
  await _shot(tester, 'flow_2_feel_$look');

  await tester.tap(find.text('Next'));
  await settle(tester);
  await _shot(tester, 'flow_3_well_empty_$look');
  await tester.enterText(find.byType(TextField), 'Gym three times and water most days.');
  await tester.tap(find.byType(IdeaChip).first);
  await _shot(tester, 'flow_3_well_$look');

  await tester.tap(find.text('Next'));
  await settle(tester);
  await _shot(tester, 'flow_4_change_$look');

  await tester.tap(find.text('Skip'));
  await settle(tester);
  await _shot(tester, 'flow_5_focus_empty_$look');
  await tester.tap(find.text('Water'));
  await tester.enterText(find.byType(TextField), 'Finish 2 L before 6 PM');
  await _shot(tester, 'flow_5_focus_$look');

  await tester.tap(find.text('Save review'));
  await waitFor(tester, () => rig.reviews.reviewOf(_week)?.done ?? false);
  await _shot(tester, 'flow_6_done_$look');
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
  await _shot(tester, 'flow_6_done_more_$look');
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the review flow, day look (Monday, last week)', skip: _skip, (tester) async {
    usePhoneSize(tester);
    late ReviewRig rig;
    await tester.runAsync(() async {
      rig = await ReviewRig.open(DateTime(2026, 12, 21, 12));
      await rig.seedReviews(_week);
    });
    await _flow(tester, rig, 'day');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(rig.close);
  });

  testWidgets('the review flow, night look (Sunday, this week)', skip: _skip, (tester) async {
    usePhoneSize(tester);
    late ReviewRig rig;
    await tester.runAsync(() async {
      rig = await ReviewRig.open(DateTime(2026, 12, 20, 22));
      await rig.seedReviews(_week);
    });
    await _flow(tester, rig, 'night');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(rig.close);
  });

  testWidgets('the flow with large text', skip: _skip, (tester) async {
    usePhoneSize(tester);
    late ReviewRig rig;
    await tester.runAsync(() async {
      rig = await ReviewRig.open(DateTime(2026, 12, 21, 12));
    });
    await _flow(tester, rig, 'large', textScale: 1.35);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(rig.close);
  });

  testWidgets('Today and Progress cards', skip: _skip, (tester) async {
    usePhoneSize(tester);
    for (final (look, at, reviewed) in [
      ('day', DateTime(2026, 12, 21, 12), false), // Monday: last week's review is due
      ('night', DateTime(2026, 12, 20, 22), false), // Sunday night: this week's is due
      ('thursday', DateTime(2026, 12, 24, 12), true), // the week's focus at work
    ]) {
      late ReviewRig rig;
      await tester.runAsync(() async {
        rig = await ReviewRig.open(at);
        await rig.seedReviews(reviewed ? weekStart(at) : _week);
      });
      await tester.pumpWidget(capturable(rig.wrap(_cards(const [ReviewPromptCard(), WeekFocusCard(), ReviewHistory()]))));
      await _shot(tester, 'cards_$look');
      await tester.pumpWidget(capturable(rig.wrap(const ReviewHistoryScreen())));
      await _shot(tester, 'history_$look');
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(rig.close);
    }
  });

  testWidgets('the cards with large text', skip: _skip, (tester) async {
    usePhoneSize(tester);
    late ReviewRig rig;
    await tester.runAsync(() async {
      rig = await ReviewRig.open(DateTime(2026, 12, 20, 22));
      await rig.seedReviews(_week);
    });
    await tester.pumpWidget(capturable(
      rig.wrap(_cards(const [ReviewPromptCard(), WeekFocusCard(), ReviewHistory()]), textScale: 1.35),
    ));
    await _shot(tester, 'cards_large');
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await _shot(tester, 'cards_large_more');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(rig.close);
  });

  testWidgets('an intention without an area, and a finished review opened again', skip: _skip, (tester) async {
    usePhoneSize(tester);
    late ReviewRig rig;
    await tester.runAsync(() async {
      rig = await ReviewRig.open(DateTime(2026, 12, 23, 21, 30));
      await rig.seedReviews(DateTime(2026, 12, 21));
      await rig.reviews.repo.upsert(WeekReview(
        weekStart: _week,
        rating: 5,
        wentWell: 'Gym three times, study every weekday',
        intention: 'Lights out by 10:30 PM',
        doneAt: DateTime(2026, 12, 20, 19, 40),
      ));
      await until(rig.reviews, () => rig.reviews.reviewOf(_week)?.focus == null);
    });
    await tester.pumpWidget(capturable(rig.wrap(_cards(const [WeekFocusCard()]))));
    await _shot(tester, 'cards_intention_only');
    await tester.pumpWidget(capturable(rig.wrap(ReviewFlowScreen(week: _week))));
    await _shot(tester, 'flow_open_saved');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(rig.close);
  });

  testWidgets('a first week and an empty one', skip: _skip, (tester) async {
    usePhoneSize(tester);
    late ReviewRig rig;
    await tester.runAsync(() async {
      rig = await ReviewRig.open(DateTime(2026, 12, 20, 18), history: false);
    });
    await tester.pumpWidget(capturable(rig.wrap(_cards(const [ReviewPromptCard(), WeekFocusCard(), ReviewHistory()]))));
    await _shot(tester, 'cards_empty');
    await tester.pumpWidget(capturable(rig.wrap(ReviewFlowScreen(week: _week))));
    await _shot(tester, 'flow_1_numbers_empty');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(rig.close);
  });
}
