import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/interview_types.dart';
import 'package:ojastrack/domain/interviews.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/interviews/interview_repository.dart';
import 'package:ojastrack/features/interviews/interviews_controller.dart';
import 'package:ojastrack/features/interviews/mock_session.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';

import 'support/interviews_rig.dart' show goNotes, until;

void main() {
  late OjasDatabase db;
  late OjasClock clock;
  late InterviewsController ctrl;

  /// What the repository stamps changes with; tests move it on.
  var stamp = DateTime(2026, 12, 23, 9, 30);

  setUp(() async {
    db = OjasDatabase(NativeDatabase.memory());
    clock = OjasClock();
    ctrl = InterviewsController(db, clock, repository: InterviewRepository(db, now: () => stamp));
    await until(ctrl, () => ctrl.loaded);
  });

  tearDown(() async {
    ctrl.dispose();
    clock.dispose();
    await db.close();
  });

  Future<ApplicationRow> add(String company, {AppStage stage = AppStage.applied, String? appliedDay}) async {
    final id = await ctrl.addApplication(
      ApplicationDraft(company: company, role: 'Go developer', stage: stage, appliedDay: appliedDay),
    );
    await until(ctrl, () => ctrl.applicationById(id) != null);
    return ctrl.applicationById(id)!;
  }

  /// Waits until [a] as the controller has it passes [test].
  Future<ApplicationRow> fresh(ApplicationRow a, bool Function(ApplicationRow a) test) async {
    await until(ctrl, () {
      final x = ctrl.applicationById(a.id);
      return x != null && test(x);
    });
    return ctrl.applicationById(a.id)!;
  }

  /// The row as stored, deleted or not.
  Future<ApplicationRow> stored(String id) =>
      (db.select(db.jobApplications)..where((a) => a.id.equals(id))).getSingle();

  test('applications are added tidy, edited and soft-deleted with their rounds', () async {
    final id = await ctrl.addApplication(const ApplicationDraft(
      company: '  Acme Software  ',
      role: ' Backend engineer ',
      link: ' ',
      location: 'Pune',
      appliedDay: '2026-12-20',
    ));
    await until(ctrl, () => ctrl.applicationById(id) != null);
    var a = ctrl.applicationById(id)!;
    expect(a.company, 'Acme Software');
    expect(a.role, 'Backend engineer');
    expect(a.link, isNull);
    expect(a.stage, AppStage.applied);
    expect(a.position, 0);

    stamp = DateTime(2026, 12, 23, 9, 45);
    await ctrl.updateApplication(a, ApplicationDraft.of(a).copyNotes('Referral from Ravi'));
    a = await fresh(a, (x) => x.notes != null);
    expect(a.notes, 'Referral from Ravi');
    expect(a.updatedAt, stamp);

    final r = await ctrl.addRound(a, RoundDraft(kind: RoundKind.phone, at: DateTime(2026, 12, 28, 11)));
    await until(ctrl, () => ctrl.roundsOf(id).length == 1);

    stamp = DateTime(2026, 12, 23, 10);
    final at = await ctrl.deleteApplication(ctrl.applicationById(id)!);
    expect(at, stamp);
    await until(ctrl, () => ctrl.applicationById(id) == null);
    expect(ctrl.rounds, isEmpty);
    final row = await stored(id);
    expect(row.deletedAt, stamp);
    expect(row.updatedAt, stamp);
    final roundRow = await (db.select(db.interviewRounds)..where((x) => x.id.equals(r.id))).getSingle();
    expect(roundRow.deletedAt, stamp);

    stamp = DateTime(2026, 12, 23, 10, 1);
    await ctrl.restoreApplication(id, at);
    await until(ctrl, () => ctrl.applicationById(id) != null && ctrl.roundsOf(id).length == 1);
    expect((await stored(id)).deletedAt, isNull);
  });

  test('the first round moves an application to interviewing', () async {
    final a = await add('Acme');
    final first = await ctrl.addRound(a, const RoundDraft(kind: RoundKind.phone));
    expect(first.movedTo, AppStage.interviewing);
    var now = await fresh(a, (x) => x.stage == AppStage.interviewing);
    expect(now.stage, AppStage.interviewing);

    final second = await ctrl.addRound(now, const RoundDraft(kind: RoundKind.technical));
    expect(second.movedTo, isNull);

    // Already further along: stays where it is.
    final offer = await add('Globex', stage: AppStage.offer);
    expect((await ctrl.addRound(offer, const RoundDraft(kind: RoundKind.hr))).movedTo, isNull);

    // A wishlist job gets an applied date when a round moves it on.
    final wish = await add('Initech', stage: AppStage.wishlist);
    expect(wish.appliedDay, isNull);
    await ctrl.addRound(wish, const RoundDraft(kind: RoundKind.onlineTest));
    final moved = await fresh(wish, (x) => x.stage == AppStage.interviewing);
    expect(moved.appliedDay, dateKey(clock.now));

    // A result can move it on instead.
    final lost = await add('Hooli');
    final r = await ctrl.addRound(
      lost,
      const RoundDraft(kind: RoundKind.technical, result: RoundResult.failed),
      moveTo: AppStage.rejected,
    );
    expect(r.movedTo, AppStage.rejected);
    now = await fresh(lost, (x) => x.stage == AppStage.rejected);
    expect(now.stage, AppStage.rejected);
  });

  test('results and edits move the application only when asked', () async {
    final a = await add('Acme', stage: AppStage.interviewing);
    final saved = await ctrl.addRound(a, RoundDraft(kind: RoundKind.hr, at: DateTime(2026, 12, 20, 15)));
    await until(ctrl, () => ctrl.roundById(saved.id) != null);
    var r = ctrl.roundById(saved.id)!;

    await ctrl.setRoundResult(r, RoundResult.waiting);
    await until(ctrl, () => ctrl.roundById(saved.id)!.result == RoundResult.waiting);
    expect(ctrl.applicationById(a.id)!.stage, AppStage.interviewing);

    r = ctrl.roundById(saved.id)!;
    await ctrl.setRoundResult(r, RoundResult.passed, moveTo: AppStage.offer);
    await fresh(a, (x) => x.stage == AppStage.offer);

    r = ctrl.roundById(saved.id)!;
    await ctrl.updateRound(r, RoundDraft.of(r).copyTopics('Notice period, joining date'));
    await until(ctrl, () => ctrl.roundById(saved.id)!.topics != null);
    expect(ctrl.applicationById(a.id)!.stage, AppStage.offer);

    stamp = DateTime(2026, 12, 23, 11);
    await ctrl.deleteRound(ctrl.roundById(saved.id)!);
    await until(ctrl, () => ctrl.roundById(saved.id) == null);
    final row = await (db.select(db.interviewRounds)..where((x) => x.id.equals(saved.id))).getSingle();
    expect(row.deletedAt, stamp);
    await ctrl.restoreRound(saved.id);
    await until(ctrl, () => ctrl.roundById(saved.id) != null);
  });

  test('applications keep their order within a stage', () async {
    final a = await add('Acme');
    final b = await add('Globex');
    final c = await add('Initech');
    List<String> order() => ctrl.inStage(AppStage.applied).map((x) => x.company).toList();
    // New ones go on top.
    expect(order(), ['Initech', 'Globex', 'Acme']);

    // A move rewrites only the one moved, so the others don't look freshly
    // updated (that would hide them from the stale list and its nudges).
    final updated = {for (final x in ctrl.applications) x.id: x.updatedAt};
    stamp = DateTime(2030, 1, 1, 12);
    await ctrl.moveApplication(a, -1);
    await until(ctrl, () => order().join() == 'InitechAcmeGlobex');
    expect(ctrl.applicationById(a.id)!.updatedAt, stamp);
    expect(ctrl.applicationById(b.id)!.updatedAt, updated[b.id]);
    expect(ctrl.applicationById(c.id)!.updatedAt, updated[c.id]);
    await ctrl.moveApplication(ctrl.applicationById(c.id)!, -1);
    expect(order(), ['Initech', 'Acme', 'Globex']);
    await ctrl.moveApplication(ctrl.applicationById(c.id)!, 1);
    await until(ctrl, () => order().join() == 'AcmeInitechGlobex');
    await ctrl.moveApplication(ctrl.applicationById(c.id)!, 1);
    await until(ctrl, () => order().join() == 'AcmeGlobexInitech');

    // No room between two neighbours (as rows from elsewhere may be): the
    // stage is spaced out again, in the new order.
    for (final (p, x) in [(0, a), (1, b), (2, c)]) {
      await (db.update(db.jobApplications)..where((r) => r.id.equals(x.id)))
          .write(JobApplicationsCompanion(position: Value(p)));
    }
    await until(ctrl, () => ctrl.inStage(AppStage.applied).map((x) => x.position).join(',') == '0,1,2');
    await ctrl.moveApplication(ctrl.applicationById(c.id)!, -1);
    await until(ctrl, () => order().join() == 'AcmeInitechGlobex');
    expect(
      ctrl.inStage(AppStage.applied).map((x) => x.position),
      [0, InterviewsController.positionGap, 2 * InterviewsController.positionGap],
    );
    await ctrl.moveApplication(ctrl.applicationById(c.id)!, -1);
    await until(ctrl, () => order().join() == 'InitechAcmeGlobex');

    await ctrl.setStage(ctrl.applicationById(b.id)!, AppStage.screening);
    await until(ctrl, () => ctrl.inStage(AppStage.screening).length == 1);
    expect(order(), ['Initech', 'Acme']);

    // Moving to a stage puts it on top there.
    await ctrl.setStage(ctrl.applicationById(a.id)!, AppStage.screening);
    await until(ctrl, () => ctrl.inStage(AppStage.screening).length == 2);
    expect(ctrl.inStage(AppStage.screening).first.company, 'Acme');
  });

  test('numbers for the summary and the Today card', () async {
    final n = clock.now;
    DateTime day(int d, int h) => DateTime(n.year, n.month, n.day + d, h);
    final a = await add('Acme', stage: AppStage.interviewing);
    await add('Globex', stage: AppStage.offer);
    await add('Initech', stage: AppStage.wishlist);
    expect(ctrl.activeCount, 2);
    expect(ctrl.offerCount, 1);
    expect(ctrl.counts[AppStage.wishlist], 1);

    expect(ctrl.forToday(n), isNull);
    await ctrl.addRound(a, RoundDraft(kind: RoundKind.technical, at: day(1, 15)));
    await ctrl.addRound(a, RoundDraft(kind: RoundKind.hr, at: day(5, 11)));
    await until(ctrl, () => ctrl.rounds.length == 2);
    final soon = ctrl.forToday(n)!;
    expect(soon.round.kind, RoundKind.technical);
    expect(ctrl.next(n)!.round.id, soon.round.id);
    expect(ctrl.moreSoon(n, soon), 0);
    expect(ctrl.upcoming(n).length, 2);
    expect(ctrl.reminders(n).where((r) => r.roundId == soon.round.id).length, greaterThanOrEqualTo(1));
    expect(ctrl.nextStepOf(ctrl.applicationById(a.id)!, n).tone, StepTone.soon);
  });

  test('checklist ticks are kept per round', () async {
    var notified = 0;
    ctrl.addListener(() => notified++);
    ctrl.toggleCheck('r1', 0);
    ctrl.toggleCheck('r1', 2);
    expect(ctrl.checked('r1'), {0, 2});
    expect(ctrl.checked('r2'), isEmpty);
    ctrl.toggleCheck('r1', 0);
    expect(ctrl.checked('r1'), {2});
    expect(notified, 3);
  });

  group('mock interviews', () {
    late PrepController prep;
    late String trackId;

    setUp(() async {
      prep = PrepController(db, clock);
      await until(prep, () => prep.loaded);
      trackId = await prep.addTemplate(goBackendTrack, startAt: 15);
      await until(prep, () => prep.progressOf(trackId).done == 15);
      await prep.importNotes(trackId, goNotes);
      await until(prep, () => prep.cardCount == 3);
    });

    tearDown(() => prep.dispose());

    PrepLessonRow lesson(String title) => prep.itemsOf(trackId).firstWhere((l) => l.title == title);

    test('ratings move the cards like revision, and the score is saved', () async {
      final variables = lesson('Variables');
      final goroutines = lesson('Goroutines');
      expect(variables.doneAt, isNotNull);
      expect(goroutines.doneAt, isNull);

      final s = MockSession.start(prep, trackId, 10, clock.now, random: math.Random(3))!;
      expect(s.cards.length, 3);
      Recall answer(PrepCardRow c) => c.question.startsWith('What is the difference')
          ? Recall.gotIt
          : c.question.startsWith('Can you redeclare')
              ? Recall.missed
              : Recall.shaky;
      for (final c in s.cards) {
        await s.rate(c, answer(c), clock.now);
      }
      expect(s.points, 1.5);
      expect(s.fraction, closeTo(0.5, 1e-9));
      expect(s.weak.map((w) => w.lessonId), [variables.id, goroutines.id]);

      await s.finish(clock.now);
      await until(prep, () => prep.scores.length == 1);
      final score = prep.scores.single;
      expect(score.kind, ScoreKind.mock);
      expect(score.score, 1.5);
      expect(score.maxScore, 3);
      expect(score.trackId, trackId);
      expect(score.title, 'Go backend mock interview · 3 questions');
      expect(score.notes, 'Mock interview on Go backend: 1 got it, 1 shaky, 1 missed. Go over: Variables, Goroutines.');
      expect(score.id, s.scoreId);

      // The finished lesson moves on its schedule: a missed card brings it back tomorrow.
      await until(prep, () => lesson('Variables').nextReview == dateKey(prep.today.add(const Duration(days: 1))));
      final cards = prep.cardsOf(variables.id);
      expect(cards.map((c) => c.lastResult), containsAll([Recall.gotIt, Recall.missed]));
      expect(cards.firstWhere((c) => c.lastResult == Recall.missed).missedCount, 1);

      // The lesson not reached yet only has its card marked.
      await until(prep, () => prep.cardsOf(goroutines.id).single.lastResult == Recall.shaky);
      expect(prep.cardsOf(goroutines.id).single.reviewedAt, isNotNull);
      expect(lesson('Goroutines').nextReview, isNull);
      expect(lesson('Goroutines').revStep, 0);
    });

    test('ending early scores what was answered; nothing answered saves nothing', () async {
      final empty = MockSession.start(prep, trackId, 5, clock.now)!;
      await empty.finish(clock.now);
      expect(empty.scoreId, isNull);

      final s = MockSession.start(prep, trackId, 5, clock.now)!;
      await s.rate(s.cards.first, Recall.gotIt, clock.now);
      await s.finish(clock.now);
      await until(prep, () => prep.scores.length == 1);
      expect(prep.scores.single.score, 1);
      expect(prep.scores.single.maxScore, 1);
      expect(prep.scores.single.title, 'Go backend mock interview · 1 question');

      // A finished interview takes no more ratings.
      await s.rate(s.cards.last, Recall.missed, clock.now);
      expect(s.answered, 1);

      expect(MockSession.start(prep, 'no such track', 5, clock.now), isNull);
    });
  });
}

extension on ApplicationDraft {
  ApplicationDraft copyNotes(String notes) => ApplicationDraft(
        company: company,
        role: role,
        stage: stage,
        appliedDay: appliedDay,
        link: link,
        source: source,
        location: location,
        notes: notes,
        trackId: trackId,
      );
}

extension on RoundDraft {
  RoundDraft copyTopics(String topics) => RoundDraft(
        kind: kind,
        at: at,
        durationMin: durationMin,
        result: result,
        topics: topics,
        withWhom: withWhom,
        link: link,
        notes: notes,
      );
}
