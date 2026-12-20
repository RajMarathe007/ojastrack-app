import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import 'today_models.dart';

/// Holds today's state.
///
/// MOCK: this is a sample day that reacts to the clock so the design can be
/// reviewed. Phases 1–2 replace it with the real SQLite-backed data.
class TodayController extends ChangeNotifier {
  TodayController() : items = _sampleDay();

  final String userName = 'Raj';
  final List<TimelineItem> items;
  final int waterTargetMl = 3000;
  final int proteinTargetG = 140;
  final int streakDays = 12;

  /// Done / not-done choices the user made, by item id.
  final Map<String, bool> _doneOverride = {};
  int _manualWaterMl = 0;

  /// Sample items that were skipped, so the "missed" state is visible.
  static const _sampleMissed = {'hydrate', 'read'};

  void addWater(int ml) {
    _manualWaterMl += ml;
    notifyListeners();
  }

  void toggleDone(TimelineItem item, int nowMin) {
    _doneOverride[item.id] = _statusOf(item, nowMin) != ItemStatus.done;
    notifyListeners();
  }

  void markDone(TimelineItem item) {
    _doneOverride[item.id] = true;
    notifyListeners();
  }

  void reschedule(TimelineItem item, int startMin) {
    item.startMin = startMin;
    _doneOverride.remove(item.id);
    notifyListeners();
  }

  /// First 15-minute-aligned gap of [durationMin] after [fromMin], before 10 PM.
  int? findFreeSlot(int fromMin, int durationMin, {String? excludeId}) {
    var t = ((fromMin + 14) ~/ 15) * 15;
    while (t + durationMin <= 22 * 60) {
      final start = t;
      final clash = items.any((i) =>
          i.id != excludeId && start < i.endMin && i.startMin < start + durationMin);
      if (!clash) return t;
      t += 15;
    }
    return null;
  }

  ItemStatus _statusOf(TimelineItem it, int nowMin) {
    final override = _doneOverride[it.id];
    if (override == true) return ItemStatus.done;
    if (nowMin < it.startMin) return ItemStatus.upcoming;
    if (nowMin < it.endMin) return ItemStatus.now;
    if (override == false || _sampleMissed.contains(it.id)) return ItemStatus.missed;
    return ItemStatus.done; // Sample data: past items count as done.
  }

  /// Sample water log: 500 ml on waking, then 250 ml every two hours.
  int _sampleWater(int nowMin) =>
      nowMin < 375 ? 0 : math.min(2500, 500 + ((nowMin - 375) ~/ 120) * 250);

  TodaySnapshot snapshot(DateTime now) {
    final nowMin = now.hour * 60 + now.minute;
    final sorted = [...items]..sort((a, b) => a.startMin.compareTo(b.startMin));
    final views = [for (final it in sorted) ItemView(it, _statusOf(it, nowMin))];
    final protein = views
        .where((v) => v.item.category == KCategory.meal && v.status == ItemStatus.done)
        .fold<int>(0, (sum, v) => sum + v.item.proteinG);
    final water = _sampleWater(nowMin) + _manualWaterMl;

    final base = TodaySnapshot(
      nowMin: nowMin,
      items: views,
      waterMl: water,
      waterTargetMl: waterTargetMl,
      proteinG: protein,
      proteinTargetG: proteinTargetG,
      streakDays: streakDays,
      nudges: const [],
    );
    return TodaySnapshot(
      nowMin: nowMin,
      items: views,
      waterMl: water,
      waterTargetMl: waterTargetMl,
      proteinG: protein,
      proteinTargetG: proteinTargetG,
      streakDays: streakDays,
      nudges: _nudges(base),
    );
  }

  /// Rules that turn today's numbers into suggestions.
  List<Nudge> _nudges(TodaySnapshot s) {
    final out = <Nudge>[];

    final missed = s.items.where((v) => v.status == ItemStatus.missed).toList();
    if (missed.isNotEmpty) {
      final m = missed.last.item;
      final slot = findFreeSlot(s.nowMin, m.durationMin, excludeId: m.id);
      out.add(Nudge(
        icon: Icons.update_rounded,
        color: KColors.danger,
        title: 'Missed: ${m.title}',
        body: slot == null
            ? 'No free slot left today. Move it to tomorrow?'
            : 'You have a free slot at ${fmtMinutes(slot)}. Move it there?',
        actionLabel: slot == null ? null : 'Move',
        onAction: slot == null ? null : () => reschedule(m, slot),
      ));
    }

    final meals = s.upcomingMeals;
    if (s.proteinLeft <= 0) {
      out.add(Nudge(
        icon: Icons.emoji_events_rounded,
        color: KColors.protein,
        title: 'Protein target hit',
        body: '${s.proteinG} g today. Great fuel for recovery.',
      ));
    } else if (meals.isNotEmpty) {
      final aim = (s.proteinLeft / meals.length).round();
      final next = meals.first.item;
      out.add(Nudge(
        icon: Icons.restaurant_rounded,
        color: KColors.protein,
        title: '${s.proteinG} / ${s.proteinTargetG} g protein',
        body: 'Aim for about $aim g at ${next.title.toLowerCase()} (${fmtMinutes(next.startMin)}).',
      ));
    } else {
      out.add(Nudge(
        icon: Icons.restaurant_rounded,
        color: KColors.protein,
        title: '${s.proteinLeft} g protein short',
        body: 'A whey shake or a bowl of curd closes the gap.',
      ));
    }

    // Expected water rises evenly from 6 AM to 10 PM.
    final expected = (waterTargetMl * ((s.nowMin - 360) / 960)).clamp(0, waterTargetMl).round();
    final behind = expected - s.waterMl;
    if (s.waterMl >= waterTargetMl) {
      out.add(const Nudge(
        icon: Icons.water_drop_rounded,
        color: KColors.water,
        title: 'Hydration goal reached',
        body: 'Nicely done. Sip as you need from here.',
      ));
    } else if (behind > 250) {
      out.add(Nudge(
        icon: Icons.water_drop_rounded,
        color: KColors.water,
        title: '${fmtMl(behind)} behind on water',
        body: 'Have a glass now to get back on pace.',
        actionLabel: '+250 ml',
        onAction: () => addWater(250),
      ));
    } else {
      out.add(Nudge(
        icon: Icons.water_drop_rounded,
        color: KColors.water,
        title: 'Hydration on pace',
        body: '${fmtMl(s.waterMl)} of ${fmtLitres(waterTargetMl)} so far.',
      ));
    }

    final w = s.workout;
    if (w != null) {
      out.add(switch (w.status) {
        ItemStatus.upcoming => Nudge(
            icon: Icons.fitness_center_rounded,
            color: KColors.workout,
            title: '${w.item.title} at ${fmtMinutes(w.item.startMin)}',
            body: 'Eat some carbs 1–2 h before. Your rest timer is ready.',
          ),
        ItemStatus.now => const Nudge(
            icon: Icons.fitness_center_rounded,
            color: KColors.workout,
            title: 'Workout in progress',
            body: 'Log your sets as you go. You have got this.',
          ),
        ItemStatus.done => const Nudge(
            icon: Icons.fitness_center_rounded,
            color: KColors.workout,
            title: 'Workout done',
            body: 'Log a protein-rich meal within the hour.',
          ),
        ItemStatus.missed => const Nudge(
            icon: Icons.fitness_center_rounded,
            color: KColors.workout,
            title: 'Workout missed',
            body: 'Move it to tomorrow morning?',
          ),
      });
    }

    out.add(Nudge(
      icon: Icons.local_fire_department_rounded,
      color: KColors.streak,
      title: '$streakDays-day streak',
      body: 'Finish 80% of today to keep it going.',
    ));
    return out;
  }

  static List<TimelineItem> _sampleDay() => [
        TimelineItem(id: 'wake', title: 'Wake up & hydrate', startMin: 360, durationMin: 15,
            category: KCategory.routine, subtitle: '500 ml water', icon: Icons.wb_twilight),
        TimelineItem(id: 'stretch', title: 'Mobility & stretch', startMin: 380, durationMin: 20,
            category: KCategory.routine),
        TimelineItem(id: 'breakfast', title: 'Breakfast', startMin: 450, durationMin: 20,
            category: KCategory.meal, subtitle: '3 eggs, 2 slices whole wheat toast', proteinG: 32),
        TimelineItem(id: 'deepwork', title: 'Deep work', startMin: 570, durationMin: 120,
            category: KCategory.focus, subtitle: 'Phone on Do Not Disturb'),
        TimelineItem(id: 'hydrate', title: 'Hydration check', startMin: 690, durationMin: 5,
            category: KCategory.water, subtitle: 'Drink 500 ml'),
        TimelineItem(id: 'lunch', title: 'Lunch', startMin: 780, durationMin: 30,
            category: KCategory.meal, subtitle: '150 g grilled chicken & rice', proteinG: 38),
        TimelineItem(id: 'read', title: 'Read 20 pages', startMin: 870, durationMin: 30,
            category: KCategory.focus, icon: Icons.menu_book_rounded),
        TimelineItem(id: 'snack', title: 'Snack', startMin: 975, durationMin: 15,
            category: KCategory.meal, subtitle: 'Greek yogurt & almonds', proteinG: 18),
        TimelineItem(id: 'workout', title: 'Push day', startMin: 1050, durationMin: 60,
            category: KCategory.workout, subtitle: 'Chest & triceps · 5 exercises'),
        TimelineItem(id: 'postworkout', title: 'Post-workout', startMin: 1125, durationMin: 15,
            category: KCategory.meal, subtitle: 'Whey shake & banana', proteinG: 28),
        TimelineItem(id: 'dinner', title: 'Dinner', startMin: 1230, durationMin: 30,
            category: KCategory.meal, subtitle: 'Paneer bhurji & 2 rotis', proteinG: 26),
        TimelineItem(id: 'winddown', title: 'Wind down', startMin: 1320, durationMin: 30,
            category: KCategory.routine, subtitle: 'No screens', icon: Icons.spa_rounded),
        TimelineItem(id: 'sleep', title: 'Lights out', startMin: 1350, durationMin: 15,
            category: KCategory.routine, icon: Icons.bedtime_rounded),
      ];
}

class TodayScope extends InheritedNotifier<TodayController> {
  const TodayScope({super.key, required TodayController controller, required super.child})
      : super(notifier: controller);

  /// Returns the controller without rebuilding on changes; listen explicitly.
  static TodayController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TodayScope>()!.notifier!;
}
