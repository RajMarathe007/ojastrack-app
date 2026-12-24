import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/exercise_book.dart';
import 'package:ojastrack/domain/exercise_library.dart';
import 'package:ojastrack/domain/exercise_motion.dart';
import 'package:ojastrack/domain/exercise_muscles.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/training.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/domain/voice_intents.dart';
import 'package:ojastrack/features/figures/exercise_guide.dart';
import 'package:ojastrack/features/masters/exercise_writes.dart';

final _t = DateTime(2026, 12, 20, 9);

/// A row of the exercises table: one of yours, or with an id from
/// builtinId, your change to a built-in one.
CustomExerciseRow _row(
  String id,
  String name, {
  String? aliases,
  ExerciseKind? kind,
  Muscle? muscle,
  String? regions,
  String? regions2,
  String? equipment,
  String? movesLike,
  int? sets,
  int? reps,
  int? seconds,
  int? restSec,
  double? weightStep,
  String? notes,
  bool hidden = false,
  DateTime? updatedAt,
  DateTime? deletedAt,
}) =>
    CustomExerciseRow(
      id: id,
      createdAt: _t,
      updatedAt: updatedAt ?? _t,
      deletedAt: deletedAt,
      name: name,
      aliases: aliases,
      kind: kind,
      muscle: muscle,
      regions: regions,
      regions2: regions2,
      equipment: equipment,
      movesLike: movesLike,
      sets: sets,
      reps: reps,
      seconds: seconds,
      restSec: restSec,
      weightStep: weightStep,
      notes: notes,
      hidden: hidden,
    );

/// Your "Hack squat": a machine squat, not the library's back squat.
CustomExerciseRow _hackSquat({String? movesLike, Muscle muscle = Muscle.legs, String? aliases}) => _row(
      'mine-hack',
      'Hack squat',
      aliases: aliases,
      kind: ExerciseKind.weighted,
      muscle: muscle,
      regions: 'quads,glutes',
      regions2: 'adductors',
      equipment: Equipment.machine,
      movesLike: movesLike,
      sets: 4,
      reps: 8,
      restSec: 120,
      weightStep: 5,
    );

SetLogRow _set(String exercise, {ExerciseKind kind = ExerciseKind.weighted, int index = 0, bool done = true}) =>
    SetLogRow(
      id: '$exercise-$index',
      createdAt: _t,
      updatedAt: _t,
      sessionId: 's',
      exercise: exercise,
      kind: kind,
      position: 0,
      setIndex: index,
      reps: 8,
      weightKg: 60,
      restSec: 90,
      done: done,
    );

void main() {
  group('The exercise book', () {
    test('on its own it is the library, as the app has it', () {
      final book = ExerciseBook.builtIn;
      expect(book.entries.length, exerciseLibrary.length);
      expect(book.builtInCount, 65);
      expect(book.yoursCount, 0);
      for (final info in exerciseLibrary) {
        final e = book.find(info.name)!;
        expect(e.name, info.name);
        expect(e.isBuiltin, isTrue);
        expect(identical(book.motionFor(info.name), motionFor(info.name)), isTrue, reason: info.name);
        expect(identical(book.musclesFor(info.name), musclesFor(info.name)), isTrue, reason: info.name);
        expect(identical(guideFor(info.name, book: book), guideFor(info.name)), isTrue, reason: info.name);
      }
      // Words the library knows find the same exercise as before.
      expect(book.find('db bench')!.name, guessExercise('db bench')!.name);
      expect(book.find('Hack squat')!.name, 'Back squat');
      expect(book.find('Tai chi'), isNull);
      expect(identical(book.motionFor('Tai chi'), genericMotion), isTrue);
      expect(book.musclesFor('Tai chi').isEmpty, isTrue);
    });

    test('your "Hack squat" is no longer counted as Back squat', () {
      final book = ExerciseBook.of([_hackSquat()]);
      final mine = book.find('  HACK   squat ')!;
      expect(mine.isYours, isTrue);
      expect(mine.name, 'Hack squat');
      expect(book.muscleOf('Hack squat'), Muscle.legs);
      expect(book.musclesFor('Hack squat').primary, {MuscleRegion.quads, MuscleRegion.glutes});
      expect(book.musclesFor('Hack squat').secondary, {MuscleRegion.adductors});
      // Without "moves like", the plain figure and general advice.
      expect(identical(book.motionFor('Hack squat'), genericMotion), isTrue);
      expect(identical(guideFor('Hack squat', book: book), genericGuide), isTrue);
      expect(book.stepKgOf('Hack squat'), 5);
      // Its own starting targets.
      final d = ExerciseDraft.forName('hack squat', book: book);
      expect(d.name, 'Hack squat');
      expect((d.sets, d.reps, d.restSec, d.kind), (4, 8, 120, ExerciseKind.weighted));
      // The back squat is still the back squat, and the library alone is unchanged.
      expect(book.find('Back squat')!.isBuiltin, isTrue);
      expect(guessExercise('Hack squat')!.name, 'Back squat');
    });

    test('"moves like" borrows a built-in figure and guide', () {
      final book = ExerciseBook.of([_hackSquat(movesLike: 'front squat')]);
      final e = book.find('Hack squat')!;
      expect(e.movesLike, 'Front squat');
      expect(e.figure, 'Front squat');
      expect(identical(book.motionFor('Hack squat'), motionNamed('Front squat')), isTrue);
      expect(identical(guideFor('Hack squat', book: book), exerciseGuides['Front squat']), isTrue);
      // A name the library doesn't have falls back to the plain figure.
      final odd = ExerciseBook.of([_hackSquat(movesLike: 'Moon walk')]);
      expect(odd.find('Hack squat')!.movesLike, isNull);
      expect(identical(odd.motionFor('Hack squat'), genericMotion), isTrue);
    });

    test('other names find your exercises and the built-in ones', () {
      final book = ExerciseBook.of([
        _hackSquat(aliases: 'sled squat, machine squat'),
        _row(builtinId('Romanian deadlift'), 'Romanian deadlift', aliases: 'Stiff leg'),
      ]);
      expect(book.find('sled squat')!.name, 'Hack squat');
      expect(book.find('stiff  LEG')!.name, 'Romanian deadlift');
      expect(ExerciseDraft.forName('Stiff leg', book: book).name, 'Romanian deadlift');
      // A built-in exercise with only other names is changed.
      final rdl = book.builtInNamed('Romanian deadlift')!;
      expect(rdl.isChanged, isTrue);
      expect(rdl.isEdited, isTrue);
      expect(book.changedCount, 1);
      // Words that only look like a name still go to the library.
      expect(book.find('front squats')!.name, 'Front squat');
    });

    test('hidden built-ins leave the picker but are still recognised', () {
      final book = ExerciseBook.of([
        _row(builtinId('Back squat'), 'Back squat', hidden: true),
        _row('mine-old', 'Old routine', kind: ExerciseKind.timed, muscle: Muscle.cardio, hidden: true),
      ]);
      bool offered(String name, String q) => [
            ...book.searchYours(q),
            ...book.searchLibrary(q, limit: 100),
          ].any((e) => e.name == name);
      expect(offered('Back squat', ''), isFalse);
      expect(offered('Back squat', 'squat'), isFalse);
      expect(offered('Back squat', 'back squat'), isFalse);
      expect(offered('Old routine', ''), isFalse);
      expect(offered('Front squat', 'squat'), isTrue);
      expect(book.visible.any((e) => e.name == 'Back squat'), isFalse);
      // Typed and spoken words still know it.
      expect(book.find('back squat')!.hidden, isTrue);
      expect(book.find('squats')!.name, 'Back squat');
      expect(book.muscleOf('squats'), Muscle.legs);
      expect(ExerciseDraft.forName('Back squat', book: book).name, 'Back squat');
      expect(book.find('old routine')!.isYours, isTrue);
      // Hiding is not a change of its values.
      expect(book.hiddenCount, 2);
      expect(book.changedCount, 0);
      expect(book.builtInNamed('Back squat')!.isChanged, isTrue);
    });

    test('the library search puts the best match first and keeps the limit', () {
      final book = ExerciseBook.builtIn;
      expect(book.searchLibrary('db bench').first.name, guessExercise('db bench')!.name);
      expect(book.searchLibrary('', muscle: Muscle.chest).every((e) => e.muscle == Muscle.chest), isTrue);
      expect(book.searchLibrary('', limit: 5), hasLength(5));
    });

    test('muscle balance counts your exercise in your muscle group', () {
      final sets = [
        for (var i = 0; i < 3; i++) _set('Tai chi', index: i),
        for (var i = 0; i < 2; i++) _set('Hack squat', index: i),
        _set('Tai chi', index: 9, done: false),
      ];
      // The library alone doesn't know tai chi, and takes hack squats for back squats.
      final library = muscleBalance(sets);
      expect(library.sets[Muscle.core], isNull);
      expect(library.sets[Muscle.legs], 2);

      final book = ExerciseBook.of([
        _row('mine-tai', 'Tai chi', kind: ExerciseKind.bodyweight, muscle: Muscle.core),
        _hackSquat(muscle: Muscle.fullBody),
      ]);
      final mine = muscleBalance(sets, book: book);
      expect(mine.sets[Muscle.core], 3);
      // Full body work isn't counted under one muscle, as for built-in ones.
      expect(mine.sets[Muscle.legs], isNull);
    });

    test('of two with the same name, the one saved last is kept', () {
      final book = ExerciseBook.of([
        _row('a', 'Hack squat', kind: ExerciseKind.weighted, muscle: Muscle.legs),
        _row('b', 'hack  squat', kind: ExerciseKind.weighted, muscle: Muscle.back, updatedAt: _t.add(const Duration(minutes: 1))),
        _row('c', 'Gone', kind: ExerciseKind.weighted, muscle: Muscle.arms, deletedAt: _t),
      ]);
      expect(book.yoursCount, 1);
      expect(book.find('Hack squat')!.id, 'b');
      expect(book.find('Gone'), isNull);
      expect(book.byId('c'), isNull);
    });

    test('values from another phone that make no sense fall back', () {
      final e = ExerciseBook.of([
        _row('x', 'Odd one', sets: 0, reps: 1000, restSec: -5, weightStep: -1, regions: 'quads,wings', movesLike: ''),
      ]).find('Odd one')!;
      expect((e.sets, e.reps, e.restSec, e.stepKg), (3, 10, 90, 2.5));
      expect(e.kind, ExerciseKind.weighted);
      expect(e.muscle, isNull);
      expect(e.muscles.primary, {MuscleRegion.quads});
      expect(e.figure, isNull);
      expect(regionsLabel('quads,wings, glutes'), 'Quads, wings, Glutes');
      expect(regionsText({MuscleRegion.quads, MuscleRegion.chest}), 'chest, quads');
      expect(Equipment.of('jetpack'), Equipment.other);
      expect(Equipment.of(' '), isNull);
    });

    test('voice hears your exercises, their other names and hidden ones', () {
      final book = ExerciseBook.of([
        _hackSquat(aliases: 'sled squat'),
        _row(builtinId('Plank'), 'Plank', hidden: true),
      ]);
      final ctx = VoiceContext(exerciseBook: book);
      final w = parseUtterance('did hack squats 3 sets of 10 at 60 kg', context: ctx).single as WorkoutIntent;
      expect((w.exercise, w.kind, w.sets, w.reps, w.kg), ('Hack squat', ExerciseKind.weighted, 3, 10, 60.0));
      // Numbers left out come from your exercise.
      final s = parseUtterance('sled squats with 40 kg', context: ctx).single as WorkoutIntent;
      expect((s.exercise, s.sets, s.reps, s.kg), ('Hack squat', 4, 8, 40.0));
      // The library alone hears a back squat.
      final lib = parseUtterance('did hack squats 3 sets of 10 at 60 kg').single as WorkoutIntent;
      expect(lib.exercise, isNot('Hack squat'));
      // Hidden still heard.
      final p = parseUtterance('plank for 60 seconds 3 sets', context: ctx).single as WorkoutIntent;
      expect((p.exercise, p.sets, p.seconds), ('Plank', 3, 60));
    });
  });

  group('The exercise form', () {
    test('refuses names and other names already taken, and needs a muscle group', () {
      final book = ExerciseBook.of([_hackSquat(aliases: 'sled squat')]);
      final f = ExerciseForm(name: '  back SQUAT ', muscle: Muscle.legs);
      expect(f.problems(book)[ExerciseField.name], 'There is already an exercise called Back squat');
      f.name = 'Sled squat';
      expect(f.problems(book)[ExerciseField.name], 'Hack squat already goes by that name');
      f.name = 'Hack squat';
      // Its own name is fine when it is the one being edited.
      expect(f.problems(book, id: 'mine-hack'), isEmpty);
      f
        ..name = 'Belt squat'
        ..aliases = 'Hack squat, belt'
        ..muscle = null;
      final p = f.problems(book);
      expect(p[ExerciseField.aliases], 'Hack squat already goes by "Hack squat"');
      expect(p[ExerciseField.muscle], 'Pick a muscle group');
      f
        ..name = 'x' * 61
        ..aliases = ''
        ..muscle = Muscle.legs;
      expect(f.problems(book)[ExerciseField.name], 'At most 60 letters');
    });

    test('other names and notes must fit as they are kept, not only as typed', () {
      final book = ExerciseBook.of([_hackSquat()]);
      // Twenty names with bare commas fit the box, but they are kept with
      // ", " between, which the database refuses.
      final names = [for (var i = 1; i <= 20; i++) 'variant${i.toString().padLeft(2, '0')}'];
      final f = ExerciseForm(name: 'Belt squat', muscle: Muscle.legs, aliases: names.join(','));
      expect(f.aliases.length, 199);
      expect(commaText(commaList(f.aliases))!.length, 218);
      const tooLong = {ExerciseField.aliases: 'At most 200 letters in all'};
      expect(f.problems(book), tooLong);
      expect(f.problems(book, id: builtinId('Plank'), builtin: true), tooLong, reason: 'a built-in one too');
      f.aliases = names.take(18).join(', ');
      expect(f.problems(book), isEmpty);

      // An emoji is one letter in the box but two in the database.
      f.notes = '\u{1F4AA}' * 300;
      expect(f.notes.runes.length, lessThan(exerciseNotesMaxLength));
      expect(f.problems(book), {ExerciseField.notes: 'At most 500 letters'});
      f.notes = '\u{1F4AA}' * 250;
      expect(f.problems(book), isEmpty);
    });

    test('a built-in one keeps only what differs from the app', () {
      final b = exerciseLibrary.firstWhere((e) => e.name == 'Bench press');
      final entry = ExerciseBook.builtIn.builtInNamed('Bench press')!;
      final f = ExerciseForm.of(entry);
      expect(f.sameAs(b), isTrue);
      f.restSec = b.restSec + 30;
      expect(f.sameAs(b), isFalse);
      final c = f.toCompanion(builtin: b);
      expect(c.name.value, 'Bench press');
      expect(c.restSec.value, b.restSec + 30);
      expect(c.sets.value, isNull);
      expect(c.reps.value, isNull);
      expect(c.kind.value, isNull);
      expect(c.muscle.value, isNull);
      expect(c.weightStep.value, isNull);
    });

    test('a built-in one opened and saved unchanged is still the built-in one', () {
      // What a save keeps, read back as the Exercises list reads it.
      ExerciseEntry saved(ExerciseInfo b, ExerciseForm f) {
        final c = f.toCompanion(builtin: b);
        return ExerciseBook.of([
          _row(
            builtinId(b.name),
            c.name.value,
            aliases: c.aliases.value,
            kind: c.kind.value,
            muscle: c.muscle.value,
            sets: c.sets.value,
            reps: c.reps.value,
            seconds: c.seconds.value,
            restSec: c.restSec.value,
            weightStep: c.weightStep.value,
            notes: c.notes.value,
            hidden: c.hidden.value,
          ),
        ]).builtInNamed(b.name)!;
      }

      for (final e in ExerciseBook.builtIn.entries) {
        final b = e.builtin!;
        final timed = b.kind == ExerciseKind.timed;
        expect(ExerciseForm.of(e).sameAs(b), isTrue, reason: b.name);
        expect(e.isEdited, isFalse, reason: b.name);
        // Hidden only: a row is kept, but the exercise isn't changed.
        final hidden = ExerciseForm.of(e)..hidden = true;
        expect(hidden.sameAs(b), isFalse, reason: b.name);
        expect((saved(b, hidden).isEdited, saved(b, hidden).hidden), (false, true), reason: b.name);
        // A count it isn't measured by is no change.
        final other = ExerciseForm.of(e);
        if (timed) {
          other.reps += 1;
        } else {
          other.seconds += 5;
        }
        expect(other.sameAs(b), isTrue, reason: b.name);
        // Any one value changed is a change, both before a save and after it.
        for (final (what, change) in <(String, void Function(ExerciseForm))>[
          ('sets', (f) => f.sets = b.sets < 10 ? b.sets + 1 : b.sets - 1),
          if (timed) ('seconds', (f) => f.seconds += 5) else ('reps', (f) => f.reps += 1),
          ('rest', (f) => f.restSec += 15),
          ('weight step', (f) => f.stepKg += 0.5),
          ('other names', (f) => f.aliases = 'x'),
          ('notes', (f) => f.notes = 'Slow on the way down'),
        ]) {
          final f = ExerciseForm.of(e);
          change(f);
          expect(f.sameAs(b), isFalse, reason: '${b.name}: $what');
          expect(saved(b, f).isEdited, isTrue, reason: '${b.name}: $what');
        }
      }
    });

    test('a target kept out of bounds is read as the app has it, and is no change', () {
      final b = exerciseLibrary.firstWhere((e) => e.name == 'Bench press');
      // As another version or a hand-edited backup may have kept it.
      final odd = ExerciseBook.of([
        _row(builtinId(b.name), b.name, sets: 0, reps: 500, restSec: 9999, weightStep: -1),
      ]).builtInNamed(b.name)!;
      expect((odd.sets, odd.reps, odd.restSec, odd.stepKg), (b.sets, b.reps, b.restSec, b.stepKg));
      expect(odd.isChanged, isTrue, reason: 'it has a row');
      expect(odd.isEdited, isFalse);
      expect(ExerciseForm.of(odd).sameAs(b), isTrue);
    });

    test('a copy of a built-in one becomes yours, moving like it', () {
      final entry = ExerciseBook.builtIn.builtInNamed('Plank')!;
      final f = ExerciseForm.copyOf(entry);
      expect(f.name, 'Plank (copy)');
      expect(f.movesLike, 'Plank');
      expect(f.kind, ExerciseKind.timed);
      expect(f.main, entry.muscles.primary);
      expect(ExerciseForm.copyName('x' * 60).length, 60);
    });

    test('a copy of one of yours leaves its other names with it, so it can be saved', () {
      final book = ExerciseBook.of([_hackSquat(aliases: 'sled squat')]);
      final f = ExerciseForm.copyOf(book.find('Hack squat')!);
      expect(f.name, 'Hack squat (copy)');
      expect(f.aliases, isEmpty);
      expect(f.problems(book), isEmpty);
      // Everything else comes along.
      expect((f.kind, f.muscle, f.equipment, f.sets, f.reps, f.restSec, f.stepKg),
          (ExerciseKind.weighted, Muscle.legs, Equipment.machine, 4, 8, 120, 5.0));
      expect(f.main, {MuscleRegion.quads, MuscleRegion.glutes});
      expect(f.helping, {MuscleRegion.adductors});
    });
  });
}
