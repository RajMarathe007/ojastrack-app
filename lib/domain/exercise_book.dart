/// Masters' exercises put together: the exercise library with your changes
/// to it, and the exercises you added. The exercise picker, the info sheet,
/// the figures, muscle balance, targets, the workout editor, a live workout
/// and voice all read exercises from one [ExerciseBook], so an exercise you
/// add or change is known the same way everywhere.
library;

import '../data/db/database.dart';
import 'exercise_library.dart';
import 'exercise_motion.dart';
import 'exercise_muscles.dart';
import 'masters.dart';
import 'training_types.dart';

/// What an exercise of yours is done with. Kept as a key, so a key this
/// version doesn't know reads as [other].
abstract final class Equipment {
  static const none = 'none';
  static const dumbbell = 'dumbbell';
  static const barbell = 'barbell';
  static const kettlebell = 'kettlebell';
  static const machine = 'machine';
  static const cable = 'cable';
  static const band = 'band';
  static const bench = 'bench';
  static const pullUpBar = 'pull_up_bar';
  static const mat = 'mat';
  static const other = 'other';

  static const all = [none, dumbbell, barbell, kettlebell, machine, cable, band, bench, pullUpBar, mat, other];

  /// [key] when it is one of [all], [other] for one this version doesn't
  /// know, and null when there is none.
  static String? of(String? key) {
    final k = key?.trim() ?? '';
    if (k.isEmpty) return null;
    return all.contains(k) ? k : other;
  }

  /// The name shown for [key]: "Dumbbells", "Pull-up bar".
  static String label(String key) => switch (key) {
        none => 'No equipment',
        dumbbell => 'Dumbbells',
        barbell => 'Barbell',
        kettlebell => 'Kettlebell',
        machine => 'Machine',
        cable => 'Cable',
        band => 'Band',
        bench => 'Bench',
        pullUpBar => 'Pull-up bar',
        mat => 'Mat',
        _ => 'Other',
      };
}

/// The muscles in [text], MuscleRegion names with commas between (as an
/// exercise of yours keeps them). Names this version doesn't know are
/// left out.
Set<MuscleRegion> regionsOf(String? text) => {
      for (final w in commaList(text)) ?_regionNames[w],
    };

final _regionNames = MuscleRegion.values.asNameMap();

/// [regions] as an exercise of yours keeps them, in the muscle map's order;
/// null when there are none.
String? regionsText(Iterable<MuscleRegion> regions) {
  final set = regions.toSet();
  return commaText([for (final r in MuscleRegion.values) if (set.contains(r)) r.name]);
}

/// [text] (kept muscles) as words, in the order kept: "Glutes, Quads". A
/// name this version doesn't know stays as it was kept.
String regionsLabel(String? text) => [for (final w in commaList(text)) _regionNames[w]?.label ?? w].join(', ');

final _libraryByKey = {for (final e in exerciseLibrary) normalizeName(e.name): e};

/// The longest an exercise's name can be (the name columns' limit).
const exerciseNameMaxLength = 60;

/// The longest its other names can be, all together.
const exerciseAliasesMaxLength = 200;

/// The longest an exercise's notes can be.
const exerciseNotesMaxLength = 500;

/// Whether an exercise kept with these targets, other names and notes is
/// just the built-in exercise [b] as the app has it: its own sets, reps
/// (seconds when it is timed), rest and weight step, no other names and no
/// notes. Hidden is not a value. ExerciseEntry.isEdited and the exercise
/// editor's save both go by this, so an exercise the list shows as built in
/// is one a save keeps built in.
bool sameAsBuiltinExercise(
  ExerciseInfo b, {
  required int sets,
  required int? reps,
  required int? seconds,
  required int restSec,
  required double stepKg,
  required String? aliases,
  required String? notes,
}) =>
    commaList(aliases).isEmpty &&
    (notes?.trim() ?? '').isEmpty &&
    sets == b.sets &&
    // An entry reads a library value it lacks as 10 reps or 45 seconds.
    (b.kind == ExerciseKind.timed ? seconds == (b.seconds ?? 45) : reps == (b.reps ?? 10)) &&
    restSec == b.restSec &&
    (stepKg - b.stepKg).abs() < 1e-9;

/// One exercise as Masters shows it: a built-in one, as the app has it or
/// with your change, or one of your own.
class ExerciseEntry {
  const ExerciseEntry._(this.id, {this.builtin, this.row});

  /// Your exercise's row id, or [builtinId] of a built-in one's name.
  final String id;

  /// The built-in exercise as the app has it; null for one of your own.
  final ExerciseInfo? builtin;

  /// Your row: your own exercise, or your change to the built-in one.
  final CustomExerciseRow? row;

  String get name => builtin?.name ?? row!.name.trim();

  bool get isBuiltin => builtin != null;

  /// One you added, not one that comes with the app.
  bool get isYours => builtin == null;

  /// A built-in exercise with a row of yours: changed, hidden, or both.
  bool get isChanged => builtin != null && row != null;

  /// A built-in exercise whose starting targets, other names or notes you
  /// changed; one you only hid is not. Its targets are read as the app uses
  /// them, as the exercise editor starts from them.
  bool get isEdited {
    final b = builtin, r = row;
    if (b == null || r == null) return false;
    return !sameAsBuiltinExercise(
      b,
      sets: sets,
      reps: reps,
      seconds: seconds,
      restSec: restSec,
      stepKg: stepKg,
      aliases: r.aliases,
      notes: r.notes,
    );
  }

  /// Left out of the picker; what you type or say still finds it.
  bool get hidden => row?.hidden ?? false;

  /// Other names it goes by, as you wrote them.
  List<String> get aliases => commaList(row?.aliases);

  /// Its muscle group: the library's for a built-in one. One of yours
  /// without one (as another phone may send it) counts in no group.
  Muscle? get muscle => builtin?.muscle ?? row?.muscle;

  /// How it is measured.
  ExerciseKind get kind => builtin?.kind ?? row?.kind ?? ExerciseKind.weighted;

  static int? _within(int? v, int min, int max) => v != null && v >= min && v <= max ? v : null;

  /// Sets it starts with in a plan.
  int get sets => _within(row?.sets, 1, 10) ?? builtin?.sets ?? 3;

  /// Reps it starts with; null when it is timed.
  int? get reps => kind == ExerciseKind.timed ? null : _within(row?.reps, 1, 100) ?? builtin?.reps ?? 10;

  /// Seconds a set starts with when it is timed; null otherwise.
  int? get seconds => kind == ExerciseKind.timed ? _within(row?.seconds, 5, 7200) ?? builtin?.seconds ?? 45 : null;

  /// Rest after each set, in seconds.
  int get restSec => _within(row?.restSec, 0, 600) ?? builtin?.restSec ?? 90;

  /// Weight added when you are ready to go up, in kg.
  double get stepKg {
    final s = row?.weightStep;
    return s != null && s.isFinite && s > 0 && s <= 50 ? s : builtin?.stepKg ?? 2.5;
  }

  /// What it is done with (a key from [Equipment]); null when not given.
  String? get equipment => Equipment.of(row?.equipment);

  /// For one of yours: the built-in exercise whose moving figure and form
  /// guide it borrows, by the library's name; null for the plain figure.
  String? get movesLike {
    final m = row?.movesLike;
    if (builtin != null || m == null) return null;
    return _libraryByKey[normalizeName(m)]?.name;
  }

  /// The library exercise whose figure and guide it shows: a built-in one's
  /// own, the one yours moves like, or null for the plain figure.
  String? get figure => builtin?.name ?? movesLike;

  /// The muscles it works: the library's map for a built-in one; for yours,
  /// the ones you picked, else a broad guess from its muscle group.
  MuscleWork get muscles {
    final b = builtin;
    if (b != null) return exerciseMuscles[b.name] ?? musclesOfGroup(b.muscle);
    final main = regionsOf(row!.regions);
    final help = regionsOf(row!.regions2).difference(main);
    if (main.isNotEmpty || help.isNotEmpty) return MuscleWork(main, help);
    final m = muscle;
    return m == null ? MuscleWork.none : musclesOfGroup(m);
  }

  /// Your notes on it, or null.
  String? get notes {
    final n = row?.notes?.trim() ?? '';
    return n.isEmpty ? null : n;
  }

  /// Whether [query] (normalized) is in its name or one of its other names.
  bool matches(String query) =>
      query.isEmpty || normalizeName(name).contains(query) || aliases.any((a) => normalizeName(a).contains(query));

  @override
  String toString() => 'ExerciseEntry($id)';
}

/// The exercise library and your rows together, as one list of exercises.
///
/// A name is looked up the way history files it (without case or extra
/// spaces): your exercises first, by their names and other names, then the
/// other names you gave built-in ones, then the built-in names, and only
/// then the library's guess from words in the name ("db bench" is the
/// dumbbell bench press). So once you add "Hack squat" yourself it is
/// yours, not a back squat. Hidden exercises are left out of [visible] and
/// of what the picker offers, but every name still finds them.
class ExerciseBook {
  ExerciseBook._(this.entries) {
    for (final e in entries) {
      _byId[e.id] = e;
      if (e.isBuiltin) _builtIns[normalizeName(e.name)] = e;
    }
    // Names before other names, so a name always wins over another
    // exercise's other name.
    for (final e in entries) {
      if (e.isYours) _named.putIfAbsent(normalizeName(e.name), () => e);
    }
    for (final e in entries) {
      if (e.isYours) {
        for (final a in e.aliases) {
          _named.putIfAbsent(normalizeName(a), () => e);
        }
      }
    }
    for (final e in entries) {
      if (e.isBuiltin) {
        for (final a in e.aliases) {
          _named.putIfAbsent(normalizeName(a), () => e);
        }
      }
    }
    _named.remove('');
  }

  /// [rows] are your exercises and your changes to built-in ones (rows
  /// whose id comes from [builtinId]). Deleted rows are left out; of two of
  /// your exercises with the same name (as two phones can make them), the
  /// one saved last is kept.
  factory ExerciseBook.of(Iterable<CustomExerciseRow> rows) {
    final changes = <String, CustomExerciseRow>{};
    final mine = <String, CustomExerciseRow>{};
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
    final yours = [for (final r in mine.values) ExerciseEntry._(r.id, row: r)]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return ExerciseBook._([
      ...yours,
      for (final info in exerciseLibrary)
        ExerciseEntry._(builtinId(info.name), builtin: info, row: changes[normalizeName(info.name)]),
    ]);
  }

  /// The library alone, as the app has it.
  static final builtIn = ExerciseBook.of(const []);

  /// Every exercise: yours by name, then the built-in ones in the library's
  /// order.
  final List<ExerciseEntry> entries;

  final _byId = <String, ExerciseEntry>{};
  final _builtIns = <String, ExerciseEntry>{};
  final _named = <String, ExerciseEntry>{};
  final _found = <String, ExerciseEntry?>{};

  /// The exercise with [id]: one of yours, or builtinId of a built-in one.
  ExerciseEntry? byId(String? id) => id == null ? null : _byId[id];

  /// The built-in exercise called [name] in the library, with your change.
  ExerciseEntry? builtInNamed(String name) => _builtIns[normalizeName(name)];

  /// The exercise [name] stands for word for word: yours by its name or
  /// other names, a built-in one by the other names you gave it, then by
  /// its own name. No guessing.
  ExerciseEntry? exact(String name) {
    final key = normalizeName(name);
    return _named[key] ?? _builtIns[key];
  }

  /// What [name] means: [exact], else the library's guess from its words
  /// ("db bench"). Null for a name nothing knows.
  ExerciseEntry? find(String name) {
    final key = normalizeName(name);
    if (key.isEmpty) return null;
    if (_found.containsKey(key)) return _found[key];
    if (_found.length >= 500) _found.clear();
    final own = exact(key);
    if (own != null) return _found[key] = own;
    final guess = guessExercise(key);
    return _found[key] = guess == null ? null : _builtIns[normalizeName(guess.name)];
  }

  /// The exercise called exactly [name], or that has it among its other
  /// names, other than the one with [id]: a name for a new or renamed
  /// exercise must not be taken.
  ExerciseEntry? taken(String name, {String? id}) {
    final key = normalizeName(name);
    if (key.isEmpty) return null;
    for (final e in entries) {
      if (e.id == id) continue;
      if (normalizeName(e.name) == key || e.aliases.any((a) => normalizeName(a) == key)) return e;
    }
    return null;
  }

  /// The muscle group [exercise] trains, or null when nothing knows it.
  Muscle? muscleOf(String exercise) => find(exercise)?.muscle;

  /// The weight added when you go up in [exercise], in kg.
  double stepKgOf(String exercise) => find(exercise)?.stepKg ?? 2.5;

  /// The motion [exercise] is drawn with: its own, the built-in one yours
  /// moves like, or a plain standing figure.
  Motion motionFor(String exercise) {
    final f = find(exercise)?.figure;
    return f == null ? genericMotion : motionLibrary[f] ?? genericMotion;
  }

  /// The muscles [exercise] works, or none for a name nothing knows.
  MuscleWork musclesFor(String exercise) => find(exercise)?.muscles ?? MuscleWork.none;

  /// Every exercise that isn't hidden.
  Iterable<ExerciseEntry> get visible => entries.where((e) => !e.hidden);

  /// Your own exercises, by name.
  Iterable<ExerciseEntry> get yours => entries.where((e) => e.isYours);

  /// How many exercises come with the app.
  int get builtInCount => exerciseLibrary.length;

  /// How many exercises you added.
  int get yoursCount => entries.where((e) => e.isYours).length;

  /// How many built-in exercises you changed (hiding one is not a change).
  int get changedCount => entries.where((e) => e.isEdited).length;

  /// How many exercises are hidden.
  int get hiddenCount => entries.where((e) => e.hidden).length;

  /// Your exercises to pick for [query] and [muscle], hidden ones left out.
  List<ExerciseEntry> searchYours(String query, {Muscle? muscle}) {
    final q = normalizeName(query);
    return [
      for (final e in entries)
        if (e.isYours && !e.hidden && (muscle == null || e.muscle == muscle) && e.matches(q)) e,
    ];
  }

  /// Built-in exercises to pick for [query] (by meaning or name), or all of
  /// [muscle]'s when nothing is typed; hidden ones left out.
  List<ExerciseEntry> searchLibrary(String query, {Muscle? muscle, int limit = 12}) {
    final q = normalizeName(query);
    final guess = q.isEmpty ? null : find(q);
    final first = guess != null && guess.isBuiltin && !guess.hidden && (muscle == null || guess.muscle == muscle)
        ? guess
        : null;
    return [
      ?first,
      for (final e in entries)
        if (e.isBuiltin && e != first && !e.hidden && (muscle == null || e.muscle == muscle) && e.matches(q)) e,
    ].take(limit).toList();
  }

  /// The words that speak of an exercise, with the name to log it under:
  /// your exercises' names and other names, and the other names you gave
  /// built-in ones. Hidden ones too.
  Iterable<(String name, String words)> get spokenNames sync* {
    for (final e in entries) {
      if (e.isYours) yield (e.name, e.name);
      for (final a in e.aliases) {
        yield (e.name, a);
      }
    }
  }
}
