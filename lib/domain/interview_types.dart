/// Kinds and states for job applications and their interview rounds.
library;

/// Where an application stands.
enum AppStage {
  wishlist('Wishlist'),
  applied('Applied'),
  screening('Screening'),
  interviewing('Interviewing'),
  offer('Offer'),
  accepted('Accepted'),
  rejected('Rejected'),
  withdrawn('Withdrawn');

  const AppStage(this.label);
  final String label;

  /// Still going: not decided yet.
  bool get isOpen => index <= offer.index;
}

/// What a round is.
enum RoundKind {
  onlineTest('Online test'),
  phone('Phone screen'),
  technical('Technical'),
  coding('Coding'),
  systemDesign('System design'),
  managerial('Managerial'),
  hr('HR'),
  other('Other');

  const RoundKind(this.label);
  final String label;
}

/// How a round went.
enum RoundResult {
  upcoming('Upcoming'),
  waiting('Waiting to hear'),
  passed('Passed'),
  failed('Not through');

  const RoundResult(this.label);
  final String label;
}
