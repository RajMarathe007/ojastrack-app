/// Saving exercises: your own, your changes to the built-in ones, and
/// renaming one of yours everywhere it was used.
library;

import 'package:drift/drift.dart' show Value;

import '../../data/db/database.dart';
import '../../domain/exercise_book.dart';
import '../../domain/exercise_library.dart';
import '../../domain/exercise_muscles.dart';
import '../../domain/masters.dart';
import '../../domain/training_types.dart';
import 'masters_controller.dart';

/// The fields of the exercise editor that can be wrong.
enum ExerciseField { name, aliases, muscle, notes }

/// An exercise as the editor holds it.
class ExerciseForm {
  ExerciseForm({
    this.name = '',
    this.aliases = '',
    this.kind = ExerciseKind.weighted,
    this.muscle,
    Set<MuscleRegion>? main,
    Set<MuscleRegion>? helping,
    this.equipment,
    this.movesLike,
    this.sets = 3,
    this.reps = 10,
    this.seconds = 45,
    this.restSec = 90,
    this.stepKg = 2.5,
    this.notes = '',
    this.hidden = false,
  })  : main = main ?? {},
        helping = helping ?? {};

  /// The exercise [e] as it is now.
  factory ExerciseForm.of(ExerciseEntry e) {
    final r = e.row;
    final main = e.isYours ? regionsOf(r?.regions) : <MuscleRegion>{};
    return ExerciseForm(
      name: e.name,
      aliases: commaText(e.aliases) ?? '',
      kind: e.kind,
      muscle: e.muscle,
      main: main,
      helping: e.isYours ? regionsOf(r?.regions2).difference(main) : {},
      equipment: e.equipment,
      movesLike: e.movesLike,
      sets: e.sets,
      reps: e.reps ?? 10,
      seconds: e.seconds ?? 45,
      restSec: e.restSec,
      stepKg: e.stepKg,
      notes: e.notes ?? '',
      hidden: e.hidden,
    );
  }

  /// A new exercise of yours to start from [e]: its measure, muscles,
  /// figure and targets, called "Plank (copy)" for Plank. Its other names
  /// stay with [e], which already goes by them.
  factory ExerciseForm.copyOf(ExerciseEntry e) {
    final form = ExerciseForm.of(e)
      ..name = copyName(e.name)
      ..hidden = false
      ..aliases = '';
    if (e.builtin case final b?) {
      final work = e.muscles;
      form
        ..main = {...work.primary}
        ..helping = work.secondary.difference(work.primary)
        ..movesLike = b.name;
    }
    return form;
  }

  /// "Plank (copy)", cut to fit an exercise's name.
  static String copyName(String name) {
    const tail = ' (copy)';
    final n = name.trim();
    return n.length + tail.length <= exerciseNameMaxLength
        ? '$n$tail'
        : '${n.substring(0, exerciseNameMaxLength - tail.length).trimRight()}$tail';
  }

  String name;

  /// Other names, with commas between.
  String aliases;

  /// How it is measured.
  ExerciseKind kind;
  Muscle? muscle;

  /// The muscles doing most of the work, and the ones helping.
  Set<MuscleRegion> main;
  Set<MuscleRegion> helping;

  /// A key from [Equipment], or null.
  String? equipment;

  /// The built-in exercise whose figure and guide it borrows, by its name in
  /// the library; null for the plain figure.
  String? movesLike;
  int sets;
  int reps;
  int seconds;
  int restSec;
  double stepKg;
  String notes;
  bool hidden;

  /// What is wrong, by field; empty when it can be saved. A name, or an
  /// other name, that another exercise in [book] (not the one with [id])
  /// already goes by is refused, and one of yours needs a muscle group.
  /// Lengths are of the text as it is kept (other names get ", " between
  /// them), counted as the database counts them: an emoji takes two.
  Map<ExerciseField, String> problems(ExerciseBook book, {String? id, bool builtin = false}) {
    final out = <ExerciseField, String>{};
    if (!builtin) {
      final n = name.trim();
      if (n.isEmpty) {
        out[ExerciseField.name] = 'Give it a name';
      } else if (n.length > exerciseNameMaxLength) {
        out[ExerciseField.name] = 'At most $exerciseNameMaxLength letters';
      } else if (book.taken(n, id: id) case final other?) {
        out[ExerciseField.name] = normalizeName(other.name) == normalizeName(n)
            ? 'There is already an exercise called ${other.name}'
            : '${other.name} already goes by that name';
      }
      if (muscle == null) out[ExerciseField.muscle] = 'Pick a muscle group';
    }
    final own = normalizeName(name);
    for (final a in commaList(aliases)) {
      if (normalizeName(a) == own) continue;
      if (book.taken(a, id: id) case final other?) {
        out[ExerciseField.aliases] = '${other.name} already goes by "$a"';
        break;
      }
    }
    if ((commaText(commaList(aliases)) ?? '').length > exerciseAliasesMaxLength) {
      out[ExerciseField.aliases] = 'At most $exerciseAliasesMaxLength letters in all';
    }
    // A built-in one's notes can't be changed here.
    if (!builtin && notes.trim().length > exerciseNotesMaxLength) {
      out[ExerciseField.notes] = 'At most $exerciseNotesMaxLength letters';
    }
    return out;
  }

  static String? _orNull(String s) => s.trim().isEmpty ? null : s.trim();

  /// The row's values. A built-in exercise keeps its own name, measure,
  /// muscles and figure, and only targets that differ from the app's are
  /// kept, so a better default in a later version still reaches it.
  CustomExercisesCompanion toCompanion({ExerciseInfo? builtin}) {
    final b = builtin;
    final k = b?.kind ?? kind;
    final timed = k == ExerciseKind.timed;
    int? differs(int v, int? app) => v == app ? null : v;
    return CustomExercisesCompanion(
      name: Value(b?.name ?? name.trim()),
      aliases: Value(commaText(commaList(aliases))),
      kind: Value(b == null ? kind : null),
      muscle: Value(b == null ? muscle : null),
      regions: Value(b == null ? regionsText(main) : null),
      regions2: Value(b == null ? regionsText(helping.difference(main)) : null),
      equipment: Value(b == null ? Equipment.of(equipment) : null),
      movesLike: Value(b == null ? movesLike : null),
      sets: Value(b == null ? sets : differs(sets, b.sets)),
      reps: Value(timed ? null : b == null ? reps : differs(reps, b.reps)),
      seconds: Value(!timed ? null : b == null ? seconds : differs(seconds, b.seconds)),
      restSec: Value(b == null ? restSec : differs(restSec, b.restSec)),
      weightStep: Value(b != null && (stepKg - b.stepKg).abs() < 1e-9 ? null : stepKg),
      notes: Value(_orNull(notes)),
      hidden: Value(hidden),
    );
  }

  /// Nothing differs from the built-in exercise [b] as the app has it, and
  /// it isn't hidden. Judged by sameAsBuiltinExercise, as the Exercises
  /// list judges whether an exercise is changed.
  bool sameAs(ExerciseInfo b) =>
      !hidden &&
      sameAsBuiltinExercise(
        b,
        sets: sets,
        reps: reps,
        seconds: seconds,
        restSec: restSec,
        stepKg: stepKg,
        aliases: aliases,
        notes: notes,
      );
}

/// Writes that change exercises.
extension ExerciseWrites on MastersController {
  /// Saves [form] as the exercise [entry], or as a new one of yours when
  /// [entry] is null. A built-in exercise saved just as the app has it goes
  /// back to the built-in one. Returns the exercise's id. To give one of
  /// yours a new name, use [renameExercise].
  Future<String> saveExercise(ExerciseEntry? entry, ExerciseForm form) async {
    final b = entry?.builtin;
    if (b == null) {
      final values = form.toCompanion();
      if (entry == null) return addExercise(values);
      await updateExercise(entry.id, values);
      return entry.id;
    }
    if (form.sameAs(b)) {
      if (entry!.row != null) await resetBuiltinExercise(b.name);
      return entry.id;
    }
    return saveBuiltinExercise(b.name, form.toCompanion(builtin: b));
  }

  /// Saves [form] as your exercise [entry] under its new name, and renames
  /// it everywhere it was used, in one go: the exercises in your workouts,
  /// the sets you logged and your photos of it.
  Future<void> renameExercise(ExerciseEntry entry, ExerciseForm form) =>
      repo.renameExercise(entry.id, from: entry.name, to: form.name.trim(), values: form.toCompanion());

  /// Back to the built-in exercise as the app has it; [undoResetExercise]
  /// brings your change back.
  Future<void> resetExercise(ExerciseInfo builtin) => resetBuiltinExercise(builtin.name);

  Future<void> undoResetExercise(ExerciseInfo builtin) => restoreExercise(builtinId(builtin.name));
}
