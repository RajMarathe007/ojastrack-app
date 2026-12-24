import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../data/repositories.dart';
import '../../domain/exercise_book.dart';
import '../../domain/schedule_types.dart';
import '../../domain/training.dart';
import '../../domain/training_types.dart';

/// One exercise inside a session, with its sets in order.
class SessionExercise {
  const SessionExercise(this.position, this.name, this.kind, this.sets);

  final int position;
  final String name;
  final ExerciseKind kind;
  final List<SetLogRow> sets;

  int get doneCount => sets.where((s) => s.done).length;
  bool get isDone => sets.isNotEmpty && doneCount == sets.length;
}

/// A finished session with its totals.
class SessionSummary {
  const SessionSummary({
    required this.session,
    required this.sets,
    required this.records,
  });

  final SessionRow session;
  final List<SetLogRow> sets;
  final List<SetLogRow> records;

  Duration get duration => (session.endedAt ?? session.startedAt).difference(session.startedAt);
  int get setCount => sets.where((s) => s.done).length;
  double get volume => volumeOf(sets);
  int get exerciseCount => {for (final s in sets) if (s.done) exerciseKey(s.exercise)}.length;
}

/// Live workout plans, sessions and sets, plus the rest timer.
class TrainingController extends ChangeNotifier {
  TrainingController(OjasDatabase db, this._clock)
      : repo = TrainingRepository(db),
        schedule = ScheduleRepository(db) {
    _day = dayOf(_clock.minutes.value);
    _subs = [
      repo.watchPlans().listen((rows) {
        plans = rows;
        _loaded |= 1;
        notifyListeners();
      }),
      repo.watchPlanExercises().listen((rows) {
        _exercisesByPlan = {};
        for (final r in rows) {
          (_exercisesByPlan[r.planId] ??= []).add(r);
        }
        _loaded |= 2;
        notifyListeners();
      }),
      // All sessions and sets: records compare against your whole history.
      repo.watchSessions('0000-00-00').listen((rows) {
        sessions = rows;
        _loaded |= 4;
        _index();
      }),
      repo.watchSets().listen((rows) {
        _allSets = rows;
        _loaded |= 8;
        _index();
      }),
    ];
    _clock.minutes.addListener(_onMinute);
  }

  final OjasClock _clock;
  final TrainingRepository repo;
  final ScheduleRepository schedule;

  /// Where exercises are looked up: the library with your exercises from
  /// Masters once the app links them, the library alone until then.
  ExerciseBook Function() exerciseBook = _library;

  static ExerciseBook _library() => ExerciseBook.builtIn;

  late final List<StreamSubscription<Object?>> _subs;
  late DateTime _day;
  int _loaded = 0;

  List<WorkoutPlanRow> plans = const [];
  List<SessionRow> sessions = const [];
  List<SetLogRow> _allSets = const [];
  Map<String, List<PlanExerciseRow>> _exercisesByPlan = {};
  Map<String, List<SetLogRow>> _setsBySession = {};

  /// Finished sessions with each exercise's sets, oldest first, by exercise key.
  Map<String, List<(SessionRow, List<SetLogRow>)>> _history = {};

  bool get loaded => _loaded == 15;
  DateTime get today => _day;

  void _onMinute() {
    final d = dayOf(_clock.minutes.value);
    if (d == _day) return;
    _day = d;
    notifyListeners();
  }

  void _index() {
    final live = {for (final s in sessions) s.id};
    _setsBySession = {};
    for (final s in _allSets) {
      if (live.contains(s.sessionId)) (_setsBySession[s.sessionId] ??= []).add(s);
    }
    _history = {};
    for (final session in sessions) {
      if (session.endedAt == null) continue;
      final byExercise = <String, List<SetLogRow>>{};
      for (final s in _setsBySession[session.id] ?? const <SetLogRow>[]) {
        if (s.done) (byExercise[exerciseKey(s.exercise)] ??= []).add(s);
      }
      for (final e in byExercise.entries) {
        (_history[e.key] ??= []).add((session, e.value));
      }
    }
    notifyListeners();
  }

  // ---- Plans ----

  WorkoutPlanRow? planById(String? id) => id == null ? null : plans.where((p) => p.id == id).firstOrNull;

  /// The plan scheduled by this activity, if any.
  WorkoutPlanRow? planForActivity(String activityId) => plans.where((p) => p.activityId == activityId).firstOrNull;

  List<PlanExerciseRow> exercisesOf(String planId) => _exercisesByPlan[planId] ?? const [];

  List<ExerciseDraft> draftsOf(String planId) => [for (final e in exercisesOf(planId)) ExerciseDraft.ofRow(e)];

  Set<String> get linkedActivityIds => {for (final p in plans) if (p.activityId != null) p.activityId!};

  /// The editable form of a plan, with its schedule from [activity].
  PlanDraft draftOf(WorkoutPlanRow p, ActivityRow? activity) => PlanDraft(
        id: p.id,
        name: p.name,
        iconKey: p.iconKey ?? activity?.iconKey ?? 'gym',
        daysMask: activity != null && activity.repeat == RepeatKind.days && activity.deletedAt == null
            ? activity.daysMask
            : 0,
        startMin: activity?.startMin ?? 18 * 60,
        durationMin: activity?.durationMin ?? 60,
        activityId: activity?.deletedAt == null ? activity?.id : null,
        exercises: draftsOf(p.id),
      );

  /// Saves a plan and its schedule: days and time live on its activity in
  /// your plan, which is created, updated or removed to match. Workouts
  /// without exercises that share its days hand those days over.
  /// Returns the names of the workouts it took days from.
  Future<List<String>> savePlan(PlanDraft d, {required List<ActivityRow> activities}) async {
    final name = d.name.trim().isEmpty ? 'Workout' : d.name.trim();
    final linked = linkedActivityIds..remove(d.activityId);
    String? activityId = d.activityId;
    final own = activities.where((a) => a.id == activityId && a.deletedAt == null).firstOrNull;
    if (d.daysMask == 0) {
      if (own != null) await schedule.delete(own.id);
      activityId = null;
    } else {
      final values = ActivitiesCompanion(
        title: Value(name),
        category: const Value(KCategory.workout),
        iconKey: Value(d.iconKey),
        startMin: Value(d.startMin),
        durationMin: Value(d.durationMin),
        repeat: const Value(RepeatKind.days),
        daysMask: Value(d.daysMask),
        onceDay: const Value(null),
        active: const Value(true),
      );
      if (own != null) {
        await schedule.update(own.id, values);
      } else {
        activityId = await schedule.add(ActivitiesCompanion.insert(
          title: name,
          category: KCategory.workout,
          iconKey: Value(d.iconKey),
          startMin: d.startMin,
          durationMin: d.durationMin,
          repeat: RepeatKind.days,
          daysMask: Value(d.daysMask),
        ));
      }
    }
    final taken = takeOverDays(
      mask: d.daysMask,
      ownActivityId: activityId,
      activities: activities,
      linkedActivityIds: linked,
    );
    for (final (a, rest) in taken) {
      if (rest == 0) {
        await schedule.delete(a.id);
      } else {
        await schedule.update(a.id, ActivitiesCompanion(daysMask: Value(rest)));
      }
    }
    await repo.savePlan(
      id: d.id,
      name: name,
      activityId: activityId,
      iconKey: d.iconKey,
      position: d.id == null ? _endPosition : null,
      exercises: d.exercises,
    );
    return [for (final (a, _) in taken) a.title];
  }

  /// The position after the last of your workouts. Deleting one leaves a
  /// gap in the positions, so the count of workouts could land between two.
  int get _endPosition => plans.isEmpty ? 0 : plans.map((p) => p.position).reduce(math.max) + 1;

  /// Deletes a plan with its exercises, and its days in your schedule unless
  /// [keepSchedule], all at one time; returns that time for [restorePlan].
  Future<DateTime> deletePlan(WorkoutPlanRow p, {bool keepSchedule = false}) =>
      repo.deletePlan(p.id, activityId: keepSchedule ? null : p.activityId);

  /// Brings back a plan deleted at [at], with the exercises and the days in
  /// your schedule that went with it.
  Future<void> restorePlan(WorkoutPlanRow p, DateTime at) => repo.restorePlan(p.id, at, activityId: p.activityId);

  /// Moves [p] up (-1) or down (+1) in your list of workouts.
  Future<void> movePlan(WorkoutPlanRow p, int delta) async {
    final order = [...plans];
    final i = order.indexWhere((x) => x.id == p.id);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= order.length) return;
    order.insert(j, order.removeAt(i));
    await repo.setPlanPositions({
      for (final (k, x) in order.indexed)
        if (x.position != k) x.id: k,
    });
  }

  /// Copies [p] and its exercises into a new workout right after it, called
  /// "Push copy" for Push, with no days in your schedule. Returns its id.
  Future<String> duplicatePlan(WorkoutPlanRow p) => repo.transaction(() async {
        final order = [...plans];
        final i = order.indexWhere((x) => x.id == p.id);
        final at = i < 0 ? order.length : i + 1;
        final id = await repo.savePlan(
          name: copyName(p.name, {for (final x in order) x.name}),
          activityId: null,
          iconKey: p.iconKey,
          position: at,
          exercises: [
            for (final e in exercisesOf(p.id))
              ExerciseDraft(
                name: e.name,
                kind: e.kind,
                sets: e.sets,
                reps: e.reps,
                weightKg: e.weightKg,
                seconds: e.seconds,
                restSec: e.restSec,
              ),
          ],
        );
        await repo.setPlanPositions({
          for (final (k, x) in order.indexed)
            if (x.position != (k < at ? k : k + 1)) x.id: k < at ? k : k + 1,
        });
        return id;
      });

  /// "Push copy", or "Push copy 2" when that is taken by one of [names]; at
  /// most 40 letters, as a workout's name can be.
  static String copyName(String name, Set<String> names) {
    final taken = {for (final n in names) exerciseKey(n)};
    for (var n = 1;; n++) {
      final tail = n == 1 ? ' copy' : ' copy $n';
      final base = name.trim();
      final cut = base.length + tail.length > 40 ? base.substring(0, 40 - tail.length).trimRight() : base;
      final out = '$cut$tail';
      if (!taken.contains(exerciseKey(out))) return out;
    }
  }

  /// Sets up a whole training week. Workouts in your schedule without
  /// exercises are replaced; the new ones keep their time of day.
  Future<void> applySplit(SplitTemplate t, {required List<ActivityRow> activities}) async {
    final linked = linkedActivityIds;
    final generic = [
      for (final a in activities)
        if (a.deletedAt == null &&
            a.category == KCategory.workout &&
            a.repeat == RepeatKind.days &&
            !linked.contains(a.id))
          a,
    ];
    final startMin = generic.firstOrNull?.startMin ?? 18 * 60;
    final duration = math.max(generic.firstOrNull?.durationMin ?? 60, 45);
    for (final a in generic) {
      await schedule.delete(a.id);
    }
    // Read once: the list of workouts can change while they are saved.
    final end = _endPosition;
    for (final p in t.plans) {
      final activityId = await schedule.add(ActivitiesCompanion.insert(
        title: p.name,
        category: KCategory.workout,
        iconKey: const Value('gym'),
        startMin: startMin,
        durationMin: duration,
        repeat: RepeatKind.days,
        daysMask: Value(p.daysMask),
      ));
      await repo.savePlan(
        name: p.name,
        activityId: activityId,
        iconKey: 'gym',
        position: end + t.plans.indexOf(p),
        exercises: [for (final name in p.exercises) ExerciseDraft.forName(name, book: exerciseBook())],
      );
    }
  }

  // ---- History ----

  /// The live session, if a workout is in progress.
  SessionRow? get active => sessions.where((s) => s.endedAt == null).lastOrNull;

  SessionRow? sessionById(String id) => sessions.where((s) => s.id == id).firstOrNull;

  List<SetLogRow> setsOf(String sessionId) => _setsBySession[sessionId] ?? const [];

  /// Finished sessions, newest first.
  List<SessionRow> get finished => [for (final s in sessions.reversed) if (s.endedAt != null) s];

  List<SessionRow> finishedOn(DateTime day) {
    final key = dateKey(day);
    return [for (final s in sessions) if (s.endedAt != null && s.day == key) s];
  }

  /// When you last finished a session of [planId].
  DateTime? lastDone(String planId) =>
      sessions.where((s) => s.planId == planId && s.endedAt != null).lastOrNull?.startedAt;

  /// A session's exercises in order, each with its sets.
  List<SessionExercise> exercisesIn(String sessionId) {
    final byPos = <int, List<SetLogRow>>{};
    for (final s in setsOf(sessionId)) {
      (byPos[s.position] ??= []).add(s);
    }
    final positions = byPos.keys.toList()..sort();
    return [
      for (final p in positions)
        SessionExercise(p, byPos[p]!.first.exercise, byPos[p]!.first.kind,
            byPos[p]!..sort((a, b) => a.setIndex.compareTo(b.setIndex))),
    ];
  }

  /// Finished sessions that included [exercise], oldest first.
  List<(SessionRow, List<SetLogRow>)> historyOf(String exercise) => _history[exerciseKey(exercise)] ?? const [];

  /// Your sets of [exercise] the last time you did it before [before].
  List<SetLogRow> lastSetsFor(String exercise, {DateTime? before}) {
    final h = historyOf(exercise);
    for (final (session, sets) in h.reversed) {
      if (before == null || session.startedAt.isBefore(before)) return sets;
    }
    return const [];
  }

  /// Your best set score for an exercise before [before], or null if new.
  double? bestBefore(String exercise, DateTime before) {
    double? best;
    for (final (session, sets) in historyOf(exercise)) {
      if (!session.startedAt.isBefore(before)) continue;
      for (final s in sets) {
        final v = setScore(s);
        if (best == null || v > best) best = v;
      }
    }
    return best;
  }

  /// What to aim for in [exercise] now, building on last time.
  Progression progressionFor(String exercise, ExerciseKind kind,
      {PlanExerciseRow? target, int? sets, DateTime? before}) {
    final info = exerciseBook().find(exercise);
    return suggestProgression(
      kind: kind,
      last: lastSetsFor(exercise, before: before ?? _clock.now),
      targetSets: target?.sets ?? sets ?? info?.sets ?? 3,
      targetReps: target?.reps ?? info?.reps,
      planWeightKg: target?.weightKg,
      targetSeconds: target?.seconds ?? info?.seconds,
      stepKg: info?.stepKg ?? 2.5,
    );
  }

  /// The sets in a session that beat your best from before it.
  List<SetLogRow> recordsIn(SessionRow s) =>
      personalRecords(setsOf(s.id), (key) => bestBefore(key, s.startedAt));

  SessionSummary summaryOf(SessionRow s) => SessionSummary(session: s, sets: setsOf(s.id), records: recordsIn(s));

  /// Finished sets in sessions on the last [days] days (today included).
  List<SetLogRow> setsInLast(int days) {
    final from = dateKey(_day.subtract(Duration(days: days - 1)));
    return [
      for (final s in sessions)
        if (s.day.compareTo(from) >= 0)
          for (final set in setsOf(s.id))
            if (set.done) set,
    ];
  }

  // ---- Sessions ----

  /// Starts a workout now (or returns the one already in progress). Sets are
  /// laid out from the plan with targets that build on last time.
  Future<String> start({WorkoutPlanRow? plan, String? activityId, String? title}) async {
    final live = active;
    if (live != null) return live.id;
    final now = _clock.now;
    final sets = <SetLogsCompanion>[];
    if (plan != null) {
      for (final (i, e) in exercisesOf(plan.id).indexed) {
        final p = progressionFor(e.name, e.kind, target: e, before: now);
        for (var n = 0; n < e.sets; n++) {
          sets.add(_set(e.name, e.kind, i, n, p.target, e.restSec));
        }
      }
    }
    return repo.startSession(
      WorkoutSessionsCompanion.insert(
        day: dateKey(now),
        planId: Value(plan?.id),
        activityId: Value(activityId),
        title: (title ?? plan?.name ?? 'Workout').substring(0, math.min(40, (title ?? plan?.name ?? 'Workout').length)),
        startedAt: now,
      ),
      sets,
    );
  }

  static SetLogsCompanion _set(String name, ExerciseKind kind, int position, int index, SetTarget t, int restSec) =>
      SetLogsCompanion.insert(
        sessionId: '',
        exercise: name,
        kind: kind,
        position: position,
        setIndex: index,
        reps: Value(kind == ExerciseKind.timed ? null : t.reps),
        weightKg: Value(kind == ExerciseKind.weighted ? t.weightKg : null),
        seconds: Value(kind == ExerciseKind.timed ? t.seconds : null),
        restSec: restSec,
      );

  /// Ticks a set done (or not) and starts the rest timer after it.
  Future<void> toggleSet(SetLogRow set) async {
    final done = !set.done;
    await repo.updateSet(set.id, SetLogsCompanion(done: Value(done), doneAt: Value(done ? _clock.now : null)));
    if (!done) {
      skipRest();
      return;
    }
    final next = nextAfter(set);
    if (next == null || set.restSec <= 0) {
      skipRest();
    } else {
      startRest(set.restSec, next: next);
    }
  }

  /// The next set still to do after [set] in its session.
  SetLogRow? nextAfter(SetLogRow set) {
    final all = [for (final e in exercisesIn(set.sessionId)) ...e.sets];
    final i = all.indexWhere((s) => s.id == set.id);
    for (final s in [...all.skip(i + 1), ...all.take(math.max(0, i))]) {
      if (!s.done && s.id != set.id) return s;
    }
    return null;
  }

  /// Changes a set; later sets of the same exercise that still had the old
  /// values follow along unless [onlyThis].
  Future<void> updateSet(SetLogRow set, SetTarget v, {bool onlyThis = false}) async {
    SetLogsCompanion values(SetTarget t) => SetLogsCompanion(
          weightKg: Value(set.kind == ExerciseKind.weighted ? t.weightKg : null),
          reps: Value(set.kind == ExerciseKind.timed ? null : t.reps),
          seconds: Value(set.kind == ExerciseKind.timed ? t.seconds : null),
        );
    await repo.updateSet(set.id, values(v));
    if (onlyThis) return;
    for (final s in setsOf(set.sessionId)) {
      if (s.position != set.position || s.setIndex <= set.setIndex || s.done) continue;
      if (s.weightKg == set.weightKg && s.reps == set.reps && s.seconds == set.seconds) {
        await repo.updateSet(s.id, values(v));
      }
    }
  }

  /// Adds a set to an exercise, copying its last set.
  Future<void> addSet(SessionExercise e, String sessionId) {
    final last = e.sets.last;
    return repo.addSet(_set(e.name, e.kind, e.position, last.setIndex + 1, SetTarget.of(last), last.restSec)
        .copyWith(sessionId: Value(sessionId)));
  }

  Future<void> removeSet(SetLogRow s) => repo.removeSets([s.id]);

  Future<void> restoreSets(List<String> ids) => repo.restoreSets(ids);

  /// Adds an exercise at the end of a session, with targets from last time.
  Future<void> addExercise(String sessionId, ExerciseDraft d) {
    final sets = setsOf(sessionId);
    final position = sets.isEmpty ? 0 : sets.map((s) => s.position).reduce(math.max) + 1;
    final p = progressionFor(d.name, d.kind, sets: d.sets);
    final target = p.firstTime ? SetTarget(weightKg: d.weightKg, reps: d.reps, seconds: d.seconds) : p.target;
    return repo.addSets([
      for (var n = 0; n < d.sets; n++)
        _set(d.name, d.kind, position, n, target, d.restSec).copyWith(sessionId: Value(sessionId)),
    ]);
  }

  /// Removes an exercise from a session; returns its set ids for undo.
  Future<List<String>> removeExercise(SessionExercise e) async {
    final ids = [for (final s in e.sets) s.id];
    await repo.removeSets(ids);
    return ids;
  }

  /// Ends a session; sets not done are dropped.
  Future<void> finish(String sessionId) async {
    skipRest();
    await repo.finishSession(sessionId, _clock.now);
  }

  Future<void> setFeel(String sessionId, int feel) =>
      repo.updateSession(sessionId, WorkoutSessionsCompanion(feel: Value(feel)));

  /// Deletes a session (live or finished); [restoreSession] undoes it.
  Future<void> removeSession(String sessionId) async {
    if (active?.id == sessionId) skipRest();
    await repo.removeSession(sessionId);
  }

  Future<void> restoreSession(String sessionId) => repo.restoreSession(sessionId);

  // ---- Rest timer ----

  DateTime? restEndsAt;
  int restTotalSec = 0;

  /// The set coming up after this rest.
  SetLogRow? restNext;

  bool get resting => restEndsAt != null;

  Duration restLeft(DateTime now) => restEndsAt == null ? Duration.zero : restEndsAt!.difference(now);

  void startRest(int seconds, {SetLogRow? next}) {
    restEndsAt = _clock.now.add(Duration(seconds: seconds));
    restTotalSec = seconds;
    restNext = next;
    notifyListeners();
  }

  /// Adds (or takes away) rest time.
  void adjustRest(int seconds) {
    final end = restEndsAt;
    if (end == null) return;
    restEndsAt = end.add(Duration(seconds: seconds));
    restTotalSec = math.max(1, restTotalSec + seconds);
    if (!restEndsAt!.isAfter(_clock.now)) {
      skipRest();
      return;
    }
    notifyListeners();
  }

  void skipRest() {
    if (restEndsAt == null) return;
    restEndsAt = null;
    restNext = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _clock.minutes.removeListener(_onMinute);
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

class TrainingScope extends InheritedNotifier<TrainingController> {
  const TrainingScope({super.key, required TrainingController controller, required super.child})
      : super(notifier: controller);

  /// Returns the controller without rebuilding on changes; listen explicitly.
  static TrainingController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TrainingScope>()!.notifier!;

  /// Like [of], or null where there is no training (as in some tests).
  static TrainingController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TrainingScope>()?.notifier;
}
