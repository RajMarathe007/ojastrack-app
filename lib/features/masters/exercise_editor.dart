import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../domain/body_types.dart';
import '../../domain/exercise_book.dart';
import '../../domain/exercise_library.dart';
import '../../domain/exercise_muscles.dart';
import '../../domain/masters.dart';
import '../../domain/training.dart';
import '../../domain/training_types.dart';
import '../../state/app_state.dart';
import '../figures/exercise_figure.dart';
import '../figures/exercise_info_sheet.dart';
import '../figures/muscle_map.dart';
import '../interviews/interview_widgets.dart' show ChoicePill, TallPill;
import '../photos/photo_widgets.dart';
import '../train/train_widgets.dart' show ValueStepper, kindIcon, muscleIcon;
import 'exercise_writes.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';

/// Adds an exercise of your own, its name starting as [name] (or every
/// value from [from], to copy one), or edits [entry]: one of yours or a
/// built-in one. Returns the exercise's id once saved.
Future<String?> showExerciseMasterEditor(
  BuildContext context, {
  ExerciseEntry? entry,
  String? name,
  ExerciseForm? from,
}) =>
    showGlassSheet<String>(
      context,
      tall: true,
      tint: KColors.workout,
      builder: (_) => ExerciseEditor(entry: entry, name: name, from: from),
    );

/// The rests to pick from, in seconds.
const _rests = [0, 30, 45, 60, 90, 120, 150, 180, 240];

/// The form for one exercise. One of yours has its names, measure, muscle
/// group, the muscles it works, equipment, the built-in exercise it moves
/// like, starting targets, notes and photos. A built-in one shows its
/// figure, guide and muscles as the app has them; its other names,
/// starting targets and whether it is hidden can change, and it can go
/// back to the app's values.
class ExerciseEditor extends StatefulWidget {
  const ExerciseEditor({super.key, this.entry, this.name, this.from});

  /// The exercise to edit; null adds one of your own.
  final ExerciseEntry? entry;

  /// A new exercise's name to start with, such as words typed in a search.
  final String? name;

  /// A new exercise's values to start with.
  final ExerciseForm? from;

  @override
  State<ExerciseEditor> createState() => _ExerciseEditorState();
}

class _ExerciseEditorState extends State<ExerciseEditor> {
  late final MastersController _masters = MastersScope.of(context);
  late final ExerciseForm _form = widget.from ??
      (widget.entry != null ? ExerciseForm.of(widget.entry!) : ExerciseForm(name: widget.name?.trim() ?? ''));

  late final _name = TextEditingController(text: _form.name);
  late final _aliases = TextEditingController(text: _form.aliases);
  late final _notes = TextEditingController(text: _form.notes);
  bool _tried = false;
  bool _saving = false;

  bool get _isNew => widget.entry == null;
  bool get _isBuiltin => widget.entry?.isBuiltin ?? false;

  @override
  void dispose() {
    for (final c in [_name, _aliases, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Everything typed, into the form.
  ExerciseForm _collect() => _form
    ..name = _name.text
    ..aliases = _aliases.text
    ..notes = _notes.text;

  Map<ExerciseField, String> _problems() =>
      _collect().problems(_masters.exerciseBook, id: widget.entry?.id, builtin: _isBuiltin);

  Future<void> _save() async {
    final problems = _problems();
    if (problems.isNotEmpty) {
      setState(() => _tried = true);
      showKSnack(context, problems.values.first, icon: Icons.edit_rounded);
      return;
    }
    if (_saving) return;
    _saving = true;
    final entry = widget.entry;
    final name = _isBuiltin ? entry!.name : _form.name.trim();
    // A new name for one of yours goes everywhere it was used.
    final renamed = entry != null && entry.isYours && name != entry.name;
    final nav = Navigator.of(context);
    final route = ModalRoute.of(context);
    final String id;
    try {
      if (renamed && !await _confirmRename(entry, name)) return;
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      if (renamed) {
        await _masters.renameExercise(entry, _form);
        id = entry.id;
      } else {
        id = await _masters.saveExercise(entry, _form);
      }
    } catch (_) {
      // Nothing was saved, and Save can be tapped again.
      if (mounted) showKSnack(context, "Couldn't save the exercise", icon: Icons.error_outline_rounded);
      return;
    } finally {
      _saving = false;
    }
    // If the sheet was swiped away while saving, popping now would close
    // the screen under it instead.
    if (!mounted || !(route?.isCurrent ?? false)) return;
    showKSnack(
      context,
      _isNew
          ? 'Added $name'
          : renamed
              ? 'Renamed to $name'
              : 'Saved $name',
      icon: Icons.fitness_center_rounded,
    );
    nav.pop(id);
  }

  /// Asks before [entry] is renamed to [name] in your workouts and history.
  /// A name your past workouts already use for something else is refused:
  /// the two would become one.
  Future<bool> _confirmRename(ExerciseEntry entry, String name) async {
    final was = await _masters.repo.exerciseNameUses(entry.name);
    final clash = normalizeName(name) == normalizeName(entry.name)
        ? (plans: 0, sets: 0)
        : await _masters.repo.exerciseNameUses(name);
    if (!mounted) return false;
    if (clash.plans + clash.sets > 0) {
      setState(() => _tried = true);
      showKSnack(context, 'Your workouts already have "$name". Pick another name.', icon: Icons.edit_rounded);
      return false;
    }
    if (was.plans + was.sets == 0) return true;
    final where = [
      if (was.plans > 0) '${was.plans} ${was.plans == 1 ? 'exercise' : 'exercises'} in your workouts',
      if (was.sets > 0) '${was.sets} logged ${was.sets == 1 ? 'set' : 'sets'}',
    ].join(' and ');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        // Scrolls: at large text, long names push the last words off the screen.
        scrollable: true,
        title: Text('Rename "${entry.name}" everywhere?'),
        content: Text(
          'It becomes "$name" in $where, and in your photos of it. Past workouts will show the new name.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rename', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _delete() async {
    final e = widget.entry!;
    await _masters.deleteExercise(e.id);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted ${e.name}. Your workouts and history keep its name.',
      icon: Icons.delete_outline_rounded,
      onAction: () => _masters.restoreExercise(e.id),
    );
    Navigator.pop(context);
  }

  Future<void> _reset() async {
    final b = widget.entry!.builtin!;
    await _masters.resetExercise(b);
    if (!mounted) return;
    showKSnack(
      context,
      '${b.name} is back to how the app has it',
      icon: Icons.restart_alt_rounded,
      onAction: () => _masters.undoResetExercise(b),
    );
    Navigator.pop(context);
  }

  Future<void> _pickMovesLike() async {
    final got = await showGlassSheet<({String? name})>(
      context,
      tall: true,
      tint: KColors.workout,
      builder: (_) => _MovesLikePicker(selected: _form.movesLike),
    );
    if (got != null && mounted) setState(() => _form.movesLike = got.name);
  }

  /// Off, then main, then helping, then off again.
  void _cycle(MuscleRegion r) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_form.main.remove(r)) {
        _form.helping.add(r);
      } else if (!_form.helping.remove(r)) {
        _form.main.add(r);
      }
    });
  }

  /// The muscles shown on the map: the ones picked, else a guess from the
  /// muscle group.
  MuscleWork get _preview {
    if (_form.main.isNotEmpty || _form.helping.isNotEmpty) {
      return MuscleWork({..._form.main}, _form.helping.difference(_form.main));
    }
    final m = _form.muscle;
    return m == null ? MuscleWork.none : musclesOfGroup(m);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final entry = widget.entry;
    final problems = _tried ? _problems() : const <ExerciseField, String>{};
    // A name already in use shows at once.
    final nameTaken = _isBuiltin ? null : _collect().problems(_masters.exerciseBook, id: entry?.id)[ExerciseField.name];
    final nameError = problems[ExerciseField.name] ?? (_name.text.trim().isEmpty ? null : nameTaken);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.only(top: 12), child: SheetHandle()),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _isNew ? 'New exercise' : 'Edit exercise',
                  style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, color: k.inkMuted),
              ),
            ],
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            children: _isBuiltin ? _builtinFields(context, entry!) : _ownFields(context, nameError, problems),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (entry != null && entry.isYours)
                TallPill(label: 'Delete', icon: Icons.delete_outline_rounded, color: KColors.danger, onTap: _delete),
              if (entry != null && entry.isChanged)
                TallPill(label: 'Reset to built-in', icon: Icons.restart_alt_rounded, color: KColors.focus, onTap: _reset),
              TallPill(
                label: _isNew ? 'Add exercise' : 'Save',
                icon: Icons.check_rounded,
                color: KColors.workout,
                filled: true,
                onTap: _save,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The fields of one of your exercises.
  List<Widget> _ownFields(BuildContext context, String? nameError, Map<ExerciseField, String> problems) {
    final k = context.k;
    final entry = widget.entry;
    final picked = _form.main.isNotEmpty || _form.helping.isNotEmpty;
    final muscleError = problems[ExerciseField.muscle];
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExerciseThumb(exercise: _form.movesLike ?? '', size: 56, opensInfo: false),
          const SizedBox(width: 14),
          Expanded(
            child: TextField(
              controller: _name,
              autofocus: _isNew && _name.text.isEmpty,
              maxLength: exerciseNameMaxLength,
              textCapitalization: TextCapitalization.sentences,
              style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                border: InputBorder.none,
                counterText: '',
                hintText: 'Name',
                errorText: nameError,
                errorMaxLines: 2,
                hintStyle: context.text.titleLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.6)),
              ),
            ),
          ),
        ],
      ),
      const MasterFieldLabel('Other names'),
      TextField(
        controller: _aliases,
        maxLength: exerciseAliasesMaxLength,
        onChanged: (_) => setState(() {}),
        decoration: masterField(
          context,
          hint: 'With commas between, like sled squat',
          error: problems[ExerciseField.aliases],
        ),
      ),
      const MasterFieldLabel('Measured by'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final kind in ExerciseKind.values)
            ChoicePill(
              label: kind.label,
              icon: kindIcon(kind),
              color: KColors.workout,
              selected: _form.kind == kind,
              onTap: () => setState(() => _form.kind = kind),
            ),
        ],
      ),
      const MasterFieldLabel('Muscle group'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final m in Muscle.values)
            ChoicePill(
              label: m.label,
              icon: muscleIcon(m),
              color: KColors.workout,
              selected: _form.muscle == m,
              onTap: () => setState(() => _form.muscle = m),
            ),
        ],
      ),
      if (muscleError != null) ...[
        const SizedBox(height: 6),
        Text(muscleError, style: context.text.bodySmall?.copyWith(color: KColors.danger)),
      ],
      const MasterFieldLabel('Muscles worked'),
      Center(child: MuscleMap(work: _preview, height: 150)),
      const SizedBox(height: 6),
      Text(
        picked
            ? 'Tap a muscle again to make it a helping one, and once more to take it off.'
            : 'A guess from its muscle group. Tap the muscles it works to say which.',
        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final r in MuscleRegion.values)
            ChoicePill(
              label: _form.main.contains(r)
                  ? '${r.label}: main'
                  : _form.helping.contains(r)
                      ? '${r.label}: helping'
                      : r.label,
              icon: _form.helping.contains(r) ? Icons.add_circle_outline_rounded : null,
              color: KColors.workout,
              selected: _form.main.contains(r),
              onTap: () => _cycle(r),
            ),
        ],
      ),
      const MasterFieldLabel('Equipment'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final e in Equipment.all)
            ChoicePill(
              label: Equipment.label(e),
              color: KColors.workout,
              selected: _form.equipment == e,
              onTap: () => setState(() => _form.equipment = _form.equipment == e ? null : e),
            ),
        ],
      ),
      const MasterFieldLabel('Moves like'),
      Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _pickMovesLike,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                ExerciseThumb(exercise: _form.movesLike ?? '', size: 44, opensInfo: false),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_form.movesLike ?? 'A plain figure', style: context.text.titleSmall),
                      Text(
                        'Its moving figure and how-to guide show for this one.',
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: k.inkMuted),
              ],
            ),
          ),
        ),
      ),
      const MasterFieldLabel('Starting targets'),
      ..._targets(context, _form.kind),
      const MasterFieldLabel('Notes'),
      TextField(
        controller: _notes,
        maxLength: exerciseNotesMaxLength,
        minLines: 2,
        maxLines: 5,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        decoration: masterField(
          context,
          hint: 'Seat height, grip, anything to remember',
          error: problems[ExerciseField.notes],
        ),
      ),
      // Photos live in the app's database; previews without one leave them out.
      if (entry != null && AppScope.maybeRead(context) != null) ...[
        const MasterFieldLabel('Your photos'),
        PhotoStrip(kind: PhotoKind.exercise, refId: exercisePhotoKey(entry.name), color: KColors.workout),
      ],
      const SizedBox(height: 10),
      _hideRow(),
    ];
  }

  /// The fields of a built-in exercise: what the app knows of it, then what
  /// can change.
  List<Widget> _builtinFields(BuildContext context, ExerciseEntry entry) {
    final k = context.k;
    final b = entry.builtin!;
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExerciseThumb(exercise: b.name, size: 56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.name, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    MasterBadge(entry.isEdited ? 'Changed' : 'Built in', color: KColors.workout),
                    Text(
                      '${b.muscle.label} · ${b.kind.label}',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: TallPill(
          label: 'How to do it',
          icon: Icons.menu_book_rounded,
          color: KColors.workout,
          onTap: () => showExerciseInfo(context, b.name),
        ),
      ),
      const MasterFieldLabel('Muscles worked'),
      Center(child: MuscleMap(work: entry.muscles, height: 150)),
      const SizedBox(height: 10),
      MuscleLegend(work: entry.muscles),
      const MasterFieldLabel('Other names'),
      TextField(
        controller: _aliases,
        maxLength: exerciseAliasesMaxLength,
        onChanged: (_) => setState(() {}),
        decoration: masterField(
          context,
          hint: 'With commas between, words you use for it',
          error: (_tried ? _problems() : const <ExerciseField, String>{})[ExerciseField.aliases],
        ),
      ),
      const MasterFieldLabel('Starting targets'),
      ..._targets(context, b.kind),
      const SizedBox(height: 10),
      _hideRow(),
    ];
  }

  /// Sets, reps or time, rest and the weight step a plan starts with.
  List<Widget> _targets(BuildContext context, ExerciseKind kind) {
    final k = context.k;
    final rests = {..._rests, _form.restSec}.toList()..sort();
    return [
      ValueStepper(
        label: 'Sets',
        value: _form.sets.toDouble(),
        min: 1,
        max: 10,
        onChanged: (v) => setState(() => _form.sets = v.round()),
      ),
      const SizedBox(height: 10),
      if (kind == ExerciseKind.timed)
        ValueStepper(
          label: 'Time',
          value: _form.seconds.toDouble(),
          step: _form.seconds >= 300 ? 60 : 5,
          min: 5,
          max: 7200,
          format: (v) => fmtSeconds(v.round()),
          typeUnit: 's',
          onChanged: (v) => setState(() => _form.seconds = v.round()),
        )
      else
        ValueStepper(
          label: 'Reps',
          value: _form.reps.toDouble(),
          min: 1,
          max: 100,
          onChanged: (v) => setState(() => _form.reps = v.round()),
        ),
      const SizedBox(height: 10),
      Text('Rest after each set', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final r in rests)
            ChoicePill(
              label: r == 0 ? 'None' : fmtSeconds(r),
              color: KColors.workout,
              selected: _form.restSec == r,
              onTap: () => setState(() => _form.restSec = r),
            ),
        ],
      ),
      if (kind == ExerciseKind.weighted) ...[
        const SizedBox(height: 10),
        ValueStepper(
          label: 'Weight step',
          value: _form.stepKg,
          step: 0.5,
          min: 0.5,
          max: 20,
          unit: 'kg',
          format: fmtWeight,
          onChanged: (v) => setState(() => _form.stepKg = v),
        ),
        Text('Added when you are ready to go up.', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
      ],
    ];
  }

  Widget _hideRow() => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _form.hidden = !_form.hidden),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              const IconBubble(icon: Icons.visibility_off_rounded, color: KColors.workout, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Hide it', style: context.text.titleSmall),
                    Text(
                      'Left out of the exercise picker; still known in what you type or say',
                      style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _form.hidden,
                activeThumbColor: KColors.workout,
                onChanged: (on) => setState(() => _form.hidden = on),
              ),
            ],
          ),
        ),
      );
}

/// Picks the built-in exercise whose figure and guide one of yours
/// borrows, or the plain figure. Gives back the choice, or null when closed.
class _MovesLikePicker extends StatefulWidget {
  const _MovesLikePicker({required this.selected});

  final String? selected;

  @override
  State<_MovesLikePicker> createState() => _MovesLikePickerState();
}

class _MovesLikePickerState extends State<_MovesLikePicker> {
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final q = normalizeName(_query.text);
    final found = [for (final e in exerciseLibrary) if (q.isEmpty || normalizeName(e.name).contains(q)) e];
    Widget row(String? name, String title, String subtitle) {
      final selected = name == widget.selected;
      return Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.pop(context, (name: name));
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            child: Row(
              children: [
                ExerciseThumb(exercise: name ?? '', size: 40, opensInfo: false),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      Text(subtitle, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                    ],
                  ),
                ),
                if (selected) const Icon(Icons.check_circle_rounded, color: KColors.workout),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SheetHandle(),
              const SizedBox(height: 14),
              Text('Moves like', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                'Its figure and guide show for your exercise.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
              const SizedBox(height: 12),
              MasterSearchField(controller: _query, hint: 'Search exercises'),
            ],
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
            children: [
              if (q.isEmpty) row(null, 'A plain figure', 'A figure standing, and general advice'),
              for (final e in found) row(e.name, e.name, e.muscle.label),
            ],
          ),
        ),
      ],
    );
  }
}
