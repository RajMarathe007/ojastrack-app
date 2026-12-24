import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart' show Tooltip;
import 'package:ojastrack/core/format.dart';
import 'package:ojastrack/core/widgets/bits.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/hydration.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/water/water_sheets.dart';

import 'support/interviews_rig.dart' show settle;
import 'support/masters_rig.dart';

var _n = 0;

WaterLogRow log(int ml, DateTime at, {bool deleted = false}) => WaterLogRow(
      id: 'w${_n++}',
      createdAt: at,
      updatedAt: at,
      deletedAt: deleted ? at : null,
      day: dateKey(at),
      loggedAt: at,
      ml: ml,
    );

void main() {
  // Wake 6:30 AM, bed 10:30 PM: drink from 6:30 AM to 8:30 PM (840 minutes).
  final window = DrinkWindow.fromRhythm(wakeMin: 390, sleepMin: 1350);

  group('DrinkWindow', () {
    test('ends two hours before bed', () {
      expect((window.startMin, window.endMin), (390, 1230));
    });

    test('handles a bedtime after midnight', () {
      // Wake 8 AM, bed 3 AM: drink until 1 AM (1,020 minutes).
      final late = DrinkWindow.fromRhythm(wakeMin: 480, sleepMin: 180);
      expect((late.startMin, late.endMin), (480, 1440 + 60));
      expect(late.place(30), 1470); // 12:30 AM still belongs to the same day's window
      expect(late.place(120), 120); // 2 AM is past it
      expect(late.progressAt(23 * 60), closeTo(900 / 1020, 0.001));
      expect(nextSipAt(30, 0, 3000, late, 250), 30); // far behind: drink now
    });

    test('is at least six hours long', () {
      final short = DrinkWindow.fromRhythm(wakeMin: 600, sleepMin: 780);
      expect(short.length, 360);
    });
  });

  group('pace', () {
    test('expected intake rises evenly through the window', () {
      expect(expectedBy(390, 2800, window), 0);
      expect(expectedBy(810, 2800, window), 1400); // halfway
      expect(expectedBy(1300, 2800, window), 2800);
      expect(expectedBy(300, 2800, window), 0);
    });

    test('states', () {
      expect(paceAt(810, 1400, 2800, window).state, PaceState.onPace);
      expect(paceAt(810, 1000, 2800, window).state, PaceState.behind);
      expect(paceAt(810, 1000, 2800, window).deltaMl, -400);
      expect(paceAt(810, 1800, 2800, window).state, PaceState.ahead);
      expect(paceAt(810, 2800, 2800, window).state, PaceState.reached);
    });

    test('next sip is now when behind, later when ahead, none when done', () {
      expect(nextSipAt(810, 1000, 2800, window, 250), 810);
      // 1,400 ml at halfway; with 250 more you'd be on pace at 1,650 ml.
      expect(nextSipAt(810, 1400, 2800, window, 250), 390 + (1650 / 2800 * 840).ceil());
      expect(nextSipAt(810, 2800, 2800, window, 250), isNull);
      expect(nextSipAt(1260, 1000, 2800, window, 250), isNull); // window over
    });
  });

  group('logs', () {
    final now = DateTime(2026, 12, 21, 18);

    test('totals per day skip deleted entries', () {
      final totals = totalsByDay([
        log(250, DateTime(2026, 12, 21, 8)),
        log(500, DateTime(2026, 12, 21, 10)),
        log(300, DateTime(2026, 12, 21, 11), deleted: true),
        log(750, DateTime(2026, 12, 20, 9)),
      ]);
      expect(totals, {'2026-12-21': 750, '2026-12-20': 750});
    });

    test('learned amounts rank by use, then recency, then fill defaults', () {
      final logs = [
        log(330, DateTime(2026, 12, 20, 8)),
        log(330, DateTime(2026, 12, 21, 8)),
        log(600, DateTime(2026, 12, 19, 8)),
        log(400, DateTime(2026, 12, 21, 9)),
        log(1000, DateTime(2026, 10, 1, 9)), // too old
      ];
      expect(learnedAmounts(logs, now), [330, 400, 600, 150]..sort());
      expect(learnedAmounts(logs, now, count: 2), [330, 400]);
      expect(learnedAmounts(const [], now), defaultAmounts);
      expect(usualAmount(logs, now), 330);
      expect(usualAmount(const [], now), 250);
    });
  });

  group('streak and summary', () {
    final today = DateTime(2026, 12, 21);
    int target(DateTime _) => 2500;

    test('streak counts met days back from today', () {
      final totals = {
        '2026-12-21': 1000, // today, not met yet: no break
        '2026-12-20': 2600,
        '2026-12-19': 2500,
        '2026-12-18': 2000,
        '2026-12-17': 3000,
      };
      expect(hydrationStreak(today: today, totals: totals, targetFor: target), 2);
      expect(
        hydrationStreak(today: today, totals: {...totals, '2026-12-21': 2500}, targetFor: target),
        3,
      );
      expect(hydrationStreak(today: today, totals: const {}, targetFor: target), 0);
    });

    test('summary averages over all counted days', () {
      final days = [for (var d = 15; d <= 21; d++) DateTime(2026, 12, d)];
      final s = summarize(days, {'2026-12-15': 3000, '2026-12-16': 1000, '2026-12-21': 2500}, target);
      expect(s.days, 7);
      expect(s.loggedDays, 3);
      expect(s.hitDays, 2);
      expect(s.averageMl, (6500 / 7).round());
      expect(s.bestDay, DateTime(2026, 12, 15));
    });

    test('container names', () {
      expect(containerName(250), 'Glass');
      expect(containerName(299), 'Glass');
      // From 300 ml it is a mug, as the built-in Mug is.
      expect(containerName(300), 'Mug');
      expect(containerName(350), 'Mug');
      expect(containerName(500), 'Small bottle');
      expect(containerName(750), 'Sports bottle');
      expect(containerName(1000), 'Bottle');
    });
  });

  testWidgets('the Log water sheet says what its minus and plus do', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(opener(rig, 'log', (context) => showWaterEntrySheet(context)));
    await tester.tap(find.text('log'));
    await settle(tester);
    final less = find.bySemanticsLabel('Less water'), more = find.bySemanticsLabel('More water');
    expect(less, findsOneWidget);
    expect(more, findsOneWidget);
    for (final tip in ['Less water', 'More water']) {
      expect(find.byWidgetPredicate((w) => w is Tooltip && w.message == tip), findsOneWidget, reason: tip);
    }

    final start = rig.water.usual;
    await tester.tap(more);
    await settle(tester);
    expect(find.widgetWithText(PillButton, 'Log ${fmtMl(start + 50)}'), findsOneWidget);
    await tester.tap(less);
    await tester.tap(less);
    await settle(tester);
    expect(find.widgetWithText(PillButton, 'Log ${fmtMl(start - 50)}'), findsOneWidget);

    semantics.dispose();
    await closeRig(tester, rig);
  });
}
