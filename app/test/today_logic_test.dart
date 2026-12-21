import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/format.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/features/today/data/today_models.dart';

DateTime at(int h, int m) => DateTime(2026, 12, 21, h, m);

void main() {
  group('DayPhase', () {
    test('maps hours to phases', () {
      expect(DayPhase.at(at(4, 59)), DayPhase.night);
      expect(DayPhase.at(at(5, 0)), DayPhase.dawn);
      expect(DayPhase.at(at(9, 0)), DayPhase.day);
      expect(DayPhase.at(at(17, 0)), DayPhase.dusk);
      expect(DayPhase.at(at(20, 0)), DayPhase.night);
    });
  });

  group('format', () {
    test('fmtMinutes', () {
      expect(fmtMinutes(0), '12:00 AM');
      expect(fmtMinutes(780), '1:00 PM');
      expect(fmtMinutes(725), '12:05 PM');
      expect(fmtMinutes(1439), '11:59 PM');
    });

    test('fmtMl and fmtLitres', () {
      expect(fmtMl(250), '250 ml');
      expect(fmtMl(1250), '1,250 ml');
      expect(fmtLitres(3000), '3 L');
      expect(fmtLitres(2500), '2.5 L');
    });

    test('fmtCountdown', () {
      expect(fmtCountdown(const Duration(minutes: 3, seconds: 7)), '03:07');
      expect(fmtCountdown(const Duration(hours: 1, minutes: 12, seconds: 5)), '1:12:05');
      expect(fmtCountdown(const Duration(seconds: -5)), '00:00');
    });
  });

  group('TodaySnapshot score', () {
    TimelineItem item(String id, KCategory c) =>
        TimelineItem(id: id, title: id, startMin: 600, durationMin: 30, category: c);

    TodaySnapshot snap(List<ItemView> items, {int water = 0}) => TodaySnapshot(
          nowMin: 700,
          items: items,
          waterMl: water,
          waterTargetMl: 3000,
          proteinG: 0,
          proteinTargetG: 140,
          streakDays: 0,
          nudges: const [],
        );

    test('rest days and untracked protein do not drag the score down', () {
      final s = snap([ItemView(item('a', KCategory.routine), ItemStatus.done)], water: 3000);
      expect(s.score, 100); // activities 100% + water 100%; no workout, protein not tracked
    });

    test('a planned workout counts once it is in the plan', () {
      final s = snap([
        ItemView(item('a', KCategory.routine), ItemStatus.done),
        ItemView(item('w', KCategory.workout), ItemStatus.upcoming),
      ], water: 3000);
      expect(s.score, ((0.5 + 1 + 0) / 3 * 100).round());
    });

    test('an empty day scores on water alone', () {
      expect(snap(const [], water: 1500).score, 50);
    });

    test('fmtMins and fmtShortDate', () {
      expect(fmtMins(90), '1h 30m');
      expect(fmtMins(45), '45m');
      expect(fmtShortDate(DateTime(2026, 12, 22)), 'Tue 22 Dec');
    });
  });
}
