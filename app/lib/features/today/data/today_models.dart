import 'package:material_ui/material_ui.dart';

import '../../../core/theme/colors.dart';

enum KCategory {
  routine('Routine', Icons.self_improvement_rounded, KColors.routine),
  focus('Focus', Icons.psychology_rounded, KColors.focus),
  meal('Meal', Icons.restaurant_rounded, KColors.protein),
  water('Hydration', Icons.water_drop_rounded, KColors.water),
  workout('Workout', Icons.fitness_center_rounded, KColors.workout);

  const KCategory(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;
}

enum ItemStatus { upcoming, now, done, missed }

class TimelineItem {
  TimelineItem({
    required this.id,
    required this.title,
    required this.startMin,
    required this.durationMin,
    required this.category,
    this.subtitle,
    this.icon,
    this.proteinG = 0,
  });

  final String id;
  final String title;
  final String? subtitle;

  /// Minutes since midnight.
  int startMin;
  final int durationMin;
  final KCategory category;
  final IconData? icon;

  /// Planned protein for meal items.
  final int proteinG;

  int get endMin => startMin + durationMin;
  IconData get displayIcon => icon ?? category.icon;
}

class ItemView {
  const ItemView(this.item, this.status);

  final TimelineItem item;
  final ItemStatus status;
}

/// A smart suggestion shown in the nudge carousel.
class Nudge {
  const Nudge({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// Today's sun times, used for light-based nudges.
class SkyInfo {
  const SkyInfo({required this.sunrise, required this.sunset, required this.goldenHour});

  final DateTime sunrise;
  final DateTime sunset;
  final DateTime goldenHour;
}

/// Everything the Today screen needs, computed for one moment in time.
class TodaySnapshot {
  const TodaySnapshot({
    required this.nowMin,
    required this.items,
    required this.waterMl,
    required this.waterTargetMl,
    required this.proteinG,
    required this.proteinTargetG,
    required this.streakDays,
    required this.nudges,
  });

  final int nowMin;
  final List<ItemView> items;
  final int waterMl;
  final int waterTargetMl;
  final int proteinG;
  final int proteinTargetG;
  final int streakDays;
  final List<Nudge> nudges;

  ItemView? get current => items.where((v) => v.status == ItemStatus.now).firstOrNull;
  ItemView? get next => items.where((v) => v.status == ItemStatus.upcoming).firstOrNull;
  ItemView? get workout => items.where((v) => v.item.category == KCategory.workout).firstOrNull;

  List<ItemView> get upcomingMeals => [
        for (final v in items)
          if (v.item.category == KCategory.meal &&
              (v.status == ItemStatus.upcoming || v.status == ItemStatus.now))
            v,
      ];

  int get doneCount => items.where((v) => v.status == ItemStatus.done).length;
  int get total => items.length;
  int get proteinLeft => proteinTargetG - proteinG;

  double get activityFrac => total == 0 ? 0 : doneCount / total;
  double get waterFrac => (waterMl / waterTargetMl).clamp(0.0, 1.0);
  double get proteinFrac => (proteinG / proteinTargetG).clamp(0.0, 1.0);
  double get workoutFrac => switch (workout?.status) {
        ItemStatus.done => 1,
        ItemStatus.now => 0.5,
        _ => 0,
      };

  /// 0–100: the average of the four rings.
  int get score =>
      ((activityFrac + waterFrac + proteinFrac + workoutFrac) / 4 * 100).round();
}
