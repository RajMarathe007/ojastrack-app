/// Kinds for weigh-ins and the photos you take in the app.
library;

/// What a photo shows; it stays on the phone and in backups, never on a server.
enum PhotoKind {
  /// Your body, next to your weight (front, side or back).
  progress('Progress'),

  /// A plate you logged.
  meal('Meal'),

  /// You, in the corner of the app.
  profile('Profile'),

  /// Your form, a machine's settings or your setup for an exercise.
  exercise('Exercise');

  const PhotoKind(this.label);
  final String label;
}

/// The angle of a progress photo, so before and after line up.
enum BodyPose {
  front('Front'),
  side('Side'),
  back('Back');

  const BodyPose(this.label);
  final String label;
}

/// Where a weigh-in came from.
abstract final class BodySource {
  static const manual = 'manual';

  /// Read from Samsung Health through Health Connect.
  static const health = 'health';
}
