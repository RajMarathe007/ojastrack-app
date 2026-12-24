/// Saving routines, and putting one into your plan.
library;

import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../../data/db/database.dart';
import '../../domain/routines.dart';
import '../../domain/schedule_types.dart';
import '../today/data/today_controller.dart';
import 'masters_controller.dart';

const _uuid = Uuid();

/// A routine as the editor holds it.
class RoutineForm {
  RoutineForm({this.name = '', this.icon, this.days, List<RoutineItemDraft>? items}) : items = items ?? [];

  /// The routine [r] with its saved [items].
  factory RoutineForm.of(RoutineRow r, List<RoutineItemRow> items) => RoutineForm(
        name: r.name,
        icon: r.icon == null || r.icon!.trim().isEmpty ? null : r.icon!.trim(),
        days: r.days == null || r.days! & 127 == 0 ? null : r.days! & 127,
        items: sortedItems([for (final i in items) RoutineItemDraft.ofRow(i)]),
      );

  String name;

  /// A key into the activity icon set, or null for none.
  String? icon;

  /// The days it is usually for, as weekday bits; null for every day.
  int? days;

  /// Its items; the editor keeps them in time order.
  List<RoutineItemDraft> items;

  /// What stops it being saved, or null.
  String? get problem {
    final n = name.trim();
    if (n.isEmpty) return 'Give it a name';
    if (n.length > routineNameMaxLength) return 'At most $routineNameMaxLength letters';
    if (items.isEmpty) return 'Add at least one item';
    // Measured as the database does, so emoji count twice.
    if (items.any((i) => i.title.trim().length > routineItemTitleMaxLength)) {
      return 'Item titles can have at most $routineItemTitleMaxLength letters';
    }
    return null;
  }

  /// "Weekdays copy", cut to fit a routine's name.
  static String copyName(String name) {
    const tail = ' copy';
    final n = name.trim();
    return n.length + tail.length <= routineNameMaxLength
        ? '$n$tail'
        : '${n.substring(0, routineNameMaxLength - tail.length).trimRight()}$tail';
  }
}

/// Writes that change routines.
extension RoutineWrites on MastersController {
  /// The place after your last routine.
  int get nextRoutinePosition => routines.fold(-1, (n, r) => r.position > n ? r.position : n) + 1;

  /// [r] as the editor holds it.
  RoutineForm routineForm(RoutineRow r) => RoutineForm.of(r, itemsOf(r.id));

  /// Saves [form] as the routine [id], or as a new one at the end of your
  /// routines; returns its id. Items keep their ids, so the ones you kept
  /// stay the same rows and the ones you removed are deleted.
  Future<String> saveRoutineForm(String? id, RoutineForm form) => saveRoutine(
        id: id,
        routine: RoutinesCompanion(
          name: Value(form.name.trim()),
          icon: Value(form.icon),
          days: Value(form.days),
          position: id == null ? Value(nextRoutinePosition) : const Value.absent(),
        ),
        items: [for (final i in sortedItems(form.items)) i.toCompanion()],
      );

  /// A copy of [r] with its items, called "Weekdays copy"; returns its id.
  Future<String> duplicateRoutine(RoutineRow r) {
    final form = routineForm(r);
    return saveRoutineForm(
      null,
      RoutineForm(
        name: RoutineForm.copyName(form.name),
        icon: form.icon,
        days: form.days,
        items: [for (final i in form.items) i.copy],
      ),
    );
  }

  /// Moves the routine [id] one place up ([by] is -1) or down (1). False
  /// when it is already at that end.
  Future<bool> moveRoutine(String id, int by) async {
    final order = [...routines];
    final i = order.indexWhere((r) => r.id == id);
    final j = i + by;
    if (i < 0 || j < 0 || j >= order.length) return false;
    final other = order[j];
    order[j] = order[i];
    order[i] = other;
    await updateRoutines({
      for (final (n, r) in order.indexed)
        if (r.position != n) r.id: RoutinesCompanion(position: Value(n)),
    });
    return true;
  }
}

/// Adds [plan]'s activities to your plan in one go; with [leaveOutClashes]
/// the ones that would overlap something are left out, and with
/// [leaveOutPassed] the ones whose time today has passed. Repeating ones
/// whose time today has passed start next time: today shows them as moved,
/// so they don't count as missed. Only adds: nothing already in your plan
/// changes. Returns the new activities' ids, so Undo can take them back.
Future<List<String>> applyRoutinePlan(
  TodayController today,
  RoutineApplyPlan plan, {
  bool leaveOutClashes = false,
  bool leaveOutPassed = false,
}) async {
  final adds = plan.chosen(leaveOutClashes: leaveOutClashes, leaveOutPassed: leaveOutPassed);
  if (adds.isEmpty) return const [];
  final ids = [for (final _ in adds) _uuid.v4()];
  await today.addActivities(
    [for (final (n, a) in adds.indexed) a.activity.copyWith(id: Value(ids[n]))],
    later: {
      for (final (n, a) in adds.indexed)
        if (a.passedToday && a.activity.repeat.value == RepeatKind.days) ids[n],
    },
    day: plan.today,
  );
  return ids;
}
