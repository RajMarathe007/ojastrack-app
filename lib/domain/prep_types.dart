/// Kinds and states for study tracks (the Prep tab).
library;

/// A track runs now, waits its turn, or is finished.
enum TrackStatus {
  active('Active'),
  next('Up next'),
  done('Done');

  const TrackStatus(this.label);
  final String label;
}

/// What an item in a module is.
enum LessonKind {
  lesson('Lesson'),
  project('Project'),
  assessment('Assessment'),
  milestone('Milestone');

  const LessonKind(this.label);
  final String label;
}

/// What a focus block was spent on.
enum FocusMode {
  learn('Learn'),
  practise('Practise'),
  revise('Revise');

  const FocusMode(this.label);
  final String label;
}

enum Difficulty {
  easy('Easy'),
  medium('Medium'),
  hard('Hard');

  const Difficulty(this.label);
  final String label;
}

enum ScoreKind {
  assessment('Module assessment'),
  quiz('Quiz'),
  mock('Mock interview'),
  online('Online assessment'),
  contest('Contest');

  const ScoreKind(this.label);
  final String label;
}

/// How well you remembered a card.
enum Recall {
  gotIt('Got it'),
  shaky('Shaky'),
  missed('Missed');

  const Recall(this.label);
  final String label;
}

/// The four steps of a lesson, stored as bits: learn it, practise it, save
/// notes, answer the interview questions.
abstract final class Ticks {
  static const learned = 1, practised = 2, notes = 4, qa = 8;
  static const all = learned | practised | notes | qa;

  /// A lesson counts as done once it is learned and practised.
  static const done = learned | practised;

  static const labels = {learned: 'Learned', practised: 'Practised', notes: 'Notes saved', qa: 'Interview Q&A'};

  static bool has(int ticks, int tick) => ticks & tick == tick;
}
