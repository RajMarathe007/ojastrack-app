import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/theme/sky.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/sun.dart';
import 'package:ojastrack/domain/targets.dart';

const ist = 330; // India Standard Time, UTC+5:30
const puneLat = 18.5204, puneLon = 73.8567;

int minuteOfDay(DateTime t) => t.hour * 60 + t.minute;

void main() {
  group('TargetCalculator', () {
    test('protein follows goal range and activity', () {
      // Maintain 1.2–1.6 g/kg; moderate is the middle (1.4) → 70 × 1.4 = 98 → 100.
      expect(TargetCalculator.protein(weightKg: 70, goal: Goal.maintain, activity: ActivityLevel.moderate), 100);
      // Build muscle, athlete: top of 1.6–2.2 → 70 × 2.2 = 154 → 155.
      expect(TargetCalculator.protein(weightKg: 70, goal: Goal.buildMuscle, activity: ActivityLevel.athlete), 155);
    });

    test('Mifflin-St Jeor BMR', () {
      // 10×70 + 6.25×175 − 5×30 + 5 = 1648.75 → 1649
      expect(TargetCalculator.bmr(weightKg: 70, heightCm: 175, age: 30, sex: Sex.male), 1649);
      expect(TargetCalculator.bmr(weightKg: 70, heightCm: 175, age: 30, sex: Sex.female), 1483);
      expect(TargetCalculator.bmr(weightKg: 70, heightCm: null, age: 30), isNull);
    });

    test('water is 35 ml/kg with a 2 L floor, plus training bonus', () {
      expect(TargetCalculator.water(weightKg: 72), 2500);
      expect(TargetCalculator.water(weightKg: 40), 2000);
      expect(TargetCalculator.trainingBonusMl(60), 500);
      expect(TargetCalculator.trainingBonusMl(20), 250);
      expect(TargetCalculator.trainingBonusMl(0), 0);
    });

    test('compute applies overrides, bonus and macros', () {
      final t = TargetCalculator.compute(
        weightKg: 70,
        heightCm: 175,
        age: 30,
        sex: Sex.male,
        goal: Goal.maintain,
        activity: ActivityLevel.moderate,
        waterOverrideMl: 3000,
        workoutMinutes: 60,
      );
      expect(t.waterMl, 3500);
      expect(t.baseWaterMl, 3000);
      expect(t.trainingBonusMl, 500);
      expect(t.waterIsCustom, isTrue);
      expect(t.caloriesKcal, 2560); // 1649 × 1.55 = 2556 → 2560
      expect(t.proteinG * 4 + t.fatG! * 9 + t.carbsG! * 4, closeTo(t.caloriesKcal!, 6));
    });
  });

  group('Sun', () {
    test('Pune, 21 December: sunrise ~7:03, sunset ~6:04 PM', () {
      final sun = Sun.day(DateTime(2026, 12, 21), puneLat, puneLon, tzOffsetMin: ist);
      expect(minuteOfDay(sun.sunrise), closeTo(7 * 60 + 3, 6));
      expect(minuteOfDay(sun.sunset), closeTo(18 * 60 + 4, 6));
      expect(sun.isPolar, isFalse);
    });

    test('noon elevation matches 90 − latitude − tilt in December', () {
      final sun = Sun.day(DateTime(2026, 12, 21), puneLat, puneLon, tzOffsetMin: ist);
      final e = Sun.elevation(sun.solarNoon, puneLat, puneLon, tzOffsetMin: ist);
      expect(e, closeTo(90 - puneLat - 23.44, 0.6));
      final midnight = Sun.elevation(DateTime(2026, 12, 21), puneLat, puneLon, tzOffsetMin: ist);
      expect(midnight, lessThan(-40));
    });

    test('polar night falls back gracefully', () {
      final sun = Sun.day(DateTime(2026, 12, 21), 78.2, 15.6, tzOffsetMin: 60); // Svalbard
      expect(sun.isPolar, isTrue);
    });
  });

  group('Living Sky phases', () {
    final sun = Sun.day(DateTime(2026, 12, 21), puneLat, puneLon, tzOffsetMin: ist);
    DayPhase at(int h, int m) {
      final t = DateTime(2026, 12, 21, h, m);
      return DayPhase.fromSun(t, sun, Sun.elevation(t, puneLat, puneLon, tzOffsetMin: ist));
    }

    test('phases follow the sun through the day', () {
      expect(at(5, 30), DayPhase.night);
      expect(at(7, 15), DayPhase.dawn);
      expect(at(13, 0), DayPhase.day);
      expect(at(17, 45), DayPhase.dusk);
      expect(at(21, 0), DayPhase.night);
    });

    test('sky palette is dark at night and light at noon', () {
      final night = SkyPalette.gradient(-30, morning: false);
      final noon = SkyPalette.gradient(45, morning: true);
      expect(night.first.computeLuminance(), lessThan(0.05));
      expect(noon.first.computeLuminance(), greaterThan(0.7));
    });
  });

  group('KSettings', () {
    test('parses stored values and falls back to defaults', () {
      final s = KSettings.fromMap({'theme_pack': 'aurora', 'sky_place': 'Pune', 'quiet_start': '1380'});
      expect(s.pack, ThemePack.aurora);
      expect(s.place.name, 'Pune');
      expect(s.quietStartMin, 1380);
      expect(s.quietEndMin, KSettings.defaults.quietEndMin);
      expect(KSettings.fromMap({'theme_pack': 'nonsense'}).pack, ThemePack.livingSky);
    });

    test('reader settings: text size, quiz mode and where you left off per track', () {
      final s = KSettings.fromMap({
        'reader_scale': '1.25',
        'reader_hide_answers': 'true',
        'read_at:t1': 'l7',
        'read_at:t2': 'l3',
      });
      expect(s.readerScale, 1.25);
      expect(s.readerHideAnswers, isTrue);
      expect(s.readAt, {'t1': 'l7', 't2': 'l3'});
      expect(KSettings.fromMap({'reader_scale': '9'}).readerScale, 1.6); // kept readable
      expect(KSettings.defaults.readerScale, 1);
      expect(KSettings.defaults.readerHideAnswers, isFalse);
    });
  });
}
