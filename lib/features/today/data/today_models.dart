import 'package:material_ui/material_ui.dart';

import '../../../core/theme/colors.dart';
import '../../../domain/schedule_types.dart';

export '../../../domain/schedule_types.dart' show KCategory;

/// Each category keeps its color and icon everywhere in the app.
extension KCategoryStyle on KCategory {
  Color get color => switch (this) {
        KCategory.routine => KColors.routine,
        KCategory.focus => KColors.focus,
        KCategory.meal => KColors.protein,
        KCategory.water => KColors.water,
        KCategory.workout => KColors.workout,
      };

  IconData get icon => switch (this) {
        KCategory.routine => Icons.self_improvement_rounded,
        KCategory.focus => Icons.psychology_rounded,
        KCategory.meal => Icons.restaurant_rounded,
        KCategory.water => Icons.water_drop_rounded,
        KCategory.workout => Icons.fitness_center_rounded,
      };
}

/// Icons an activity can use, by key (stored in the database).
const activityIcons = <String, IconData>{
  'wake': Icons.wb_twilight,
  'sun': Icons.wb_sunny_rounded,
  'stretch': Icons.self_improvement_rounded,
  'yoga': Icons.sports_gymnastics_rounded,
  'walk': Icons.directions_walk_rounded,
  'run': Icons.directions_run_rounded,
  'gym': Icons.fitness_center_rounded,
  'meal': Icons.restaurant_rounded,
  'coffee': Icons.coffee_rounded,
  'cook': Icons.soup_kitchen_rounded,
  'water': Icons.water_drop_rounded,
  'read': Icons.menu_book_rounded,
  'work': Icons.laptop_mac_rounded,
  'focus': Icons.psychology_rounded,
  'study': Icons.school_rounded,
  'meditate': Icons.spa_rounded,
  'journal': Icons.edit_note_rounded,
  'music': Icons.music_note_rounded,
  'meds': Icons.medication_rounded,
  'shower': Icons.shower_rounded,
  'family': Icons.family_restroom_rounded,
  'call': Icons.call_rounded,
  'clean': Icons.cleaning_services_rounded,
  'commute': Icons.directions_car_rounded,
  'winddown': Icons.nights_stay_rounded,
  'sleep': Icons.bedtime_rounded,
  'alarm': Icons.alarm_rounded,
};

/// What each of [activityIcons] is called, for screen readers.
const activityIconNames = <String, String>{
  'wake': 'Wake up',
  'sun': 'Sunshine',
  'stretch': 'Stretch',
  'yoga': 'Yoga',
  'walk': 'Walk',
  'run': 'Run',
  'gym': 'Gym',
  'meal': 'Meal',
  'coffee': 'Coffee',
  'cook': 'Cooking',
  'water': 'Water',
  'read': 'Reading',
  'work': 'Work',
  'focus': 'Focus',
  'study': 'Study',
  'meditate': 'Meditation',
  'journal': 'Journal',
  'music': 'Music',
  'meds': 'Medicine',
  'shower': 'Shower',
  'family': 'Family',
  'call': 'Call',
  'clean': 'Cleaning',
  'commute': 'Commute',
  'winddown': 'Wind down',
  'sleep': 'Sleep',
  'alarm': 'Alarm',
};

/// The name of the activity icon [key], as a screen reader says it.
String activityIconName(String key) => activityIconNames[key] ?? 'Icon';

enum ItemStatus { upcoming, now, done, missed }

/// One activity on one day, as the Today screen shows it.
class TimelineItem {
  const TimelineItem({
    required this.id,
    required this.title,
    required this.startMin,
    required this.durationMin,
    required this.category,
    this.subtitle,
    this.icon,
    this.iconKey,
    this.proteinG = 0,
    this.movedFrom,
  });

  /// The activity id.
  final String id;
  final String title;
  final String? subtitle;

  /// Minutes since midnight (after any reschedule today).
  final int startMin;
  final int durationMin;
  final KCategory category;
  final IconData? icon;

  /// The icon chosen in the activity editor, a hint for its picture.
  final String? iconKey;

  /// Logged protein for meal items (filled in by meal logging).
  final int proteinG;

  /// The planned start, when the item was moved to a new time today.
  final int? movedFrom;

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
    this.onOpen,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// An action that opens a screen (such as starting a workout).
  final void Function(BuildContext context)? onOpen;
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
    this.proteinTracked = false,
    this.trainedToday = false,
    this.studyMin = 0,
    this.studyTargetMin = 90,
    this.studyIds = const {},
    this.hasTracks = false,
  });

  final int nowMin;
  final List<ItemView> items;
  final int waterMl;
  final int waterTargetMl;
  final int proteinG;
  final int proteinTargetG;
  final int streakDays;
  final List<Nudge> nudges;

  /// False until meal logging exists; the protein ring then stays out of the score.
  final bool proteinTracked;

  /// A workout was finished today, planned or not.
  final bool trainedToday;

  /// Minutes studied today (focus blocks and logged time), and the daily target.
  final int studyMin;
  final int studyTargetMin;

  /// Today's study blocks, by activity id.
  final Set<String> studyIds;

  /// You follow at least one study track.
  final bool hasTracks;

  ItemView? get current => items.where((v) => v.status == ItemStatus.now).firstOrNull;
  ItemView? get next => items.where((v) => v.status == ItemStatus.upcoming).firstOrNull;
  ItemView? get workout => items.where((v) => v.item.category == KCategory.workout).firstOrNull;
  List<ItemView> get studyItems => [for (final v in items) if (studyIds.contains(v.item.id)) v];

  /// Study counts in the score on days with a study block, or once the
  /// target is reached on a day without one.
  bool get studyPlanned => studyIds.isNotEmpty;
  bool get studyShown => studyPlanned || hasTracks || studyMin > 0;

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

  /// Study blocks ticked off by hand count in full.
  double get studyFrac => studyPlanned && studyItems.every((v) => v.status == ItemStatus.done)
      ? 1
      : studyTargetMin <= 0
          ? 0
          : (studyMin / studyTargetMin).clamp(0.0, 1.0);

  /// 0–100: the average of the rings that apply today. Rest days leave the
  /// workout ring out, and an empty schedule leaves the activity ring out.
  int get score {
    final rings = [
      if (total > 0) activityFrac,
      waterFrac,
      if (proteinTracked) proteinFrac,
      if (workout != null)
        workoutFrac
      else if (trainedToday)
        1.0, // an extra session on a rest day counts in full
      if (studyPlanned)
        studyFrac
      else if (studyTargetMin > 0 && studyMin >= studyTargetMin)
        1.0,
    ];
    return (rings.fold<double>(0, (a, b) => a + b) / rings.length * 100).round();
  }
}
