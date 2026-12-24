/// Masters' activity types put together: the built-in ones with your
/// changes, and the types you added. The activity editor's chips, its smart
/// entry and Remind me all read them from one [ActivityTypeBook].
///
/// A type is only a starting point. Picking one copies its values into the
/// new activity, which keeps no link to it, so changing or deleting a type
/// later never changes your activities or past days.
library;

import '../data/db/database.dart';
import 'masters.dart';
import 'schedule.dart';
import 'schedule_types.dart';

/// An activity type that comes with the app.
class BuiltinActivityType {
  const BuiltinActivityType(this.name, this.category, this.icon, this.minutes);

  /// Its name, which is also its key: [builtinId] of it holds your change
  /// to it, so it stays the same from one version to the next.
  final String name;
  final KCategory category;

  /// A key into the activity icon set.
  final String icon;

  /// How long it usually takes.
  final int minutes;
}

/// The built-in types in their starting order: the activity editor's
/// suggestions, then the Remind me ideas. Each has the category, icon and
/// length the smart-entry rules ([guessActivity]) give its name; the two
/// the rules don't know are five-minute reminders, as Remind me makes them.
const builtinActivityTypes = [
  BuiltinActivityType('Morning walk', KCategory.workout, 'walk', 30),
  BuiltinActivityType('Gym', KCategory.workout, 'gym', 60),
  BuiltinActivityType('Deep work', KCategory.focus, 'focus', 90),
  BuiltinActivityType('Drink water', KCategory.water, 'water', 5),
  BuiltinActivityType('Read 20 pages', KCategory.focus, 'read', 30),
  BuiltinActivityType('Meditate', KCategory.routine, 'meditate', 15),
  BuiltinActivityType('Lunch', KCategory.meal, 'meal', 30),
  BuiltinActivityType('Protein shake', KCategory.meal, 'meal', 10),
  BuiltinActivityType('Journal', KCategory.focus, 'journal', 15),
  BuiltinActivityType('Take vitamins', KCategory.routine, 'meds', 5),
  BuiltinActivityType('Yoga', KCategory.workout, 'yoga', 30),
  BuiltinActivityType('Study', KCategory.focus, 'study', 60),
  BuiltinActivityType('Call home', KCategory.routine, 'call', 15),
  BuiltinActivityType('Stretch', KCategory.routine, 'stretch', 15),
  BuiltinActivityType('Revise notes', KCategory.routine, 'alarm', 5),
  BuiltinActivityType('Pay bills', KCategory.routine, 'alarm', 5),
];

/// The longest a type's name can be (an activity title's limit).
const activityTypeNameMaxLength = 60;

/// The longest a type's note can be: as long as an activity's note.
const activityTypeNoteMaxLength = 120;

/// The longest its words can be, all together.
const activityTypeWordsMaxLength = 200;

/// The shortest and longest a type can usually take, in minutes.
const activityTypeMinMinutes = 5;
const activityTypeMaxMinutes = 600;

/// Whether a type kept with these values is just the built-in type [b] as
/// the app has it: its own name, category, icon and length, no picture,
/// the usual alert, no note and no words. Hidden and its place are not
/// values. ActivityTypeEntry.isChanged and the activity type editor's save
/// both go by this, so a type the list shows as built in is one a save
/// keeps built in.
bool sameAsBuiltinType(
  BuiltinActivityType b, {
  required String name,
  required KCategory category,
  required String icon,
  required String? picture,
  required int minutes,
  required int? alertBefore,
  required String? note,
  required String? words,
}) =>
    name.trim() == b.name &&
    category == b.category &&
    icon.trim() == b.icon &&
    (picture?.trim() ?? '').isEmpty &&
    minutes == b.minutes &&
    alertBefore == null &&
    (note?.trim() ?? '').isEmpty &&
    commaList(words).isEmpty;

/// One activity type as Masters shows it: a built-in one, as the app has it
/// or with your change, or one of your own.
class ActivityTypeEntry {
  const ActivityTypeEntry._(this.id, {this.builtin, this.row, this.index = 0});

  /// Your type's row id, or [builtinId] of a built-in type's name.
  final String id;

  /// The built-in type as the app has it; null for one of your own.
  final BuiltinActivityType? builtin;

  /// Your row: your own type, or your change to the built-in one.
  final ActivityTypeRow? row;

  /// A built-in type's place in [builtinActivityTypes], where it starts.
  final int index;

  bool get isBuiltin => builtin != null;

  /// One you added, not one that comes with the app.
  bool get isYours => builtin == null;

  String get name {
    final n = row?.name.trim() ?? '';
    return n.isNotEmpty ? n : builtin?.name ?? row!.name;
  }

  KCategory get category => row?.category ?? builtin!.category;

  /// A key into the activity icon set; empty for the category's icon.
  String get icon => row != null ? row!.icon.trim() : builtin!.icon;

  /// [icon] as an activity keeps it: null for the category's icon.
  String? get iconKey => icon.isEmpty ? null : icon;

  /// A bundled picture you chose, or null for the one its name suggests.
  String? get picture {
    final p = row?.picture?.trim() ?? '';
    return p.isEmpty ? null : p;
  }

  /// How long it usually takes, in minutes.
  int get minutes {
    final m = row?.minutes;
    return m != null && m >= activityTypeMinMinutes && m <= activityTypeMaxMinutes ? m : builtin?.minutes ?? 30;
  }

  /// As an activity's: null uses your usual lead time, 0 alerts at the
  /// start and -1 turns the alert off.
  int? get alertBefore {
    final a = row?.alertBefore;
    return a != null && a >= -1 && a <= 24 * 60 ? a : null;
  }

  /// The note a new activity of this type starts with, or null.
  String? get note {
    final n = row?.note?.trim() ?? '';
    return n.isEmpty ? null : n;
  }

  /// Words in a typed title that pick this type, as you wrote them.
  List<String> get words => commaList(row?.words);

  /// Its place in your order.
  int get position => row?.position ?? index;

  /// Left out of the chips and Remind me; typed words still find it.
  bool get hidden => row?.hidden ?? false;

  /// A built-in type whose values you changed. One you only hid or moved is
  /// not. Its values are read as the app uses them, as the type editor
  /// starts from them.
  bool get isChanged {
    final b = builtin, r = row;
    if (b == null || r == null) return false;
    return !sameAsBuiltinType(
      b,
      name: name,
      category: category,
      icon: icon,
      picture: picture,
      minutes: minutes,
      alertBefore: alertBefore,
      note: note,
      words: r.words,
    );
  }

  /// Whether [query] (normalized) is in its name or one of its words.
  bool matches(String query) =>
      query.isEmpty || normalizeName(name).contains(query) || words.any((w) => normalizeName(w).contains(query));

  @override
  String toString() => 'ActivityTypeEntry($id)';
}

/// The built-in types and your rows together, as one list in your order.
///
/// A typed title is matched against your types first: their names and
/// words, the words you gave built-in types, and the names of built-in types
/// you changed, the longest first. Only then do the built-in rules guess
/// from words in the title ([guessActivity]), so "Read study notes" still
/// guesses the way it always has unless you said otherwise.
class ActivityTypeBook {
  ActivityTypeBook._(this.entries) {
    for (final e in entries) {
      _byId[e.id] = e;
    }
    final phrases = <(String, int, ActivityTypeEntry)>[];
    for (final (i, e) in entries.indexed) {
      if (e.isYours || e.isChanged) phrases.add((normalizeName(e.name), i, e));
      for (final w in e.words) {
        phrases.add((normalizeName(w), i, e));
      }
    }
    // The longest first, so "evening walk" wins over "walk"; then yours, then
    // your order.
    phrases.sort((a, b) {
      final byLength = b.$1.length.compareTo(a.$1.length);
      if (byLength != 0) return byLength;
      if (a.$3.isYours != b.$3.isYours) return a.$3.isYours ? -1 : 1;
      return a.$2.compareTo(b.$2);
    });
    _phrases = [
      for (final (p, _, e) in phrases)
        if (p.isNotEmpty) (RegExp('(?<![a-z0-9])${RegExp.escape(p)}(?:e?s)?(?![a-z0-9])'), e),
    ];
  }

  /// [rows] are your types and your changes to built-in ones (rows whose id
  /// comes from [builtinId]). Deleted rows are left out; of two of your
  /// types with the same name (as two phones can make them), the one saved
  /// last is kept.
  factory ActivityTypeBook.of(Iterable<ActivityTypeRow> rows) {
    final changes = <String, ActivityTypeRow>{};
    final mine = <String, ActivityTypeRow>{};
    for (final r in rows) {
      if (r.deletedAt != null) continue;
      final key = builtinKeyOf(r.id);
      if (key != null) {
        changes[key] = r;
        continue;
      }
      final name = normalizeName(r.name);
      if (name.isEmpty) continue;
      final had = mine[name];
      if (had == null || r.updatedAt.isAfter(had.updatedAt)) mine[name] = r;
    }
    final entries = <ActivityTypeEntry>[
      for (final (i, b) in builtinActivityTypes.indexed)
        ActivityTypeEntry._(builtinId(b.name), builtin: b, row: changes[normalizeName(b.name)], index: i),
      for (final r in mine.values) ActivityTypeEntry._(r.id, row: r, index: builtinActivityTypes.length),
    ]..sort(_inOrder);
    return ActivityTypeBook._(List.unmodifiable(entries));
  }

  /// The built-in types alone, as the app has them.
  static final builtIn = ActivityTypeBook.of(const []);

  /// Every type in your order, hidden ones too.
  final List<ActivityTypeEntry> entries;

  final _byId = <String, ActivityTypeEntry>{};
  late final List<(RegExp, ActivityTypeEntry)> _phrases;

  static int _inOrder(ActivityTypeEntry a, ActivityTypeEntry b) {
    final byPosition = a.position.compareTo(b.position);
    if (byPosition != 0) return byPosition;
    if (a.isBuiltin != b.isBuiltin) return a.isBuiltin ? -1 : 1;
    if (a.isBuiltin) return a.index.compareTo(b.index);
    return a.row!.createdAt.compareTo(b.row!.createdAt);
  }

  /// The types the chips and Remind me offer, in your order.
  List<ActivityTypeEntry> get visible => [for (final e in entries) if (!e.hidden) e];

  /// Your own types, in your order.
  List<ActivityTypeEntry> get yours => [for (final e in entries) if (e.isYours) e];

  int get builtInCount => builtinActivityTypes.length;

  int get yoursCount => entries.where((e) => e.isYours).length;

  int get changedCount => entries.where((e) => e.isChanged).length;

  /// The place after the last type, for one you add.
  int get nextPosition => entries.fold(-1, (n, e) => e.position > n ? e.position : n) + 1;

  ActivityTypeEntry? byId(String? id) => id == null ? null : _byId[id];

  /// The type other than [id] that already goes by [name], or null.
  ActivityTypeEntry? taken(String name, {String? id}) {
    final n = normalizeName(name);
    if (n.isEmpty) return null;
    for (final e in entries) {
      if (e.id != id && normalizeName(e.name) == n) return e;
    }
    return null;
  }

  /// The type a typed [title] names: one of yours by its name or words, or
  /// a built-in one by the words you gave it, or by its name once you
  /// changed it. Hidden types count too. Null leaves the title to the
  /// built-in rules (see [guess]).
  ActivityTypeEntry? match(String title) {
    final t = normalizeName(title);
    if (t.isEmpty) return null;
    for (final (re, e) in _phrases) {
      if (re.hasMatch(t)) return e;
    }
    return null;
  }

  /// What smart entry fills in for a typed [title]: the values of the type
  /// [match] finds, else the built-in rules' guess. A type that uses its
  /// category's icon gives an empty icon key.
  ActivityGuess? guess(String title) {
    final e = match(title);
    return e == null ? guessActivity(title) : ActivityGuess(e.category, e.icon, e.minutes);
  }
}
