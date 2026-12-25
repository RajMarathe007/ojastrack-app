import '../body/body_controller.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../domain/activity_types.dart';
import '../../domain/body_types.dart';
import '../../domain/exercise_book.dart';
import '../../domain/nutrition.dart';
import '../../domain/schedule.dart' show ActivityGuess, PlannedItem;
import '../../domain/schedule_types.dart';
import '../../domain/training_types.dart';
import '../../domain/voice_intents.dart';
import '../../state/app_state.dart';
import '../masters/masters_controller.dart';
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart' show TimelineItem;

/// Something logged by voice, and how to take it back.
class VoiceLog {
  const VoiceLog(this.intent, this.undo);

  final VoiceIntent intent;

  /// Removes what was logged, and puts back any item in today's plan that
  /// logging it ticked off.
  final Future<void> Function() undo;
}

/// What the parser understood from one utterance, and the words it used
/// (the recogniser's best guess, or another guess that made more sense).
typedef VoiceReading = ({String text, List<VoiceIntent> intents});

/// Logs what you said through the same controllers the rest of the app
/// uses: water and meals through Today (so planned items tick off), study
/// through Prep, workouts as a finished session in Train, weigh-ins in the
/// body log and "done with …" on today's plan.
class VoiceActions {
  VoiceActions({required this.today, required this.db, required this.clock, this.body, this.masters});

  /// The app's controllers, from the scopes around [context].
  factory VoiceActions.of(BuildContext context) => VoiceActions(
        today: TodayScope.of(context),
        db: AppScope.read(context).db,
        clock: ClockScope.of(context),
        body: BodyScope.maybeOf(context),
        masters: MastersScope.maybeOf(context),
      );

  final TodayController today;
  final OjasDatabase db;
  final OjasClock clock;

  /// Weigh-ins go through this when it is there, as from the weigh-in
  /// sheet: rounded the same way, and the profile weight follows.
  final BodyController? body;

  /// Your foods, exercises and water sizes, when Masters is around: spoken
  /// meals, workouts and drinks then know them too.
  final MastersController? masters;

  /// Your exercises first, then the library.
  ExerciseBook get _exercises => masters?.exerciseBook ?? ExerciseBook.builtIn;

  /// Your activity types first, then the built-in guesses.
  ActivityTypeBook get _types => masters?.activityTypeBook ?? ActivityTypeBook.builtIn;

  static const _uuid = Uuid();

  /// Names from your day for the parser: today's activities (with their
  /// icons and categories, so "gym done" finds "Strength training"), your
  /// tracks, the exercises you train and your saved meals.
  VoiceContext context() {
    final training = today.training;
    final exercises = <String>{
      for (final p in training.plans)
        for (final e in training.exercisesOf(p.id)) e.name,
      for (final s in training.setsInLast(60)) s.exercise,
    };
    final plan = today.planOn(today.day);
    return VoiceContext(
      activities: [for (final p in plan) p.activity.title],
      plan: [
        for (final p in plan)
          VoicePlanItem(p.activity.title, iconKey: p.activity.iconKey, category: p.activity.category),
      ],
      tracks: [for (final t in today.prep.orderedTracks) t.name],
      exercises: exercises.toList(),
      meals: [
        for (final s in today.meals.saved)
          KnownMeal(s.description, proteinG: s.proteinG, carbsG: s.carbsG, fatG: s.fatG, kcal: s.kcal),
      ],
      // A spoken "drank water" adds your one-tap size, as the widget does.
      usualWaterMl: masters?.waterSizes.oneTapMl ?? today.water.usual,
      foods: masters?.foodBook,
      exerciseBook: masters?.exerciseBook,
      waterSizes: masters?.waterSizes,
      // Plans' times are worked out from now.
      now: clock.now,
    );
  }

  /// How many of the phone's readings [understand] tries, best first.
  static const readingsTried = 5;

  /// Reads [readings] (best first, up to [readingsTried]) and keeps the one
  /// that understood the most, with a lift's weight filled in from last time
  /// when not said.
  VoiceReading understand(List<String> readings) {
    final ctx = context();
    VoiceReading? best;
    var bestScore = -1 << 20;
    for (final text in readings.take(readingsTried)) {
      final got = parseUtterance(text, context: ctx);
      final known = got.where((i) => i is! UnknownIntent).length;
      final score = known * 2 - (got.length - known);
      if (score > bestScore) {
        best = (text: text, intents: got);
        bestScore = score;
      }
    }
    if (best == null) return (text: '', intents: const []);
    return (text: best.text, intents: [for (final i in best.intents) _withMinutes(_withHistory(i))]);
  }

  /// Something done that today's plan doesn't have, said without minutes,
  /// gets the time its kind usually takes ("gym" an hour); so does a plan
  /// said without how long it lasts (see [planMinutes]). A plan is never
  /// longer than an item in the plan can be, so the chip, the sheet and
  /// what is saved agree.
  VoiceIntent _withMinutes(VoiceIntent i) {
    if (i is ScheduleIntent) {
      return i.copyWith(minutes: (i.minutes ?? planMinutes(i.title)).clamp(1, activityTypeMaxMinutes));
    }
    if (i is! DoneIntent || i.planned || i.minutes != null) return i;
    return i.copyWith(minutes: _types.guess(i.activity)?.durationMin ?? _usualMinutes);
  }

  /// Minutes for something done that the app has no usual time for.
  static const _usualMinutes = 30;

  /// How long a plan called [title] lasts when that wasn't said: the time
  /// your activity type for it takes; else 15 minutes for a call, 30 for a
  /// meeting, an appointment or a class, what the built-in guesses say for
  /// the rest ("gym" an hour; see [guessSpokenPlan]), and 5 for a reminder,
  /// as Remind me makes it.
  int planMinutes(String title) {
    final type = _types.match(title);
    if (type != null) return type.minutes;
    if (_callWords.hasMatch(title)) return 15;
    if (_eventWords.hasMatch(title)) return 30;
    return guessSpokenPlan(title, _types)?.durationMin ?? 5;
  }

  static final _callWords = RegExp(r'\b(?:calls?|phone)\b', caseSensitive: false);

  /// Things that take a while and happen at a set time.
  static final _eventWords = RegExp(
      r'\b(?:meetings?|meet|meetup|catch ?up|appointments?|appt|dentist|doctor|checkup|check-up|consultation|'
      r'therapy|physio|vet|haircut|salon|sessions?|class(?:es)?|lessons?|lectures?|tuition|coaching|webinar|'
      r'workshop|seminar|party|function|ceremony|puja|pooja|visit)\b',
      caseSensitive: false);

  VoiceIntent _withHistory(VoiceIntent i) {
    if (i is! WorkoutIntent || i.kind != ExerciseKind.weighted || i.kg != null) return i;
    final last = today.training.lastSetsFor(i.exercise).where((s) => s.weightKg != null).lastOrNull;
    return last == null ? i : i.copyWith(kg: last.weightKg);
  }

  /// Logs each of [intents] in order and returns what was logged; words
  /// that weren't understood are skipped. Workouts said together become one
  /// session (or join the one in progress).
  ///
  /// One thing that can't be saved doesn't stop the rest: it is left out of
  /// the result and added to [failed], so it can be tried again.
  Future<List<VoiceLog>> applyAll(List<VoiceIntent> intents, {List<VoiceIntent>? failed}) async {
    final out = <VoiceLog>[];
    final workouts = intents.whereType<WorkoutIntent>().toList();
    var workoutsDone = false;
    for (final i in intents) {
      if (i is WorkoutIntent && workoutsDone) continue;
      try {
        switch (i) {
          case WaterIntent():
            out.add(await _water(i));
          case MealIntent():
            final log = await _meal(i);
            if (log != null) out.add(log);
          case WorkoutIntent():
            workoutsDone = true;
            out.addAll(await _workouts(workouts));
          case StudyIntent():
            out.add(await _study(i));
          case WeightIntent():
            out.add(await _weight(i));
          case DoneIntent():
            final log = await _done(i);
            if (log != null) out.add(log);
          case ScheduleIntent():
            out.add(await _plan(i));
          case UnknownIntent():
            break;
        }
      } on Object catch (e) {
        debugPrint('Could not log ${i.summary}: $e');
        failed?.addAll(i is WorkoutIntent ? workouts : [i]);
      }
    }
    return out;
  }

  /// Takes back everything in [logs], the last one first. One that can't be
  /// taken back doesn't keep the others.
  static Future<void> undoAll(List<VoiceLog> logs) async {
    for (final l in logs.reversed) {
      try {
        await l.undo();
      } on Object catch (e) {
        debugPrint('Could not undo ${l.intent.summary}: $e');
      }
    }
  }

  // ---- Ticks in today's plan ----

  /// Today's outcomes as stored, by activity.
  Future<Map<String, OccurrenceRow>> _outcomes() async {
    final rows = await (db.select(db.occurrences)
          ..where((o) => o.day.equals(today.todayKey) & o.deletedAt.isNull()))
        .get();
    return {for (final r in rows) r.activityId: r};
  }

  /// What logging changed in today's plan since [before], and how to put it back.
  Future<Future<void> Function()> _ticksSince(Map<String, OccurrenceRow> before) async {
    final after = await _outcomes();
    final changed = [
      for (final e in after.entries)
        if (before[e.key]?.status != e.value.status) e.key,
    ];
    return () async {
      for (final id in changed) {
        await today.restoreOutcome(id, before[id]);
      }
    };
  }

  // ---- Each kind ----

  Future<VoiceLog> _water(WaterIntent w) async {
    final before = await _outcomes();
    final id = await today.addWater(w.ml);
    final ticks = await _ticksSince(before);
    return VoiceLog(w, () async {
      await today.removeWater(id);
      await ticks();
    });
  }

  Future<VoiceLog?> _meal(MealIntent m) async {
    final description = m.description;
    if (description.isEmpty) return null;
    final slot = m.slot ?? today.guessSlotNow();
    final before = await _outcomes();
    final id = await today.addMeal(MealValues(
      slot: slot.length > 30 ? slot.substring(0, 30) : slot,
      description: description.length > 200 ? '${description.substring(0, 199)}…' : description,
      proteinG: m.proteinG,
      carbsG: m.carbsG,
      fatG: m.fatG,
      kcal: m.kcal,
    ));
    final ticks = await _ticksSince(before);
    return VoiceLog(m, () async {
      await today.removeMeal(id);
      await ticks();
    });
  }

  /// Study time on the track you named (or the current one), on a lesson
  /// whose title has the topic in it when there is one; otherwise the topic
  /// is kept as the session's note.
  Future<VoiceLog> _study(StudyIntent s) async {
    final prep = today.prep;
    final track = s.track == null ? null : prep.tracks.where((t) => t.name == s.track).firstOrNull;
    final lesson = _lessonFor(s.topic, track?.id);
    final now = clock.now;
    final before = await _outcomes();
    final id = await prep.repo.addFocus(FocusSessionsCompanion.insert(
      day: today.todayKey,
      trackId: Value(lesson?.trackId ?? track?.id ?? prep.currentTrack?.id),
      lessonId: Value(lesson?.id),
      mode: s.mode,
      startedAt: now.subtract(Duration(minutes: s.minutes)),
      endedAt: Value(now),
      plannedMin: s.minutes,
      note: Value(lesson == null ? s.topic : null),
    ));
    await _until(prep, () => prep.focus.any((f) => f.id == id));
    await today.syncStudy();
    final ticks = await _ticksSince(before);
    return VoiceLog(s, () async {
      await prep.removeFocus(id);
      await ticks();
    });
  }

  /// A lesson (on [trackId], or any track) whose title has every word of
  /// [topic]: "channels" finds "Goroutines and channels". Lessons not done
  /// yet come first.
  PrepLessonRow? _lessonFor(String? topic, String? trackId) {
    if (topic == null) return null;
    final words = [for (final w in topic.toLowerCase().split(' ')) if (w.length > 2) w];
    if (words.isEmpty) return null;
    final prep = today.prep;
    final tracks = trackId != null ? [trackId] : [for (final t in prep.orderedTracks) t.id];
    final matches = [
      for (final id in tracks)
        for (final l in prep.itemsOf(id))
          if (words.every(l.title.toLowerCase().contains)) l,
    ]..sort((a, b) => (a.doneAt == null ? 0 : 1).compareTo(b.doneAt == null ? 0 : 1));
    return matches.firstOrNull;
  }

  /// A weigh-in: through [body] when there is one, else written to the
  /// body log. Sync stamps use the real time, as the repositories do.
  Future<VoiceLog> _weight(WeightIntent w) async {
    final body = this.body;
    if (body != null) {
      final id = await body.add(w.kg);
      return VoiceLog(w, () => body.remove(id));
    }
    final now = clock.now;
    final row = await db.into(db.bodyLogs).insertReturning(BodyLogsCompanion.insert(
      day: today.todayKey,
      loggedAt: now,
      weightKg: w.kg,
      source: const Value(BodySource.manual),
    ));
    return VoiceLog(w, () async {
      final stamp = DateTime.now();
      await (db.update(db.bodyLogs)..where((b) => b.id.equals(row.id)))
          .write(BodyLogsCompanion(deletedAt: Value(stamp), updatedAt: Value(stamp)));
    });
  }

  /// Ticks off the activity in today's plan; with several of the same name
  /// ("Drink water"), the one closest to now that isn't done. One the plan
  /// doesn't have is added to today first.
  Future<VoiceLog?> _done(DoneIntent d) async {
    if (!d.planned) return _addDone(d);
    final now = clock.now;
    final nowMin = now.hour * 60 + now.minute;
    final want = d.activity.toLowerCase();
    final same = [
      for (final p in today.planOn(today.day))
        if (p.activity.title.toLowerCase() == want) p,
    ];
    if (same.isEmpty) return null;
    int rank(PlannedItem p) => (p.isDone ? 10000 : 0) + (p.startMin - nowMin).abs();
    same.sort((a, b) => rank(a).compareTo(rank(b)));
    final p = same.first;
    // Already done: nothing changes, so there is nothing to take back.
    if (p.isDone) return VoiceLog(d, () async {});
    final before = today.outcomeToday(p.activity.id);
    await today.markDone(TodayController.itemOf(p));
    return VoiceLog(d, () => today.restoreOutcome(p.activity.id, before));
  }

  /// Something done that isn't in today's plan: added to today, just for
  /// today, as having ended now, and ticked off. Its kind's category and
  /// icon come from your activity types or the built-in guesses. It keeps
  /// the minutes the chip says; just after midnight it starts at midnight.
  /// Undo takes it away again.
  Future<VoiceLog> _addDone(DoneIntent d) async {
    final now = clock.now;
    final nowMin = now.hour * 60 + now.minute;
    final title = d.activity.trim().isEmpty ? 'Activity' : d.activity.trim();
    final short = title.length > 60 ? title.substring(0, 60) : title;
    final guess = _types.guess(short);
    final length = (d.minutes ?? guess?.durationMin ?? _usualMinutes).clamp(1, activityTypeMaxMinutes);
    final start = math.max(0, nowMin - length);
    final category = guess?.category ?? KCategory.routine;
    final icon = guess == null || guess.iconKey.isEmpty ? null : guess.iconKey;
    final id = await today.addActivity(ActivitiesCompanion.insert(
      title: short,
      category: category,
      iconKey: Value(icon),
      startMin: start,
      durationMin: length,
      repeat: RepeatKind.once,
      onceDay: Value(today.todayKey),
      // It is over already: nothing to be reminded of.
      alertBefore: const Value(-1),
    ));
    await today.markDone(TimelineItem(
      id: id,
      title: short,
      startMin: start,
      durationMin: length,
      category: category,
      iconKey: icon,
    ));
    return VoiceLog(d, () => today.deleteActivities([id]));
  }

  /// Something to do later, added to your plan as Remind me adds one: once
  /// on its day or on the days it repeats, with its alert. Your activity
  /// types or the built-in guesses give its category and icon (see
  /// [guessSpokenPlan]); otherwise it is a reminder. Undo takes it away
  /// again.
  Future<VoiceLog> _plan(ScheduleIntent p) async {
    final said = p.title.trim().isEmpty ? 'Reminder' : p.title.trim();
    final title = said.length > 60 ? said.substring(0, 60) : said;
    final guess = guessSpokenPlan(title, _types);
    final repeat = p.repeat;
    final activity = ActivitiesCompanion.insert(
      title: title,
      category: guess?.category ?? KCategory.routine,
      iconKey: Value(guess == null ? 'alarm' : (guess.iconKey.isEmpty ? null : guess.iconKey)),
      startMin: p.startMin,
      durationMin: (p.minutes ?? planMinutes(title)).clamp(1, activityTypeMaxMinutes),
      repeat: repeat.kind,
      daysMask: repeat.isOnce ? const Value.absent() : Value(repeat.mask),
      onceDay: repeat.isOnce ? Value(p.onceDay) : const Value.absent(),
      alertBefore: Value(p.alertBefore),
    );
    // A repeat that comes today too, at a time already past: today shows
    // it as moved, not missed, as when a routine is added.
    final now = clock.now;
    final passedToday = DayMask.has(repeat.mask, today.day.weekday) && p.startMin <= now.hour * 60 + now.minute;
    if (!repeat.isOnce && passedToday) {
      final id = _uuid.v4();
      await today.addActivities([activity.copyWith(id: Value(id))], later: {id});
      return VoiceLog(p, () => today.deleteActivities([id]));
    }
    final id = await today.addActivity(activity);
    return VoiceLog(p, () => today.deleteActivity(id));
  }

  /// Workouts as the Train tab records them: a finished session with every
  /// set done, ending now. With a workout in progress, the sets join it.
  Future<List<VoiceLog>> _workouts(List<WorkoutIntent> ws) async {
    if (ws.isEmpty) return const [];
    final training = today.training;
    final now = clock.now;
    final live = training.active;

    // Lay the sets out back to back, so the session's times add up.
    final total = ws.fold(Duration.zero, (sum, w) => sum + _timeOf(w));
    var at = live != null ? now : now.subtract(total);
    var position = live == null
        ? 0
        : training.setsOf(live.id).fold<int>(-1, (m, s) => math.max(m, s.position)) + 1;
    final setsByWorkout = <List<SetLogsCompanion>>[];
    for (final w in ws) {
      final rest = _restOf(w);
      final sets = <SetLogsCompanion>[];
      for (var n = 0; n < (w.sets ?? 1); n++) {
        if (n > 0) at = at.add(Duration(seconds: rest));
        at = at.add(Duration(seconds: _setSeconds(w)));
        sets.add(SetLogsCompanion.insert(
          id: Value(_uuid.v4()),
          sessionId: live?.id ?? '',
          exercise: w.exercise.length > 60 ? w.exercise.substring(0, 60) : w.exercise,
          kind: w.kind,
          position: position,
          setIndex: n,
          reps: Value(w.kind == ExerciseKind.timed ? null : w.reps),
          weightKg: Value(w.kind == ExerciseKind.weighted ? w.kg : null),
          seconds: Value(w.kind == ExerciseKind.timed ? w.seconds : null),
          restSec: rest,
          done: const Value(true),
          doneAt: Value(at.isAfter(now) || live != null ? now : at),
        ));
      }
      setsByWorkout.add(sets);
      position++;
    }

    String sessionId;
    if (live != null) {
      sessionId = live.id;
      await training.repo.addSets([for (final s in setsByWorkout) ...s]);
    } else {
      sessionId = await training.repo.startSession(
        WorkoutSessionsCompanion.insert(
          day: today.todayKey,
          title: _titleOf(ws),
          startedAt: now.subtract(total),
          endedAt: Value(now),
        ),
        [for (final s in setsByWorkout) ...s],
      );
    }

    // Undoing every exercise of a session made here removes the session too.
    var left = ws.length;
    return [
      for (final (i, w) in ws.indexed)
        VoiceLog(w, () async {
          await training.repo.removeSets([for (final s in setsByWorkout[i]) s.id.value]);
          left--;
          if (live == null && left == 0) await training.removeSession(sessionId);
        }),
    ];
  }

  /// "Running · 5 km", "Push-ups", or "Workout" for several exercises.
  static String _titleOf(List<WorkoutIntent> ws) {
    final names = {for (final w in ws) w.exercise};
    var title = names.length == 1 ? names.first : 'Workout';
    final km = ws.length == 1 ? ws.single.km : null;
    if (km != null) title = '$title · ${_trim(km)} km';
    return title.length > 40 ? title.substring(0, 40) : title;
  }

  static String _trim(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

  /// How long one set takes: its time, or about three seconds a rep.
  static int _setSeconds(WorkoutIntent w) =>
      w.kind == ExerciseKind.timed ? (w.seconds ?? 60) : math.max(20, (w.reps ?? 10) * 3);

  /// Rest between sets, from your exercises or the library; none for one go
  /// of cardio.
  int _restOf(WorkoutIntent w) =>
      w.kind == ExerciseKind.timed && (w.sets ?? 1) <= 1 ? 0 : _exercises.find(w.exercise)?.restSec ?? 60;

  /// A whole exercise with the rests between its sets.
  Duration _timeOf(WorkoutIntent w) {
    final sets = w.sets ?? 1;
    return Duration(seconds: sets * _setSeconds(w) + (sets - 1) * _restOf(w));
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
}

/// What a plan said out loud is, for its category, icon and usual length:
/// your activity type that [title] names (see [ActivityTypeBook.match]),
/// else a built-in guess made on whole words. Water, a meal or a workout,
/// which Today ticks off and times by itself, must be what the title starts
/// with ("drink water at 6", "lunch with Asha", "gym at 6"), so "water the
/// plants", "pay the water bill", "create the presentation" and "call mom
/// back" stay reminders. Null leaves it a reminder.
ActivityGuess? guessSpokenPlan(String title, ActivityTypeBook types) {
  final type = types.match(title);
  if (type != null) return ActivityGuess(type.category, type.icon, type.minutes);
  final t = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  for (final (re, guess) in _planGuesses) {
    if (re.hasMatch(t)) return guess;
  }
  return null;
}

/// Words that may come before what a plan is: "my gym", "evening walk",
/// "go for a run".
const _planLead = '^(?:(?:my|the|a|an|go|to|for|do|have|eat|morning|evening|afternoon|night|daily|quick|team|'
    'family) )*';

/// The built-in guesses for a plan said out loud, on whole words, in the
/// order smart entry tries them.
final _planGuesses = <(RegExp, ActivityGuess)>[
  (RegExp(r'\b(?:deep work|focus)\b'), const ActivityGuess(KCategory.focus, 'focus', 90)),
  (RegExp('$_planLead(?:protein shake|whey|shake)\\b'), const ActivityGuess(KCategory.meal, 'meal', 10)),
  (
    RegExp('$_planLead(?:breakfast|brunch|lunch|dinner|supper|snacks?|meals?)\\b'),
    const ActivityGuess(KCategory.meal, 'meal', 30),
  ),
  (RegExp(r'\b(?:coffee|tea|chai)\b'), const ActivityGuess(KCategory.routine, 'coffee', 10)),
  (RegExp('$_planLead(?:cook|cooking)\\b'), const ActivityGuess(KCategory.meal, 'cook', 30)),
  (
    RegExp(r'^(?:(?:drink|drinking|hydrate)\b|(?:water|hydration|water break)$)'),
    const ActivityGuess(KCategory.water, 'water', 5),
  ),
  (RegExp(r'\b(?:wake|wake up|morning routine)\b'), const ActivityGuess(KCategory.routine, 'wake', 15)),
  (RegExp('${_planLead}yoga\\b'), const ActivityGuess(KCategory.workout, 'yoga', 30)),
  (RegExp(r'\b(?:stretch|stretching|mobility)\b'), const ActivityGuess(KCategory.routine, 'stretch', 15)),
  (RegExp('$_planLead(?:walk|walking|steps)\\b'), const ActivityGuess(KCategory.workout, 'walk', 30)),
  (
    RegExp('$_planLead(?:run|running|jog|jogging|cardio|cycle|cycling|swim|swimming)\\b'),
    const ActivityGuess(KCategory.workout, 'run', 30),
  ),
  (
    RegExp('$_planLead(?:gym|workout|work out|strength|weights|lifting|training|abs|core|'
        '(?:push|pull|leg|legs|chest|back|arm|arms) (?:day|workout))\\b'),
    const ActivityGuess(KCategory.workout, 'gym', 60),
  ),
  (RegExp(r'\b(?:read|reading)\b'), const ActivityGuess(KCategory.focus, 'read', 30)),
  (
    RegExp(r'\b(?:study|studying|class|classes|learn|learning|course|exam|exams)\b'),
    const ActivityGuess(KCategory.focus, 'study', 60),
  ),
  (RegExp(r'\b(?:work|office|meeting|meetings|code|coding)\b'), const ActivityGuess(KCategory.focus, 'work', 60)),
  (
    RegExp(r'\b(?:meditate|meditation|breathe|breathing|pray|prayer|puja|pooja|mindful|mindfulness)\b'),
    const ActivityGuess(KCategory.routine, 'meditate', 15),
  ),
  (
    RegExp(r'\b(?:journal|journaling|write|writing|diary|plan|planning)\b'),
    const ActivityGuess(KCategory.focus, 'journal', 15),
  ),
  (RegExp(r'\b(?:wind down|relax|unwind)\b'), const ActivityGuess(KCategory.routine, 'winddown', 30)),
  (RegExp(r'\b(?:sleep|bed|bedtime|lights out|nap)\b'), const ActivityGuess(KCategory.routine, 'sleep', 15)),
  (RegExp(r'\b(?:shower|bath)\b'), const ActivityGuess(KCategory.routine, 'shower', 15)),
  (
    RegExp(r'\b(?:medicine|medicines|meds|vitamins?|supplements?|tablets?)\b'),
    const ActivityGuess(KCategory.routine, 'meds', 5),
  ),
  (RegExp(r'\b(?:family|kids|parents)\b'), const ActivityGuess(KCategory.routine, 'family', 30)),
  (RegExp(r'\b(?:call|calls)\b'), const ActivityGuess(KCategory.routine, 'call', 15)),
  (RegExp(r'\b(?:clean|cleaning|laundry|chores)\b'), const ActivityGuess(KCategory.routine, 'clean', 30)),
  (RegExp(r'\b(?:commute|drive|travel)\b'), const ActivityGuess(KCategory.routine, 'commute', 30)),
  (RegExp(r'\b(?:music|guitar|piano|sing|singing)\b'), const ActivityGuess(KCategory.focus, 'music', 30)),
  (RegExp(r'\b(?:sun|sunlight|outside|fresh air)\b'), const ActivityGuess(KCategory.routine, 'sun', 15)),
];

/// The snack line after logging: the one thing, or how many.
String voiceLoggedMessage(List<VoiceLog> logs) =>
    logs.length == 1 ? logs.single.intent.summary : '${logs.length} things logged';

/// The snack line after "Add all": what was logged, how many [failed]
/// things couldn't be saved, and the plans left [untimed] because no time
/// was picked for them.
String voiceAddedMessage(List<VoiceLog> logs, {int failed = 0, List<String> untimed = const []}) {
  final parts = [
    if (logs.isNotEmpty) voiceLoggedMessage(logs),
    if (failed > 0) failed == 1 ? '1 thing couldn’t be saved' : '$failed things couldn’t be saved',
    // Plans said without a time wait in the sheet until they have one.
    if (untimed.isNotEmpty)
      untimed.length == 1 ? '${untimed.single} wasn’t added: no time set' : '${untimed.length} plans weren’t added: no time set',
  ];
  if (parts.isEmpty) return 'Nothing new to log';
  // Nothing went in because of a problem: say to try again.
  if (logs.isEmpty && untimed.isEmpty) return '${parts.single}. Try again.';
  return parts.join(' · ');
}
