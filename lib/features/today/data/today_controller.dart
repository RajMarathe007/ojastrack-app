import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/time/ojas_clock.dart';
import '../../../data/db/database.dart';
import '../../../data/repositories.dart';
import '../../../domain/hydration.dart';
import '../../../domain/nutrition.dart';
import '../../../domain/profile_enums.dart';
import '../../../domain/schedule.dart' as rules;
import '../../../domain/schedule.dart' show PlannedItem;
import '../../../domain/schedule_types.dart';
import '../../meals/meal_controller.dart';
import '../../water/water_controller.dart';
import 'today_models.dart';

/// Live schedule, outcomes, water and meals for today, from the local database.
///
/// Also serves other days (the Plan tab and tomorrow's preview), and turns
/// today's numbers, the schedule and the sun into nudges.
class TodayController extends ChangeNotifier {
  TodayController(OjasDatabase db, this._clock, this.water, this.meals) : schedule = ScheduleRepository(db) {
    _day = dayOf(_clock.minutes.value);
    _activitySub = schedule.watchActivities().listen((rows) {
      activities = rows;
      _activitiesLoaded = true;
      _changed();
    });
    // Enough history for the streak; future days are always included.
    final since = dateKey(_day.subtract(const Duration(days: 130)));
    _occurrenceSub = schedule.watchOccurrences(since).listen((rows) {
      occurrences = rows;
      _occurrencesLoaded = true;
      _changed();
    });
    water.addListener(notifyListeners);
    meals.addListener(notifyListeners);
    _clock.minutes.addListener(_onMinute);
  }

  final OjasClock _clock;
  final ScheduleRepository schedule;
  final WaterController water;
  final MealController meals;

  late final StreamSubscription<List<ActivityRow>> _activitySub;
  late final StreamSubscription<List<OccurrenceRow>> _occurrenceSub;
  bool _activitiesLoaded = false;
  bool _occurrencesLoaded = false;

  late DateTime _day;
  List<ActivityRow> activities = const [];
  List<OccurrenceRow> occurrences = const [];
  List<PlannedItem> _todayPlan = const [];
  int streakDays = 0;

  /// Free slots are looked for before this minute (follows your bedtime).
  int dayEndMin = 22 * 60;

  /// Your wake-up time, for guessing meal slots.
  int wakeMin = 390;

  bool get loaded => _activitiesLoaded && _occurrencesLoaded;
  DateTime get day => _day;
  String get todayKey => dateKey(_day);
  int get waterTodayMl => water.todayMl;
  bool get hasActivities => activities.isNotEmpty;

  /// Minutes of training planned today (drives the water bonus).
  int get plannedWorkoutMinutes => _todayPlan
      .where((p) => p.activity.category == KCategory.workout)
      .fold(0, (sum, p) => sum + p.activity.durationMin);

  ActivityRow? activityById(String id) => activities.where((a) => a.id == id).firstOrNull;

  /// The plan for any day, with what happened on it.
  List<PlannedItem> planOn(DateTime day) => rules.planFor(day, activities, occurrences);

  void _onMinute() {
    final d = dayOf(_clock.minutes.value);
    if (d == _day) return;
    _day = d; // Midnight: a new day begins.
    _changed();
  }

  void _changed() {
    _todayPlan = rules.planFor(_day, activities, occurrences);
    streakDays = rules.computeStreak(today: _day, activities: activities, occurrences: occurrences);
    notifyListeners();
  }

  // ---- Actions ----

  /// Logs water now; returns the entry id so it can be undone. A hydration
  /// item in your plan around this time is ticked off automatically.
  Future<String> addWater(int ml) async {
    final id = await water.add(ml);
    final now = _clock.now;
    final nowMin = now.hour * 60 + now.minute;
    final due = _todayPlan
        .where((p) =>
            p.activity.category == KCategory.water &&
            !p.isDone &&
            nowMin >= p.startMin - 30 &&
            nowMin <= p.endMin + 180)
        .toList()
      ..sort((a, b) => (a.startMin - nowMin).abs().compareTo((b.startMin - nowMin).abs()));
    if (due.isNotEmpty) await markDone(itemOf(due.first));
    return id;
  }

  Future<void> removeWater(String id) => water.remove(id);

  /// The meal slot for something eaten now: after a workout, a planned meal
  /// around now, or the time of day.
  String guessSlotNow() {
    final now = _clock.now;
    final nowMin = now.hour * 60 + now.minute;
    final workoutEnds = [
      for (final p in _todayPlan)
        if (p.activity.category == KCategory.workout && (p.isDone || p.endMin <= nowMin)) p.endMin,
    ];
    return guessSlot(
      nowMin,
      wakeMin: wakeMin,
      lastLoggedMin: meals.lastLoggedToday,
      workoutEndMin: workoutEnds.isEmpty ? null : workoutEnds.reduce((a, b) => a > b ? a : b),
      plannedMeals: [
        for (final p in _todayPlan)
          if (p.activity.category == KCategory.meal) (p.activity.title, p.startMin),
      ],
    );
  }

  /// Logs a meal now; returns the entry id so it can be undone. The meal in
  /// your plan with the same name, or the one due around now, is ticked off.
  Future<String> addMeal(MealValues v) async {
    final id = await meals.add(v);
    final now = _clock.now;
    final nowMin = now.hour * 60 + now.minute;
    final slot = v.slot.toLowerCase();
    bool named(PlannedItem p) => p.activity.title.toLowerCase() == slot;
    final due = _todayPlan
        .where((p) =>
            p.activity.category == KCategory.meal &&
            !p.isDone &&
            ((named(p) && nowMin >= p.startMin - 90) || (nowMin >= p.startMin - 45 && nowMin <= p.endMin + 120)))
        .toList()
      ..sort((a, b) {
        if (named(a) != named(b)) return named(a) ? -1 : 1;
        return (a.startMin - nowMin).abs().compareTo((b.startMin - nowMin).abs());
      });
    if (due.isNotEmpty) await markDone(itemOf(due.first));
    return id;
  }

  Future<void> removeMeal(String id) => meals.remove(id);

  PlannedItem? _planned(TimelineItem item) =>
      _todayPlan.where((p) => p.activity.id == item.id).firstOrNull;

  /// A start time moved within today, kept when marking done or missed.
  int? _movedStart(TimelineItem item) => _planned(item)?.occurrence?.startMin;

  Future<void> toggleDone(TimelineItem item) async {
    final p = _planned(item);
    if (p == null) return;
    if (p.isDone) {
      final moved = p.occurrence?.startMin;
      if (moved != null) {
        await schedule.setOutcome(item.id, todayKey, status: OccurrenceStatus.pending, startMin: moved);
      } else {
        await schedule.clearOutcome(item.id, todayKey);
      }
    } else {
      await markDone(item);
    }
  }

  Future<void> markDone(TimelineItem item) => schedule.setOutcome(item.id, todayKey,
      status: OccurrenceStatus.done, startMin: _movedStart(item));

  Future<void> markMissed(TimelineItem item) => schedule.setOutcome(item.id, todayKey,
      status: OccurrenceStatus.missed, startMin: _movedStart(item));

  /// Undo any outcome or time change for today.
  Future<void> resetToday(TimelineItem item) => schedule.clearOutcome(item.id, todayKey);

  /// Today's recorded outcome for an activity, if any (used for undo).
  OccurrenceRow? outcomeToday(String activityId) =>
      _todayPlan.where((p) => p.activity.id == activityId).firstOrNull?.occurrence;

  /// Puts back an outcome captured with [outcomeToday].
  Future<void> restoreOutcome(String activityId, OccurrenceRow? previous) => previous == null
      ? schedule.clearOutcome(activityId, todayKey)
      : schedule.setOutcome(activityId, todayKey,
          status: previous.status, startMin: previous.startMin, movedToDay: previous.movedToDay);

  /// Moves the item to [startMin] later today.
  Future<void> reschedule(TimelineItem item, int startMin) => schedule.setOutcome(item.id, todayKey,
      status: OccurrenceStatus.pending, startMin: startMin);

  /// Moves today's item to another day as a one-time activity.
  Future<void> moveToDay(TimelineItem item, DateTime day, int startMin) async {
    final a = activityById(item.id);
    if (a == null) return;
    await schedule.moveToDay(a, todayKey, dateKey(day), startMin);
  }

  Future<String> addActivity(ActivitiesCompanion a) => schedule.add(a);

  Future<void> updateActivity(String id, ActivitiesCompanion changes) => schedule.update(id, changes);

  Future<void> deleteActivity(String id) => schedule.delete(id);

  /// Fills an empty schedule with a routine built from your rhythm.
  Future<void> addStarterRoutine({
    required int wakeMin,
    required int sleepMin,
    required ActivityLevel activity,
  }) =>
      schedule.addAll(rules.starterRoutine(wakeMin: wakeMin, sleepMin: sleepMin, activity: activity));

  /// First free 15-minute-aligned slot today after [fromMin].
  int? findFreeSlot(int fromMin, int durationMin, {String? excludeId}) => rules.findFreeSlot(
        [
          for (final p in _todayPlan)
            if (p.activity.id != excludeId) (p.startMin, p.endMin),
        ],
        fromMin,
        durationMin,
        dayEndMin: dayEndMin,
      );

  // ---- Snapshot ----

  static ItemStatus statusOf(PlannedItem p, int nowMin) {
    switch (p.occurrence?.status) {
      case OccurrenceStatus.done:
        return ItemStatus.done;
      case OccurrenceStatus.missed:
        return ItemStatus.missed;
      default:
        if (nowMin < p.startMin) return ItemStatus.upcoming;
        if (nowMin < p.endMin) return ItemStatus.now;
        return ItemStatus.missed; // Its time passed and it was not done.
    }
  }

  static TimelineItem itemOf(PlannedItem p, {int proteinG = 0}) {
    final a = p.activity;
    final moved = p.occurrence?.startMin;
    return TimelineItem(
      id: a.id,
      title: a.title,
      subtitle: a.note,
      startMin: p.startMin,
      durationMin: a.durationMin,
      category: a.category,
      icon: activityIcons[a.iconKey],
      proteinG: proteinG,
      movedFrom: moved != null && moved != a.startMin ? a.startMin : null,
    );
  }

  TodaySnapshot snapshot(
    DateTime now, {
    int waterTargetMl = 3000,
    int proteinTargetG = 140,
    int trainingBonusMl = 0,
    SkyInfo? sky,
    DrinkWindow window = DrinkWindow.standard,
  }) {
    final nowMin = now.hour * 60 + now.minute;
    final views = [
      for (final p in _todayPlan)
        ItemView(
          itemOf(p, proteinG: p.activity.category == KCategory.meal ? meals.proteinInSlot(p.activity.title) : 0),
          statusOf(p, nowMin),
        ),
    ];

    TodaySnapshot build(List<Nudge> nudges) => TodaySnapshot(
          nowMin: nowMin,
          items: views,
          waterMl: waterTodayMl,
          waterTargetMl: waterTargetMl,
          proteinG: meals.todayProteinG,
          proteinTargetG: proteinTargetG,
          proteinTracked: meals.isTracking,
          streakDays: streakDays,
          nudges: nudges,
        );
    return build(_nudges(build(const []), now, trainingBonusMl, sky, window));
  }

  /// Rules that turn today's numbers, the schedule and the sun into suggestions.
  List<Nudge> _nudges(TodaySnapshot s, DateTime now, int trainingBonusMl, SkyInfo? sky, DrinkWindow window) {
    final out = <Nudge>[];
    final waterTargetMl = s.waterTargetMl;

    if (sky != null) {
      if (now.isAfter(sky.sunrise) && now.difference(sky.sunrise).inMinutes < 150) {
        out.add(const Nudge(
          icon: Icons.wb_sunny_rounded,
          color: Color(0xFFFFB547),
          title: 'Catch some morning light',
          body: '10 minutes of daylight now helps you sleep better tonight.',
        ));
      } else if (now.isAfter(sky.goldenHour) && now.isBefore(sky.sunset)) {
        out.add(Nudge(
          icon: Icons.wb_twilight,
          color: const Color(0xFFFFB547),
          title: 'Golden hour now',
          body: 'Sunset at ${fmtTime(sky.sunset)}. Step outside for a few minutes.',
        ));
      } else if (now.isBefore(sky.goldenHour) && sky.goldenHour.difference(now).inMinutes < 180) {
        out.add(Nudge(
          icon: Icons.wb_twilight,
          color: const Color(0xFFFFB547),
          title: 'Golden hour at ${fmtTime(sky.goldenHour)}',
          body: 'A great window for a walk or a calm stretch outside.',
        ));
      }
    }

    if (trainingBonusMl > 0 && s.waterMl < waterTargetMl) {
      out.add(Nudge(
        icon: Icons.bolt_rounded,
        color: KColors.water,
        title: 'Training day: +${fmtMl(trainingBonusMl)} water',
        body: 'Your target rose to ${fmtLitres(waterTargetMl)} automatically for your workout.',
      ));
    }

    final missed = s.items.where((v) => v.status == ItemStatus.missed).toList();
    if (missed.isNotEmpty) {
      final m = missed.last.item;
      final slot = findFreeSlot(s.nowMin, m.durationMin, excludeId: m.id);
      out.add(Nudge(
        icon: Icons.update_rounded,
        color: KColors.danger,
        title: missed.length == 1 ? 'Missed: ${m.title}' : '${missed.length} missed · ${m.title}',
        body: slot == null
            ? 'No free slot left today. Move it to tomorrow from the timeline.'
            : 'You have a free slot at ${fmtMinutes(slot)}. Move it there?',
        actionLabel: slot == null ? null : 'Move',
        onAction: slot == null ? null : () => reschedule(m, slot),
      ));
    }

    out.addAll(_proteinNudges(s, now));

    // Water pace runs from waking up to two hours before bed.
    final sip = water.usual;
    final pace = paceAt(s.nowMin, s.waterMl, waterTargetMl, window);
    final nextSip = nextSipAt(s.nowMin, s.waterMl, waterTargetMl, window, sip);
    out.add(switch (pace.state) {
      PaceState.reached => const Nudge(
          icon: Icons.water_drop_rounded,
          color: KColors.water,
          title: 'Hydration goal reached',
          body: 'Nicely done. Sip as you need from here.',
        ),
      PaceState.behind => Nudge(
          icon: Icons.water_drop_rounded,
          color: KColors.water,
          title: '${fmtMl(-pace.deltaMl)} behind on water',
          body: 'Have ${fmtMl(sip)} now to get back on pace.',
          actionLabel: '+${fmtMl(sip)}',
          onAction: () => addWater(sip),
        ),
      _ when window.place(s.nowMin) >= window.endMin => Nudge(
          icon: Icons.nights_stay_rounded,
          color: KColors.water,
          title: '${fmtMl(waterTargetMl - s.waterMl)} short today',
          body: 'Small sips only this close to bed. Start tomorrow with a big glass.',
        ),
      _ => Nudge(
          icon: Icons.water_drop_rounded,
          color: KColors.water,
          title: pace.state == PaceState.ahead ? 'Ahead on water' : 'Hydration on pace',
          body: nextSip == null
              ? '${fmtMl(s.waterMl)} of ${fmtLitres(waterTargetMl)} so far.'
              : '${fmtMl(s.waterMl)} so far. Next ${fmtMl(sip)} around ${fmtMinutes(nextSip)}.',
        ),
    });

    final w = s.workout;
    if (w != null) {
      out.add(switch (w.status) {
        ItemStatus.upcoming => Nudge(
            icon: Icons.fitness_center_rounded,
            color: KColors.workout,
            title: '${w.item.title} at ${fmtMinutes(w.item.startMin)}',
            body: 'Eat some carbs 1–2 h before and keep water close.',
          ),
        ItemStatus.now => const Nudge(
            icon: Icons.fitness_center_rounded,
            color: KColors.workout,
            title: 'Workout in progress',
            body: 'Tick it off when you finish. You have got this.',
          ),
        ItemStatus.done => const Nudge(
            icon: Icons.fitness_center_rounded,
            color: KColors.workout,
            title: 'Workout done',
            body: 'Have a protein-rich meal within the hour.',
          ),
        ItemStatus.missed => const Nudge(
            icon: Icons.fitness_center_rounded,
            color: KColors.workout,
            title: 'Workout missed',
            body: 'Tap it in the timeline to move it to tomorrow.',
          ),
      });
    }

    if (s.total > 0) {
      out.add(s.streakDays > 0
          ? Nudge(
              icon: Icons.local_fire_department_rounded,
              color: KColors.streak,
              title: '${s.streakDays}-day streak',
              body: 'Finish 80% of today to keep it going.',
            )
          : const Nudge(
              icon: Icons.local_fire_department_rounded,
              color: KColors.streak,
              title: 'Start a streak today',
              body: 'Finish 80% of your plan and day one is yours.',
            ));
    }
    return out;
  }

  /// Protein: what to aim for at the next meal, a gap to close in the evening
  /// (with one of your own go-to meals to log in one tap), or a target hit.
  List<Nudge> _proteinNudges(TodaySnapshot s, DateTime now) {
    final planned = s.items.where((v) => v.item.category == KCategory.meal).toList();
    final upcoming = s.upcomingMeals;
    final nextMeal = upcoming.firstOrNull?.item;
    if (!s.proteinTracked) {
      if (planned.isEmpty || nextMeal == null) return const [];
      final aim = (s.proteinTargetG / planned.length).round();
      return [
        Nudge(
          icon: Icons.restaurant_rounded,
          color: KColors.protein,
          title: 'About $aim g protein per meal',
          body: '${s.proteinTargetG} g over ${planned.length} meals. Next: '
              '${nextMeal.title.toLowerCase()} at ${fmtMinutes(nextMeal.startMin)}.',
        ),
      ];
    }
    final left = s.proteinLeft;
    if (left <= 0) {
      return [
        Nudge(
          icon: Icons.emoji_events_rounded,
          color: KColors.protein,
          title: 'Protein target hit',
          body: '${s.proteinG} g of ${s.proteinTargetG} g today. Nicely fuelled.',
        ),
      ];
    }
    if (nextMeal != null) {
      final aim = (left / upcoming.length).round();
      return [
        Nudge(
          icon: Icons.restaurant_rounded,
          color: KColors.protein,
          title: 'Aim for ~$aim g protein at ${nextMeal.title.toLowerCase()}',
          body: '${s.proteinG} g so far, $left g to go'
              '${upcoming.length > 1 ? ' over ${upcoming.length} meals' : ''}.',
        ),
      ];
    }
    // No meal left in the plan: in the evening, offer your own go-to meal.
    if (s.nowMin < 17 * 60 || left < 15) return const [];
    final slot = guessSlotNow();
    final pick = bestForGap(meals.suggestions(count: 30), left);
    return [
      Nudge(
        icon: Icons.restaurant_rounded,
        color: KColors.protein,
        title: '$left g protein to go today',
        body: pick == null
            ? 'A protein-rich ${slot.toLowerCase()} closes the gap. Log it from Fuel.'
            : 'Your go-to: ${pick.values.description} (${pick.values.proteinG} g).',
        actionLabel: pick == null ? null : 'Log it',
        onAction: pick == null ? null : () => addMeal(pick.values.withSlot(slot)),
      ),
    ];
  }

  @override
  void dispose() {
    _clock.minutes.removeListener(_onMinute);
    _activitySub.cancel();
    _occurrenceSub.cancel();
    water.removeListener(notifyListeners);
    meals.removeListener(notifyListeners);
    super.dispose();
  }
}

class TodayScope extends InheritedNotifier<TodayController> {
  const TodayScope({super.key, required TodayController controller, required super.child})
      : super(notifier: controller);

  /// Returns the controller without rebuilding on changes; listen explicitly.
  static TodayController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TodayScope>()!.notifier!;
}
