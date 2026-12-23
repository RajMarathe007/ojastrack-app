import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/domain/progress.dart';
import 'package:ojastrack/domain/week_review.dart';
import 'package:ojastrack/features/progress/progress_data.dart';
import 'package:ojastrack/features/review/review_cards.dart';
import 'package:ojastrack/features/review/review_data.dart';
import 'package:ojastrack/features/review/review_flow_screen.dart';
import 'package:ojastrack/features/review/review_widgets.dart';

import 'revision_screen_test.dart' show settle, waitFor;
import 'support/capture.dart' show usePhoneSize;
import 'support/review_rig.dart';

/// Monday 14 December 2026: the week reviewed.
final _week = DateTime(2026, 12, 14);

const _prompt = 'Your week in review · 3 min';

Future<ReviewRig> _open(WidgetTester tester, DateTime now) async {
  usePhoneSize(tester);
  late ReviewRig rig;
  await tester.runAsync(() async => rig = await ReviewRig.open(now));
  return rig;
}

Future<void> _close(WidgetTester tester, ReviewRig rig) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(rig.close);
}

/// A page with a button that opens the review, as a card on Today would.
Widget _home() => Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => openWeekReview(context, week: _week),
            child: const Text('Open review'),
          ),
        ),
      ),
    );

/// The Today cards and the Progress history in one list.
Widget _cards() => const Scaffold(
      body: SingleChildScrollView(
        child: Column(children: [ReviewPromptCard(), WeekFocusCard(), ReviewHistory()]),
      ),
    );

Future<void> _openReview(WidgetTester tester, ReviewRig rig) async {
  await tester.pumpWidget(rig.wrap(_home()));
  await tester.tap(find.text('Open review'));
  await settle(tester);
}

Future<void> _next(WidgetTester tester, [String label = 'Next']) async {
  await tester.tap(find.text(label));
  await settle(tester);
}

String _firstIdea(WidgetTester tester) => tester.widget<IdeaChip>(find.byType(IdeaChip).first).label;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('rate, write, choose a focus and save: the week gets its row', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 20, 18));
    await _openReview(tester, rig);
    expect(find.text('Your week in numbers'), findsOneWidget);
    expect(find.text('1 of 5'), findsOneWidget);

    await _next(tester);
    expect(find.text('How did the week feel?'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget, reason: 'nothing rated yet');
    await tester.tap(find.text('Great'));
    await settle(tester);
    expect(find.text('A great week. Note what made it work.'), findsOneWidget);

    await _next(tester);
    expect(find.text('What went well?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Water most days');
    final idea = _firstIdea(tester);
    await tester.tap(find.byType(IdeaChip).first);
    await tester.pump();
    expect(find.text('Water most days. $idea'), findsOneWidget);

    await _next(tester);
    expect(find.text('What will you change?'), findsOneWidget);
    final change = _firstIdea(tester);
    await tester.tap(find.byType(IdeaChip).first);
    await tester.pump();

    await _next(tester);
    expect(find.text('Focus for the week ahead'), findsOneWidget);
    await tester.tap(find.text('Water'));
    await tester.enterText(find.byType(TextField), 'Finish 2 L before 6 PM');
    await tester.tap(find.text('Save review'));
    await waitFor(tester, () => rig.reviews.reviewOf(_week)?.done ?? false);
    await settle(tester);
    expect(find.text('Week reviewed'), findsOneWidget);
    expect(find.text('Saved. Your focus shows on Today all next week.'), findsOneWidget);

    final rows = (await tester.runAsync(() => rig.db.select(rig.db.weeklyReviews).get()))!;
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.weekStart, '2026-12-14');
    expect((row.score, row.focusArea, row.intention), (5, 'water', 'Finish 2 L before 6 PM'));
    expect((row.wentWell, row.toChange), ('Water most days. $idea', change));
    expect((row.doneAt, row.deletedAt), (DateTime(2026, 12, 20, 18), null));
    await _close(tester, rig);
  });

  testWidgets('swipes, Back and the back gesture move between steps', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 20, 18));
    await _openReview(tester, rig);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await settle(tester);
    expect(find.text('2 of 5'), findsOneWidget);

    await _next(tester, 'Back');
    expect(find.text('1 of 5'), findsOneWidget);

    // Part way through, the back gesture steps back rather than leaving.
    await _next(tester);
    await _next(tester, 'Skip');
    expect(find.text('3 of 5'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('2 of 5'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Open review'), findsOneWidget);
    expect(rig.reviews.reviewOf(_week), isNull, reason: 'nothing was filled in');
    await _close(tester, rig);
  });

  testWidgets('opened without a week (from the reminder), it picks the right one', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 20, 15));
    await tester.pumpWidget(rig.wrap(Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(onPressed: () => openWeekReview(context), child: const Text('Open review')),
        ),
      ),
    )));
    await settle(tester);

    Future<DateTime> opensAt(DateTime now) async {
      rig.clock.set(now);
      await settle(tester);
      await tester.tap(find.text('Open review'));
      await settle(tester);
      final week = tester.widget<ReviewFlowScreen>(find.byType(ReviewFlowScreen)).week;
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
      return week;
    }

    expect(await opensAt(DateTime(2026, 12, 20, 15)), _week, reason: 'a reminder set before 5 PM on Sunday');
    expect(await opensAt(DateTime(2026, 12, 20, 19)), _week, reason: 'Sunday evening');
    expect(await opensAt(DateTime(2026, 12, 21, 9)), _week, reason: 'Monday, for the week just gone');
    expect(await opensAt(DateTime(2026, 12, 23, 12)), _week, reason: 'a reminder tapped late');
    expect(await opensAt(DateTime(2026, 12, 27, 15)), DateTime(2026, 12, 21));
    expect(rig.reviews.reviews, isEmpty, reason: 'only opened, nothing filled in');
    await _close(tester, rig);
  });

  testWidgets('leaving part way keeps a draft to pick up again', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 20, 18));
    await _openReview(tester, rig);
    await _next(tester);
    await tester.tap(find.text('Okay'));
    await settle(tester);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    await waitFor(tester, () => rig.reviews.reviewOf(_week) != null);
    final draft = rig.reviews.reviewOf(_week)!;
    expect((draft.rating, draft.done), (3, false));
    expect(rig.reviews.promptDue(rig.clock.now), isTrue, reason: 'a draft isn’t a finished review');

    await tester.tap(find.text('Open review'));
    await settle(tester);
    await _next(tester);
    expect(find.text('A steady week, with room to grow.'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    await _close(tester, rig);
  });

  testWidgets('opened again part way through (a reminder tapped), it picks up what was filled in', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 20, 18));
    await _openReview(tester, rig);
    await _next(tester);
    await tester.tap(find.text('Great'));
    await settle(tester);
    await _next(tester);
    await tester.enterText(find.byType(TextField), 'Water most days');
    await tester.pump();

    // As a tapped reminder does: back to the first screen and the review
    // opened afresh, before the one closing has kept its draft.
    final home = tester.element(find.text('Open review', skipOffstage: false));
    Navigator.of(home).popUntil((r) => r.isFirst);
    unawaited(openWeekReview(home, week: _week));
    await settle(tester);
    await waitFor(tester, () => rig.reviews.reviewOf(_week)?.rating == 5);
    await settle(tester);
    expect(find.byType(ReviewFlowScreen), findsOneWidget);
    expect(find.text('1 of 5'), findsOneWidget);
    await _next(tester);
    expect(find.text('A great week. Note what made it work.'), findsOneWidget);
    await _next(tester);
    expect(find.text('Water most days'), findsOneWidget);

    // Closed again without a change, the draft stays as it was.
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    final row = (await tester.runAsync(() => rig.db.select(rig.db.weeklyReviews).getSingle()))!;
    expect((row.score, row.wentWell, row.doneAt), (5, 'Water most days', null));
    await _close(tester, rig);
  });

  testWidgets('a copy saved elsewhere fills in an untouched review, never over a change', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 20, 18));
    await _openReview(tester, rig);
    // A draft arrives (a sync) while the review is open and untouched.
    await tester.runAsync(() => rig.reviews.save(WeekReview(weekStart: _week, rating: 3, toChange: 'Sleep earlier')));
    await waitFor(tester, () => rig.reviews.reviewOf(_week)?.rating == 3);
    await settle(tester);
    await _next(tester);
    expect(find.text('A steady week, with room to grow.'), findsOneWidget);

    // Changed here, then another copy arrives: what's here stays, and is
    // what's kept on the way out.
    await tester.tap(find.text('Good'));
    await settle(tester);
    await tester.runAsync(() => rig.reviews.save(WeekReview(weekStart: _week, rating: 1)));
    await waitFor(tester, () => rig.reviews.reviewOf(_week)?.rating == 1);
    await settle(tester);
    expect(find.text('A good week. Worth noting what helped.'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    await waitFor(tester, () => rig.reviews.reviewOf(_week)?.rating == 4);
    expect(rig.reviews.reviewOf(_week)!.toChange, 'Sleep earlier');

    // A review finished elsewhere while this one is blank opens to read.
    await tester.runAsync(() => rig.reviews.remove(_week));
    await waitFor(tester, () => rig.reviews.reviewOf(_week) == null);
    await tester.tap(find.text('Open review'));
    await settle(tester);
    expect(find.text('1 of 5'), findsOneWidget);
    await tester.runAsync(() => rig.reviews.save(WeekReview(weekStart: _week, rating: 4, wentWell: 'Gym three times'), finish: true));
    await waitFor(tester, () => rig.reviews.reviewOf(_week)?.done ?? false);
    await settle(tester);
    expect(find.text('Your review'), findsOneWidget);
    expect(find.text('Gym three times'), findsOneWidget);
    await _close(tester, rig);
  });

  testWidgets('opened with any day of a week, it reviews that week', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 20, 18));
    await tester.pumpWidget(rig.wrap(ReviewFlowScreen(week: DateTime(2026, 12, 17, 9))));
    await settle(tester);
    expect(find.text('14 – 20 Dec'), findsOneWidget);
    await _next(tester);
    await tester.tap(find.text('Okay'));
    await settle(tester);
    // Closing keeps the draft, under the week's Monday.
    await tester.pumpWidget(const SizedBox());
    await waitFor(tester, () => rig.reviews.reviews.isNotEmpty);
    expect([for (final r in rig.reviews.reviews) (r.weekKey, r.rating)], [('2026-12-14', 3)]);
    await tester.runAsync(rig.close);
  });

  testWidgets('a finished review opens to read; edits save over it and keep when it was done', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 23, 12));
    final doneAt = DateTime(2026, 12, 20, 19, 40);
    await tester.runAsync(() async {
      await rig.reviews.repo.upsert(WeekReview(
        weekStart: _week,
        rating: 4,
        wentWell: 'Gym three times',
        focus: Area.protein,
        intention: 'Reach 135 g of protein every day',
        doneAt: doneAt,
      ));
    });
    await waitFor(tester, () => rig.reviews.reviewOf(_week)?.done ?? false);
    await _openReview(tester, rig);
    expect(find.text('Your review'), findsOneWidget);
    expect(find.text('Done Sun 20 Dec at 7:40 PM'), findsOneWidget);
    expect(find.text('Gym three times'), findsOneWidget);
    expect(find.text('Reach 135 g of protein every day'), findsOneWidget);

    await _next(tester, 'Edit');
    expect(find.text('2 of 5'), findsOneWidget);
    expect(find.text('A good week. Worth noting what helped.'), findsOneWidget);
    await tester.tap(find.text('Okay'));
    await settle(tester);
    await _next(tester);
    await _next(tester);
    await _next(tester, 'Skip');
    await tester.tap(find.text('Save review'));
    await waitFor(tester, () => rig.reviews.reviewOf(_week)?.rating == 3);
    await settle(tester);
    // Reviewed late, its focus is for the week under way.
    expect(find.text('Saved. Your focus shows on Today all this week.'), findsOneWidget);

    final row = (await tester.runAsync(() => rig.db.select(rig.db.weeklyReviews).getSingle()))!;
    expect((row.score, row.focusArea, row.wentWell), (3, 'protein', 'Gym three times'));
    expect(row.doneAt, doneAt);
    await _close(tester, rig);
  });

  testWidgets('the prompt shows from Sunday 5 PM until Monday night, until the review is done', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 20, 16, 59));
    await tester.pumpWidget(rig.wrap(_cards()));
    await settle(tester);
    expect(find.text(_prompt), findsNothing);

    rig.clock.set(DateTime(2026, 12, 20, 17));
    await settle(tester);
    expect(find.text(_prompt), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Review this week'), findsOneWidget, reason: 'and Progress offers it too');

    rig.clock.set(DateTime(2026, 12, 21, 23, 59));
    await settle(tester);
    expect(find.text(_prompt), findsOneWidget, reason: 'Monday is for the week just gone');

    await tester.tap(find.text('Start'));
    await settle(tester);
    expect(find.text('Your week in numbers'), findsOneWidget);
    expect(find.text('14 – 20 Dec'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);

    await tester.runAsync(() => rig.reviews.save(WeekReview(weekStart: _week, rating: 4), finish: true));
    await waitFor(tester, () => rig.reviews.doneWeekStarts.contains('2026-12-14'));
    await settle(tester);
    expect(find.text(_prompt), findsNothing);
    expect(find.text('Review last week'), findsNothing);
    await _close(tester, rig);
  });

  testWidgets('without the reviews in scope the cards show nothing', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 20, 18));
    await tester.pumpWidget(rig.wrap(_cards(), withReviews: false));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text(_prompt), findsNothing);
    expect(find.text('WEEKLY REVIEWS'), findsNothing);

    await tester.pumpWidget(rig.wrap(_cards()));
    await settle(tester);
    expect(find.text(_prompt), findsOneWidget, reason: 'the same cards, with the reviews in scope');
    expect(find.text('WEEKLY REVIEWS'), findsOneWidget);
    await _close(tester, rig);
  });

  testWidgets('the focus card follows the chosen area through the week', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 24, 12));
    await tester.pumpWidget(rig.wrap(_cards()));
    await settle(tester);
    expect(find.text('THIS WEEK’S FOCUS'), findsNothing, reason: 'no focus chosen yet');

    await tester.runAsync(() => rig.reviews.save(
          WeekReview(weekStart: _week, rating: 4, focus: Area.water, intention: 'Finish 2 L before 6 PM'),
          finish: true,
        ));
    await waitFor(tester, () => rig.reviews.focusFor(rig.clock.now) != null);
    await settle(tester);
    final soFar = focusSoFar(ProgressData(rig.app, rig.today, rig.clock), Area.water);
    expect(soFar.counted, 3, reason: 'Monday to Wednesday, with today still open');
    expect(find.text('THIS WEEK’S FOCUS'), findsOneWidget);
    expect(find.text('“Finish 2 L before 6 PM”'), findsOneWidget);
    expect(find.text('Water: ${soFar.soFarText}'), findsOneWidget);

    await tester.tap(find.text('“Finish 2 L before 6 PM”'));
    await settle(tester);
    expect(find.text('Your review'), findsOneWidget);
    await _close(tester, rig);
  });

  testWidgets('past reviews list on Progress, with all of them a tap away', (tester) async {
    final rig = await _open(tester, DateTime(2026, 12, 23, 12));
    await tester.runAsync(() => rig.seedReviews(DateTime(2026, 12, 21), count: 5));
    await tester.pumpWidget(rig.wrap(_cards()));
    await settle(tester);
    expect(find.byType(ReviewHistoryRow), findsNWidgets(4));
    expect(find.text('14 – 20 Dec'), findsOneWidget);
    expect(find.text('16 – 22 Nov'), findsNothing);

    await tester.tap(find.text('See all 5'));
    await settle(tester);
    expect(find.text('Weekly reviews'), findsOneWidget);
    expect(find.byType(ReviewHistoryRow), findsNWidgets(5));

    await tester.tap(find.text('16 – 22 Nov'));
    await settle(tester);
    expect(find.text('Your review'), findsOneWidget);
    expect(find.text('Gym three times, water most days'), findsOneWidget);
    await _close(tester, rig);
  });
}
