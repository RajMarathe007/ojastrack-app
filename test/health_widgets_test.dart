import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/domain/health_stats.dart';
import 'package:ojastrack/features/health/health_cards.dart';
import 'package:ojastrack/features/health/health_screen.dart';
import 'package:ojastrack/features/health/health_source.dart';
import 'package:ojastrack/features/health/health_trends.dart';
import 'package:ojastrack/features/progress/progress_charts.dart' show TrendBars;

import 'support/health_rig.dart';

/// Today's health section as Today lays it out.
Widget today() => Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
        children: const [HealthTodaySection()],
      ),
    );

/// Progress's trends for [days] days.
Widget progress(int days) => Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
        children: [HealthProgressSection(days: days)],
      ),
    );

void usePhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1236, 2676); // Galaxy S24 Ultra at 3x
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('Today invites you to connect, then shows steps and last night’s sleep', (tester) async {
    usePhone(tester);
    final r = await HealthRig.openFor(tester);
    await tester.pumpWidget(r.wrap(today()));
    await settle(tester);
    expect(find.text('Bring in Samsung Health'), findsOneWidget);
    expect(find.text('Steps'), findsNothing);

    await tester.tap(find.text('Connect'));
    await waitFor(tester, () => r.health.on && r.health.lastRead != null && !r.health.reading);
    await waitFor(tester, () => r.health.dayOn(r.daysAgo(0)) != null);
    await settle(tester, 10);
    expect(find.text('Bring in Samsung Health'), findsNothing);
    expect(find.text('Samsung Health connected'), findsOneWidget);
    expect(find.text('Steps'), findsOneWidget);
    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('of 8,000'), findsOneWidget);
    expect(find.text('of 8h'), findsOneWidget);
    final night = r.health.dayOn(r.daysAgo(0))!;
    expect(night.hasWindow, isTrue);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('Asleep from ')), findsOneWidget);
    semantics.dispose();
    expect(find.byType(StreakLine), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // A card opens its last days; the sheet goes to 30 and on to settings.
    await tester.tap(find.text('Sleep'));
    await settle(tester, 10);
    expect(find.text('LAST NIGHT'), findsOneWidget);
    expect(find.text('SLEEP · LAST 7 NIGHTS'), findsOneWidget);
    await tester.tap(find.text('30 nights'));
    await settle(tester, 4);
    expect(find.text('SLEEP · LAST 30 NIGHTS'), findsOneWidget);
    await tester.ensureVisible(find.text('Goals and Samsung Health'));
    await tester.pump();
    await tester.tap(find.text('Goals and Samsung Health'));
    await settle(tester, 10);
    expect(find.byType(HealthScreen), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await r.closeFor(tester);
  });

  testWidgets('putting the invitation away hides it for good', (tester) async {
    usePhone(tester);
    final r = await HealthRig.openFor(tester);
    await tester.pumpWidget(r.wrap(today()));
    await settle(tester);
    await tester.tap(find.byTooltip('Not now'));
    await waitFor(tester, () => r.app.settings.flag(HealthKeys.inviteDismissed));
    await settle(tester);
    expect(find.text('Bring in Samsung Health'), findsNothing);
    expect(r.health.on, isFalse);
    await r.closeFor(tester);
  });

  testWidgets('the Samsung Health screen connects, sets goals and disconnects', (tester) async {
    usePhone(tester);
    final r = await HealthRig.openFor(tester);
    await tester.pumpWidget(r.wrap(const HealthScreen()));
    await settle(tester, 10);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Allowed'), findsNothing);

    await tester.tap(find.text('Connect'));
    await waitFor(tester, () => r.health.on && r.health.lastRead != null && !r.health.reading);
    await settle(tester, 10);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Allowed'), findsNWidgets(3));
    expect(find.text('Sample data in this preview.'), findsOneWidget);

    await tester.tap(find.text('Read now'));
    await waitFor(tester, () => find.text('Read just now').evaluate().isNotEmpty);
    ScaffoldMessenger.of(tester.element(find.byType(HealthScreen))).removeCurrentSnackBar();
    await settle(tester, 2);

    // The steps goal: a preset, then a step up.
    await tester.tap(find.text('8,000 a day'));
    await settle(tester, 8);
    expect(find.text('Steps goal'), findsOneWidget);
    await tester.tap(find.text('10,000'));
    await waitFor(tester, () => r.health.stepsGoal == 10000);
    await tester.tap(find.byTooltip('More'));
    await waitFor(tester, () => r.health.stepsGoal == 10500);
    await settle(tester, 2);
    expect(find.text('10,500'), findsOneWidget);
    await tester.tapAt(const Offset(20, 60)); // outside the sheet
    await settle(tester, 8);
    expect(find.text('10,500 a day'), findsOneWidget);

    // The sleep goal: set, then back to following the sleep times.
    await tester.tap(find.text('8h a night'));
    await settle(tester, 8);
    await tester.tap(find.text('7h 30m'));
    await waitFor(tester, () => r.health.sleepGoalMin == 450 && !r.health.sleepGoalFromProfile);
    await tester.tap(find.text('Follow my sleep times: 8h'));
    await waitFor(tester, () => r.health.sleepGoalFromProfile);
    await tester.tapAt(const Offset(20, 60));
    await settle(tester, 8);

    // Disconnect: asked first, then off, and what was read stays.
    await tester.scrollUntilVisible(find.text('Disconnect'), 300, scrollable: find.byType(Scrollable).first);
    await settle(tester, 2);
    await tester.tap(find.text('Disconnect'));
    await settle(tester, 8);
    expect(find.text('Disconnect Samsung Health?'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Disconnect')));
    await waitFor(tester, () => !r.health.on && r.app.settings.flag(HealthKeys.inviteDismissed));
    await settle(tester, 8);
    expect(find.text('Disconnected. Remove OjasTrack in Health Connect too?'), findsOneWidget);
    expect(find.text('Allowed'), findsNothing);
    expect(r.health.rows, isNotEmpty);
    expect(tester.takeException(), isNull);
    await r.closeFor(tester);
  });

  testWidgets('Progress shows steps and sleep for 7 and 30 days against the goal', (tester) async {
    usePhone(tester);
    final r = await HealthRig.openFor(tester, on: true);
    await tester.pumpWidget(r.wrap(progress(7)));
    await settle(tester);
    expect(find.text('STEPS · LAST 7 DAYS'), findsOneWidget);
    expect(find.text('SLEEP · LAST 7 NIGHTS'), findsOneWidget);
    expect(find.text('Goal 8,000'), findsOneWidget);
    expect(find.text('Goal 8h'), findsOneWidget);
    expect(find.text('30-day average'), findsOneWidget);
    expect(find.text('Bedtime'), findsOneWidget);
    expect(find.text('Best day'), findsOneWidget);

    await tester.pumpWidget(r.wrap(progress(30)));
    await settle(tester);
    expect(find.text('STEPS · LAST 30 DAYS'), findsOneWidget);
    expect(find.text('7-night average'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final shows = HealthProgressSection.shows(tester.element(find.byType(HealthProgressSection)));
    expect(shows, isTrue);
    await r.closeFor(tester);
  });

  testWidgets('a bar picked among 30 days is let go when only 7 are shown', (tester) async {
    usePhone(tester);
    final r = await HealthRig.openFor(tester, on: true);
    Future<void> pickLastBar() async {
      final bars = tester.getRect(find.byType(TrendBars).first);
      await tester.tapAt(Offset(bars.right - 3, bars.center.dy));
      await settle(tester, 2);
    }

    // The sheet from Today, switched from 30 nights back to 7.
    await tester.pumpWidget(r.wrap(today()));
    await settle(tester);
    await tester.tap(find.text('Sleep'));
    await settle(tester, 10);
    await tester.tap(find.text('30 nights'));
    await settle(tester, 4);
    await pickLastBar();
    await tester.tap(find.text('7 nights'));
    await settle(tester, 4);
    expect(tester.takeException(), isNull);
    expect(find.text('SLEEP · LAST 7 NIGHTS'), findsOneWidget);
    await tester.tapAt(const Offset(20, 60)); // outside the sheet
    await settle(tester, 8);
    expect(find.text('LAST NIGHT'), findsNothing);

    // Progress going from a month to a week.
    await tester.pumpWidget(r.wrap(progress(30)));
    await settle(tester);
    await pickLastBar();
    await tester.pumpWidget(r.wrap(progress(7)));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('STEPS · LAST 7 DAYS'), findsOneWidget);
    await r.closeFor(tester);
  });

  test('the sleep bar runs from 6 PM to noon and leaves an afternoon nap off it', () {
    DateTime t(int day, int hour, [int minute = 0]) => DateTime(2026, 12, day, hour, minute);
    const span = SleepWindowBar.span;
    expect(SleepWindowBar.place(t(21, 23), t(22, 7)), (from: 300 / span, to: 780 / span));
    expect(SleepWindowBar.place(t(22, 17), t(22, 23)), (from: 0.0, to: 300 / span), reason: 'asleep before 6 PM');
    expect(SleepWindowBar.place(t(22, 5), t(22, 13, 30)), (from: 660 / span, to: 1.0), reason: 'awake after noon');
    final nap = SleepWindowBar.place(t(22, 13), t(22, 15));
    expect(nap.from, nap.to, reason: 'nothing of it between 6 PM and noon');
  });

  testWidgets('the cards and the screen fit with large text', (tester) async {
    usePhone(tester);
    final r = await HealthRig.openFor(tester, on: true);
    await tester.pumpWidget(r.wrap(today(), textScale: 1.6));
    await settle(tester);
    expect(find.byType(StepsCard), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(r.wrap(const HealthScreen(), textScale: 1.6));
    await settle(tester, 10);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(r.wrap(progress(30), textScale: 1.6));
    await settle(tester);
    expect(tester.takeException(), isNull);
    await r.closeFor(tester);
  });

  testWidgets('Disconnect stays within reach when Health Connect needs an update', (tester) async {
    usePhone(tester);
    final source = FakeHealthSource()
      ..current = HealthAccess.everything
      ..available = HealthAvailability.needsInstall;
    final r = await HealthRig.openFor(tester, source: source);
    await tester.runAsync(() => r.app.setSetting(HealthKeys.on, true));
    await waitFor(tester, () => r.health.on);
    await tester.pumpWidget(r.wrap(const HealthScreen()));
    await settle(tester, 10);
    expect(find.text('Health Connect needed'), findsOneWidget);
    expect(find.text('Open Play Store'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Disconnect'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Open Health Connect'), findsNothing);
    expect(tester.takeException(), isNull);
    await r.closeFor(tester);
  });

  testWidgets('nothing shows on Today where there is no Health Connect', (tester) async {
    usePhone(tester);
    final r = await HealthRig.openFor(tester, source: const NoHealthSource());
    await tester.pumpWidget(r.wrap(today()));
    await settle(tester);
    expect(find.byType(ConnectHealthCard), findsNothing);
    final section = find.byType(HealthTodaySection, skipOffstage: false);
    expect(tester.getSize(section).height, 0);
    expect(HealthTodaySection.shows(tester.element(section)), isFalse);
    await r.closeFor(tester);
  });
}
