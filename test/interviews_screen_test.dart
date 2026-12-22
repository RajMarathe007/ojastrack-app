import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/format.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/interview_types.dart';
import 'package:ojastrack/domain/interviews.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/interviews/application_screen.dart';
import 'package:ojastrack/features/interviews/application_sheet.dart';
import 'package:ojastrack/features/interviews/interview_cards.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart';
import 'package:ojastrack/features/interviews/interviews_screen.dart';
import 'package:ojastrack/features/interviews/mock_interview_screen.dart';
import 'package:ojastrack/features/interviews/round_sheet.dart';

import 'support/interviews_rig.dart';

const longCompany = 'Tyrell Consolidated Systems Global Engineering and Research Centre India';
const longRole = 'Senior backend engineer, payments platform (Go, gRPC, Kafka, Postgres)';

/// A plain page with one button that opens [route], so pages can pop.
Widget launcher(Route<void> Function() route) => Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(route()),
            child: const Text('open'),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  late InterviewsRig rig;

  Future<void> open(WidgetTester tester, {int previewMin = 10 * 60}) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      rig = await InterviewsRig.open();
      rig.clock.previewAt(previewMin);
    });
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(rig.close);
  }

  /// Taps [finder] and lets the result land.
  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  /// Scrolls a sheet until [finder] is fully in view.
  Future<void> reveal(WidgetTester tester, Finder finder, Finder scrollable) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: scrollable);
    await tester.ensureVisible(finder);
    await settle(tester);
  }

  testWidgets('the list groups applications by stage, filters, and takes long names and large text', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      final long = await rig.addApp(longCompany, role: longRole, stage: AppStage.interviewing, location: 'Bengaluru');
      await rig.addRound(
        long,
        RoundDraft(
          kind: RoundKind.systemDesign,
          at: rig.todayAt(15 * 60, days: 1),
          topics: 'Rate limiter, caching',
          link: 'meet.google.com/abc-defg-hij',
        ),
      );
      await rig.addApp('Initech', daysOld: 20);
      await rig.addApp('Globex', stage: AppStage.offer);
      await rig.addApp('Hooli', stage: AppStage.wishlist);
      await rig.addApp('Vandelay Industries', stage: AppStage.rejected);
    });

    await tester.pumpWidget(rig.wrap(launcher(InterviewsScreen.route)));
    await tapAndSettle(tester, find.text('open'));
    expect(find.text('Interviews'), findsOneWidget);
    expect(find.text('5 applications'), findsOneWidget);
    expect(find.text('NEXT INTERVIEW'), findsOneWidget);
    expect(find.text('System design round'), findsOneWidget);
    expect(find.textContaining('Response rate 50%'), findsOneWidget);
    expect(find.textContaining('1 application quiet for two weeks'), findsOneWidget);
    expect(find.text('All · 5'), findsOneWidget);

    await tapAndSettle(tester, find.text('Offer · 1'));
    expect(find.text('OFFER · 1'), findsOneWidget);
    expect(find.text('Globex'), findsOneWidget);
    expect(find.text('Initech'), findsNothing);
    expect(find.text('Offer in hand · decide and reply'), findsOneWidget);

    // Press and hold for quick changes.
    await tester.longPress(find.text('Globex'));
    await settle(tester);
    expect(find.text('MOVE TO'), findsOneWidget);
    await tapAndSettle(tester, find.widgetWithText(ChoicePill, 'Accepted'));
    await waitFor(tester, () => rig.interviews.inStage(AppStage.accepted).length == 1);
    await settle(tester);
    expect(find.text('Globex moved to Accepted'), findsOneWidget);
    expect(find.text('Nothing in Offer right now'), findsOneWidget);
    await tapAndSettle(tester, find.text('Show all'));

    // Large text: everything still fits.
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -1500));
    await settle(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await settle(tester);
    expect(tester.takeException(), isNull);

    await close(tester);
  });

  testWidgets('a new application is added from the sheet', (tester) async {
    await open(tester);
    await tester.pumpWidget(rig.wrap(launcher(InterviewsScreen.route)));
    await tapAndSettle(tester, find.text('open'));
    expect(find.text('Your job hunt, in one place'), findsOneWidget);

    await tapAndSettle(tester, find.byTooltip('Add application'));
    expect(find.text('New application'), findsOneWidget);

    // Not without a company and a role.
    await tapAndSettle(tester, find.widgetWithText(TallPill, 'Add application').last);
    expect(find.text('Add the company and the role'), findsOneWidget);
    expect(rig.interviews.applications, isEmpty);

    await tester.enterText(find.widgetWithText(TextField, 'Company'), longCompany);
    await tester.enterText(find.widgetWithText(TextField, 'Role, like Backend engineer (Go)'), 'Go developer');
    await settle(tester);
    expect(find.text('T'), findsWidgets);
    await tapAndSettle(tester, find.text('Screening'));
    await reveal(
      tester,
      find.text('LinkedIn'),
      find.descendant(of: find.byType(ApplicationSheet), matching: find.byType(Scrollable)).first,
    );
    await tapAndSettle(tester, find.text('LinkedIn'));
    await tapAndSettle(tester, find.widgetWithText(TallPill, 'Add application').last);
    await waitFor(tester, () => rig.interviews.applications.length == 1);
    await settle(tester);

    final a = rig.interviews.applications.single;
    expect(a.company, longCompany);
    expect(a.role, 'Go developer');
    expect(a.stage, AppStage.screening);
    expect(a.source, 'LinkedIn');
    expect(a.appliedDay, dateKey(rig.clock.now));
    expect(find.text('Added $longCompany'), findsOneWidget);
    expect(find.text('SCREENING · 1'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await close(tester);
  });

  testWidgets('an application: a first round moves it on, the stepper and a result move it again', (tester) async {
    late ApplicationRow app;
    await open(tester);
    await tester.runAsync(() async {
      final trackId = await rig.goTrack();
      app = await rig.addApp(
        'Acme',
        location: 'Pune',
        source: 'Referral',
        link: 'acme.example.com/jobs/42',
        notes: 'Team builds the payments API.',
        trackId: trackId,
      );
    });

    await tester.pumpWidget(rig.wrap(launcher(() => ApplicationScreen.route(app.id))));
    await tapAndSettle(tester, find.text('open'));
    expect(find.text('Acme'), findsOneWidget);
    expect(find.text('Pune · Referral'), findsOneWidget);
    expect(find.text('No rounds yet'), findsOneWidget);
    expect(find.text('Team builds the payments API.'), findsOneWidget);
    expect(find.text('Applied today · give it a week'), findsOneWidget);

    await tapAndSettle(tester, find.widgetWithText(TallPill, 'Add round').first);
    expect(find.text('New round'), findsOneWidget);
    await tapAndSettle(tester, find.widgetWithText(ChoicePill, 'Coding'));
    final sheetList = find.descendant(of: find.byType(RoundSheet), matching: find.byType(Scrollable)).first;
    final topics = find.widgetWithText(TextField, 'Goroutines, channels, REST APIs');
    await reveal(tester, topics, sheetList);
    await tester.enterText(topics, 'Goroutines, channels');
    await settle(tester);
    await tapAndSettle(tester, find.widgetWithText(TallPill, 'Add round').last);
    await waitFor(
      tester,
      () => rig.interviews.roundsOf(app.id).length == 1 && rig.interviews.applicationById(app.id)!.stage == AppStage.interviewing,
    );
    await settle(tester);
    expect(find.text('Round added · moved to Interviewing'), findsOneWidget);
    final round = rig.interviews.roundsOf(app.id).single;
    expect(round.kind, RoundKind.coding);
    expect(round.at, rig.todayAt(11 * 60, days: 1));
    expect(round.topics, 'Goroutines, channels');
    expect(find.text('Coding round'), findsOneWidget);
    expect(find.text('Goroutines'), findsOneWidget);
    expect(find.textContaining('Coding round tomorrow at 11:00 AM'), findsOneWidget);

    // The stepper moves it.
    await tapAndSettle(tester, find.bySemanticsLabel('Move to Offer'));
    await waitFor(tester, () => rig.interviews.applicationById(app.id)!.stage == AppStage.offer);
    await settle(tester);
    expect(find.text('Moved to Offer'), findsOneWidget);

    // A result offers the stage it points to.
    await tapAndSettle(tester, find.text('Coding round'));
    expect(find.text('Edit round'), findsOneWidget);
    await reveal(tester, find.text('Not through'), sheetList);
    await tapAndSettle(tester, find.text('Not through'));
    expect(find.text('Also move the application to Rejected'), findsOneWidget);
    await tapAndSettle(tester, find.widgetWithText(TallPill, 'Save'));
    await waitFor(tester, () => rig.interviews.applicationById(app.id)!.stage == AppStage.rejected);
    await settle(tester);
    expect(rig.interviews.roundsOf(app.id).single.result, RoundResult.failed);
    expect(find.text('Closed after 1 round'), findsOneWidget);
    expect(find.text('Tap a stage above to open it again.'), findsOneWidget);

    // Practise opens a mock interview on the linked track.
    await tapAndSettle(tester, find.widgetWithText(TallPill, 'Practise'));
    expect(find.text('Mock interview'), findsOneWidget);
    expect(find.text('Go backend'), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('Close'));
    expect(find.text('Acme'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await close(tester);
  });

  testWidgets('sheets and the application page fit long names at large text', (tester) async {
    late ApplicationRow app;
    await open(tester);
    await tester.runAsync(() async {
      app = await rig.addApp(longCompany, role: longRole, stage: AppStage.interviewing, location: 'Bengaluru');
      await rig.addRound(
        app,
        RoundDraft(
          kind: RoundKind.systemDesign,
          at: rig.todayAt(9 * 60 + 30),
          withWhom: 'Alexandra Example-Whitfield, principal engineer, payments infrastructure',
          topics: 'Designing a distributed rate limiter for a payments gateway, idempotency keys, retries',
          link: 'meet.google.com/abc-defg-hij',
          notes: 'Bring the architecture diagram.',
        ),
      );
      await rig.addRound(app, const RoundDraft(kind: RoundKind.managerial));
    });
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(rig.wrap(launcher(() => ApplicationScreen.route(app.id))));
    await tapAndSettle(tester, find.text('open'));
    expect(find.text('System design round under way'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit application'));
    await settle(tester);
    expect(find.text('Edit application'), findsWidgets);
    await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
    await settle(tester);
    await tapAndSettle(tester, find.byTooltip('Close').last);

    final page = find.descendant(of: find.byType(ApplicationScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Under way · ends 10:30 AM'), 300, scrollable: page);
    await settle(tester);
    await tapAndSettle(tester, find.text('System design round'));
    expect(find.text('Edit round'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
    await settle(tester);
    await tapAndSettle(tester, find.byTooltip('Close').last);

    await tester.drag(page, const Offset(0, -3000));
    await settle(tester);
    expect(find.text('Bring the architecture diagram.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await close(tester);
  });

  testWidgets('a round and an application from long ago still open the date picker', (tester) async {
    late ApplicationRow app;
    late DateTime roundAt;
    await open(tester);
    await tester.runAsync(() async {
      app = await rig.addApp('Initech', stage: AppStage.interviewing, daysOld: 3 * 365);
      roundAt = rig.todayAt(11 * 60, days: -500);
      await rig.addRound(app, RoundDraft(kind: RoundKind.technical, at: roundAt, result: RoundResult.passed));
    });

    await tester.pumpWidget(rig.wrap(launcher(() => ApplicationScreen.route(app.id))));
    await tapAndSettle(tester, find.text('open'));

    // The round was more than a year ago, before the picker's usual range.
    await tapAndSettle(tester, find.text('Technical round'));
    expect(find.text('Edit round'), findsOneWidget);
    await tapAndSettle(
      tester,
      find.descendant(of: find.byType(RoundSheet), matching: find.widgetWithText(ChoicePill, fmtShortDate(roundAt))),
    );
    expect(find.byType(DatePickerDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tapAndSettle(tester, find.text('Cancel'));
    await tapAndSettle(tester, find.byTooltip('Close').last);

    // The application was sent three years ago, before the usual two.
    await tapAndSettle(tester, find.byTooltip('Edit application'));
    final applied = parseDateKey(rig.interviews.applicationById(app.id)!.appliedDay!);
    final sheetList = find.descendant(of: find.byType(ApplicationSheet), matching: find.byType(Scrollable)).first;
    final pill = find.descendant(
      of: find.byType(ApplicationSheet),
      matching: find.widgetWithText(ChoicePill, fmtShortDate(applied)),
    );
    await reveal(tester, pill, sheetList);
    await tapAndSettle(tester, pill);
    expect(find.byType(DatePickerDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tapAndSettle(tester, find.text('Cancel'));

    await close(tester);
  });

  testWidgets('a mock interview asks, rates and saves the score; ending early scores what was answered',
      (tester) async {
    late String trackId;
    await open(tester);
    await tester.runAsync(() async => trackId = await rig.goTrack());

    await tester.pumpWidget(rig.wrap(launcher(MockInterviewScreen.route)));
    await tapAndSettle(tester, find.text('open'));
    expect(find.text('Mock interview'), findsOneWidget);
    expect(find.text('Go backend'), findsOneWidget);
    expect(find.text('3 cards'), findsOneWidget);
    await tapAndSettle(tester, find.text('5 questions'));
    expect(find.text('This track has 3 cards, so you get all of them.'), findsOneWidget);
    await tapAndSettle(tester, find.text('Start'));

    for (final (i, r) in const [(0, 'Got it'), (1, 'Got it'), (2, 'Missed')].indexed) {
      expect(find.text('Question ${i + 1} of 3'), findsOneWidget);
      expect(find.text('Answer out loud, as you would in the room. Then check.'), findsOneWidget);
      await tapAndSettle(tester, find.text('Reveal answer'));
      expect(find.text('ANSWER'), findsOneWidget);
      await tapAndSettle(tester, find.text(r.$2));
    }
    expect(find.text('How it went'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('2 of 3'), findsOneWidget);
    await waitFor(tester, () => rig.prep.scores.length == 1);
    await waitFor(tester, () => rig.app.settings.raw[mockLengthKey] == '5');
    await settle(tester);
    expect(find.text('Saved to your Prep scores. Missed and shaky cards come back sooner.'), findsOneWidget);
    final score = rig.prep.scores.single;
    expect(score.kind, ScoreKind.mock);
    expect(score.score, 2);
    expect(score.maxScore, 3);
    expect(score.trackId, trackId);
    final cards = [for (final l in rig.prep.itemsOf(trackId)) ...rig.prep.cardsOf(l.id)];
    expect(cards.where((c) => c.lastResult == Recall.gotIt).length, 2);
    expect(cards.where((c) => c.lastResult == Recall.missed).length, 1);
    expect(find.text('GO OVER THESE'), findsOneWidget);

    // Again, ending after one answer.
    await tapAndSettle(tester, find.text('Go again'));
    expect(find.text('Question 1 of 3'), findsOneWidget);
    await tapAndSettle(tester, find.text('Reveal answer'));
    await tapAndSettle(tester, find.text('Shaky'));
    await tapAndSettle(tester, find.byTooltip('End the mock interview'));
    expect(find.text('End the mock interview?'), findsOneWidget);
    expect(find.text('You’ve answered 1 of 3. Ending now scores those and saves them.'), findsOneWidget);
    await tapAndSettle(tester, find.text('End and score'));
    await waitFor(tester, () => rig.prep.scores.length == 2);
    await settle(tester);
    expect(find.text('50%'), findsOneWidget);
    expect(rig.prep.scores.last.maxScore, 1);

    await tapAndSettle(tester, find.widgetWithText(TallPill, 'Done'));
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await close(tester);
  });

  testWidgets('the Today card counts down, ticks the checklist, joins, then asks how it went', (tester) async {
    late RoundRow round;
    String? copied;
    await open(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.runAsync(() async {
      final app = await rig.addApp(longCompany, role: 'Go developer', stage: AppStage.interviewing);
      round = await rig.addRound(
        app,
        RoundDraft(
          kind: RoundKind.technical,
          at: rig.todayAt(15 * 60),
          topics: 'Goroutines, channels',
          withWhom: 'Priya',
          link: 'meet.google.com/abc-defg-hij',
        ),
      );
    });
    expect(TodayInterviewCard.showsAt(rig.interviews, rig.clock.now), isTrue);

    await tester.pumpWidget(rig.wrap(Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [TodayInterviewCard(), SizedBox(height: 12), PrepInterviewsCard()],
      ),
    )));
    await settle(tester);
    expect(find.text('INTERVIEW TODAY'), findsOneWidget);
    expect(find.textContaining('in 4:5'), findsWidgets);
    expect(find.text('3:00 PM – 4:00 PM · with Priya'), findsOneWidget);
    expect(find.text('LAST-MINUTE CHECK'), findsOneWidget);
    expect(find.text('0 of 2'), findsOneWidget);
    // The Prep card shows the pipeline and the way into mock interviews.
    expect(find.text('Interviews'), findsOneWidget);
    expect(find.text('1 active · 1 this week'), findsOneWidget);
    expect(find.text('Interviewing · 1'), findsOneWidget);
    expect(find.widgetWithText(TallPill, 'Mock interview'), findsOneWidget);

    await tapAndSettle(tester, find.text('Goroutines'));
    expect(rig.interviews.checked(round.id), {0});
    expect(find.text('1 of 2'), findsOneWidget);

    await tapAndSettle(tester, find.text('Join'));
    await waitFor(tester, () => copied != null);
    await settle(tester);
    expect(copied, 'https://meet.google.com/abc-defg-hij');
    expect(find.text('Link copied · paste it in your browser'), findsOneWidget);

    // Under way, then over.
    rig.clock.previewAt(15 * 60 + 10);
    await settle(tester);
    expect(find.text('INTERVIEW NOW'), findsOneWidget);
    expect(find.text('ends 4:00 PM'), findsOneWidget);

    rig.clock.previewAt(16 * 60 + 30);
    await settle(tester);
    expect(find.text('EARLIER TODAY'), findsOneWidget);
    expect(find.text('How did it go?'), findsOneWidget);
    await tapAndSettle(tester, find.text('Passed'));
    await waitFor(tester, () => rig.interviews.roundById(round.id)!.result == RoundResult.passed);
    await settle(tester);
    expect(find.text('Technical round: passed'), findsOneWidget);
    expect(find.text('EARLIER TODAY'), findsNothing);
    expect(TodayInterviewCard.showsAt(rig.interviews, rig.clock.now), isFalse);
    expect(tester.takeException(), isNull);

    await close(tester);
  });
}
