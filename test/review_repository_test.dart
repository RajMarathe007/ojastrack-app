import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/progress.dart';
import 'package:ojastrack/domain/week_review.dart';
import 'package:ojastrack/features/review/review_controller.dart';
import 'package:ojastrack/features/review/review_repository.dart';

import 'revision_screen_test.dart' show until;

void main() {
  late OjasDatabase db;
  late ReviewRepository repo;
  var now = DateTime(2026, 12, 20, 19, 30);

  setUp(() {
    db = OjasDatabase(NativeDatabase.memory());
    now = DateTime(2026, 12, 20, 19, 30);
    repo = ReviewRepository(db, now: () => now);
  });
  tearDown(() => db.close());

  final week = DateTime(2026, 12, 14);

  test('upsert adds a week once, then updates the same row', () async {
    final id = await repo.upsert(WeekReview(weekStart: week, rating: 4, wentWell: '  Water every day  ', focus: Area.water));
    var row = await db.select(db.weeklyReviews).getSingle();
    expect(row.id, id);
    expect(row.weekStart, '2026-12-14');
    expect((row.score, row.wentWell, row.toChange, row.focusArea, row.doneAt), (4, 'Water every day', null, 'water', null));
    expect(row.createdAt, now);

    now = now.add(const Duration(minutes: 3));
    final again = await repo.upsert(WeekReview(
      weekStart: week,
      rating: 5,
      wentWell: 'Water every day',
      toChange: 'Sleep earlier',
      intention: 'Lights out by 10:30 PM',
      doneAt: now,
    ));
    expect(again, id);
    row = await db.select(db.weeklyReviews).getSingle();
    expect((row.score, row.toChange, row.focusArea, row.intention), (5, 'Sleep earlier', null, 'Lights out by 10:30 PM'));
    expect((row.doneAt, row.updatedAt), (now, now));

    final read = (await repo.get(week))!;
    expect((read.rating, read.focus, read.done, read.intention), (5, null, true, 'Lights out by 10:30 PM'));
    expect(await repo.get(DateTime(2026, 12, 7)), isNull);
  });

  test('history lists finished weeks, newest first; drafts stay out', () async {
    await repo.upsert(WeekReview(weekStart: DateTime(2026, 11, 30), rating: 3, doneAt: now));
    await repo.upsert(WeekReview(weekStart: week, rating: 4, doneAt: now));
    await repo.upsert(WeekReview(weekStart: DateTime(2026, 12, 7), wentWell: 'Draft'));
    expect([for (final r in await repo.history()) r.weekKey], ['2026-12-14', '2026-11-30']);
    expect([for (final r in await repo.watchAll().first) r.weekKey], ['2026-12-14', '2026-12-07', '2026-11-30']);
  });

  test('delete is soft; saving the week again brings its row back', () async {
    final id = await repo.upsert(WeekReview(weekStart: week, rating: 2, doneAt: now));
    now = now.add(const Duration(minutes: 1));
    await repo.delete(week);
    final gone = await db.select(db.weeklyReviews).getSingle();
    expect((gone.deletedAt, gone.updatedAt), (now, now));
    expect(await repo.get(week), isNull);
    expect(await repo.history(), isEmpty);

    await repo.restore(week);
    expect((await repo.get(week))!.rating, 2);

    await repo.delete(week);
    // One row per week: a new review of a deleted week reuses it.
    expect(await repo.upsert(WeekReview(weekStart: week, rating: 4)), id);
    final rows = await db.select(db.weeklyReviews).get();
    expect(rows, hasLength(1));
    expect((rows.single.deletedAt, rows.single.score, rows.single.doneAt), (null, 4, null));
  });

  test('a finished review stays finished, with when it was first done', () async {
    final done = now;
    await repo.upsert(WeekReview(weekStart: week, rating: 4, doneAt: done));

    // A draft written from a copy that hadn't seen the finish yet.
    now = now.add(const Duration(seconds: 2));
    await repo.upsert(WeekReview(weekStart: week, rating: 5, wentWell: 'Water most days'));
    var row = await db.select(db.weeklyReviews).getSingle();
    expect((row.score, row.wentWell, row.doneAt, row.updatedAt), (5, 'Water most days', done, now));

    // Finished again later: still the first time.
    now = now.add(const Duration(minutes: 5));
    await repo.upsert(WeekReview(weekStart: week, rating: 5, doneAt: now));
    row = await db.select(db.weeklyReviews).getSingle();
    expect((row.doneAt, row.updatedAt), (done, now));
  });

  test('a stored score outside 1 to 5 reads as not rated', () async {
    await db.into(db.weeklyReviews).insert(WeeklyReviewsCompanion.insert(weekStart: '2026-12-14', score: const Value(72)));
    expect((await repo.get(week))!.rating, isNull);
  });

  test('the controller keeps a draft a draft and a finished review its first time', () async {
    final clock = OjasClock();
    final reviews = ReviewController(db, clock, repo: repo);
    addTearDown(() {
      reviews.dispose();
      clock.dispose();
    });
    await reviews.save(WeekReview(weekStart: week, rating: 3));
    await until(reviews, () => reviews.reviewOf(week)?.rating == 3);
    expect(reviews.reviewOf(week)!.done, isFalse);
    expect(reviews.doneWeekStarts, isEmpty);

    await reviews.save(WeekReview(weekStart: week, rating: 4), finish: true);
    await until(reviews, () => reviews.reviewOf(week)?.rating == 4);
    final first = reviews.reviewOf(week)!.doneAt!;
    expect(reviews.doneWeekStarts, {'2026-12-14'});
    expect(reviews.history.single.rating, 4);

    // Editing later, finished or not, keeps when it was first done.
    await reviews.save(WeekReview(weekStart: week, rating: 5, focus: Area.protein));
    await until(reviews, () => reviews.reviewOf(week)?.rating == 5);
    expect(reviews.reviewOf(week)!.doneAt, first);
    expect(reviews.focusFor(DateTime(2026, 12, 23, 9))!.focus, Area.protein);
    expect(reviews.focusFor(DateTime(2026, 12, 16, 9)), isNull);
    expect(reviews.promptDue(DateTime(2026, 12, 21, 9)), isFalse);
    expect(reviews.promptDue(DateTime(2026, 12, 27, 18)), isTrue);
    expect(reviews.dueWeek(DateTime(2026, 12, 27, 18)), DateTime(2026, 12, 21));
  });
}
