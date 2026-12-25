import 'training_types.dart';

/// A common exercise with sensible starting targets.
class ExerciseInfo {
  const ExerciseInfo(
    this.name,
    this.pattern,
    this.muscle,
    this.kind, {
    this.sets = 3,
    this.reps,
    this.seconds,
    this.restSec = 90,
    this.stepKg = 2.5,
  });

  final String name;

  /// Words that mean this exercise (a regular expression).
  final String pattern;
  final Muscle muscle;
  final ExerciseKind kind;
  final int sets;
  final int? reps;
  final int? seconds;
  final int restSec;

  /// Weight added when you are ready to go up.
  final double stepKg;
}

const _w = ExerciseKind.weighted, _b = ExerciseKind.bodyweight, _t = ExerciseKind.timed;

/// Most specific first: "romanian deadlift" must win over "deadlift",
/// "leg curl" over "curl".
const exerciseLibrary = <ExerciseInfo>[
  // Chest (rear delt fly and dips first: "fly" and "bench dips" are not chest presses)
  ExerciseInfo('Rear delt fly', r'rear delt|reverse fl', Muscle.shoulders, _w, reps: 15, restSec: 60, stepKg: 1),
  ExerciseInfo('Dips', r'\bdips?\b', Muscle.chest, _b, reps: 10),
  ExerciseInfo('Incline dumbbell press', r'incline', Muscle.chest, _w, reps: 10, stepKg: 2),
  ExerciseInfo('Close-grip bench press', r'close.?grip', Muscle.arms, _w, reps: 8, restSec: 120),
  ExerciseInfo('Dumbbell bench press', r'(db|dumbbell) (bench|chest)', Muscle.chest, _w, reps: 10, stepKg: 2),
  ExerciseInfo('Bench press', r'bench|chest press', Muscle.chest, _w, reps: 8, restSec: 120),
  ExerciseInfo('Chest fly', r'\bfl(y|ies|yes)\b|pec deck|cable cross|crossover', Muscle.chest, _w,
      reps: 12, restSec: 60, stepKg: 2),
  ExerciseInfo('Push-ups', r'push.?ups?\b|press.?ups?\b', Muscle.chest, _b, reps: 12, restSec: 60),

  // Back and legs that share words
  ExerciseInfo('Romanian deadlift', r'romanian|\brdl\b|stiff.?leg', Muscle.legs, _w, reps: 10, restSec: 120, stepKg: 5),
  ExerciseInfo('Deadlift', r'dead.?lift', Muscle.back, _w, reps: 5, restSec: 180, stepKg: 5),
  ExerciseInfo('Pull-ups', r'pull.?ups?\b|chin.?ups?\b', Muscle.back, _b, reps: 8, restSec: 120),
  ExerciseInfo('Lat pulldown', r'pull.?downs?|lat pull', Muscle.back, _w, reps: 10),
  ExerciseInfo('Seated cable row', r'(cable|seated) rows?\b', Muscle.back, _w, reps: 10),
  ExerciseInfo('Dumbbell row', r'(db|dumbbell|one.?arm|single.?arm) rows?\b', Muscle.back, _w, reps: 10, stepKg: 2),
  ExerciseInfo('Upright row', r'upright rows?\b', Muscle.shoulders, _w, reps: 12, restSec: 60),
  ExerciseInfo('Barbell row', r'\brows?\b', Muscle.back, _w, reps: 8, restSec: 120),
  ExerciseInfo('Face pull', r'face.?pulls?', Muscle.shoulders, _w, reps: 15, restSec: 60),
  ExerciseInfo('Back extension', r'back extension|hyper.?extension|superman', Muscle.back, _b, reps: 12, restSec: 60),

  // Shoulders
  ExerciseInfo('Arnold press', r'arnold', Muscle.shoulders, _w, reps: 10, stepKg: 2),
  ExerciseInfo('Overhead press', r'overhead press|\bohp\b|military|shoulder press', Muscle.shoulders, _w,
      reps: 8, restSec: 120),
  ExerciseInfo('Lateral raise', r'lateral|side raise|lat raise', Muscle.shoulders, _w, reps: 12, restSec: 60, stepKg: 1),
  ExerciseInfo('Front raise', r'front raise', Muscle.shoulders, _w, reps: 12, restSec: 60, stepKg: 1),
  ExerciseInfo('Shrugs', r'shrugs?', Muscle.shoulders, _w, reps: 12, restSec: 60),

  // Legs (before arms: "leg curl" is not a biceps curl)
  ExerciseInfo('Leg curl', r'(leg|hamstring) curls?', Muscle.legs, _w, reps: 12, restSec: 60),
  ExerciseInfo('Leg extension', r'leg extensions?', Muscle.legs, _w, reps: 12, restSec: 60),
  ExerciseInfo('Leg press', r'leg press', Muscle.legs, _w, reps: 10, restSec: 120, stepKg: 5),
  ExerciseInfo('Bulgarian split squat', r'bulgarian|split squat', Muscle.legs, _w, reps: 10, stepKg: 2),
  ExerciseInfo('Goblet squat', r'goblet', Muscle.legs, _w, reps: 12, stepKg: 2),
  ExerciseInfo('Front squat', r'front squat', Muscle.legs, _w, reps: 6, restSec: 150, stepKg: 5),
  ExerciseInfo('Bodyweight squats', r'(bodyweight|body weight|air|bw) squats?', Muscle.legs, _b, reps: 15, restSec: 60),
  ExerciseInfo('Back squat', r'squats?', Muscle.legs, _w, reps: 6, restSec: 150, stepKg: 5),
  ExerciseInfo('Lunges', r'lunges?', Muscle.legs, _b, reps: 12, restSec: 60),
  ExerciseInfo('Step-ups', r'step.?ups?', Muscle.legs, _b, reps: 10, restSec: 60),
  ExerciseInfo('Glute bridge', r'glute bridge', Muscle.legs, _b, reps: 15, restSec: 60),
  ExerciseInfo('Hip thrust', r'hip thrusts?', Muscle.legs, _w, reps: 10, stepKg: 5),
  ExerciseInfo('Calf raise', r'calf|calves', Muscle.legs, _w, reps: 15, restSec: 60, stepKg: 5),

  // Arms
  ExerciseInfo('Hammer curl', r'hammer', Muscle.arms, _w, reps: 12, restSec: 60, stepKg: 1),
  ExerciseInfo('Preacher curl', r'preacher', Muscle.arms, _w, reps: 10, restSec: 60, stepKg: 1),
  ExerciseInfo('Bicep curl', r'curls?\b|biceps?', Muscle.arms, _w, reps: 12, restSec: 60, stepKg: 1),
  ExerciseInfo('Triceps pushdown', r'push.?downs?|rope (push|ext)', Muscle.arms, _w, reps: 12, restSec: 60),
  ExerciseInfo('Skull crusher', r'skull|lying tricep', Muscle.arms, _w, reps: 10, restSec: 60, stepKg: 2),
  ExerciseInfo('Overhead triceps extension', r'triceps?', Muscle.arms, _w, reps: 12, restSec: 60, stepKg: 2),

  // Core
  ExerciseInfo('Side plank', r'side plank', Muscle.core, _t, seconds: 30, restSec: 30),
  ExerciseInfo('Plank', r'plank', Muscle.core, _t, seconds: 45, restSec: 45),
  ExerciseInfo('Hanging leg raise', r'leg raises?|knee raises?', Muscle.core, _b, reps: 12, restSec: 60),
  ExerciseInfo('Crunches', r'crunch|sit.?ups?', Muscle.core, _b, reps: 15, restSec: 45),
  ExerciseInfo('Russian twist', r'russian|twists?', Muscle.core, _b, reps: 20, restSec: 45),
  ExerciseInfo('Ab wheel', r'ab (wheel|roll)|roll.?outs?', Muscle.core, _b, reps: 10, restSec: 60),
  ExerciseInfo('Dead bug', r'dead.?bugs?', Muscle.core, _b, reps: 12, restSec: 45),
  ExerciseInfo('Mountain climbers', r'mountain', Muscle.core, _t, seconds: 30, restSec: 30),

  // Full body
  ExerciseInfo('Kettlebell swing', r'swings?', Muscle.fullBody, _w, reps: 15, restSec: 60, stepKg: 4),
  ExerciseInfo('Power clean', r'cleans?(?![a-z])', Muscle.fullBody, _w, reps: 5, restSec: 120),
  ExerciseInfo('Thrusters', r'thrusters?', Muscle.fullBody, _w, reps: 10),
  ExerciseInfo('Burpees', r'burpees?', Muscle.fullBody, _b, reps: 10, restSec: 60),
  ExerciseInfo("Farmer's walk", r'farmer|carry', Muscle.fullBody, _t, seconds: 40, restSec: 60),
  ExerciseInfo('Stretching', r'stretch|mobility|yoga|foam roll', Muscle.fullBody, _t, sets: 1, seconds: 600, restSec: 0),

  // Cardio
  ExerciseInfo('Jump rope', r'skipping|jump.?rope|skip.?rope', Muscle.cardio, _t, seconds: 60, restSec: 45),
  ExerciseInfo('Rowing machine', r'rowing|rower|\berg\b', Muscle.cardio, _t, sets: 1, seconds: 600, restSec: 0),
  ExerciseInfo('Cycling', r'cycl|bike|spin', Muscle.cardio, _t, sets: 1, seconds: 1200, restSec: 0),
  ExerciseInfo('Stair climber', r'stair', Muscle.cardio, _t, sets: 1, seconds: 600, restSec: 0),
  ExerciseInfo('Elliptical', r'elliptical|cross.?trainer', Muscle.cardio, _t, sets: 1, seconds: 900, restSec: 0),
  ExerciseInfo('Swimming', r'swim', Muscle.cardio, _t, sets: 1, seconds: 1800, restSec: 0),
  ExerciseInfo('HIIT intervals', r'hiit|interval|sprint', Muscle.cardio, _t, sets: 1, seconds: 900, restSec: 0),
  ExerciseInfo('Running', r'run|jog|treadmill', Muscle.cardio, _t, sets: 1, seconds: 1200, restSec: 0),
  ExerciseInfo('Brisk walk', r'walk', Muscle.cardio, _t, sets: 1, seconds: 1800, restSec: 0),
];

final _patterns = [for (final e in exerciseLibrary) RegExp(e.pattern)];

/// Smart entry: "db bench" → Dumbbell bench press, chest, 3 × 10, 90 s rest.
ExerciseInfo? guessExercise(String name) {
  final t = name.toLowerCase().trim();
  if (t.isEmpty) return null;
  for (var i = 0; i < exerciseLibrary.length; i++) {
    if (_patterns[i].hasMatch(t)) return exerciseLibrary[i];
  }
  return null;
}

/// The muscle an exercise trains, if it is a known one.
Muscle? muscleOf(String exercise) => guessExercise(exercise)?.muscle;

/// Library exercises matching what you typed (by name or meaning), or all
/// exercises for [muscle] when nothing is typed.
List<ExerciseInfo> searchExercises(String query, {Muscle? muscle, int limit = 12}) {
  final q = query.toLowerCase().trim();
  final guess = guessExercise(q);
  final out = <ExerciseInfo>[
    if (guess != null && (muscle == null || guess.muscle == muscle)) guess,
    for (final e in exerciseLibrary)
      if (e != guess &&
          (muscle == null || e.muscle == muscle) &&
          (q.isEmpty || e.name.toLowerCase().contains(q)))
        e,
  ];
  return out.take(limit).toList();
}
