import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../domain/progress.dart';
import '../../domain/schedule_types.dart';
import '../../domain/week_review.dart';
import 'review_repository.dart';

/// Your weekly reviews, live from the database: which weeks are reviewed,
/// whether this week's review is due, and the focus you chose for this week.
class ReviewController extends ChangeNotifier {
  ReviewController(OjasDatabase db, this._clock, {ReviewRepository? repo}) : repo = repo ?? ReviewRepository(db) {
    _sub = this.repo.watchAll().listen((rows) {
      reviews = rows;
      _byWeek = {for (final r in rows) r.weekKey: r};
      _done = {for (final r in rows) if (r.done) r.weekKey};
      _loaded = true;
      notifyListeners();
    });
  }

  final OjasClock _clock;

  /// Where the reviews are kept.
  final ReviewRepository repo;
  late final StreamSubscription<List<WeekReview>> _sub;
  bool _loaded = false;

  /// Every review, drafts included, newest week first.
  List<WeekReview> reviews = const [];
  Map<String, WeekReview> _byWeek = const {};
  Set<String> _done = const {};

  /// The saved reviews have been read at least once.
  bool get loaded => _loaded;

  /// The Mondays ("yyyy-mm-dd") of the weeks you've reviewed.
  Set<String> get doneWeekStarts => _done;

  /// Finished reviews, newest week first.
  List<WeekReview> get history => [for (final r in reviews) if (r.done) r];

  /// The review (or draft) of the week starting [weekStart].
  WeekReview? reviewOf(DateTime weekStart) => _byWeek[dateKey(weekStart)];

  /// Whether Today should offer the review at [now] (Sunday 5 PM to Monday).
  bool promptDue(DateTime now) => _loaded && reviewDue(now, _done);

  /// The week the review prompt at [now] is for, or null when none is due.
  DateTime? dueWeek(DateTime now) => promptDue(now) ? reviewWeekAt(now) : null;

  /// This week's focus: last week's finished review, when it chose an area
  /// or wrote an intention.
  WeekReview? focusFor(DateTime now) {
    final monday = weekStart(now);
    final r = reviewOf(DateTime(monday.year, monday.month, monday.day - 7));
    return r != null && r.done && (r.focus != null || r.hasIntention) ? r : null;
  }

  /// When the next Sunday reminder should ring (see [nextReviewReminder]).
  DateTime? nextReminder({int atMin = ReviewPrefs.defaultAtMin}) =>
      nextReviewReminder(_clock.now, _done, atMin: atMin);

  /// Saves [review]. With [finish] it is marked done now (a review finished
  /// before keeps its first time); otherwise it stays as done as it was, so
  /// a draft stays a draft. Returns the row's id.
  Future<String> save(WeekReview review, {bool finish = false}) {
    final before = reviewOf(review.weekStart)?.doneAt;
    return repo.upsert(WeekReview(
      weekStart: review.weekStart,
      rating: review.rating,
      wentWell: review.wentWell,
      toChange: review.toChange,
      focus: review.focus,
      intention: review.intention,
      doneAt: before ?? (finish ? _clock.now : null),
    ));
  }

  /// Soft-deletes the review of [weekStart]; [restore] undoes it.
  Future<void> remove(DateTime weekStart) => repo.delete(weekStart);

  /// Brings back the review of [weekStart] removed a moment ago (undo).
  Future<void> restore(DateTime weekStart) => repo.restore(weekStart);

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

/// Puts the [ReviewController] above the app's screens (see app.dart).
class ReviewScope extends InheritedNotifier<ReviewController> {
  const ReviewScope({super.key, required ReviewController controller, required super.child})
      : super(notifier: controller);

  /// Returns the controller without rebuilding on changes; listen explicitly.
  static ReviewController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ReviewScope>()!.notifier!;

  /// Like [of], for places that may be shown without it.
  static ReviewController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ReviewScope>()?.notifier;

  /// Returns the controller and rebuilds when reviews change.
  static ReviewController watch(BuildContext context) => maybeWatch(context)!;

  /// Like [watch], for screens that may be shown without it, such as Today
  /// or Progress in a test: null then, and nothing to rebuild for.
  static ReviewController? maybeWatch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReviewScope>()?.notifier;
}
