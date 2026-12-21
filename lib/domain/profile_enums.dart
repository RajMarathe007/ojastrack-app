enum Sex {
  male('Male'),
  female('Female');

  const Sex(this.label);
  final String label;
}

enum Goal {
  loseFat('Lose fat', 'Drop body fat, keep your muscle'),
  maintain('Maintain', 'Stay strong and steady'),
  buildMuscle('Build muscle', 'Lean gain with extra protein');

  const Goal(this.label, this.description);
  final String label;
  final String description;
}

enum ActivityLevel {
  sedentary('Mostly sitting', 'Desk job, little exercise', 1.2),
  light('Lightly active', 'Exercise 1–2 days a week', 1.375),
  moderate('Moderately active', 'Exercise 3–4 days a week', 1.55),
  active('Very active', 'Exercise 5–6 days a week', 1.725),
  athlete('Athlete', 'Hard training most days', 1.9);

  const ActivityLevel(this.label, this.description, this.multiplier);
  final String label;
  final String description;

  /// Mifflin-St Jeor activity multiplier.
  final double multiplier;
}
