/// The weekly review with the phone's text set much larger: every step, the
/// summary, the Today cards and the history lay out without overflowing.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/domain/progress.dart';
import 'package:ojastrack/domain/week_review.dart';
import 'package:ojastrack/features/review/review_cards.dart';
import 'package:ojastrack/features/review/review_flow_screen.dart';
import 'package:ojastrack/features/review/review_widgets.dart';

import 'revision_screen_test.dart' show settle, waitFor;
import 'support/capture.dart' show usePhoneSize;
import 'support/review_rig.dart';

/// Monday 14 December 2026: the week reviewed.
final _week = DateTime(2026, 12, 14);

/// Opens the rig at [now] with four finished reviews before [_week], and
/// loads the app's own fonts (the test font's letters are far wider).
Future<ReviewRig> _open(WidgetTester tester, DateTime now) async {
  usePhoneSize(tester);
  late ReviewRig rig;
  await tester.runAsync(() async {
    rig = await ReviewRig.open(now);
    await rig.seedReviews(_week);
  });
  await tester.pumpWidget(rig.wrap(const SizedBox()));
  await tester.runAsync(() => GoogleFonts.pendingFonts());
  return rig;
}

Future<void> _close(WidgetTester tester, ReviewRig rig) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(rig.close);
}

/// Lets the screen settle (fonts too) and checks nothing overflowed.
Future<void> _fits(WidgetTester tester, String where) async {
  await settle(tester);
  await tester.runAsync(() => GoogleFonts.pendingFonts());
  await tester.pump(const Duration(milliseconds: 50));
  expect(tester.takeException(), isNull, reason: where);
}

/// Scrolls the step on screen until [f] is in view.
Future<void> _show(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 150, scrollable: find.byType(Scrollable).at(1));
  await tester.pump();
}

Future<void> _next(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await settle(tester);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final scale in [1.6, 2.0]) {
    testWidgets('with text $scale times its size every step and the summary fit', (tester) async {
      final rig = await _open(tester, DateTime(2026, 12, 20, 22));
      await tester.pumpWidget(rig.wrap(ReviewFlowScreen(week: _week), textScale: scale));
      await _fits(tester, 'the week in numbers');
      await tester.drag(find.byType(Scrollable).at(1), const Offset(0, -700));
      await _fits(tester, 'the week in numbers, further down');

      await _next(tester, 'Next');
      await _fits(tester, 'how the week felt');
      await _show(tester, find.text('Good'));
      await tester.tap(find.text('Good'));
      await _fits(tester, 'how the week felt, rated');

      await _next(tester, 'Next');
      await _show(tester, find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Gym three times and water on most days');
      await _show(tester, find.byType(IdeaChip).first);
      await tester.tap(find.byType(IdeaChip).first);
      await _fits(tester, 'what went well');

      await _next(tester, 'Next');
      await _show(tester, find.byType(IdeaChip).first);
      await tester.tap(find.byType(IdeaChip).first);
      await _fits(tester, 'what to change');

      await _next(tester, 'Next');
      await _fits(tester, 'the focus');
      await _show(tester, find.text('Water'));
      await tester.tap(find.text('Water'));
      await _show(tester, find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Finish 2 L before 6 PM and keep a bottle by the desk all day');
      await _fits(tester, 'the focus, chosen');

      await tester.tap(find.text('Save review'));
      await waitFor(tester, () => rig.reviews.reviewOf(_week)?.done ?? false);
      await _fits(tester, 'the summary');
      expect(find.text('Week reviewed'), findsOneWidget);
      final row = (await tester.runAsync(() => rig.db.select(rig.db.weeklyReviews).get()))!
          .singleWhere((r) => r.weekStart == '2026-12-14');
      expect((row.score, row.focusArea), (4, 'water'), reason: 'the taps landed');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await _fits(tester, 'the summary, further down');
      await _close(tester, rig);
    });

    testWidgets('with text $scale times its size the cards and the history fit', (tester) async {
      // Monday: last week's review is due.
      final rig = await _open(tester, DateTime(2026, 12, 21, 12));
      await tester.pumpWidget(rig.wrap(
        const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(20),
            child: Column(children: [
              ReviewPromptCard(),
              SizedBox(height: 16),
              WeekFocusCard(),
              SizedBox(height: 16),
              ReviewHistory(),
            ]),
          ),
        ),
        textScale: scale,
      ));
      await _fits(tester, 'the prompt and the history');
      expect(find.text('Your week in review · 3 min'), findsOneWidget);

      await tester.runAsync(() => rig.reviews.save(
            WeekReview(
              weekStart: _week,
              rating: 4,
              focus: Area.water,
              intention: 'Finish 2 L before 6 PM and keep a bottle by the desk all day',
            ),
            finish: true,
          ));
      await waitFor(tester, () => rig.reviews.focusFor(rig.clock.now) != null);
      await _fits(tester, 'the week’s focus');
      expect(find.text('THIS WEEK’S FOCUS'), findsOneWidget);

      await tester.ensureVisible(find.text('See all 5'));
      await tester.pump();
      await tester.tap(find.text('See all 5'));
      await _fits(tester, 'every review');
      expect(find.text('Weekly reviews'), findsOneWidget);

      await tester.tap(find.text('14 – 20 Dec'));
      await _fits(tester, 'a review opened from the history');
      expect(find.text('Your review'), findsOneWidget);
      await _close(tester, rig);
    });
  }
}
