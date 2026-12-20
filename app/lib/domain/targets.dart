import 'dart:math' as math;

import 'profile_enums.dart';

/// The day's nutrition and hydration targets.
class DailyTargets {
  const DailyTargets({
    required this.proteinG,
    required this.waterMl,
    required this.baseWaterMl,
    required this.caloriesKcal,
    required this.carbsG,
    required this.fatG,
    this.proteinIsCustom = false,
    this.waterIsCustom = false,
    this.caloriesIsCustom = false,
  });

  final int proteinG;

  /// Today's water target, including any training-day bonus.
  final int waterMl;

  /// Water target before the training-day bonus.
  final int baseWaterMl;

  /// Null when height or age is unknown.
  final int? caloriesKcal;
  final int? carbsG;
  final int? fatG;

  final bool proteinIsCustom;
  final bool waterIsCustom;
  final bool caloriesIsCustom;

  int get trainingBonusMl => waterMl - baseWaterMl;
}

/// Evidence-based starting points. Every target can be overridden.
abstract final class TargetCalculator {
  /// Protein in g per kg of body weight, low and high end, by goal.
  static const proteinRange = {
    Goal.loseFat: (1.8, 2.2),
    Goal.maintain: (1.2, 1.6),
    Goal.buildMuscle: (1.6, 2.2),
  };

  /// More active people sit higher in their goal's range.
  static int protein({required double weightKg, required Goal goal, required ActivityLevel activity}) {
    final (lo, hi) = proteinRange[goal]!;
    final factor = lo + (hi - lo) * activity.index / (ActivityLevel.values.length - 1);
    return roundTo(weightKg * factor, 5);
  }

  /// Mifflin-St Jeor basal metabolic rate. Without sex, the midpoint is used.
  static int? bmr({required double weightKg, double? heightCm, int? age, Sex? sex}) {
    if (heightCm == null || age == null) return null;
    final base = 10 * weightKg + 6.25 * heightCm - 5 * age;
    final adjust = switch (sex) {
      Sex.male => 5,
      Sex.female => -161,
      null => -78,
    };
    return (base + adjust).round();
  }

  static int? calories({
    required double weightKg,
    double? heightCm,
    int? age,
    Sex? sex,
    required Goal goal,
    required ActivityLevel activity,
  }) {
    final b = bmr(weightKg: weightKg, heightCm: heightCm, age: age, sex: sex);
    if (b == null) return null;
    final goalFactor = switch (goal) {
      Goal.loseFat => 0.8,
      Goal.maintain => 1.0,
      Goal.buildMuscle => 1.1,
    };
    return roundTo(b * activity.multiplier * goalFactor, 10);
  }

  /// 35 ml per kg, at least 2 L.
  static int water({required double weightKg}) => math.max(2000, roundTo(weightKg * 35, 250));

  /// About 500 ml extra per hour of training.
  static int trainingBonusMl(int workoutMinutes) =>
      workoutMinutes <= 0 ? 0 : math.max(250, roundTo(workoutMinutes / 60 * 500, 250));

  static DailyTargets compute({
    required double weightKg,
    double? heightCm,
    int? age,
    Sex? sex,
    required Goal goal,
    required ActivityLevel activity,
    int? proteinOverrideG,
    int? waterOverrideMl,
    int? caloriesOverride,
    int workoutMinutes = 0,
  }) {
    final proteinG = proteinOverrideG ?? protein(weightKg: weightKg, goal: goal, activity: activity);
    final baseWater = waterOverrideMl ?? water(weightKg: weightKg);
    final kcal = caloriesOverride ??
        calories(
          weightKg: weightKg,
          heightCm: heightCm,
          age: age,
          sex: sex,
          goal: goal,
          activity: activity,
        );
    int? fat, carbs;
    if (kcal != null) {
      fat = (kcal * 0.25 / 9).round();
      carbs = math.max(0, ((kcal - proteinG * 4 - fat * 9) / 4).round());
    }
    return DailyTargets(
      proteinG: proteinG,
      waterMl: baseWater + trainingBonusMl(workoutMinutes),
      baseWaterMl: baseWater,
      caloriesKcal: kcal,
      carbsG: carbs,
      fatG: fat,
      proteinIsCustom: proteinOverrideG != null,
      waterIsCustom: waterOverrideMl != null,
      caloriesIsCustom: caloriesOverride != null,
    );
  }
}

int roundTo(num value, int step) => (value / step).round() * step;
