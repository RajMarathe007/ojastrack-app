import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/prep.dart';
import 'package:ojastrack/domain/prep_import.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';

/// Waits until the controller's streams have delivered what [test] expects.
Future<void> until(Listenable c, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  c.addListener(check);
  await done.future.timeout(const Duration(seconds: 5));
  c.removeListener(check);
}

const roadmap = '''
# Rust roadmap

## Module 1 — Basics
- [ ] Variables and mutability
- [ ] Functions
- [ ] Module assessment

## Module 2 — Collections
- [ ] Vectors
- [ ] Hash maps
''';

const notes = '''
# MODULE 1 — BASICS

# LESSON 1 — Variables and mutability

Immutable by default.

### Q1. How do you make a variable mutable?

Use the mut keyword.

# LESSON 2 — Functions

Declared with fn.

# MODULE 1 — INTERVIEW QUESTIONS

### Q1. What is shadowing?

A new variable with the same name.

# MODULE 2 — COLLECTIONS

# 1. Hash maps

**Q: Is a hash map ordered?**
No.
''';

void main() {
  late OjasDatabase db;
  late OjasClock clock;
  late PrepController prep;

  setUp(() async {
    db = OjasDatabase(NativeDatabase.memory());
    clock = OjasClock();
    prep = PrepController(db, clock);
    await until(prep, () => prep.loaded);
  });

  tearDown(() async {
    prep.dispose();
    clock.dispose();
    await db.close();
  });

  Future<String> rust() async {
    final id = await prep.addRoadmap('Rust', parseRoadmap(roadmap).modules);
    await until(prep, () => prep.itemsOf(id).length == 5);
    return id;
  }

  PrepLessonRow item(String trackId, String title) => prep.itemsOf(trackId).firstWhere((l) => l.title == title);

  test('the Go roadmap starts from the lesson you are on', () async {
    final id = await prep.addTemplate(goBackendTrack, startAt: 13);
    await until(prep, () => prep.itemsOf(id).length == goBackendTrack.itemCount);

    final t = prep.trackById(id)!;
    expect(t.status, TrackStatus.active);
    expect(t.name, 'Go backend');
    expect(prep.modulesOf(id), hasLength(10));
    expect(prep.progressOf(id).done, 13);
    expect(prep.currentLesson(id)!.title, 'Arrays'); // Module 2, after the 12 lessons and the assessment
    expect(prep.placeOf(prep.currentLesson(id)!), 'Module 2 · Lesson 1');
    expect(prep.itemsOf(id).take(13).every((l) => l.ticks == Ticks.all), isTrue);

    // What came before comes back for revision, two a day from tomorrow.
    final tomorrow = dateKey(prep.today.add(const Duration(days: 1)));
    final reviews = [for (final l in prep.itemsOf(id).take(13)) l.nextReview];
    expect(reviews.first, tomorrow);
    expect(reviews.where((r) => r == tomorrow), hasLength(2));
    expect(reviews.last, isNull); // the assessment isn't revised
    expect(prep.dueLessons, isEmpty);

    // Setup ticks don't count as pace.
    expect(prep.paceOf(id), 0);
    expect(prep.promptFor(prep.currentLesson(id)!), contains('Module 2, Lesson 1: Arrays'));
  });

  test('learned and practised finish a lesson and start its revision', () async {
    final id = await rust();
    final v = item(id, 'Variables and mutability');

    await prep.toggleTick(v, Ticks.learned);
    await until(prep, () => item(id, v.title).ticks == Ticks.learned);
    expect(item(id, v.title).doneAt, isNull);
    expect(prep.progressFor(id), contains('Variables and mutability (practice pending)'));

    await prep.toggleTick(item(id, v.title), Ticks.practised);
    await until(prep, () => item(id, v.title).doneAt != null);
    expect(item(id, v.title).nextReview, dateKey(prep.today.add(const Duration(days: 1))));
    expect(prep.currentLesson(id)!.title, 'Functions');

    // Taking a tick away opens it again.
    await prep.toggleTick(item(id, v.title), Ticks.practised);
    await until(prep, () => item(id, v.title).doneAt == null);
    expect(item(id, v.title).nextReview, isNull);

    // Projects and assessments are simply done or not.
    final a = item(id, 'Module assessment');
    expect(a.kind, LessonKind.assessment);
    await prep.setDone(a, true);
    await until(prep, () => item(id, a.title).doneAt != null);
    expect(item(id, a.title).ticks, Ticks.all);
  });

  test('setting where you are ticks what came before and opens what follows', () async {
    final id = await rust();
    await prep.setCurrent(id, item(id, 'Vectors'));
    await until(prep, () => prep.progressOf(id).done == 3);
    expect(prep.currentLesson(id)!.title, 'Vectors');

    await prep.setCurrent(id, item(id, 'Functions'));
    await until(prep, () => prep.progressOf(id).done == 1);
    expect(item(id, 'Module assessment').doneAt, isNull);
    expect(item(id, 'Functions').ticks, 0);
  });

  test('a finished track hands over to the next one', () async {
    final first = await rust();
    final second = await prep.addTemplate(trackTemplates.firstWhere((t) => t.key == 'sql'));
    await until(prep, () => prep.trackById(second) != null);
    expect(prep.trackById(second)!.status, TrackStatus.next);
    expect(prep.currentTrack!.id, first);

    for (final l in prep.itemsOf(first)) {
      await prep.setDone(l, true);
    }
    await until(prep, () => prep.trackById(first)!.status == TrackStatus.done);
    await until(prep, () => prep.trackById(second)!.status == TrackStatus.active);
    expect(prep.currentTrack!.id, second);
    expect(prep.orderedTracks.map((t) => t.id), [second, first]);
  });

  test('updating from a roadmap keeps progress and adds what is new', () async {
    final id = await rust();
    await prep.setDone(item(id, 'Functions'), true);
    await until(prep, () => item(id, 'Functions').doneAt != null);

    final updated = parseRoadmap('''
## Module 1 — Basics
- [ ] Variables and mutability
- [ ] Functions
- [x] Closures
- [ ] Module assessment
## Module 3 — Errors
- [ ] Result and Option
''');
    final added = await prep.mergeRoadmap(id, updated.modules);
    expect(added, 2);
    await until(prep, () => prep.itemsOf(id).length == 7);
    expect(item(id, 'Functions').doneAt, isNotNull); // kept
    expect(item(id, 'Closures').doneAt, isNotNull); // ticked in the file
    expect(prep.modulesOf(id).map((m) => m.title), ['Basics', 'Collections', 'Errors']);
  });

  test('notes become lesson notes and interview cards, without duplicates', () async {
    final id = await rust();
    final r = await prep.importNotes(id, notes);
    expect(r.lessons, 4);
    expect(r.added, 3);
    expect(r.unmatched, isEmpty);
    await until(prep, () => prep.cardCount == 3);

    final v = item(id, 'Variables and mutability');
    expect(v.notes, contains('Immutable by default.'));
    expect(Ticks.has(v.ticks, Ticks.notes | Ticks.qa), isTrue);
    expect(prep.cardsOf(v.id).single.answer, 'Use the mut keyword.');
    expect(Ticks.has(item(id, 'Functions').ticks, Ticks.qa), isFalse); // notes, no questions
    expect(prep.cardsOf(item(id, 'Module assessment').id).single.question, 'What is shadowing?');
    expect(prep.cardsOf(item(id, 'Hash maps').id).single.answer, 'No.');

    // Importing again only changes what changed.
    final again = await prep.importNotes(id, notes.replaceAll('Use the mut keyword.', 'Add mut before the name.'));
    expect(again.added, 0);
    expect(again.updated, 1);
    await until(prep, () => prep.cardsOf(item(id, 'Variables and mutability').id).single.answer == 'Add mut before the name.');
    expect(prep.cardCount, 3);
  });

  test('a revision moves the lesson along its schedule', () async {
    final id = await rust();
    await prep.importNotes(id, notes);
    await prep.setCurrent(id, item(id, 'Vectors')); // the first three are done
    await until(prep, () => prep.progressOf(id).done == 3 && prep.cardCount == 3);

    final v = item(id, 'Variables and mutability');
    expect(v.revStep, 1);
    final card = prep.cardsOf(v.id).single;
    await prep.reviewLesson(v, {card.id: Recall.gotIt});
    await until(prep, () => item(id, v.title).revStep == 2);
    expect(item(id, v.title).nextReview, reviewDayAfter(clock.now, 2));
    expect(prep.cardsOf(v.id).single.lastResult, Recall.gotIt);

    await prep.reviewLesson(item(id, v.title), {card.id: Recall.missed});
    await until(prep, () => item(id, v.title).revStep == 0);
    expect(prep.cardsOf(v.id).single.missedCount, 1);
    expect(prep.cardsForReview(v.id).first.id, card.id);

    // A lesson without cards takes one overall answer.
    final f = item(id, 'Functions');
    await prep.reviewLesson(f, const {}, overall: Recall.shaky);
    await until(prep, () => item(id, f.title).nextReview == reviewDayAfter(clock.now, 1));
  });

  test('focus time adds up by day, and short blocks are dropped', () async {
    final id = await rust();
    final v = item(id, 'Variables and mutability');
    await prep.startFocus(lesson: v, minutes: 25);
    await until(prep, () => prep.live != null);
    expect(prep.live!.lessonId, v.id);
    expect(await prep.startFocus(), prep.live!.id); // one at a time

    await prep.pauseFocus();
    await until(prep, () => prep.paused);
    await prep.resumeFocus();
    await until(prep, () => !prep.paused);
    await prep.extendFocus(5);
    await until(prep, () => prep.live!.plannedMin == 30);

    expect(await prep.finishFocus(), 0); // under a minute
    await until(prep, () => prep.live == null);
    expect(prep.history, isEmpty);

    await prep.logTime(day: prep.today, minutes: 45, lesson: v);
    await prep.logTime(day: prep.today.subtract(const Duration(days: 1)), minutes: 20);
    await until(prep, () => prep.history.length == 2);
    expect(prep.minutesToday(), 45);
    expect(prep.minutesFor(v.id), 45);
    expect(prep.streak, 2);
    expect(prep.minutesBetween(prep.today.subtract(const Duration(days: 6)), prep.today), 65);
  });

  test('a weak score brings its lessons back tomorrow; practice and scores add up', () async {
    final id = await rust();
    await prep.setCurrent(id, item(id, 'Vectors'));
    await until(prep, () => prep.progressOf(id).done == 3);
    final v = item(id, 'Variables and mutability');
    final tomorrow = dateKey(prep.today.add(const Duration(days: 1)));

    // Revised well, so it moved a few days out.
    await prep.reviewLesson(v, const {}, overall: Recall.gotIt);
    await until(prep, () => item(id, v.title).revStep == 2);

    await prep.addScore(
      kind: ScoreKind.assessment,
      title: 'Module 1 assessment',
      score: 14,
      maxScore: 20,
      moduleId: prep.modulesOf(id).first.id,
      weakLessonIds: [v.id, item(id, 'Hash maps').id], // the second isn't done: left alone
    );
    await until(prep, () => prep.scores.length == 1 && item(id, v.title).nextReview == tomorrow);
    expect(item(id, v.title).revStep, 0);
    expect(item(id, 'Hash maps').nextReview, isNull);
    expect(prep.scores.single.weakLessonIds, contains(v.id));
    expect(prep.scoresOf(id), hasLength(1));

    final p = await prep.addPractice(title: 'Two Sum', link: ' ', difficulty: Difficulty.easy);
    await until(prep, () => prep.practice.length == 1);
    expect(prep.practice.single.link, isNull); // blank links are dropped
    expect(prep.practiceSince(prep.today), hasLength(1));
    await prep.removePractice(p);
    await until(prep, () => prep.practice.isEmpty);
    await prep.removePractice(p, restore: true);
    await until(prep, () => prep.practice.length == 1);
  });

  test('the journey summary lists finished modules, projects with links and scores', () async {
    final id = await prep.addTemplate(trackTemplates.firstWhere((t) => t.key == 'sql'));
    await until(prep, () => prep.itemsOf(id).isNotEmpty);
    final first = prep.modulesOf(id).first;
    for (final l in prep.lessonsOf(first.id)) {
      await prep.setDone(l, true);
    }
    await prep.logTime(day: prep.today, minutes: 120);
    await prep.addScore(kind: ScoreKind.mock, title: 'SQL mock', score: 7.5, maxScore: 10, trackId: id);
    await until(prep, () => prep.lessonsOf(first.id).every((l) => l.doneAt != null) && prep.scores.isNotEmpty);
    final text = prep.summaryFor(id);
    expect(text, startsWith('My SQL & PostgreSQL journey'));
    expect(text, contains('- 2 hours of focused study in 1 session'));
    expect(text, contains('- Modules: ${first.title}'));
    expect(text, contains('SQL mock 7.5/10'));
    expect(text, contains('LinkedIn'));
  });

  test('deleting a track can be undone', () async {
    final id = await rust();
    await prep.importNotes(id, notes);
    await until(prep, () => prep.cardCount == 3);
    final at = await prep.deleteTrack(prep.trackById(id)!);
    await until(prep, () => prep.tracks.isEmpty && prep.cardCount == 0);
    await prep.restoreTrack(id, at);
    await until(prep, () => prep.itemsOf(id).length == 5 && prep.cardCount == 3);
  });

  test('a version 4 database (Phase 5) gains the study tables', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('ojas');
    final file = File('${dir.path}/v4.db');
    var d = OjasDatabase(NativeDatabase(file));
    await d.into(d.mealLogs).insert(MealLogsCompanion.insert(
        day: '2026-12-01', loggedAt: DateTime(2026, 12, 1), slot: 'Lunch', description: 'Dal', proteinG: 12));
    for (final t in ['prep_scores', 'practice_logs', 'focus_sessions', 'prep_cards', 'prep_lessons', 'prep_modules', 'prep_tracks']) {
      await d.customStatement('DROP TABLE $t');
    }
    await d.customStatement('ALTER TABLE profiles DROP COLUMN study_target_min');
    await d.customStatement('PRAGMA user_version = 4');
    await d.close();

    d = OjasDatabase(NativeDatabase(file)); // migrates 4 → 5
    expect((await d.select(d.mealLogs).getSingle()).description, 'Dal'); // kept
    final c = PrepController(d, clock);
    await until(c, () => c.loaded);
    final id = await c.addTemplate(goBackendTrack, startAt: 3);
    await until(c, () => c.progressOf(id).done == 3);
    c.dispose();
    await d.close();
    dir.deleteSync(recursive: true);
  });
}
