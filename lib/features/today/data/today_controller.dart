import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/time/ojas_clock.dart';
import '../../../data/db/database.dart';
import '../../../data/repositories.dart';
import '../../../domain/hydration.dart';
import '../../../domain/nutrition.dart';
import '../../../domain/prep.dart';
import '../../../domain/prep_types.dart';
import '../../../domain/profile_enums.dart';
import '../../../domain/schedule.dart' as rules;
import '../../../domain/schedule.dart' show PlannedItem;
import '../../../domain/schedule_types.dart';
import '../../../domain/training.dart';
import '../../meals/meal_controller.dart';
import '../../prep/prep_controller.dart';
import '../../train/training_controller.dart';
import '../../water/water_controller.dart';
import 'today_models.dart';

/// Live schedule, outcomes, water, meals and workouts for today, from the local database.
///
/// Also serves other days (the Plan tab and tomorrow's preview), and turns
/// today's numbers, the schedule and the sun into nudges.
class TodayController extends ChangeNotifier {
  TodayController(OjasDatabase db, this._clock, this.water, this.meals, this.training, this.prep)
      : schedule = ScheduleRepository(db) {
    _day = dayOf(_clock.minutes.value);
    _activitySub = schedule.watchActivities().listen((rows) {
      activities = rows;
      _activitiesLoaded = true;
      _changed();
    });
    // Enough history for streaks and a year of Progress; future days are always included.
    final since = dateKey(_day.subtract(const Duration(days: historyDays)));
    _occurrenceSub = schedule.watchOccurrences(since).listen((rows) {
      occurrences = rows;
      _occurrencesLoaded = true;
      _changed();
    });
    water.addListener(notifyListeners);
    meals.addListener(notifyListeners);
    training.addListener(notifyListeners);
    prep.addListener(notifyListeners);
    _clock.minutes.addListener(_onMinute);
  }

  final OjasClock _clock;
  final ScheduleRepository schedule;
  final WaterController water;
  final MealController meals;
  final TrainingController training;
  final PrepController prep;

  /// How far back activity outcomes are loaded: older days aren't known.
  static const historyDays = 400;

  /// Opens the live focus block, or a sheet to start one; set by the app.
  void Function(BuildContext context)? openFocus;

  /// Opens today's revision; set by the app.
  void Function(BuildContext context)? openRevision;

  /// Opens a workout (starting it if needed) for a planned activity; set by
  /// the app so nudges can open the workout screen.
  void Function(BuildContext context, String? activityId)? openWorkout;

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

  /// Study blocks in today's plan, in time order.
  List<PlannedItem> get studyPlan => [for (final p in _todayPlan) if (isStudyActivity(p.activity)) p];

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
    final due = rules.dueWaterItem(_todayPlan, now.hour * 60 + now.minute);
    if (due != null) await markDone(itemOf(due));
    return id;
  }

  Future<void> removeWater(String id) => water.remove(id);

  /// The meal slot for something eaten now: after a workout, a planned meal
  /// around now, or the time of day.
  String guessSlotNow() {
    final now = _clock.now;
    final nowMin = now.hour * 60 + now.minute;
    // Planned workouts count once their time has passed (one ticked off
    // early has no time to go by); logged sessions by when they ended.
    final workoutEnds = [
      for (final p in _todayPlan)
        if (p.activity.category == KCategory.workout && p.endMin <= nowMin) p.endMin,
      for (final s in training.finishedOn(_day)) s.endedAt!.hour * 60 + s.endedAt!.minute,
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

  /// Starts a workout now: the plan scheduled by [activityId], another
  /// [plan], or an empty workout. Returns the session id (the live one if a
  /// workout is already in progress).
  Future<String> startWorkout({String? activityId, WorkoutPlanRow? plan}) {
    final p = plan ?? (activityId == null ? null : training.planForActivity(activityId));
    var link = activityId;
    final own = p?.activityId;
    if (link == null && own != null && _todayPlan.any((x) => x.activity.id == own)) link = own;
    return training.start(plan: p, activityId: link, title: p?.name ?? activityById(activityId ?? '')?.title);
  }

  /// Ends a workout and ticks off the workout in today's plan it belongs to:
  /// its own, the same plan, or the one closest in time.
  Future<void> finishWorkout(String sessionId) async {
    final s = training.sessionById(sessionId);
    await training.finish(sessionId);
    if (s == null || s.day != todayKey) return;
    final open = _todayPlan.where((p) => p.activity.category == KCategory.workout && !p.isDone).toList();
    if (open.isEmpty) return;
    final startMin = s.startedAt.hour * 60 + s.startedAt.minute;
    int rank(PlannedItem p) => p.activity.id == s.activityId
        ? 0
        : s.planId != null && training.planForActivity(p.activity.id)?.id == s.planId
            ? 1
            : 2;
    open.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : (a.startMin - startMin).abs().compareTo((b.startMin - startMin).abs());
    });
    await markDone(itemOf(open.first));
  }

  /// Ends the live focus block and ticks off the study blocks it fills.
  /// Returns the minutes logged.
  Future<int> finishFocus() async {
    final m = await prep.finishFocus();
    await _until(prep, () => prep.live == null);
    await syncStudy();
    return m;
  }

  /// Logs study done away from the timer.
  Future<String> logStudy({required DateTime day, required int minutes, PrepLessonRow? lesson, FocusMode mode = FocusMode.learn}) async {
    final id = await prep.logTime(day: day, minutes: minutes, lesson: lesson, mode: mode);
    await _until(prep, () => prep.focus.any((f) => f.id == id));
    await syncStudy();
    return id;
  }

  /// Ticks off today's study blocks in order once the minutes studied
  /// today fill them (most of each block is enough).
  Future<void> syncStudy() async {
    final minutes = prep.minutesToday();
    var need = 0;
    for (final p in studyPlan) {
      need += p.activity.durationMin;
      if (minutes < (need * 0.85).round()) break;
      if (!p.isDone) await markDone(itemOf(p));
    }
  }

  /// Waits (briefly) until a controller's stream has caught up.
  static Future<void> _until(Listenable l, bool Function() test) async {
    if (test()) return;
    final done = Completer<void>();
    void check() {
      if (test() && !done.isCompleted) done.complete();
    }

    l.addListener(check);
    await done.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    l.removeListener(check);
  }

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

  /// Adds [activities] (their ids set) in one go. Those whose ids are in
  /// [later] start after [day] ("yyyy-mm-dd", today unless given), as their
  /// time that day has passed: they don't show as missed there.
  Future<void> addActivities(List<ActivitiesCompanion> activities, {Set<String> later = const {}, String? day}) =>
      schedule.addAllSkipping(activities, day: day ?? todayKey, skip: later);

  /// Takes back activities added in one go: [ids] go at one time, with
  /// what was recorded for them.
  Future<void> deleteActivities(List<String> ids) => schedule.deleteAll(ids);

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

  static TimelineItem itemOf(PlannedItem p, {int proteinG = 0, String? hint}) {
    final a = p.activity;
    final moved = p.occurrence?.startMin;
    return TimelineItem(
      id: a.id,
      title: a.title,
      subtitle: a.note ?? hint,
      startMin: p.startMin,
      durationMin: a.durationMin,
      category: a.category,
      icon: activityIcons[a.iconKey],
      iconKey: a.iconKey,
      proteinG: proteinG,
      movedFrom: moved != null && moved != a.startMin ? a.startMin : null,
    );
  }

  TodaySnapshot snapshot(
    DateTime now, {
    int waterTargetMl = 3000,
    int proteinTargetG = 140,
    int trainingBonusMl = 0,
    int studyTargetMin = 90,
    SkyInfo? sky,
    DrinkWindow window = DrinkWindow.standard,
  }) {
    final nowMin = now.hour * 60 + now.minute;
    // Study blocks say what is next, and show as live while you focus.
    final study = studyPlan;
    final studyIds = {for (final p in study) p.activity.id};
    final next = prep.nextUp;
    final studyHint = next == null ? null : 'Next: ${next.title}';
    final focusing = prep.live != null && prep.live!.day == todayKey;
    final studyLiveId = !focusing
        ? null
        : study
            .where((p) => !p.isDone && nowMin >= p.startMin && nowMin < p.endMin)
            .followedBy(study.where((p) => !p.isDone))
            .firstOrNull
            ?.activity
            .id;
    // A workout in progress shows as live on its planned item.
    final live = training.active;
    final liveId = live == null
        ? null
        : _todayPlan
            .where((p) => p.activity.id == live.activityId)
            .followedBy(_todayPlan.where((p) => p.activity.category == KCategory.workout && !p.isDone))
            .firstOrNull
            ?.activity
            .id;
    final views = [
      for (final p in _todayPlan)
        ItemView(
          itemOf(
            p,
            proteinG: p.activity.category == KCategory.meal ? meals.proteinInSlot(p.activity.title) : 0,
            hint: studyIds.contains(p.activity.id) ? studyHint : null,
          ),
          (p.activity.id == liveId || p.activity.id == studyLiveId) && !p.isDone ? ItemStatus.now : statusOf(p, nowMin),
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
          trainedToday: training.finishedOn(_day).isNotEmpty,
          studyMin: prep.minutesToday(now: now),
          studyTargetMin: studyTargetMin,
          studyIds: studyIds,
          hasTracks: prep.tracks.isNotEmpty,
          streakDays: streakDays,
          nudges: nudges,
        );
    return build(_nudges(build(const []), now, trainingBonusMl, sky, window));
  }

  // Outcomes by day, rebuilt when the outcomes change, so a year of history
  // doesn't scan every outcome for every day.
  List<OccurrenceRow>? _indexed;
  Map<String, List<OccurrenceRow>> _byDay = const {};
  List<OccurrenceRow> _outcomesOn(DateTime day) {
    if (!identical(_indexed, occurrences)) {
      final m = <String, List<OccurrenceRow>>{};
      for (final o in occurrences) {
        (m[o.day] ??= []).add(o);
      }
      _byDay = m;
      _indexed = occurrences;
    }
    return _byDay[dateKey(day)] ?? const [];
  }

  /// Planned workout minutes on [day], for its water target.
  int workoutMinutesOn(DateTime day) => rules
      .planFor(day, activities, _outcomesOn(day), onlyExisting: true)
      .where((p) => p.activity.category == KCategory.workout)
      .fold(0, (sum, p) => sum + p.activity.durationMin);

  /// A finished day the way the Day Score saw it at its end: each planned
  /// item done or missed, with that day's water, protein, training and study.
  TodaySnapshot dayOn(
    DateTime day, {
    required int waterTargetMl,
    required int proteinTargetG,
    required int studyTargetMin,
    required bool proteinTracked,
  }) {
    final plan = rules.planFor(day, activities, _outcomesOn(day), onlyExisting: true);
    return TodaySnapshot(
      nowMin: 24 * 60,
      items: [for (final p in plan) ItemView(itemOf(p), p.isDone ? ItemStatus.done : ItemStatus.missed)],
      waterMl: water.totalOn(day),
      waterTargetMl: waterTargetMl,
      proteinG: meals.on(day).proteinG,
      proteinTargetG: proteinTargetG,
      proteinTracked: proteinTracked,
      trainedToday: training.finishedOn(day).isNotEmpty,
      studyMin: prep.minutesOn(day),
      studyTargetMin: studyTargetMin,
      studyIds: {for (final p in plan) if (isStudyActivity(p.activity)) p.activity.id},
      hasTracks: prep.tracks.isNotEmpty,
      streakDays: 0,
      nudges: const [],
    );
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

    // A workout in progress or due now goes first.
    final workout = _workoutNudges(s, now);
    if (training.active != null || s.workout?.status == ItemStatus.now) {
      out.insertAll(0, workout);
    } else {
      out.addAll(workout);
    }

    // So does focus time running now, or a study block due now.
    final study = _studyNudges(s, now);
    if (prep.live != null || s.studyItems.any((v) => v.status == ItemStatus.now)) {
      out.insertAll(0, study);
    } else {
      out.addAll(study);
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

  /// Workouts: a live one to resume, today's to start (with what is ready to
  /// go up), or a finished one with its numbers and a post-workout meal.
  List<Nudge> _workoutNudges(TodaySnapshot s, DateTime now) {
    const icon = Icons.fitness_center_rounded, color = KColors.workout;
    final open = openWorkout;
    void Function(BuildContext)? opener(String? activityId) => open == null ? null : (ctx) => open(ctx, activityId);

    final live = training.active;
    if (live != null) {
      final sets = training.setsOf(live.id);
      final done = sets.where((x) => x.done).length;
      return [
        Nudge(
          icon: icon,
          color: color,
          title: '${live.title} in progress',
          body: '$done of ${sets.length} sets done · started ${fmtTime(live.startedAt)}.',
          actionLabel: 'Resume',
          onOpen: opener(live.activityId),
        ),
      ];
    }

    final finished = training.finishedOn(_day).lastOrNull;
    if (finished != null) {
      final sum = training.summaryOf(finished);
      final stats = [
        fmtDuration(sum.duration),
        if (sum.volume > 0) '${fmtVolume(sum.volume)} moved',
        if (sum.records.isNotEmpty) '${sum.records.length} PR${sum.records.length == 1 ? '' : 's'}',
      ].join(' · ');
      // Refuel within two hours, unless a meal was logged since.
      final end = finished.endedAt!;
      final ateSince = meals.logsOn(_day).any((m) => !m.loggedAt.isBefore(end));
      final soon = now.difference(end).inMinutes < 120;
      final pick = !soon || ateSince ? null : meals.suggestions(slot: 'Post-workout', count: 1).firstOrNull;
      return [
        Nudge(
          icon: Icons.emoji_events_rounded,
          color: color,
          title: '${finished.title} done',
          body: pick == null
              ? '$stats.${soon && !ateSince ? ' Have a protein-rich meal within the hour.' : ''}'
              : '$stats. Refuel: ${pick.values.description} (${pick.values.proteinG} g).',
          actionLabel: pick == null ? null : 'Log it',
          onAction: pick == null ? null : () => addMeal(pick.values.withSlot('Post-workout')),
        ),
      ];
    }

    final w = s.workout;
    if (w == null) return const [];
    final plan = training.planForActivity(w.item.id);
    final exercises = plan == null ? const [] : training.exercisesOf(plan.id);
    final ready = [
      for (final e in exercises)
        if (training.progressionFor(e.name, e.kind, target: e, before: now).up) e,
    ];
    final first = exercises.firstOrNull;
    final firstUp = first == null ? null : training.progressionFor(first.name, first.kind, target: first, before: now);
    return [
      switch (w.status) {
        ItemStatus.upcoming => Nudge(
            icon: icon,
            color: color,
            title: '${w.item.title} at ${fmtMinutes(w.item.startMin)}',
            body: plan == null || exercises.isEmpty
                ? 'Eat some carbs 1–2 h before and keep water close.'
                : '${exercises.length} exercises, about ${estimateMinutes(training.draftsOf(plan.id))} min'
                    '${ready.isEmpty ? '' : '. ${ready.length} ready to go up'}. Have some carbs 1–2 h before.',
            actionLabel: w.item.startMin - s.nowMin <= 30 ? 'Start' : null,
            onOpen: w.item.startMin - s.nowMin <= 30 ? opener(w.item.id) : null,
          ),
        ItemStatus.now => Nudge(
            icon: icon,
            color: color,
            title: 'Time for ${w.item.title}',
            body: first == null
                ? 'Start it to log your sets, with a rest timer between them.'
                : 'First up: ${first.name}, ${first.sets} × ${firstUp!.target.describe(first.kind)}.',
            actionLabel: 'Start',
            onOpen: opener(w.item.id),
          ),
        ItemStatus.done => const Nudge(
            icon: icon,
            color: color,
            title: 'Workout done',
            body: 'Have a protein-rich meal within the hour.',
          ),
        ItemStatus.missed => Nudge(
            icon: icon,
            color: color,
            title: 'Workout missed',
            body: 'Train now, or move it to tomorrow from the timeline.',
            actionLabel: 'Start',
            onOpen: opener(w.item.id),
          ),
      },
    ];
  }

  /// Study: the focus block running, today's study block, revisions due,
  /// and the daily target.
  List<Nudge> _studyNudges(TodaySnapshot s, DateTime now) {
    const icon = Icons.school_rounded, color = KColors.study;
    final focus = openFocus, revise = openRevision;
    final live = prep.live;
    if (live != null) {
      final left = prep.secondsLeft(now);
      final lesson = prep.lessonById(live.lessonId);
      return [
        Nudge(
          icon: Icons.timer_rounded,
          color: color,
          title: prep.paused
              ? 'Focus paused'
              : left > 0
                  ? 'Focus · ${fmtMins((left / 60).ceil())} left'
                  : 'Focus block is up',
          body: '${lesson?.title ?? 'Study'} · ${live.mode.label}. ${fmtMins(s.studyMin)} today.',
          actionLabel: 'Open',
          onOpen: focus,
        ),
      ];
    }
    if (prep.tracks.isEmpty) return const [];
    final out = <Nudge>[];
    final next = prep.nextUp;
    final what = next == null
        ? 'Pick a track in Prep.'
        : 'Next: ${next.title}${switch (pendingLabel(next.kind, next.ticks)) { null => '', final p => ' ($p)' }}.';
    final due = prep.dueLessons;
    final reached = s.studyTargetMin > 0 && s.studyMin >= s.studyTargetMin;
    final block = s.studyItems.where((v) => v.status != ItemStatus.done).firstOrNull;
    if (reached) {
      out.add(Nudge(
        icon: Icons.emoji_events_rounded,
        color: color,
        title: 'Study target reached',
        body: '${fmtMins(s.studyMin)} today${prep.streak > 1 ? ' · ${prep.streak}-day streak' : ''}. Nicely done.',
      ));
    } else if (block != null) {
      final b = block.item;
      final soon = b.startMin - s.nowMin <= 30;
      out.add(switch (block.status) {
        ItemStatus.now => Nudge(icon: icon, color: color, title: 'Study time', body: what, actionLabel: 'Start', onOpen: focus),
        ItemStatus.missed => Nudge(
            icon: icon,
            color: color,
            title: s.studyMin > 0 ? '${fmtMins(s.studyMin)} studied today' : 'Study block missed',
            body: 'Even 25 minutes now keeps the streak going. $what',
            actionLabel: 'Start',
            onOpen: focus,
          ),
        _ => Nudge(
            icon: icon,
            color: color,
            title: '${b.title} at ${fmtMinutes(b.startMin)}',
            body: what,
            actionLabel: soon ? 'Start' : null,
            onOpen: soon ? focus : null,
          ),
      });
    } else if (s.studyMin == 0 && s.nowMin >= 17 * 60 && s.nowMin < 22 * 60) {
      out.add(Nudge(
        icon: icon,
        color: color,
        title: 'No study yet today',
        body: '$what A 25-minute block counts.',
        actionLabel: 'Start',
        onOpen: focus,
      ));
    }
    if (due.isNotEmpty) {
      out.add(Nudge(
        icon: Icons.replay_rounded,
        color: color,
        title: due.length == 1 ? 'Revise ${due.first.title}' : '${due.length} lessons to revise',
        body: 'About ${fmtMins(prep.revisionMinutes(due))}. Recall now is what makes it stick.',
        actionLabel: revise == null ? null : 'Revise',
        onOpen: revise,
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
    training.removeListener(notifyListeners);
    prep.removeListener(notifyListeners);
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
