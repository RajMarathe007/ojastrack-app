import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/prep.dart';
import 'package:ojastrack/domain/prep_import.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/schedule_types.dart';

// Synthetic samples, written like typical study files.

const roadmapMd = '''
# 🚀 Rust Learning Roadmap

Some intro text that is not a lesson.

## Module 1 — Basics
- [x] Variables and mutability
- [x] **Functions**
  - parameters
  - return values
- [ ] Ownership and borrowing
- [ ] Mini project: build a CLI todo app
- [ ] Module assessment

## Module 2: Collections
1. Vectors
2. Strings and slices that wrap
   onto a second line
3. Hash maps

```text
- not an item, it is code
```

## Resources
- The official book
''';

const notesMd = r'''
# MODULE 1 — BASICS

# LESSON 1 — Variables and mutability

Variables are immutable by default.

# 1. Shadowing

A new binding with the same name.

## Interview Questions

### Q1. Why are variables immutable by default?

**Answer:** Safety and easier reasoning.

### Q2. How do you make a variable mutable?

Use the mut keyword.

---

# LESSON 2 — Functions

Functions are declared with fn.

**Q: What does a function return without a semicolon?**\
The value of its last expression.

**Q: Can functions be
nested?**
Yes, inner functions are allowed.

# MODULE 1 — INTERVIEW QUESTIONS

### Q1. What is shadowing?

Declaring a new variable with the same name.

# MODULE 2 — COLLECTIONS

# 1. Vectors

A growable array.

# 2. Hash maps

A key-value store.

**Q: Is a hash map ordered?**
No.

# MODULE 9 — SOMETHING ELSE

Notes for a module the track does not have.
''';

void main() {
  group('roadmap import', () {
    final r = parseRoadmap(roadmapMd);

    test('reads the title, modules and items', () {
      expect(r.title, 'Rust Learning Roadmap');
      expect(r.modules.map((m) => m.title), ['Basics', 'Collections', 'Resources']);
      expect(r.modules[0].items.map((i) => i.title), [
        'Variables and mutability',
        'Functions',
        'Ownership and borrowing',
        'Mini project: build a CLI todo app',
        'Module assessment',
      ]);
      expect(r.modules[0].items.map((i) => i.done), [true, true, false, false, false]);
      expect(r.itemCount, 9);
    });

    test('guesses projects and assessments, and joins wrapped lines', () {
      final basics = r.modules[0].items;
      expect(basics[3].kind, LessonKind.project);
      expect(basics[4].kind, LessonKind.assessment);
      expect(basics[0].kind, LessonKind.lesson);
      expect(r.modules[1].items[1].title, 'Strings and slices that wrap onto a second line');
      expect(r.modules[1].items, hasLength(3)); // the code block is skipped
    });

    test('marks sections that look like the roadmap', () {
      expect(r.modules.map((m) => m.likely), [true, true, false]);
    });
  });

  test('imports take text files and turn away Word files and PDFs', () {
    final md = '# Roadmap\n- [x] Variables'.codeUnits;
    expect(notTextReason('roadmap.md', md), isNull);
    expect(notTextReason('notes.txt', md), isNull);
    expect(notTextReason('README', md), isNull);
    expect(notTextReason('Roadmap.docx', const [0x50, 0x4B, 0x03, 0x04]), startsWith('That’s a Word document'));
    expect(notTextReason('roadmap', const [0x50, 0x4B, 0x03, 0x04, 0x14]), startsWith('That file is packed'));
    expect(notTextReason('notes.pdf', md), startsWith('PDFs'));
    expect(notTextReason('scan', '%PDF-1.7'.codeUnits), startsWith('PDFs'));
    expect(notTextReason('photo.jpg', const [0xFF, 0xD8, 0xFF, 0x00, 0x10]), startsWith('That isn’t a text file'));
  });

  group('notes import', () {
    final units = parseNotes(notesMd);

    test('splits notes into lessons, module parts and topics', () {
      expect(units.map((u) => (u.kind, u.module, u.lesson, u.title)), [
        (NoteUnitKind.lesson, 1, 1, 'Variables and mutability'),
        (NoteUnitKind.lesson, 1, 2, 'Functions'),
        (NoteUnitKind.module, 1, null, 'INTERVIEW QUESTIONS'),
        (NoteUnitKind.topic, 2, null, 'Vectors'),
        (NoteUnitKind.topic, 2, null, 'Hash maps'),
        (NoteUnitKind.module, 9, null, 'SOMETHING ELSE'),
      ]);
      // Other top headings inside a lesson stay in it.
      expect(units[0].body, contains('A new binding with the same name.'));
    });

    test('lesson headings can sit one level below modules', () {
      final nested = parseNotes('# MODULE 1 — A\n\n## LESSON 1 — X\n\nx notes\n\n## LESSON 2 — Y\n\ny notes\n');
      expect(nested.map((u) => (u.kind, u.lesson, u.title)), [
        (NoteUnitKind.lesson, 1, 'X'),
        (NoteUnitKind.lesson, 2, 'Y'),
      ]);
      expect(nested[1].body, contains('y notes'));
    });

    test('finds interview cards in both styles', () {
      final l1 = units[0].cards;
      expect(l1.map((c) => c.question), [
        'Why are variables immutable by default?',
        'How do you make a variable mutable?',
      ]);
      expect(l1[0].answer, 'Safety and easier reasoning.');
      expect(l1[1].answer, 'Use the mut keyword.');

      final l2 = units[1].cards;
      expect(l2.map((c) => c.question), [
        'What does a function return without a semicolon?',
        'Can functions be nested?',
      ]);
      expect(l2[0].answer, 'The value of its last expression.');
      expect(l2[1].answer, 'Yes, inner functions are allowed.');
    });

    test('matches notes to lessons by title, number or the module review item', () {
      final modules = [
        const OutlineModule([
          ('v', 'Variables & mutability', LessonKind.lesson),
          ('f', 'Functions', LessonKind.lesson),
          ('a', 'Module 1 assessment', LessonKind.assessment),
          ('p', 'Mini project', LessonKind.project),
        ]),
        const OutlineModule([
          ('vec', 'Vectors', LessonKind.lesson),
          ('map', 'Hash maps', LessonKind.lesson),
        ]),
      ];
      final m = matchNotes(units, modules);
      expect(m.notes.keys, unorderedEquals(['v', 'f', 'a', 'vec', 'map']));
      expect(m.cards['v'], hasLength(2));
      expect(m.cards['f'], hasLength(2));
      expect(m.cards['a']!.single.question, 'What is shadowing?'); // module-wide → its assessment
      expect(m.cards['map']!.single.answer, 'No.');
      expect(m.cardCount, 6);
      expect(m.unmatched, ['SOMETHING ELSE']);
    });

    test('compares titles loosely', () {
      expect(titleSimilarity('Structs (deeper understanding)', 'Structs'), 1);
      expect(titleSimilarity('Maps', 'Hash maps'), 1);
      expect(titleSimilarity('Pointers', 'Interfaces'), 0);
      expect(questionKey('What is a Slice?'), questionKey('what is a slice'));
    });
  });

  group('revision', () {
    test('got it moves on, shaky repeats, missed steps back', () {
      expect(nextRevisionStep(1, got: 5), 2);
      expect(nextRevisionStep(2, got: 2, shaky: 3), 2);
      expect(nextRevisionStep(3, got: 9, missed: 1), 2);
      expect(nextRevisionStep(3, got: 2, missed: 2), 0);
      expect(nextRevisionStep(lastRevisionStep, got: 3), lastRevisionStep);
      expect(nextRevisionStep(0), 1); // a lesson without cards
    });

    test('comes back after 1, 3, 7, 21, 45 and 90 days', () {
      final now = DateTime(2026, 12, 22, 21, 30);
      expect(reviewDayAfter(now, 0), '2026-12-23');
      expect(reviewDayAfter(now, 2), '2026-12-29');
      expect(reviewDayAfter(now, 99), '2027-03-22');
    });

    test('lessons finished before tracking come back a couple a day', () {
      expect(staggeredReviews(DateTime(2026, 12, 22), 5), ['2026-12-23', '2026-12-23', '2026-12-24', '2026-12-24', '2026-12-25']);
    });
  });

  group('lessons and pace', () {
    test('learned and practised finish a lesson', () {
      expect(doneByTicks(Ticks.learned), isFalse);
      expect(doneByTicks(Ticks.learned | Ticks.practised), isTrue);
      expect(pendingLabel(LessonKind.lesson, Ticks.learned), 'practice pending');
      expect(pendingLabel(LessonKind.lesson, Ticks.notes), 'learning pending');
      expect(pendingLabel(LessonKind.lesson, 0), isNull);
      expect(pendingLabel(LessonKind.project, Ticks.learned), isNull);
    });

    test('pace counts the last four weeks, a week at least', () {
      final now = DateTime(2026, 12, 22, 20);
      expect(pacePerWeek([], now), 0);
      // Three today: three a week, not twenty-one.
      expect(pacePerWeek([now, now, now], now), 3);
      final spread = [for (var i = 0; i < 8; i++) now.subtract(Duration(days: i * 3))];
      expect(pacePerWeek(spread, now), closeTo(8 * 7 / 22, 0.01));
      // Older than four weeks is left out.
      expect(pacePerWeek([now.subtract(const Duration(days: 40))], now), 0);
    });

    test('forecasts the finish and compares it with a target', () {
      final today = DateTime(2026, 12, 22);
      expect(forecastFinish(6, 3, today), DateTime(2027, 1, 5));
      expect(targetPace(10, 5, today, DateTime(2027, 1, 5)).state, TargetPace.onTrack);
      expect(targetPace(10, 2, today, DateTime(2027, 1, 5)).state, TargetPace.behind);
      expect(targetPace(10, 2, today, DateTime(2027, 1, 5)).needPerWeek, 5);
      expect(targetPace(2, 5, today, DateTime(2027, 1, 5)).state, TargetPace.ahead);
      expect(targetPace(2, 5, today, today).state, TargetPace.passed);
    });

    test('the study streak counts days with 15 minutes or more', () {
      final today = DateTime(2026, 12, 22);
      final m = {'2026-12-19': 30, '2026-12-20': 20, '2026-12-21': 60};
      expect(studyStreak(m, today), 3); // today not studied yet
      expect(studyStreak({...m, '2026-12-22': 15}, today), 4);
      expect(studyStreak({...m, '2026-12-20': 10}, today), 1);
    });

    test('focus time leaves pauses out', () {
      final start = DateTime(2026, 12, 22, 20);
      FocusRow row({DateTime? ended, int pausedSec = 0, DateTime? pausedAt}) => FocusRow(
            id: 'f',
            createdAt: start,
            updatedAt: start,
            day: '2026-12-22',
            mode: FocusMode.learn,
            startedAt: start,
            endedAt: ended,
            plannedMin: 50,
            pausedSec: pausedSec,
            pausedAt: pausedAt,
          );
      final now = start.add(const Duration(minutes: 30));
      expect(focusSeconds(row(), now), 1800);
      expect(focusSeconds(row(pausedSec: 300), now), 1500);
      expect(focusSeconds(row(pausedAt: start.add(const Duration(minutes: 20))), now), 1200);
      expect(focusSeconds(row(ended: start.add(const Duration(minutes: 10))), now), 600);
    });
  });

  group('tracks and prompts', () {
    test('ready-made tracks are complete and unique', () {
      expect(trackTemplates.first, goBackendTrack);
      expect(goBackendTrack.modules, hasLength(10));
      expect({for (final t in trackTemplates) t.key}, hasLength(trackTemplates.length));
      for (final t in trackTemplates) {
        expect(t.modules, isNotEmpty, reason: t.key);
        expect(t.modules.every((m) => m.items.isNotEmpty), isTrue, reason: t.key);
        expect(templateByKey(t.key), t);
      }
      expect(templateItem('P: Book CRUD API'), ('Book CRUD API', LessonKind.project));
      expect(templateItem('A: Module 9 assessment').$2, LessonKind.assessment);
      expect(templateItem('Maps'), ('Maps', LessonKind.lesson));
    });

    final items = [
      const OutlineItem(moduleNo: 1, moduleTitle: 'Basics', itemNo: 1, title: 'Variables', kind: LessonKind.lesson, ticks: Ticks.all, done: true),
      const OutlineItem(moduleNo: 1, moduleTitle: 'Basics', itemNo: 2, title: 'Functions', kind: LessonKind.lesson, ticks: Ticks.all, done: true),
      const OutlineItem(moduleNo: 2, moduleTitle: 'Collections', itemNo: 1, title: 'Vectors', kind: LessonKind.lesson, ticks: Ticks.all, done: true),
      const OutlineItem(moduleNo: 2, moduleTitle: 'Collections', itemNo: 2, title: 'Strings', kind: LessonKind.lesson, ticks: Ticks.learned, done: false),
      const OutlineItem(moduleNo: 2, moduleTitle: 'Collections', itemNo: 3, title: 'Hash maps', kind: LessonKind.lesson, ticks: 0, done: false),
      const OutlineItem(moduleNo: 2, moduleTitle: 'Collections', itemNo: 4, title: 'Word counter', kind: LessonKind.project, ticks: 0, done: false),
    ];

    test('progress reads completed, in progress, current and upcoming', () {
      final text = progressText('Rust', items);
      expect(text, startsWith('Rust progress: 3 of 6 done (50%)'));
      expect(text, contains('- Module 1: Basics (all 2)'));
      expect(text, contains('- Module 2 (Collections): Vectors'));
      expect(text, contains('In progress: Strings (practice pending)'));
      expect(text, contains('Current: Module 2, Lesson 2: Strings'));
      expect(text, contains('Upcoming: Hash maps, Word counter'));
    });

    test('the lesson prompt carries the place, the teaching style and progress', () {
      final p = lessonPrompt('Rust', items, items[4]);
      expect(p, contains('Next lesson: Module 2, Lesson 3: Hash maps (Collections).'));
      expect(p, contains('NOTES TO SAVE'));
      expect(p, contains('Rust progress: 3 of 6 done'));
      final project = lessonPrompt('Rust', items, items[5], style: 'Custom style');
      expect(project, contains('project in Module 2'));
      expect(project, isNot(contains('Custom style'))); // the style is for lessons
      expect(lessonPrompt('Rust', items, items[4], style: 'Custom style'), contains('Custom style'));
    });

    test('study blocks are found by icon or name', () {
      ActivityRow a(String title, KCategory c, {String? icon}) => ActivityRow(
            id: 'a',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
            title: title,
            category: c,
            iconKey: icon,
            startMin: 1200,
            durationMin: 90,
            repeat: RepeatKind.days,
            daysMask: DayMask.everyDay,
            active: true,
          );
      expect(isStudyActivity(a('Go study', KCategory.focus)), isTrue);
      expect(isStudyActivity(a('Deep work', KCategory.focus)), isFalse);
      expect(isStudyActivity(a('Evening block', KCategory.focus, icon: 'study')), isTrue);
      expect(isStudyActivity(a('Study walk', KCategory.routine)), isFalse);
    });
  });
}
