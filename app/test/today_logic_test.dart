import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/format.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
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

  group('TodayController', () {
    test('lunch is current at 1:10 PM and past meals count toward protein', () {
      final c = TodayController();
      final s = c.snapshot(at(13, 10));
      expect(s.current?.item.id, 'lunch');
      expect(s.next?.item.id, 'read');
      expect(s.proteinG, 32); // breakfast only; lunch still in progress
      final hydrate = s.items.firstWhere((v) => v.item.id == 'hydrate');
      expect(hydrate.status, ItemStatus.missed);
    });

    test('toggleDone flips an item and changes the score', () {
      final c = TodayController();
      final before = c.snapshot(at(13, 10));
      final lunch = before.current!.item;
      c.toggleDone(lunch, 13 * 60 + 10);
      final after = c.snapshot(at(13, 10));
      expect(after.items.firstWhere((v) => v.item.id == 'lunch').status, ItemStatus.done);
      expect(after.proteinG, 32 + 38);
      expect(after.score, greaterThan(before.score));
    });

    test('findFreeSlot skips busy times and reschedule moves the item', () {
      final c = TodayController();
      final read = c.items.firstWhere((i) => i.id == 'read');
      // At 4:10 PM the snack (4:15–4:30) blocks 4:15, so the next 30-min gap is 4:30.
      final slot = c.findFreeSlot(16 * 60 + 10, read.durationMin, excludeId: read.id);
      expect(slot, 16 * 60 + 30);
      c.reschedule(read, slot!);
      expect(read.startMin, 16 * 60 + 30);
    });

    test('score stays within 0–100 all day', () {
      final c = TodayController();
      for (var m = 0; m < 1440; m += 30) {
        final s = c.snapshot(at(m ~/ 60, m % 60));
        expect(s.score, inInclusiveRange(0, 100));
        expect(s.nudges, isNotEmpty);
      }
    });
  });
}
