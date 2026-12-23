/// Pictures of the Samsung Health screen, cards and sheets in the day and
/// night looks, to check them by eye; nothing is compared. Run with
/// OJAS_SHOTS set to the folder for the pictures (or to 1 for one in the
/// temp folder).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/ambient_background.dart';
import 'package:ojastrack/domain/health_stats.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/health/health_cards.dart';
import 'package:ojastrack/features/health/health_screen.dart';
import 'package:ojastrack/features/health/health_source.dart';
import 'package:ojastrack/features/health/health_trends.dart';

import 'support/capture.dart';
import 'support/health_rig.dart';

final _skip = !Platform.environment.containsKey('OJAS_SHOTS');
final _dir = () {
  final folder = Platform.environment['OJAS_SHOTS'] ?? '';
  return folder.length > 1 ? folder : '${Directory.systemTemp.path}/ojas_shots/health';
}();

Future<void> _shot(WidgetTester tester, String name) => savePng(tester, '$_dir/$name.png');

/// [children] on the app's background, as Today and Progress show cards.
Widget _page(List<Widget> children) => Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 16), child: c),
            ],
          ),
        ),
      ),
    );

Future<void> _scrollTo(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(find.text(text), 250, scrollable: find.byType(Scrollable).first);
  await settle(tester, 4);
}

Future<void> _closeSheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(20, 60));
  await settle(tester, 8);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final (look, minute) in [('day', 12 * 60), ('night', 22 * 60)]) {
    testWidgets('Today cards and the invitation, $look', skip: _skip, (tester) async {
      usePhoneSize(tester);
      final r = await HealthRig.openFor(tester, minute: minute);
      await tester.pumpWidget(capturable(r.wrap(_page(const [HealthTodaySection()]))));
      await settle(tester, 10);
      await _shot(tester, 'today_invite_$look');

      await tester.runAsync(r.health.connect);
      await waitFor(tester, () => r.health.rows.isNotEmpty && !r.health.reading);
      await settle(tester, 10);
      await _shot(tester, 'today_cards_$look');

      showHealthTrendSheet(tester.element(find.byType(HealthTodaySection)), HealthMetric.sleep);
      await settle(tester, 10);
      await _shot(tester, 'sheet_sleep_$look');
      await tester.tap(find.text('30 nights'));
      await settle(tester, 4);
      await _shot(tester, 'sheet_sleep_30_$look');
      await _closeSheet(tester);

      showHealthTrendSheet(tester.element(find.byType(HealthTodaySection)), HealthMetric.steps);
      await settle(tester, 10);
      await _shot(tester, 'sheet_steps_$look');
      await _closeSheet(tester);
      await r.closeFor(tester);
    });

    testWidgets('Progress trends, $look', skip: _skip, (tester) async {
      usePhoneSize(tester);
      final r = await HealthRig.openFor(tester, minute: minute, on: true);
      await tester.pumpWidget(capturable(r.wrap(_page(const [HealthProgressSection(days: 7)]))));
      await settle(tester, 10);
      await _shot(tester, 'progress_7_$look');
      await tester.pumpWidget(capturable(r.wrap(_page(const [HealthProgressSection(days: 30)]))));
      await settle(tester, 10);
      await _shot(tester, 'progress_30_$look');
      await r.closeFor(tester);
    });

    testWidgets('the Samsung Health screen and its sheets, $look', skip: _skip, (tester) async {
      usePhoneSize(tester);
      final r = await HealthRig.openFor(tester, minute: minute);
      await tester.pumpWidget(capturable(r.wrap(const HealthScreen())));
      await settle(tester, 12);
      await _shot(tester, 'screen_off_$look');

      await tester.tap(find.text('Connect'));
      await waitFor(tester, () => r.health.on && r.health.lastRead != null && !r.health.reading);
      await settle(tester, 30); // the snack goes
      await _shot(tester, 'screen_on_$look');

      await tester.tap(find.text('8,000 a day'));
      await settle(tester, 10);
      await _shot(tester, 'goal_steps_$look');
      await _closeSheet(tester);

      await tester.tap(find.text('8h a night'));
      await settle(tester, 10);
      await _shot(tester, 'goal_sleep_$look');
      await _closeSheet(tester);

      await _scrollTo(tester, 'Set up Samsung Health'.toUpperCase());
      await _shot(tester, 'screen_setup_$look');
      await _scrollTo(tester, 'Disconnect');
      await _shot(tester, 'screen_bottom_$look');

      await tester.tap(find.text('Disconnect'));
      await settle(tester, 10);
      await _shot(tester, 'sheet_disconnect_$look');
      await _closeSheet(tester);
      await r.closeFor(tester);
    });

    testWidgets('Health Connect missing, nothing allowed, and no Health Connect, $look', skip: _skip, (tester) async {
      usePhoneSize(tester);
      final source = FakeHealthSource()..available = HealthAvailability.needsInstall;
      final r = await HealthRig.openFor(tester, source: source, minute: minute);
      await tester.pumpWidget(capturable(r.wrap(_page(const [HealthTodaySection()]))));
      await settle(tester, 10);
      await tester.tap(find.text('Connect'));
      await waitFor(tester, () => find.text('Health Connect needed').evaluate().isNotEmpty);
      await settle(tester, 10);
      await _shot(tester, 'sheet_install_$look');
      await _closeSheet(tester);

      await tester.pumpWidget(capturable(r.wrap(const HealthScreen())));
      await settle(tester, 12);
      await _shot(tester, 'screen_install_$look');

      source
        ..available = HealthAvailability.ready
        ..grants = HealthAccess.none;
      await tester.pumpWidget(capturable(r.wrap(_page(const [HealthTodaySection()]))));
      await settle(tester, 10);
      await tester.tap(find.text('Connect'));
      await waitFor(tester, () => find.text('Nothing was allowed').evaluate().isNotEmpty);
      await settle(tester, 10);
      await _shot(tester, 'sheet_denied_$look');
      await _closeSheet(tester);
      await r.closeFor(tester);

      final none = await HealthRig.openFor(tester, source: const NoHealthSource(), minute: minute);
      await tester.pumpWidget(capturable(none.wrap(const HealthScreen())));
      await settle(tester, 12);
      await _shot(tester, 'screen_unsupported_$look');
      await none.closeFor(tester);
    });
  }

  testWidgets('a read that went wrong, and large text', skip: _skip, (tester) async {
    usePhoneSize(tester);
    final source = FakeHealthSource();
    final r = await HealthRig.openFor(tester, source: source);
    final today = r.daysAgo(0), yesterday = r.daysAgo(1);
    for (var i = 0; i < 8; i++) {
      source.stepsByDay[dateKey(r.daysAgo(i))] = 6400 + i * 700;
    }
    source.sessions.add(SleepSession(
      start: DateTime(yesterday.year, yesterday.month, yesterday.day, 23, 40),
      end: DateTime(today.year, today.month, today.day, 6, 15),
      asleepMin: 371,
      id: 'n',
    ));
    await tester.runAsync(r.health.connect);
    await tester.runAsync(() async {
      source.current = HealthAccess.none;
      await r.health.sync(force: true);
    });
    await tester.pumpWidget(capturable(r.wrap(_page(const [HealthTodaySection()]))));
    await settle(tester, 10);
    await _shot(tester, 'today_problem_day');

    await tester.pumpWidget(capturable(r.wrap(_page(const [HealthTodaySection()]), textScale: 1.6)));
    await settle(tester, 10);
    await _shot(tester, 'today_large_text_day');
    await tester.pumpWidget(capturable(r.wrap(const HealthScreen(), textScale: 1.6)));
    await settle(tester, 12);
    await _shot(tester, 'screen_large_text_day');
    await r.closeFor(tester);
  });
}
