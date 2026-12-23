import 'package:drift/drift.dart';

import '../../data/db/database.dart';
import '../../domain/schedule_types.dart';
import '../../domain/week_review.dart';

/// Your weekly reviews in the database: one row per week, found by its
/// Monday. Deleting is a soft delete, so a sync can pass it on; saving a
/// week again brings its row back rather than adding a second one.
///
/// The row's `score` holds how the week felt, 1 (rough) to 5 (great); the
/// week's Day Score is worked out from your history whenever it's shown.
class ReviewRepository {
  ReviewRepository(this._db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final OjasDatabase _db;

  /// The time written to createdAt, updatedAt and deletedAt.
  final DateTime Function() _now;

  /// Every review that isn't deleted, drafts included, newest week first.
  Stream<List<WeekReview>> watchAll() => (_db.select(_db.weeklyReviews)
        ..where((r) => r.deletedAt.isNull())
        ..orderBy([(r) => OrderingTerm.desc(r.weekStart)]))
      .watch()
      .map((rows) => [for (final r in rows) reviewOfRow(r)]);

  /// Finished reviews, newest week first.
  Future<List<WeekReview>> history() async => [
        for (final r in await watchAll().first)
          if (r.done) r,
      ];

  /// The review of the week starting [weekStart], or null.
  Future<WeekReview?> get(DateTime weekStart) async {
    final row = await (_db.select(_db.weeklyReviews)
          ..where((r) => r.weekStart.equals(dateKey(weekStart)) & r.deletedAt.isNull()))
        .getSingleOrNull();
    return row == null ? null : reviewOfRow(row);
  }

  /// Saves [review] as its week's review and returns the row's id: the
  /// week's row is updated (and brought back if it was deleted), or added.
  /// Empty text is stored as null. A finished review keeps when it was first
  /// done, so a later save (a draft kept on the way out, written from a
  /// copy that hadn't caught up yet) can't turn it back into a draft.
  Future<String> upsert(WeekReview review) => _db.transaction(() async {
        final key = review.weekKey;
        final now = _now();
        final existing = await (_db.select(_db.weeklyReviews)..where((r) => r.weekStart.equals(key))).getSingleOrNull();
        final firstDone = existing == null || existing.deletedAt != null ? null : existing.doneAt;
        final values = WeeklyReviewsCompanion(
          score: Value(review.rating),
          wentWell: Value(_clean(review.wentWell)),
          toChange: Value(_clean(review.toChange)),
          focusArea: Value(review.focus?.name),
          intention: Value(_clean(review.intention)),
          doneAt: Value(firstDone ?? review.doneAt),
          deletedAt: const Value(null),
          updatedAt: Value(now),
        );
        if (existing == null) {
          final row = await _db
              .into(_db.weeklyReviews)
              .insertReturning(values.copyWith(weekStart: Value(key), createdAt: Value(now)));
          return row.id;
        }
        await (_db.update(_db.weeklyReviews)..where((r) => r.id.equals(existing.id))).write(values);
        return existing.id;
      });

  /// Soft-deletes the review of the week starting [weekStart].
  Future<void> delete(DateTime weekStart) {
    final now = _now();
    return (_db.update(_db.weeklyReviews)
          ..where((r) => r.weekStart.equals(dateKey(weekStart)) & r.deletedAt.isNull()))
        .write(WeeklyReviewsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  /// Brings back a review deleted with [delete].
  Future<void> restore(DateTime weekStart) =>
      (_db.update(_db.weeklyReviews)..where((r) => r.weekStart.equals(dateKey(weekStart)) & r.deletedAt.isNotNull()))
          .write(WeeklyReviewsCompanion(deletedAt: const Value(null), updatedAt: Value(_now())));

  static String? _clean(String? text) {
    final t = text?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}

/// A review as the app uses it, from its database row.
WeekReview reviewOfRow(WeeklyReviewRow r) => WeekReview(
      id: r.id,
      weekStart: parseDateKey(r.weekStart),
      rating: r.score == null || r.score! < 1 || r.score! > 5 ? null : r.score,
      wentWell: r.wentWell,
      toChange: r.toChange,
      focus: areaNamed(r.focusArea),
      intention: r.intention,
      doneAt: r.doneAt,
    );
