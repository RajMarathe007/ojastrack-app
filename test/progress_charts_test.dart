import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/domain/progress.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/progress/progress_charts.dart';

/// Pumps [chart] once the app's fonts have loaded, so loading them doesn't
/// ask for a frame after the test has ended.
Future<void> _show(WidgetTester tester, Widget chart) async {
  await tester.pumpWidget(_host(chart));
  await tester.runAsync(() => GoogleFonts.pendingFonts());
  await tester.pump();
}

Widget _host(Widget chart) => MaterialApp(
      theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
      home: Scaffold(body: Center(child: SizedBox(width: 360, child: chart))),
    );

TrendBars _bars(int n) => TrendBars(
      values: [for (var i = 0; i < n; i++) 500.0 + i * 10],
      labels: [for (var i = 0; i < n; i++) 'Day ${i + 1}'],
      color: Colors.blue,
      format: (v) => '${v.round()} ml',
      target: 600,
      targetLabel: 'target 600 ml',
    );

ScoreLine _line(int n) => ScoreLine(
      days: [
        for (var i = 0; i < n; i++)
          DayRecord(
            day: DateTime(2026, 11, 1).add(Duration(days: i)),
            score: 40 + i,
            waterTargetMl: 2500,
            proteinTargetG: 120,
            studyTargetMin: 90,
          ),
      ],
      average: 55,
    );

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  // Picking a late bar or day in a month and then switching to a week used to
  // keep the old index, which is past the end of the shorter range.
  testWidgets('a bar picked in a month is forgotten when the week shows', (tester) async {
    await _show(tester, _bars(30));
    await tester.tapAt(tester.getTopRight(find.byType(TrendBars)) + const Offset(-4, 60));
    await tester.pump();
    expect(find.textContaining('Day 30', findRichText: true), findsOneWidget);

    await tester.pumpWidget(_host(_bars(7)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Day ', findRichText: true), findsNothing);
  });

  testWidgets('a day picked on the score line is forgotten when the range shrinks', (tester) async {
    await _show(tester, _line(30));
    final box = tester.getRect(find.byType(ScoreLine));
    final gesture = await tester.startGesture(Offset(box.right - 2, box.center.dy));
    // Past the press timeout the tap counts, and the last day (score 69) shows.
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.textContaining('69', findRichText: true), findsOneWidget);

    await tester.pumpWidget(_host(_line(7)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await gesture.up();
    await tester.pump(const Duration(seconds: 3));
  });
}
