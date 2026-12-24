import 'dart:math' as math;

import '../data/db/database.dart';
import 'exercise_book.dart';
import 'exercise_library.dart';
import 'profile_enums.dart';
import 'schedule_types.dart';
import 'training_types.dart';

// ---- Formatting ----

/// 62.5 → "62.5 kg", 60 → "60 kg".
String fmtKg(double kg) => '${fmtWeight(kg)} kg';

/// 62.5 → "62.5", 60 → "60", 61.25 → "61.25".
String fmtWeight(double kg) {
  if (kg == kg.roundToDouble()) return kg.toStringAsFixed(0);
  final s = kg.toStringAsFixed(2);
  return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
}

/// 45 → "45 s", 90 → "1:30", 1200 → "20 min".
String fmtSeconds(int s) {
  if (s < 60) return '$s s';
  if (s >= 600 && s % 60 == 0) return '${s ~/ 60} min';
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// 12450 → "12,450 kg", 41500 → "41.5 t" when [short].
String fmtVolume(double kg, {bool short = false}) {
  if (short && kg >= 10000) {
    final t = kg / 1000;
    return '${t >= 100 || t % 1 < 0.05 ? t.toStringAsFixed(0) : t.toStringAsFixed(1)} t';
  }
  final n = kg.round().toString();
  final out = StringBuffer();
  for (var i = 0; i < n.length; i++) {
    if (i > 0 && (n.length - i) % 3 == 0) out.write(',');
    out.write(n[i]);
  }
  return '$out kg';
}

// ---- Targets ----

/// What to do in one set (or what was done): weight × reps, reps, or time.
class SetTarget {
  const SetTarget({this.weightKg, this.reps, this.seconds});

  final double? weightKg;
  final int? reps;
  final int? seconds;

  /// "62.5 kg × 8", "12 reps", "45 s".
  String describe(ExerciseKind kind) => switch (kind) {
        ExerciseKind.weighted => weightKg == null ? '${reps ?? '?'} reps' : '${fmtKg(weightKg!)} × ${reps ?? '?'}',
        ExerciseKind.bodyweight => '${reps ?? '?'} reps',
        ExerciseKind.timed => fmtSeconds(seconds ?? 0),
      };

  static SetTarget of(SetLogRow s) => SetTarget(weightKg: s.weightKg, reps: s.reps, seconds: s.seconds);
}

/// One exercise of a plan, being edited or about to be logged.
class ExerciseDraft {
  const ExerciseDraft({
    required this.name,
    required this.kind,
    required this.sets,
    required this.restSec,
    this.reps,
    this.weightKg,
    this.seconds,
    this.id,
  });

  /// Starting targets for [name] ("db bench" → 3 × 10, 90 s rest), from
  /// [book] (the library alone when not given). A name the book knows word
  /// for word, or by another name, takes the exercise's own name.
  factory ExerciseDraft.forName(String name, {ExerciseBook? book}) {
    final b = book ?? ExerciseBook.builtIn;
    final exact = b.exact(name);
    final e = exact ?? b.find(name);
    if (e == null) {
      return ExerciseDraft(name: name, kind: ExerciseKind.weighted, sets: 3, reps: 10, restSec: 90);
    }
    return ExerciseDraft.ofEntry(e).copyWith(name: exact != null ? e.name : name.trim());
  }

  /// [e]'s starting targets, under its name.
  factory ExerciseDraft.ofEntry(ExerciseEntry e) => ExerciseDraft(
        name: e.name,
        kind: e.kind,
        sets: e.sets,
        reps: e.reps,
        seconds: e.seconds,
        restSec: e.restSec,
      );

  factory ExerciseDraft.ofRow(PlanExerciseRow r) => ExerciseDraft(
        id: r.id,
        name: r.name,
        kind: r.kind,
        sets: r.sets,
        reps: r.reps,
        weightKg: r.weightKg,
        seconds: r.seconds,
        restSec: r.restSec,
      );

  /// Existing plan exercise id, or null for a new one.
  final String? id;
  final String name;
  final ExerciseKind kind;
  final int sets;
  final int? reps;
  final double? weightKg;
  final int? seconds;
  final int restSec;

  ExerciseDraft copyWith({
    String? name,
    ExerciseKind? kind,
    int? sets,
    int? reps,
    double? weightKg,
    bool clearWeight = false,
    int? seconds,
    int? restSec,
  }) =>
      ExerciseDraft(
        id: id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        sets: sets ?? this.sets,
        reps: reps ?? this.reps,
        weightKg: clearWeight ? null : weightKg ?? this.weightKg,
        seconds: seconds ?? this.seconds,
        restSec: restSec ?? this.restSec,
      );

  /// Changing the kind fills in a sensible target for it.
  ExerciseDraft withKind(ExerciseKind k) => ExerciseDraft(
        id: id,
        name: name,
        kind: k,
        sets: sets,
        reps: k == ExerciseKind.timed ? null : reps ?? 10,
        weightKg: k == ExerciseKind.weighted ? weightKg : null,
        seconds: k == ExerciseKind.timed ? seconds ?? 45 : null,
        restSec: restSec,
      );

  /// "3 × 8 · 60 kg · rest 2:00", "3 × 45 s · rest 45 s".
  String get summary {
    final target = switch (kind) {
      ExerciseKind.weighted => '$sets × ${reps ?? '?'}${weightKg == null ? '' : ' · ${fmtKg(weightKg!)}'}',
      ExerciseKind.bodyweight => '$sets × ${reps ?? '?'}',
      ExerciseKind.timed => sets == 1 ? fmtSeconds(seconds ?? 0) : '$sets × ${fmtSeconds(seconds ?? 0)}',
    };
    return restSec == 0 ? target : '$target · rest ${fmtSeconds(restSec)}';
  }

  Muscle? get muscle => muscleOf(name);

  double get stepKg => guessExercise(name)?.stepKg ?? 2.5;

  /// Its muscle group as [book] knows it (yours first, then the library).
  Muscle? muscleIn(ExerciseBook book) => book.muscleOf(name);

  /// The weight added when you go up, as [book] knows it.
  double stepKgIn(ExerciseBook book) => book.stepKgOf(name);
}

/// Roughly how long a plan takes: work plus rest, rounded to 5 minutes.
int estimateMinutes(List<ExerciseDraft> exercises) {
  var s = 0;
  for (final e in exercises) {
    final work = e.kind == ExerciseKind.timed ? (e.seconds ?? 45) : 40;
    s += e.sets * work + math.max(0, e.sets - 1) * e.restSec + 60; // a minute to set up
  }
  return math.max(5, ((s / 60) / 5).round() * 5);
}

// ---- Progressive overload ----

/// What to aim for this time, and why.
class Progression {
  const Progression(this.target, this.reason, {this.up = false, this.firstTime = false});

  final SetTarget target;
  final String reason;

  /// A step up from last time (more weight, reps or time).
  final bool up;
  final bool firstTime;
}

/// Builds on last time: hit every set at the target and the next step is
/// suggested (+[stepKg], +1 rep, or more time); fall short and you repeat it.
Progression suggestProgression({
  required ExerciseKind kind,
  required List<SetLogRow> last,
  required int targetSets,
  int? targetReps,
  double? planWeightKg,
  int? targetSeconds,
  double stepKg = 2.5,
}) {
  final done = [for (final s in last) if (s.done) s];
  if (done.isEmpty) {
    final target = SetTarget(weightKg: planWeightKg, reps: targetReps, seconds: targetSeconds);
    final reason = switch (kind) {
      ExerciseKind.weighted when planWeightKg == null =>
        'First time: pick a weight you could lift 2–3 more times',
      _ => 'First time: ${target.describe(kind)}',
    };
    return Progression(target, reason, firstTime: true);
  }
  String list(Iterable<int?> v) => v.map((x) => '${x ?? 0}').join(', ');

  switch (kind) {
    case ExerciseKind.weighted:
      final top = done.map((s) => s.weightKg ?? 0).reduce(math.max);
      final atTop = [for (final s in done) if ((s.weightKg ?? 0) == top) s];
      final goal = targetReps ?? atTop.map((s) => s.reps ?? 0).reduce(math.min);
      final hit = done.length >= targetSets && atTop.length >= targetSets && atTop.every((s) => (s.reps ?? 0) >= goal);
      if (top <= 0) {
        return Progression(SetTarget(weightKg: planWeightKg, reps: goal), 'Last time: ${list(done.map((s) => s.reps))} reps');
      }
      if (hit) {
        return Progression(
          SetTarget(weightKg: top + stepKg, reps: goal),
          '+${fmtKg(stepKg)}: you hit $targetSets × $goal at ${fmtKg(top)} last time',
          up: true,
        );
      }
      return Progression(
        SetTarget(weightKg: top, reps: goal),
        'Same weight: last time ${fmtKg(top)} × ${list(atTop.map((s) => s.reps))}',
      );
    case ExerciseKind.bodyweight:
      final low = done.map((s) => s.reps ?? 0).reduce(math.min);
      final goal = targetReps ?? low;
      final hit = done.length >= targetSets && low >= goal;
      if (hit) {
        return Progression(SetTarget(reps: low + 1), '+1 rep: you did ${list(done.map((s) => s.reps))} last time', up: true);
      }
      return Progression(SetTarget(reps: goal), 'Aim for $goal: last time ${list(done.map((s) => s.reps))}');
    case ExerciseKind.timed:
      final low = done.map((s) => s.seconds ?? 0).reduce(math.min);
      final goal = targetSeconds ?? low;
      final hit = done.length >= targetSets && low >= goal;
      final step = low < 120 ? 5 : 60;
      if (hit) {
        return Progression(SetTarget(seconds: low + step),
            '+${fmtSeconds(step)}: you held ${fmtSeconds(low)} on every set last time', up: true);
      }
      return Progression(SetTarget(seconds: goal), 'Aim for ${fmtSeconds(goal)}: last time ${fmtSeconds(low)}');
  }
}

// ---- Records and totals ----

/// Estimated one-rep max (Epley): how strong a set was, whatever the reps.
double estimatedMax(double kg, int reps) => reps <= 1 ? kg : kg * (1 + reps / 30);

/// How good a set is, to compare with your best: estimated max for weights,
/// reps for bodyweight, seconds for timed.
double setScore(SetLogRow s) => switch (s.kind) {
      ExerciseKind.weighted => (s.weightKg ?? 0) <= 0 ? 0 : estimatedMax(s.weightKg!, s.reps ?? 0),
      ExerciseKind.bodyweight => (s.reps ?? 0).toDouble(),
      ExerciseKind.timed => (s.seconds ?? 0).toDouble(),
    };

/// Exercise names compared without case or extra spaces.
String exerciseKey(String name) => name.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');

/// The sets in [session] that beat your best before it (one per exercise).
/// First attempts are a baseline, not a record.
List<SetLogRow> personalRecords(List<SetLogRow> session, double? Function(String exerciseKey) bestBefore) {
  final best = <String, SetLogRow>{};
  for (final s in session) {
    if (!s.done) continue;
    final k = exerciseKey(s.exercise);
    if (best[k] == null || setScore(s) > setScore(best[k]!)) best[k] = s;
  }
  return [
    for (final e in best.entries)
      if (bestBefore(e.key) case final before? when setScore(e.value) > before + 0.01) e.value,
  ];
}

/// Total weight moved: weight × reps over finished weighted sets.
double volumeOf(Iterable<SetLogRow> sets) => sets
    .where((s) => s.done && s.kind == ExerciseKind.weighted)
    .fold(0.0, (sum, s) => sum + (s.weightKg ?? 0) * (s.reps ?? 0));

/// Finished sets per muscle (strength work), and cardio minutes. [book]
/// places each exercise (the library alone when not given).
({Map<Muscle, int> sets, int cardioMinutes}) muscleBalance(Iterable<SetLogRow> sets, {ExerciseBook? book}) {
  final out = <Muscle, int>{};
  var cardio = 0;
  final b = book ?? ExerciseBook.builtIn;
  for (final s in sets) {
    if (!s.done) continue;
    final m = b.muscleOf(s.exercise);
    if (m == Muscle.cardio) {
      cardio += s.seconds ?? 0;
    } else if (m != null && m != Muscle.fullBody) {
      out[m] = (out[m] ?? 0) + 1;
    }
  }
  return (sets: out, cardioMinutes: (cardio / 60).round());
}

/// A hint for the weakest muscle group: below [low] sets a week while
/// others are trained, e.g. "Back: 4 sets this week. Add some rows or pull-ups."
///
/// [coming] maps muscles to the workout that trains them soon ("Push day
/// today"): a muscle with one coming is only mentioned if nothing else is
/// behind, and then as taken care of.
String? balanceTip(Map<Muscle, int> sets, {int low = 8, Map<Muscle, String> coming = const {}}) {
  if (sets.values.fold(0, (a, b) => a + b) < 10) return null;
  final behind = [
    for (final m in Muscle.strength)
      if ((sets[m] ?? 0) < low && m != Muscle.core) m,
  ]..sort((a, b) {
      final c = (sets[a] ?? 0).compareTo(sets[b] ?? 0);
      return c != 0 ? c : a.index.compareTo(b.index);
    });
  if (behind.isEmpty) return null;
  final m = behind.where((m) => !coming.containsKey(m)).firstOrNull;
  if (m == null) {
    final first = behind.first;
    return '${first.label}: ${sets[first] ?? 0} sets in the last 7 days. ${coming[first]} takes care of it.';
  }
  final ideas = switch (m) {
    Muscle.chest => 'bench press or push-ups',
    Muscle.back => 'rows or pull-ups',
    Muscle.shoulders => 'overhead press or lateral raises',
    Muscle.arms => 'curls and pushdowns',
    Muscle.legs => 'squats or lunges',
    _ => 'a few sets',
  };
  return '${m.label}: ${sets[m] ?? 0} sets in the last 7 days. Add $ideas to balance it out.';
}

// ---- Training splits ----

/// One workout of a split: a name, its weekdays and its exercises.
class PlanTemplate {
  const PlanTemplate(this.name, this.daysMask, this.exercises);

  final String name;
  final int daysMask;
  final List<String> exercises;
}

/// A ready-made training week.
class SplitTemplate {
  const SplitTemplate(this.id, this.name, this.description, this.plans);

  final String id;
  final String name;
  final String description;
  final List<PlanTemplate> plans;

  int get daysPerWeek => plans.fold(0, (n, p) => n | p.daysMask).bitCount;
}

extension on int {
  int get bitCount {
    var n = this, c = 0;
    while (n != 0) {
      c += n & 1;
      n >>= 1;
    }
    return c;
  }
}

const _mon = 1, _tue = 2, _wed = 4, _thu = 8, _fri = 16, _sat = 32;

const _push = ['Bench press', 'Overhead press', 'Incline dumbbell press', 'Lateral raise', 'Triceps pushdown'];
const _pull = ['Deadlift', 'Pull-ups', 'Seated cable row', 'Face pull', 'Bicep curl'];
const _legs = ['Back squat', 'Romanian deadlift', 'Leg press', 'Leg curl', 'Calf raise', 'Plank'];

const splitTemplates = [
  SplitTemplate('home', 'Home bodyweight', 'No equipment. Three short full-body sessions a week.', [
    PlanTemplate('Home workout', _mon | _wed | _fri,
        ['Push-ups', 'Bodyweight squats', 'Lunges', 'Glute bridge', 'Back extension', 'Plank', 'Mountain climbers']),
  ]),
  SplitTemplate('full', 'Full body', 'Every muscle three times a week. Great for starting out.', [
    PlanTemplate('Full body', _mon | _wed | _fri,
        ['Back squat', 'Bench press', 'Barbell row', 'Overhead press', 'Romanian deadlift', 'Plank']),
  ]),
  SplitTemplate('ppl3', 'Push · Pull · Legs', 'Three focused days: pushing, pulling and legs.', [
    PlanTemplate('Push day', _mon, _push),
    PlanTemplate('Pull day', _wed, _pull),
    PlanTemplate('Leg day', _fri, _legs),
  ]),
  SplitTemplate('upper', 'Upper / Lower', 'Four days: upper body twice and legs twice.', [
    PlanTemplate('Upper body', _mon | _thu,
        ['Bench press', 'Barbell row', 'Overhead press', 'Lat pulldown', 'Bicep curl', 'Triceps pushdown']),
    PlanTemplate('Lower body', _tue | _fri,
        ['Back squat', 'Romanian deadlift', 'Leg press', 'Leg curl', 'Calf raise', 'Hanging leg raise']),
  ]),
  SplitTemplate('ppl6', 'Push · Pull · Legs ×2', 'Six days, each muscle twice a week. For experienced lifters.', [
    PlanTemplate('Push day', _mon | _thu, _push),
    PlanTemplate('Pull day', _tue | _fri, _pull),
    PlanTemplate('Leg day', _wed | _sat, _legs),
  ]),
];

/// The split that suits your activity level best.
SplitTemplate recommendedSplit(ActivityLevel level) => splitTemplates.firstWhere((t) =>
    t.id ==
    switch (level) {
      ActivityLevel.sedentary => 'home',
      ActivityLevel.light => 'full',
      ActivityLevel.moderate => 'ppl3',
      ActivityLevel.active => 'upper',
      ActivityLevel.athlete => 'ppl6',
    });

/// "Mon, Thu · 6:00 PM" style schedule label for a mask; "Any day" for none.
/// When a workout repeats: "Mondays", "Mon, Wed, Fri", "Every day".
String daysLabel(int mask) {
  if (mask == 0) return 'Any day';
  final days = DayMask.weekdaysIn(mask);
  if (days.length == 1) return '${DayMask.longNames[days.first - 1]}s';
  return DayMask.describe(mask);
}

// ---- Plans and your schedule ----

/// A workout plan being edited: its exercises and when it happens.
class PlanDraft {
  const PlanDraft({
    this.id,
    required this.name,
    this.iconKey = 'gym',
    this.daysMask = 0,
    this.startMin = 18 * 60,
    this.durationMin = 60,
    this.activityId,
    this.exercises = const [],
  });

  /// A plan for a workout already in your schedule ("Strength training").
  factory PlanDraft.fromActivity(ActivityRow a) => PlanDraft(
        name: a.title.length > 40 ? a.title.substring(0, 40) : a.title,
        iconKey: a.iconKey ?? 'gym',
        daysMask: a.repeat == RepeatKind.days ? a.daysMask : 0,
        startMin: a.startMin,
        durationMin: a.durationMin,
        activityId: a.id,
      );

  final String? id;
  final String name;
  final String iconKey;

  /// Weekdays it is scheduled on; 0 means any day (not in your plan).
  final int daysMask;
  final int startMin;
  final int durationMin;

  /// The scheduled activity it is linked to, if any.
  final String? activityId;
  final List<ExerciseDraft> exercises;

  PlanDraft copyWith({
    String? name,
    String? iconKey,
    int? daysMask,
    int? startMin,
    int? durationMin,
    List<ExerciseDraft>? exercises,
  }) =>
      PlanDraft(
        id: id,
        name: name ?? this.name,
        iconKey: iconKey ?? this.iconKey,
        daysMask: daysMask ?? this.daysMask,
        startMin: startMin ?? this.startMin,
        durationMin: durationMin ?? this.durationMin,
        activityId: activityId,
        exercises: exercises ?? this.exercises,
      );
}

/// Workouts in your schedule that have no exercises yet (such as the
/// starter routine's "Strength training") and share days with [mask]: this
/// plan takes those days over. Returns each one with its remaining days
/// (0 means it goes away).
List<(ActivityRow, int)> takeOverDays({
  required int mask,
  required String? ownActivityId,
  required List<ActivityRow> activities,
  required Set<String> linkedActivityIds,
}) =>
    [
      for (final a in activities)
        if (mask != 0 &&
            a.id != ownActivityId &&
            a.deletedAt == null &&
            a.category == KCategory.workout &&
            a.repeat == RepeatKind.days &&
            !linkedActivityIds.contains(a.id) &&
            a.daysMask & mask != 0)
          (a, a.daysMask & ~mask),
    ];
