/// Which muscles each library exercise works, for the muscle map.
library;

import 'exercise_library.dart';
import 'training_types.dart';

/// Which side of the body a muscle shows on in the muscle map.
enum BodySide { front, back }

/// A muscle group on the muscle map: finer than [Muscle], which only sorts
/// exercises into broad areas.
enum MuscleRegion {
  chest('Chest', {BodySide.front}),
  frontDelts('Front shoulders', {BodySide.front}),
  sideDelts('Side shoulders', {BodySide.front, BodySide.back}),
  rearDelts('Rear shoulders', {BodySide.back}),
  biceps('Biceps', {BodySide.front}),
  triceps('Triceps', {BodySide.back}),
  forearms('Forearms', {BodySide.front, BodySide.back}),
  abs('Abs', {BodySide.front}),
  obliques('Obliques', {BodySide.front}),
  traps('Traps', {BodySide.back}),
  lats('Lats', {BodySide.back}),
  lowerBack('Lower back', {BodySide.back}),
  glutes('Glutes', {BodySide.back}),
  quads('Quads', {BodySide.front}),
  adductors('Inner thighs', {BodySide.front}),
  hamstrings('Hamstrings', {BodySide.back}),
  calves('Calves', {BodySide.front, BodySide.back});

  const MuscleRegion(this.label, this.sides);

  /// The name shown in the legend.
  final String label;

  /// The views of the body it can be seen in.
  final Set<BodySide> sides;
}

/// The muscles an exercise works: [primary] do most of the work,
/// [secondary] help or hold steady.
class MuscleWork {
  const MuscleWork(this.primary, [this.secondary = const {}]);

  /// The muscles doing most of the work, drawn strong on the map.
  final Set<MuscleRegion> primary;

  /// The muscles that help or hold steady, drawn light.
  final Set<MuscleRegion> secondary;

  /// Nothing marked, for names the app can't place.
  static const none = MuscleWork({});

  /// Whether nothing is marked.
  bool get isEmpty => primary.isEmpty && secondary.isEmpty;

  /// Every marked muscle, the main ones first.
  List<MuscleRegion> get all => [...primary, ...secondary.where((r) => !primary.contains(r))];
}

/// The muscles [exercise] works: the library's match, else a broad guess from
/// its muscle group, else none.
MuscleWork musclesFor(String exercise) {
  final info = guessExercise(exercise);
  if (info == null) return MuscleWork.none;
  return exerciseMuscles[info.name] ?? _byGroup[info.muscle] ?? MuscleWork.none;
}

/// A broad guess at the muscles an exercise for [muscle] works, for one
/// without its own map.
MuscleWork musclesOfGroup(Muscle muscle) => _byGroup[muscle] ?? MuscleWork.none;

const _byGroup = <Muscle, MuscleWork>{
  Muscle.chest: MuscleWork({_R.chest}, {_R.frontDelts, _R.triceps}),
  Muscle.back: MuscleWork({_R.lats}, {_R.traps, _R.biceps}),
  Muscle.shoulders: MuscleWork({_R.frontDelts, _R.sideDelts}, {_R.triceps}),
  Muscle.arms: MuscleWork({_R.biceps, _R.triceps}, {_R.forearms}),
  Muscle.legs: MuscleWork({_R.quads, _R.glutes}, {_R.hamstrings, _R.calves}),
  Muscle.core: MuscleWork({_R.abs}, {_R.obliques}),
  Muscle.cardio: MuscleWork({_R.quads, _R.calves}, {_R.glutes, _R.hamstrings}),
  Muscle.fullBody: MuscleWork({_R.glutes, _R.quads}, {_R.abs, _R.frontDelts}),
};

/// Shorter name for the tables below.
typedef _R = MuscleRegion;

/// Every library exercise's muscles, by its name in the library.
const exerciseMuscles = <String, MuscleWork>{
  // Chest.
  'Bench press': MuscleWork({_R.chest}, {_R.frontDelts, _R.triceps}),
  'Dumbbell bench press': MuscleWork({_R.chest}, {_R.frontDelts, _R.triceps}),
  'Incline dumbbell press': MuscleWork({_R.chest, _R.frontDelts}, {_R.triceps}),
  'Close-grip bench press': MuscleWork({_R.triceps, _R.chest}, {_R.frontDelts}),
  'Chest fly': MuscleWork({_R.chest}, {_R.frontDelts}),
  'Push-ups': MuscleWork({_R.chest, _R.triceps}, {_R.frontDelts, _R.abs}),
  'Dips': MuscleWork({_R.chest, _R.triceps}, {_R.frontDelts}),

  // Back.
  'Deadlift': MuscleWork({_R.glutes, _R.hamstrings, _R.lowerBack}, {_R.quads, _R.traps, _R.lats, _R.forearms}),
  'Romanian deadlift': MuscleWork({_R.hamstrings, _R.glutes}, {_R.lowerBack, _R.forearms}),
  'Pull-ups': MuscleWork({_R.lats, _R.biceps}, {_R.rearDelts, _R.traps, _R.forearms}),
  'Lat pulldown': MuscleWork({_R.lats}, {_R.biceps, _R.rearDelts}),
  'Seated cable row': MuscleWork({_R.lats, _R.traps}, {_R.biceps, _R.rearDelts}),
  'Dumbbell row': MuscleWork({_R.lats}, {_R.traps, _R.biceps, _R.rearDelts}),
  'Barbell row': MuscleWork({_R.lats, _R.traps}, {_R.rearDelts, _R.biceps, _R.lowerBack}),
  'Back extension': MuscleWork({_R.lowerBack}, {_R.glutes, _R.hamstrings}),

  // Shoulders.
  'Overhead press': MuscleWork({_R.frontDelts}, {_R.sideDelts, _R.triceps, _R.traps}),
  'Arnold press': MuscleWork({_R.frontDelts, _R.sideDelts}, {_R.triceps}),
  'Lateral raise': MuscleWork({_R.sideDelts}, {_R.frontDelts, _R.traps}),
  'Front raise': MuscleWork({_R.frontDelts}, {_R.sideDelts, _R.chest}),
  'Rear delt fly': MuscleWork({_R.rearDelts}, {_R.traps}),
  'Face pull': MuscleWork({_R.rearDelts}, {_R.traps, _R.sideDelts}),
  'Upright row': MuscleWork({_R.sideDelts, _R.traps}, {_R.frontDelts, _R.biceps}),
  'Shrugs': MuscleWork({_R.traps}, {_R.forearms}),

  // Legs.
  'Back squat': MuscleWork({_R.quads, _R.glutes}, {_R.adductors, _R.hamstrings, _R.lowerBack}),
  'Front squat': MuscleWork({_R.quads}, {_R.glutes, _R.adductors, _R.abs}),
  'Goblet squat': MuscleWork({_R.quads, _R.glutes}, {_R.adductors, _R.abs}),
  'Bodyweight squats': MuscleWork({_R.quads, _R.glutes}, {_R.adductors, _R.hamstrings}),
  'Leg press': MuscleWork({_R.quads, _R.glutes}, {_R.hamstrings, _R.adductors}),
  'Lunges': MuscleWork({_R.quads, _R.glutes}, {_R.hamstrings, _R.adductors, _R.calves}),
  'Bulgarian split squat': MuscleWork({_R.quads, _R.glutes}, {_R.adductors, _R.hamstrings}),
  'Step-ups': MuscleWork({_R.quads, _R.glutes}, {_R.hamstrings, _R.calves}),
  'Leg extension': MuscleWork({_R.quads}),
  'Leg curl': MuscleWork({_R.hamstrings}, {_R.calves}),
  'Glute bridge': MuscleWork({_R.glutes}, {_R.hamstrings}),
  'Hip thrust': MuscleWork({_R.glutes}, {_R.hamstrings, _R.quads}),
  'Calf raise': MuscleWork({_R.calves}),

  // Arms.
  'Bicep curl': MuscleWork({_R.biceps}, {_R.forearms}),
  'Hammer curl': MuscleWork({_R.biceps, _R.forearms}),
  'Preacher curl': MuscleWork({_R.biceps}, {_R.forearms}),
  'Triceps pushdown': MuscleWork({_R.triceps}),
  'Skull crusher': MuscleWork({_R.triceps}),
  'Overhead triceps extension': MuscleWork({_R.triceps}),

  // Core.
  'Plank': MuscleWork({_R.abs}, {_R.obliques, _R.frontDelts}),
  'Side plank': MuscleWork({_R.obliques}, {_R.abs, _R.glutes}),
  'Crunches': MuscleWork({_R.abs}, {_R.obliques}),
  'Hanging leg raise': MuscleWork({_R.abs}, {_R.obliques, _R.forearms}),
  'Russian twist': MuscleWork({_R.obliques}, {_R.abs}),
  'Ab wheel': MuscleWork({_R.abs}, {_R.lats, _R.obliques}),
  'Dead bug': MuscleWork({_R.abs}, {_R.obliques}),
  'Mountain climbers': MuscleWork({_R.abs}, {_R.quads, _R.frontDelts, _R.obliques}),

  // Full body.
  'Kettlebell swing': MuscleWork({_R.glutes, _R.hamstrings}, {_R.lowerBack, _R.forearms, _R.abs}),
  'Power clean': MuscleWork({_R.glutes, _R.hamstrings, _R.traps}, {_R.quads, _R.lowerBack, _R.calves}),
  'Thrusters': MuscleWork({_R.quads, _R.glutes, _R.frontDelts}, {_R.triceps, _R.sideDelts, _R.abs}),
  'Burpees': MuscleWork({_R.quads, _R.chest}, {_R.glutes, _R.triceps, _R.abs, _R.calves}),
  "Farmer's walk": MuscleWork({_R.forearms, _R.traps}, {_R.obliques, _R.glutes, _R.calves}),
  'Stretching': MuscleWork({_R.hamstrings}, {_R.lowerBack, _R.calves}),

  // Cardio.
  'Running': MuscleWork({_R.quads, _R.calves}, {_R.hamstrings, _R.glutes}),
  'Brisk walk': MuscleWork({_R.glutes, _R.calves}, {_R.quads, _R.hamstrings}),
  'Cycling': MuscleWork({_R.quads}, {_R.glutes, _R.hamstrings, _R.calves}),
  'Rowing machine': MuscleWork({_R.lats, _R.quads}, {_R.glutes, _R.hamstrings, _R.biceps, _R.rearDelts}),
  'Swimming': MuscleWork({_R.lats, _R.frontDelts}, {_R.triceps, _R.chest, _R.abs, _R.quads}),
  'Jump rope': MuscleWork({_R.calves}, {_R.quads, _R.forearms}),
  'Stair climber': MuscleWork({_R.glutes, _R.quads}, {_R.calves, _R.hamstrings}),
  'Elliptical': MuscleWork({_R.quads, _R.glutes}, {_R.hamstrings, _R.calves}),
  'HIIT intervals': MuscleWork({_R.quads, _R.calves}, {_R.sideDelts, _R.glutes}),
};
