import '../body/body_controller.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../domain/body_types.dart';
import '../../domain/exercise_book.dart';
import '../../domain/nutrition.dart';
import '../../domain/schedule.dart' show PlannedItem;
import '../../domain/training_types.dart';
import '../../domain/voice_intents.dart';
import '../../state/app_state.dart';
import '../masters/masters_controller.dart';
import '../today/data/today_controller.dart';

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

  static const _uuid = Uuid();

  /// Names from your day for the parser: today's activities, your tracks,
  /// the exercises you train and your saved meals.
  VoiceContext context() {
    final training = today.training;
    final exercises = <String>{
      for (final p in training.plans)
        for (final e in training.exercisesOf(p.id)) e.name,
      for (final s in training.setsInLast(60)) s.exercise,
    };
    return VoiceContext(
      activities: [for (final p in today.planOn(today.day)) p.activity.title],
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
      waterSizes: masters?.waterSizes.spoken ?? const [],
    );
  }

  /// Reads [readings] (best first) and keeps the one that understood the
  /// most, with a lift's weight filled in from last time when not said.
  VoiceReading understand(List<String> readings) {
    final ctx = context();
    VoiceReading? best;
    var bestScore = -1 << 20;
    for (final text in readings.take(5)) {
      final got = parseUtterance(text, context: ctx);
      final known = got.where((i) => i is! UnknownIntent).length;
      final score = known * 2 - (got.length - known);
      if (score > bestScore) {
        best = (text: text, intents: got);
        bestScore = score;
      }
    }
    if (best == null) return (text: '', intents: const []);
    return (text: best.text, intents: [for (final i in best.intents) _withHistory(i)]);
  }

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
  /// ("Drink water"), the one closest to now that isn't done.
  Future<VoiceLog?> _done(DoneIntent d) async {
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

/// The snack line after logging: the one thing, or how many.
String voiceLoggedMessage(List<VoiceLog> logs) =>
    logs.length == 1 ? logs.single.intent.summary : '${logs.length} things logged';

/// The snack line after "Add all": what was logged, and how many [failed]
/// things couldn't be saved.
String voiceAddedMessage(List<VoiceLog> logs, {int failed = 0}) {
  if (failed == 0) return logs.isEmpty ? 'Nothing new to log' : voiceLoggedMessage(logs);
  final notSaved = failed == 1 ? '1 thing couldn’t be saved' : '$failed things couldn’t be saved';
  return logs.isEmpty ? '$notSaved. Try again.' : '${voiceLoggedMessage(logs)} · $notSaved';
}
