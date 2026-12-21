/// Basic training types shared by the database and the UI.
library;

/// How an exercise is measured.
enum ExerciseKind {
  weighted('Weight × reps'),
  bodyweight('Reps'),
  timed('Time');

  const ExerciseKind(this.label);
  final String label;
}

/// The main area an exercise trains, for the weekly muscle balance.
enum Muscle {
  chest('Chest'),
  back('Back'),
  shoulders('Shoulders'),
  arms('Arms'),
  legs('Legs'),
  core('Core'),
  cardio('Cardio'),
  fullBody('Full body');

  const Muscle(this.label);
  final String label;

  /// Muscles counted in sets per week (cardio is counted in minutes).
  static const strength = [chest, back, shoulders, arms, legs, core];
}
