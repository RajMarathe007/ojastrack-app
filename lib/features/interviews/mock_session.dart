import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;

import '../../data/db/database.dart';
import '../../domain/interviews.dart';
import '../../domain/prep_types.dart';
import '../prep/prep_controller.dart';

/// Every flash card in a track's lessons, in course order.
List<PrepCardRow> cardsOfTrack(PrepController prep, String trackId) => [
      for (final l in prep.itemsOf(trackId)) ...prep.cardsOf(l.id),
    ];

/// One mock interview, from the questions picked to the score saved.
///
/// Ratings reach the cards lesson by lesson, as soon as a lesson's questions
/// are all answered, the same way revision records them: a finished lesson
/// moves along its revision schedule, and a lesson still being learned only
/// has its cards marked. The end saves the score with your other Prep scores.
class MockSession {
  MockSession._(this._prep, this.track, this.cards, this.startedAt);

  /// Picks up to [count] questions from [trackId]'s flash cards, the weak and
  /// due ones first. Null when the track is gone or has no cards.
  static MockSession? start(
    PrepController prep,
    String trackId,
    int count,
    DateTime now, {
    math.Random? random,
  }) {
    final track = prep.trackById(trackId);
    if (track == null) return null;
    final due = {
      for (final l in prep.dueLessons)
        if (l.trackId == trackId) l.id,
    };
    final cards = pickMockCards(cardsOfTrack(prep, trackId), count: count, dueLessonIds: due, random: random);
    return cards.isEmpty ? null : MockSession._(prep, track, cards, now);
  }

  final PrepController _prep;
  final PrepTrackRow track;

  /// The questions, in the order they are asked.
  final List<PrepCardRow> cards;
  final DateTime startedAt;

  /// Ratings so far, by card id.
  final results = <String, Recall>{};

  final _reviewed = <String>{};
  final _writes = <Future<void>>[];
  bool _ended = false;
  String? _scoreId;

  int get answered => results.length;
  bool get isOver => _ended;

  /// The saved score's id, once there is one.
  String? get scoreId => _scoreId;

  Map<Recall, int> get counts => {
        for (final r in Recall.values) r: results.values.where((x) => x == r).length,
      };

  double get points => mockPoints(results.values);

  /// Points out of the questions answered, from 0 to 1.
  double get fraction => answered == 0 ? 0 : points / answered;

  /// Lessons with missed or shaky answers, worst first.
  List<WeakLesson> get weak => weakLessons(results, {for (final c in cards) c.id: c.lessonId});

  /// Records the rating for [card] at once; a lesson whose questions are
  /// all rated is saved in the background, and [finish] waits for it.
  Future<void> rate(PrepCardRow card, Recall recall, DateTime now) {
    if (_ended) return Future.value();
    results[card.id] = recall;
    final write = _review(now);
    _writes.add(write);
    return write;
  }

  Future<void> _review(DateTime now, {bool all = false}) async {
    final byLesson = <String, Map<String, Recall>>{};
    for (final c in cards) {
      final r = results[c.id];
      if (r != null) (byLesson[c.lessonId] ??= {})[c.id] = r;
    }
    for (final MapEntry(key: lessonId, value: rated) in byLesson.entries) {
      if (_reviewed.contains(lessonId)) continue;
      final complete = cards.where((c) => c.lessonId == lessonId).every((c) => results.containsKey(c.id));
      if (!complete && !all) continue;
      _reviewed.add(lessonId);
      final lesson = _prep.lessonById(lessonId);
      if (lesson == null) continue;
      if (lesson.doneAt != null) {
        await _prep.reviewLesson(lesson, rated);
      } else {
        await _markCards(rated, now);
      }
    }
  }

  /// Marks the cards of a lesson not finished yet, leaving its schedule be.
  Future<void> _markCards(Map<String, Recall> rated, DateTime now) {
    final byId = {for (final c in _prep.cardsOf(cards.firstWhere((c) => rated.containsKey(c.id)).lessonId)) c.id: c};
    return _prep.repo.updateCards({
      for (final MapEntry(key: id, value: r) in rated.entries)
        if (byId[id] case final c?)
          id: PrepCardsCompanion(
            lastResult: Value(r),
            reviewedAt: Value(now),
            missedCount: Value(c.missedCount + (r == Recall.missed ? 1 : 0)),
          ),
    });
  }

  /// Ends the interview: saves any ratings not saved yet and, when at least
  /// one question was answered, the score with a note naming the track and
  /// the lessons to go over.
  Future<void> finish(DateTime now) async {
    if (_ended) return;
    _ended = true;
    await Future.wait(_writes);
    await _review(now, all: true);
    if (results.isEmpty) return;
    final weakTitles = [
      for (final w in weak)
        if (_prep.lessonById(w.lessonId) case final l?) l.title,
    ];
    _scoreId = await _prep.addScore(
      kind: ScoreKind.mock,
      title: '${track.name} mock interview · $answered ${answered == 1 ? 'question' : 'questions'}',
      score: points,
      maxScore: answered.toDouble(),
      trackId: track.id,
      notes: mockNote(track.name, counts, weakTitles),
    );
  }
}
