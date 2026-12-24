/// Saving activity types: your own, your changes to the built-in ones,
/// hiding, moving and putting a built-in one back as the app has it.
library;

import 'package:drift/drift.dart' show Value;

import '../../data/db/database.dart';
import '../../domain/activity_types.dart';
import '../../domain/masters.dart';
import '../../domain/schedule_types.dart';
import 'masters_controller.dart';

/// The fields of the activity type editor that can be wrong.
enum ActivityTypeField { name, words }

/// An activity type as the editor holds it.
class ActivityTypeForm {
  ActivityTypeForm({
    this.name = '',
    this.category = KCategory.routine,
    this.icon = '',
    this.picture,
    this.minutes = 30,
    this.alertBefore,
    this.note = '',
    this.words = '',
    this.hidden = false,
  });

  /// The type [e] as it is now.
  factory ActivityTypeForm.of(ActivityTypeEntry e) => ActivityTypeForm(
        name: e.name,
        category: e.category,
        icon: e.icon,
        picture: e.picture,
        minutes: e.minutes,
        alertBefore: e.alertBefore,
        note: e.note ?? '',
        words: commaText(e.words) ?? '',
        hidden: e.hidden,
      );

  /// The built-in type [b] as the app has it.
  factory ActivityTypeForm.ofBuiltin(BuiltinActivityType b) =>
      ActivityTypeForm(name: b.name, category: b.category, icon: b.icon, minutes: b.minutes);

  /// A new type of yours to start from [e], called "Gym (copy)" for Gym.
  /// Its words stay with [e].
  factory ActivityTypeForm.copyOf(ActivityTypeEntry e) => ActivityTypeForm.of(e)
    ..name = copyName(e.name)
    ..words = ''
    ..hidden = false;

  /// "Gym (copy)", cut to fit a type's name.
  static String copyName(String name) {
    const tail = ' (copy)';
    final n = name.trim();
    return n.length + tail.length <= activityTypeNameMaxLength
        ? '$n$tail'
        : '${n.substring(0, activityTypeNameMaxLength - tail.length).trimRight()}$tail';
  }

  String name;
  KCategory category;

  /// A key into the activity icon set; empty for the category's icon.
  String icon;

  /// A bundled picture, or null for the one the name suggests.
  String? picture;
  int minutes;

  /// As an activity's: null uses your usual lead time, 0 alerts at the
  /// start and -1 turns the alert off.
  int? alertBefore;
  String note;

  /// Words that pick it as you type a title, with commas between.
  String words;
  bool hidden;

  /// What is wrong, by field; empty when it can be saved. A name another
  /// type in [book] (not the one with [id]) already has is refused.
  Map<ActivityTypeField, String> problems(ActivityTypeBook book, {String? id}) {
    final out = <ActivityTypeField, String>{};
    final n = name.trim();
    if (n.isEmpty) {
      out[ActivityTypeField.name] = 'Give it a name';
    } else if (n.length > activityTypeNameMaxLength) {
      out[ActivityTypeField.name] = 'At most $activityTypeNameMaxLength letters';
    } else if (book.taken(n, id: id) case final other?) {
      out[ActivityTypeField.name] = 'There is already a type called ${other.name}';
    }
    if (words.trim().length > activityTypeWordsMaxLength) {
      out[ActivityTypeField.words] = 'At most $activityTypeWordsMaxLength letters';
    }
    return out;
  }

  static String? _orNull(String s) => s.trim().isEmpty ? null : s.trim();

  /// The row's values, in the place [position].
  ActivityTypesCompanion toCompanion({required int position}) {
    final n = note.trim();
    return ActivityTypesCompanion(
      name: Value(name.trim()),
      category: Value(category),
      icon: Value(icon.trim()),
      picture: Value(picture == null ? null : _orNull(picture!)),
      minutes: Value(minutes.clamp(activityTypeMinMinutes, activityTypeMaxMinutes)),
      alertBefore: Value(alertBefore),
      note: Value(n.isEmpty ? null : n.substring(0, n.length.clamp(0, activityTypeNoteMaxLength))),
      words: Value(commaText(commaList(words))),
      position: Value(position),
      hidden: Value(hidden),
    );
  }

  /// Nothing differs from the built-in type [b] as the app has it, and it
  /// isn't hidden. What a save would keep is judged by sameAsBuiltinType,
  /// as the Activity types list judges whether a type is changed.
  bool sameAs(BuiltinActivityType b) =>
      !hidden &&
      sameAsBuiltinType(
        b,
        name: name,
        category: category,
        icon: icon,
        picture: picture,
        minutes: minutes.clamp(activityTypeMinMinutes, activityTypeMaxMinutes),
        alertBefore: alertBefore,
        note: note,
        words: words,
      );
}

/// Writes that change activity types.
extension ActivityTypeWrites on MastersController {
  /// Saves [form] as the type [entry], or as a new one of yours at the end
  /// of your order when [entry] is null. A built-in type saved just as the
  /// app has it, in its own place, goes back to the built-in one. Returns
  /// the type's id.
  Future<String> saveActivityType(ActivityTypeEntry? entry, ActivityTypeForm form) {
    if (entry == null) return addActivityType(form.toCompanion(position: activityTypeBook.nextPosition));
    return _writeType(entry, form, entry.position);
  }

  Future<String> _writeType(ActivityTypeEntry entry, ActivityTypeForm form, int position) async {
    final b = entry.builtin;
    if (b == null) {
      await updateActivityType(entry.id, form.toCompanion(position: position));
      return entry.id;
    }
    if (form.sameAs(b) && position == entry.index) {
      await resetBuiltinActivityType(b.name);
      return entry.id;
    }
    return saveBuiltinActivityType(b.name, form.toCompanion(position: position));
  }

  /// Hides [entry] from the chips and Remind me, or shows it again.
  Future<void> hideActivityType(ActivityTypeEntry entry, bool hidden) =>
      saveActivityType(entry, ActivityTypeForm.of(entry)..hidden = hidden);

  /// Moves [entry] one place up ([by] is -1) or down (1) among the types of
  /// its category. False when it is already at that end.
  Future<bool> moveActivityType(ActivityTypeEntry entry, int by) async {
    final all = activityTypeBook.entries;
    final same = [for (final e in all) if (e.category == entry.category) e];
    final i = same.indexWhere((e) => e.id == entry.id);
    final j = i + by;
    if (i < 0 || j < 0 || j >= same.length) return false;
    final order = [...all];
    final a = order.indexWhere((e) => e.id == entry.id), c = order.indexWhere((e) => e.id == same[j].id);
    order[a] = same[j];
    order[c] = entry;
    // Every type takes its place in the new order; only the ones whose
    // place changed are written.
    await repo.transaction(() async {
      for (final (n, e) in order.indexed) {
        if (e.position != n) await _writeType(e, ActivityTypeForm.of(e), n);
      }
    });
    return true;
  }

  /// Puts the built-in type [entry] back as the app has it, keeping where
  /// you put it and whether you hid it; [undoResetActivityType] with the
  /// entry as it was brings your change back.
  Future<void> resetActivityType(ActivityTypeEntry entry) =>
      _writeType(entry, ActivityTypeForm.ofBuiltin(entry.builtin!)..hidden = entry.hidden, entry.position);

  Future<void> undoResetActivityType(ActivityTypeEntry was) => _writeType(was, ActivityTypeForm.of(was), was.position);
}
