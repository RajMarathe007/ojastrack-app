import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule.dart';
import 'package:ojastrack/domain/schedule_types.dart';

final _created = DateTime(2026, 12, 1);
var _n = 0;

ActivityRow activity({
  String? id,
  String title = 'Thing',
  KCategory category = KCategory.routine,
  int start = 600,
  int duration = 30,
  RepeatKind repeat = RepeatKind.days,
  int mask = DayMask.everyDay,
  String? onceDay,
  bool active = true,
  DateTime? created,
}) =>
    ActivityRow(
      id: id ?? 'a${_n++}',
      createdAt: created ?? _created,
      updatedAt: created ?? _created,
      title: title,
      category: category,
      startMin: start,
      durationMin: duration,
      repeat: repeat,
      daysMask: mask,
      onceDay: onceDay,
      active: active,
    );

OccurrenceRow outcome(String activityId, DateTime day, OccurrenceStatus status, {int? start}) =>
    OccurrenceRow(
      id: 'o${_n++}',
      createdAt: _created,
      updatedAt: _created,
      activityId: activityId,
      day: dateKey(day),
      status: status,
      startMin: start,
    );

// 21 Dec 2026 is a Monday.
final monday = DateTime(2026, 12, 21);
final saturday = DateTime(2026, 12, 26);

void main() {
  group('DayMask', () {
    test('presets, toggles and names', () {
      expect(DayMask.has(DayMask.weekdays, DateTime.monday), isTrue);
      expect(DayMask.has(DayMask.weekdays, DateTime.saturday), isFalse);
      expect(DayMask.has(DayMask.weekends, DateTime.sunday), isTrue);
      expect(DayMask.toggle(DayMask.weekdays, DateTime.saturday), 63);
      expect(DayMask.describe(DayMask.everyDay), 'Every day');
      expect(DayMask.describe(DayMask.weekends), 'Weekends');
      expect(DayMask.describe(DayMask.bit(DateTime.wednesday)), 'Only Wednesday');
      expect(DayMask.describe(DayMask.bit(1) | DayMask.bit(4)), 'Mon, Thu');
      expect(DayMask.weekdaysIn(DayMask.weekends), [6, 7]);
    });

    test('date keys round-trip', () {
      expect(dateKey(DateTime(2026, 3, 7, 22, 15)), '2026-03-07');
      expect(parseDateKey('2026-03-07'), DateTime(2026, 3, 7));
    });
  });

  group('planFor', () {
    test('follows day rules and sorts by time', () {
      final gym = activity(title: 'Gym', start: 1080, mask: DayMask.bit(1) | DayMask.bit(3));
      final walk = activity(title: 'Walk', start: 420, mask: DayMask.weekends);
      final read = activity(title: 'Read', start: 1300);
      final once = activity(title: 'Dentist', start: 600, repeat: RepeatKind.once, onceDay: '2026-12-26');
      final all = [gym, walk, read, once];

      expect(planFor(monday, all, []).map((p) => p.activity.title), ['Gym', 'Read']);
      expect(planFor(saturday, all, []).map((p) => p.activity.title), ['Walk', 'Dentist', 'Read']);
    });

    test('skips paused, deleted and moved items; applies time changes', () {
      final a = activity(title: 'A', start: 600);
      final b = activity(title: 'B', start: 700, active: false);
      final c = activity(title: 'C', start: 800);
      final d = activity(title: 'D', start: 900);
      final plan = planFor(monday, [a, b, c, d], [
        outcome(c.id, monday, OccurrenceStatus.moved),
        outcome(d.id, monday, OccurrenceStatus.pending, start: 500),
      ]);
      expect(plan.map((p) => p.activity.title), ['D', 'A']);
      expect(plan.first.startMin, 500);
    });

    test('history ignores activities created later', () {
      final newer = activity(created: DateTime(2026, 12, 21, 9));
      expect(planFor(DateTime(2026, 12, 20), [newer], [], onlyExisting: true), isEmpty);
      expect(planFor(monday, [newer], [], onlyExisting: true), hasLength(1));
    });
  });

  group('computeStreak', () {
    final a = activity(title: 'A');
    final b = activity(title: 'B');
    List<OccurrenceRow> doneOn(List<DateTime> days) => [
          for (final d in days) ...[
            outcome(a.id, d, OccurrenceStatus.done),
            outcome(b.id, d, OccurrenceStatus.done),
          ],
        ];

    test('counts finished days back from yesterday; today counts once done', () {
      final days = [for (var i = 1; i <= 3; i++) monday.subtract(Duration(days: i))];
      expect(computeStreak(today: monday, activities: [a, b], occurrences: doneOn(days)), 3);
      expect(
        computeStreak(today: monday, activities: [a, b], occurrences: doneOn([...days, monday])),
        4,
      );
    });

    test('a weak day breaks the streak', () {
      final occ = [
        ...doneOn([monday.subtract(const Duration(days: 1))]),
        outcome(a.id, monday.subtract(const Duration(days: 2)), OccurrenceStatus.done),
        ...doneOn([monday.subtract(const Duration(days: 3))]),
      ];
      expect(computeStreak(today: monday, activities: [a, b], occurrences: occ), 1);
    });

    test('days with nothing planned are skipped', () {
      final weekdaysOnly = activity(mask: DayMask.weekdays);
      // Fri 18 Dec done, weekend has nothing planned, Monday is today.
      final occ = [outcome(weekdaysOnly.id, DateTime(2026, 12, 18), OccurrenceStatus.done)];
      expect(computeStreak(today: monday, activities: [weekdaysOnly], occurrences: occ), 1);
    });
  });

  group('findFreeSlot', () {
    test('finds the first 15-minute-aligned gap', () {
      final busy = [(600, 660), (675, 720)];
      expect(findFreeSlot(busy, 590, 30), 720);
      expect(findFreeSlot(busy, 590, 15), 660);
      expect(findFreeSlot(busy, 1300, 60, dayEndMin: 1320), isNull);
    });
  });

  group('findConflicts', () {
    test('overlap needs shared days and overlapping times', () {
      final gym = activity(title: 'Gym', start: 1080, duration: 60, mask: DayMask.bit(1) | DayMask.bit(3));
      final once = activity(title: 'Party', start: 1110, repeat: RepeatKind.once, onceDay: '2026-12-21');
      final all = [gym, once];

      const weekdaysDraft =
          ActivityDraft(startMin: 1100, durationMin: 30, repeat: RepeatKind.days, daysMask: DayMask.weekdays);
      final weekdays = findConflicts(weekdaysDraft, all);
      expect(weekdays.map((c) => c.$1.title), ['Gym', 'Party']); // the party is on a Monday
      expect(weekdays.first.$2, [1, 3]);
      // Once the party is in the past it no longer clashes.
      expect(findConflicts(weekdaysDraft, all, fromDay: '2026-12-22').map((c) => c.$1.title), ['Gym']);

      final weekend = findConflicts(
        const ActivityDraft(startMin: 1100, durationMin: 30, repeat: RepeatKind.days, daysMask: DayMask.weekends),
        all,
      );
      expect(weekend, isEmpty);

      final mondayOnce = findConflicts(
        const ActivityDraft(
            startMin: 1050, durationMin: 75, repeat: RepeatKind.once, daysMask: 0, onceDay: '2026-12-21'),
        all,
      );
      expect(mondayOnce.map((c) => c.$1.title), ['Gym', 'Party']);

      final editingSelf = findConflicts(
        ActivityDraft(id: gym.id, startMin: 1080, durationMin: 60, repeat: RepeatKind.days, daysMask: gym.daysMask),
        [gym],
      );
      expect(editingSelf, isEmpty);
    });
  });

  group('guessActivity', () {
    test('reads intent from the title', () {
      final walk = guessActivity('Morning walk')!;
      expect((walk.category, walk.iconKey, walk.durationMin), (KCategory.workout, 'walk', 30));
      expect(guessActivity('Deep work block')!.category, KCategory.focus);
      expect(guessActivity('Protein shake')!.durationMin, 10);
      expect(guessActivity('Drink 500 ml water')!.category, KCategory.water);
      expect(guessActivity('Leg day')!.iconKey, 'gym');
      expect(guessActivity('Zzqx'), isNull);
    });
  });

  group('starterRoutine', () {
    test('fits between wake and sleep and scales workouts with activity', () {
      final r = starterRoutine(wakeMin: 390, sleepMin: 1350, activity: ActivityLevel.moderate);
      expect(r, hasLength(11));
      expect(r.first.startMin.value, 390);
      expect(r.last.startMin.value, 1350);
      for (final a in r) {
        expect(a.startMin.value, inInclusiveRange(390, 1350));
        expect(a.daysMask.value, isNot(0));
      }
      int workoutMask(ActivityLevel l) => starterRoutine(wakeMin: 390, sleepMin: 1350, activity: l)
          .firstWhere((a) => a.category.value == KCategory.workout)
          .daysMask
          .value;
      expect(DayMask.weekdaysIn(workoutMask(ActivityLevel.moderate)), hasLength(3));
      expect(workoutMask(ActivityLevel.athlete), DayMask.everyDay);
    });

    test('handles a bedtime after midnight', () {
      final r = starterRoutine(wakeMin: 480, sleepMin: 30, activity: ActivityLevel.light);
      expect(r.last.startMin.value, 30); // 12:30 AM
      expect(r.map((a) => a.startMin.value), everyElement(inInclusiveRange(0, 1439)));
    });
  });
}
