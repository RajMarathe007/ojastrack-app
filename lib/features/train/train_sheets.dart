import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/exercise_book.dart';
import '../../domain/schedule_types.dart';
import '../../domain/training.dart';
import '../../domain/training_types.dart';
import '../../state/app_state.dart';
import '../figures/exercise_figure.dart';
import '../masters/exercise_scope.dart';
import '../today/data/today_controller.dart';
import 'train_widgets.dart';
import 'training_controller.dart';

// ---- Add an exercise ----

/// Search the exercise library (or type your own); returns the exercise
/// with sensible sets, reps and rest filled in.
Future<ExerciseDraft?> showExercisePicker(BuildContext context) => showGlassSheet<ExerciseDraft>(
      context,
      tall: true,
      tint: KColors.workout,
      builder: (_) => const _ExercisePicker(),
    );

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker();

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  final _query = TextEditingController();
  Muscle? _muscle;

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
    final training = TrainingScope.of(context);
    // Your exercises first, then the library; hidden ones are left out.
    final book = exercisesOf(context);
    final q = _query.text.trim();
    final mine = book.searchYours(q, muscle: _muscle);
    final results = book.searchLibrary(q, muscle: _muscle, limit: 30);
    // Exercises you have done before come first when nothing is typed.
    final recent = q.isEmpty && _muscle == null
        ? [
            for (final s in training.finished.take(12))
              for (final e in training.exercisesIn(s.id)) e.name,
          ].fold<List<String>>([], (list, n) {
            if (!list.any((x) => exerciseKey(x) == exerciseKey(n))) list.add(n);
            return list;
          }).take(5).toList()
        : const <String>[];
    final known = book.exact(q);
    final exact = known != null && (mine.contains(known) || results.contains(known));

    Widget row(String name, String subtitle, Muscle? m, ExerciseDraft Function() draft, {IconData? icon}) => InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.pop(context, draft());
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
            child: Row(
              children: [
                IconBubble(icon: icon ?? muscleIcon(m), color: KColors.workout, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      Text(subtitle, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                    ],
                  ),
                ),
                const Icon(Icons.add_circle_rounded, color: KColors.workout),
              ],
            ),
          ),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SheetHandle(),
              const SizedBox(height: 14),
              Text('Add an exercise', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              TextField(
                controller: _query,
                textCapitalization: TextCapitalization.sentences,
                // What you type can become the exercise's name.
                maxLength: exerciseNameMaxLength,
                decoration: InputDecoration(
                  hintText: 'Search, or type your own',
                  counterText: '',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: k.track,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 10),
              // As tall as the pills need, so large text isn't cut.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                child: Row(
                  children: [
                    for (final m in [null, ...Muscle.values])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: PillButton(
                          label: m?.label ?? 'All',
                          color: KColors.workout,
                          filled: _muscle == m,
                          onTap: () => setState(() => _muscle = m),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
            children: [
              if (q.isNotEmpty && !exact)
                row('Add "$q"', ExerciseDraft.forName(q, book: book).summary, book.muscleOf(q),
                    () => ExerciseDraft.forName(q, book: book), icon: Icons.edit_rounded),
              if (recent.isNotEmpty) ...[
                Text('Recent', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
                for (final n in recent)
                  row(n, book.muscleOf(n)?.label ?? 'Your exercise', book.muscleOf(n),
                      () => ExerciseDraft.forName(n, book: book), icon: Icons.history_rounded),
                const SizedBox(height: 8),
              ],
              if (mine.isNotEmpty) ...[
                Text('Mine', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
                for (final e in mine)
                  row(e.name, [?e.muscle?.label, ExerciseDraft.ofEntry(e).summary].join(' · '), e.muscle,
                      () => ExerciseDraft.ofEntry(e)),
                const SizedBox(height: 8),
              ],
              if (recent.isNotEmpty || mine.isNotEmpty)
                Text('Library', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
              for (final e in results)
                row(e.name, [?e.muscle?.label, ExerciseDraft.ofEntry(e).summary].join(' · '), e.muscle,
                    () => ExerciseDraft.ofEntry(e)),
            ],
          ),
        ),
      ],
    );
  }
}

// ---- Edit a plan exercise ----

/// Sets, reps, weight or time and rest for one exercise in a plan.
Future<ExerciseDraft?> showExerciseEditor(BuildContext context, ExerciseDraft e) => showGlassSheet<ExerciseDraft>(
      context,
      tall: true,
      tint: KColors.workout,
      builder: (_) => _ExerciseEditor(e),
    );

class _ExerciseEditor extends StatefulWidget {
  const _ExerciseEditor(this.initial);

  final ExerciseDraft initial;

  @override
  State<_ExerciseEditor> createState() => _ExerciseEditorState();
}

class _ExerciseEditorState extends State<_ExerciseEditor> {
  late ExerciseDraft _e = widget.initial;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final e = _e;
    final book = exercisesOf(context);
    final step = e.stepKgIn(book);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Row(
            children: [
              ExerciseThumb(exercise: e.name, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.name, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    Text(e.muscleIn(book)?.label ?? 'Your own exercise', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            children: [
              for (final kind in ExerciseKind.values)
                PillButton(
                  label: kind.label,
                  icon: kindIcon(kind),
                  color: KColors.workout,
                  filled: e.kind == kind,
                  onTap: () => setState(() => _e = e.withKind(kind)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ValueStepper(
                  label: 'Sets',
                  value: e.sets.toDouble(),
                  min: 1,
                  max: 10,
                  onChanged: (v) => setState(() => _e = e.copyWith(sets: v.round())),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: e.kind == ExerciseKind.timed
                    ? ValueStepper(
                        label: 'Time',
                        value: (e.seconds ?? 45).toDouble(),
                        step: (e.seconds ?? 45) >= 300 ? 60 : 5,
                        min: 5,
                        max: 7200,
                        format: (v) => fmtSeconds(v.round()),
                        typeUnit: 's',
                        onChanged: (v) => setState(() => _e = e.copyWith(seconds: v.round())),
                      )
                    : ValueStepper(
                        label: 'Reps',
                        value: (e.reps ?? 10).toDouble(),
                        min: 1,
                        max: 100,
                        onChanged: (v) => setState(() => _e = e.copyWith(reps: v.round())),
                      ),
              ),
            ],
          ),
          if (e.kind == ExerciseKind.weighted) ...[
            const SizedBox(height: 14),
            ValueStepper(
              label: e.weightKg == null ? 'Starting weight (optional)' : 'Starting weight',
              value: e.weightKg ?? 0,
              step: step,
              max: 500,
              unit: 'kg',
              format: fmtWeight,
              quick: [-step * 2, step * 2, step * 4],
              onChanged: (v) => setState(() => _e = v <= 0 ? e.copyWith(clearWeight: true) : e.copyWith(weightKg: v)),
            ),
            Text('After your first session, OjasTrack builds on what you actually lifted.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ],
          const SizedBox(height: 16),
          Text('Rest between sets', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in const [0, 30, 45, 60, 90, 120, 150, 180, 240])
                PillButton(
                  label: r == 0 ? 'None' : fmtSeconds(r),
                  color: KColors.workout,
                  filled: e.restSec == r,
                  onTap: () => setState(() => _e = e.copyWith(restSec: r)),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(child: Text(e.summary, style: context.text.bodyMedium?.copyWith(color: k.inkMuted))),
              PillButton(
                label: 'Done',
                icon: Icons.check_rounded,
                color: KColors.workout,
                filled: true,
                onTap: () => Navigator.pop(context, _e),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- Edit a set during a workout ----

enum SetEditAction { save, saveAndTick }

/// Weight, reps or time for one set. Returns the values, whether only this
/// set changes, and whether to tick it off.
Future<(SetTarget, bool, SetEditAction)?> showSetEditor(
  BuildContext context, {
  required SetLogRow set,
  SetLogRow? previous,
  String? hint,
}) =>
    showGlassSheet<(SetTarget, bool, SetEditAction)>(
      context,
      tint: KColors.workout,
      builder: (_) => _SetEditor(set: set, previous: previous, hint: hint),
    );

class _SetEditor extends StatefulWidget {
  const _SetEditor({required this.set, this.previous, this.hint});

  final SetLogRow set;
  final SetLogRow? previous;
  final String? hint;

  @override
  State<_SetEditor> createState() => _SetEditorState();
}

class _SetEditorState extends State<_SetEditor> {
  late double _weight = widget.set.weightKg ?? widget.previous?.weightKg ?? 20;
  late int _reps = widget.set.reps ?? widget.previous?.reps ?? 10;
  late int _seconds = widget.set.seconds ?? widget.previous?.seconds ?? 45;
  bool _following = true;

  SetTarget get _value => SetTarget(weightKg: _weight, reps: _reps, seconds: _seconds);

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final s = widget.set;
    final step = exercisesOf(context).stepKgOf(s.exercise);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('${s.exercise} · set ${s.setIndex + 1}',
              style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          if (widget.hint != null || widget.previous != null) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (widget.previous != null) 'Last time: ${SetTarget.of(widget.previous!).describe(s.kind)}',
                ?widget.hint,
              ].join(' · '),
              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
            ),
          ],
          const SizedBox(height: 16),
          if (s.kind == ExerciseKind.weighted) ...[
            ValueStepper(
              label: 'Weight',
              value: _weight,
              step: step,
              max: 500,
              unit: 'kg',
              format: fmtWeight,
              quick: [-step * 2, step * 2, step * 4],
              onChanged: (v) => setState(() => _weight = v),
            ),
            const SizedBox(height: 12),
          ],
          if (s.kind == ExerciseKind.timed)
            ValueStepper(
              label: 'Time',
              value: _seconds.toDouble(),
              step: _seconds >= 300 ? 60 : 5,
              min: 5,
              max: 7200,
              format: (v) => fmtSeconds(v.round()),
              typeUnit: 's',
              onChanged: (v) => setState(() => _seconds = v.round()),
            )
          else
            ValueStepper(
              label: 'Reps',
              value: _reps.toDouble(),
              min: 0,
              max: 100,
              quick: const [-2, 2],
              onChanged: (v) => setState(() => _reps = v.round()),
            ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _following,
            activeThumbColor: KColors.workout,
            title: Text('Update the sets after this one', style: context.text.titleSmall),
            subtitle: Text('Only sets that still had the same numbers',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            onChanged: (v) => setState(() => _following = v),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context, (_value, !_following, SetEditAction.save)),
                child: const Text('Save'),
              ),
              const Spacer(),
              if (!s.done)
                PillButton(
                  label: 'Save & tick off',
                  icon: Icons.check_rounded,
                  color: KColors.workout,
                  filled: true,
                  onTap: () => Navigator.pop(context, (_value, !_following, SetEditAction.saveAndTick)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- Training splits ----

/// Ready-made training weeks; picking one builds its workouts and schedule.
Future<void> showSplitPicker(BuildContext context) => showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.workout,
      builder: (_) => const _SplitPicker(),
    );

class _SplitPicker extends StatelessWidget {
  const _SplitPicker();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final app = AppScope.read(context);
    final today = TodayScope.of(context);
    final training = TrainingScope.of(context);
    final recommended = recommendedSplit(app.profile!.activityLevel);
    final linked = training.linkedActivityIds;
    final generic = [
      for (final a in today.activities)
        if (a.category == KCategory.workout && a.repeat == RepeatKind.days && !linked.contains(a.id)) a,
    ];
    final templates = [recommended, ...splitTemplates.where((t) => t != recommended)];

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Text('Pick a training split', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          'Builds your workouts with exercises, sets and rest, and puts them in your plan. '
          '${generic.isEmpty ? 'They start at 6:00 PM' : 'They replace "${generic.first.title}" and keep its time, ${fmtMinutes(generic.first.startMin)}'}. '
          'Change anything later.',
          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
        ),
        const SizedBox(height: 14),
        for (final t in templates)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GlassCard(
              tint: t == recommended ? KColors.workout : null,
              radius: 20,
              padding: const EdgeInsets.all(14),
              onTap: () async {
                HapticFeedback.mediumImpact();
                final nav = Navigator.of(context);
                await training.applySplit(t, activities: today.activities);
                if (!context.mounted) return;
                showKSnack(context, '${t.name} is in your plan', icon: Icons.fitness_center_rounded);
                nav.pop();
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(t.name, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      if (t == recommended)
                        const InfoChip('For you', icon: Icons.auto_awesome_rounded, color: KColors.workout),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(t.description, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  const SizedBox(height: 10),
                  WeekDots(mask: t.plans.fold(0, (m, p) => m | p.daysMask)),
                  const SizedBox(height: 8),
                  for (final p in t.plans)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text.rich(TextSpan(children: [
                        TextSpan(
                            text: '${p.name}  ', style: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w800)),
                        TextSpan(
                          text: '${daysLabel(p.daysMask)} · ${p.exercises.take(3).join(', ')}'
                              '${p.exercises.length > 3 ? ' +${p.exercises.length - 3}' : ''}',
                          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                        ),
                      ])),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Seven small day letters, the training days filled in.
class WeekDots extends StatelessWidget {
  const WeekDots({super.key, required this.mask});

  final int mask;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (var d = 1; d <= 7; d++)
            Container(
              width: 26,
              height: 26,
              margin: const EdgeInsets.only(right: 5),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: DayMask.has(mask, d) ? KColors.workout : context.k.track,
              ),
              child: Text(DayMask.letters[d - 1],
                  style: context.text.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: DayMask.has(mask, d) ? Colors.white : context.k.inkMuted,
                  )),
            ),
        ],
      );
}

// ---- Pick a workout to start ----

/// Choose which workout to start: one of your plans or an empty one.
/// Returns the plan, or null for an empty workout; cancels return false.
Future<(bool, WorkoutPlanRow?)?> showWorkoutPicker(BuildContext context) =>
    showGlassSheet<(bool, WorkoutPlanRow?)>(
      context,
      tint: KColors.workout,
      builder: (_) => const _WorkoutPicker(),
    );

class _WorkoutPicker extends StatelessWidget {
  const _WorkoutPicker();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final training = TrainingScope.of(context);
    final today = training.today;
    final plans = [...training.plans]..sort((a, b) {
        // The one you have not done for longest comes first.
        final da = training.lastDone(a.id), db = training.lastDone(b.id);
        if (da == null || db == null) return da == null ? (db == null ? 0 : -1) : 1;
        return da.compareTo(db);
      });

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('Start a workout', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (final p in plans)
            _PickRow(
              icon: Icons.fitness_center_rounded,
              title: p.name,
              subtitle: [
                '${training.exercisesOf(p.id).length} exercises',
                switch (training.lastDone(p.id)) {
                  null => 'not done yet',
                  final d => 'last done ${_ago(today, d)}',
                },
              ].join(' · '),
              onTap: () => Navigator.pop(context, (true, p)),
            ),
          _PickRow(
            icon: Icons.add_rounded,
            title: 'Empty workout',
            subtitle: 'Add exercises as you go',
            onTap: () => Navigator.pop(context, (true, null)),
          ),
          if (plans.isEmpty) ...[
            const SizedBox(height: 6),
            Text('Tip: pick a training split in Train to get ready-made workouts.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ],
        ],
      ),
    );
  }
}

/// "today", "yesterday", "3 days ago".
String _ago(DateTime today, DateTime when) {
  final days = today.difference(dayOf(when)).inDays;
  return switch (days) {
    <= 0 => 'today',
    1 => 'yesterday',
    _ => '$days days ago',
  };
}

String agoLabel(DateTime today, DateTime when) => _ago(today, when);

class _PickRow extends StatelessWidget {
  const _PickRow({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: Row(
            children: [
              IconBubble(icon: icon, color: KColors.workout, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                  ],
                ),
              ),
              Icon(Icons.play_circle_fill_rounded, color: KColors.workout, size: 30),
            ],
          ),
        ),
      );
}

// ---- A finished workout ----

/// Every set of a finished workout, its records, and delete (with undo).
Future<void> showSessionDetail(BuildContext context, SessionRow session) => showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.workout,
      builder: (_) => _SessionDetail(session),
    );

class _SessionDetail extends StatelessWidget {
  const _SessionDetail(this.session);

  final SessionRow session;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final training = TrainingScope.of(context);
    final sum = training.summaryOf(session);
    final records = {for (final r in sum.records) r.id};
    final feel = session.feel;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Text(session.title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        Text(
          '${fmtDate(session.startedAt)} · ${fmtTime(session.startedAt)}'
          '${feel == null ? '' : ' · felt ${feelLabels[feel - 1].toLowerCase()}'}',
          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
        ),
        const SizedBox(height: 14),
        SummaryStats(summary: sum),
        const SizedBox(height: 8),
        for (final e in training.exercisesIn(session.id)) ...[
          const SizedBox(height: 10),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showExerciseHistory(context, e.name),
            child: Row(
              children: [
                ExerciseThumb(exercise: e.name, size: 30, opensInfo: false),
                const SizedBox(width: 10),
                Expanded(child: Text(e.name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
                Icon(Icons.show_chart_rounded, size: 18, color: k.inkMuted),
              ],
            ),
          ),
          for (final s in e.sets)
            Padding(
              padding: const EdgeInsets.fromLTRB(40, 4, 0, 0),
              child: Row(
                children: [
                  SizedBox(
                      width: 22,
                      child: Text('${s.setIndex + 1}', style: context.text.labelMedium?.copyWith(color: k.inkMuted))),
                  Expanded(child: Text(SetTarget.of(s).describe(s.kind), style: context.text.bodyMedium)),
                  if (records.contains(s.id)) const InfoChip('PR', icon: Icons.star_rounded, color: KColors.protein),
                ],
              ),
            ),
        ],
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: PillButton(
            label: 'Delete workout',
            icon: Icons.delete_outline_rounded,
            color: KColors.danger,
            onTap: () async {
              final nav = Navigator.of(context);
              await training.removeSession(session.id);
              if (!context.mounted) return;
              showKSnack(context, 'Deleted "${session.title}"',
                  icon: Icons.delete_outline_rounded, onAction: () => training.restoreSession(session.id));
              nav.pop();
            },
          ),
        ),
      ],
    );
  }
}

/// Duration, sets, volume and records in a row.
class SummaryStats extends StatelessWidget {
  const SummaryStats({super.key, required this.summary, this.large = false});

  final SessionSummary summary;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final cells = [
      (Icons.timer_rounded, fmtDuration(s.duration), 'time'),
      (Icons.done_all_rounded, '${s.setCount}', s.setCount == 1 ? 'set' : 'sets'),
      (Icons.fitness_center_rounded, s.volume > 0 ? fmtVolume(s.volume, short: true) : '—', 'moved'),
      (Icons.star_rounded, '${s.records.length}', s.records.length == 1 ? 'record' : 'records'),
    ];
    return Row(
      children: [
        for (final (icon, value, label) in cells)
          Expanded(
            child: Column(
              children: [
                Icon(icon, size: large ? 22 : 18, color: label.startsWith('record') ? KColors.protein : KColors.workout),
                const SizedBox(height: 4),
                Text(value, style: numberStyle(context, large ? 24 : 18), maxLines: 1),
                Text(label, style: context.text.labelSmall?.copyWith(color: context.k.inkMuted)),
              ],
            ),
          ),
      ],
    );
  }
}

// ---- One exercise over time ----

/// Your best set per session for one exercise, your records and recent sets.
Future<void> showExerciseHistory(BuildContext context, String exercise) => showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.workout,
      builder: (_) => _ExerciseHistory(exercise),
    );

class _ExerciseHistory extends StatelessWidget {
  const _ExerciseHistory(this.exercise);

  final String exercise;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final training = TrainingScope.of(context);
    final history = training.historyOf(exercise);
    final kind = history.firstOrNull?.$2.first.kind ?? exercisesOf(context).find(exercise)?.kind ?? ExerciseKind.weighted;
    SetLogRow bestOf(List<SetLogRow> sets) => sets.reduce((a, b) => setScore(b) > setScore(a) ? b : a);
    final bests = [for (final (_, sets) in history) bestOf(sets)];
    final best = bests.isEmpty ? null : bestOf(bests);
    final metric = switch (kind) {
      ExerciseKind.weighted => 'Estimated one-rep max per session',
      ExerciseKind.bodyweight => 'Most reps in a set per session',
      ExerciseKind.timed => 'Longest set per session',
    };
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Row(
          children: [
            ExerciseThumb(exercise: exercise, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(exercise, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  Text('${history.length} session${history.length == 1 ? '' : 's'}',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (history.isEmpty)
          Text('No sets logged yet. Your progress shows up here after your first workout with it.',
              style: context.text.bodyMedium?.copyWith(color: k.inkMuted))
        else ...[
          Text(metric, style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 8),
          TrendLine(values: [for (final b in bests.length > 16 ? bests.sublist(bests.length - 16) : bests) setScore(b)]),
          const SizedBox(height: 12),
          if (best != null)
            Row(
              children: [
                const Icon(Icons.star_rounded, color: KColors.protein, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Best: ${SetTarget.of(best).describe(kind)}'
                    '${kind == ExerciseKind.weighted ? ' (about ${fmtKg(setScore(best).roundToDouble())} for one rep)' : ''}',
                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 12),
          for (final (session, sets) in history.reversed.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 86,
                    child: Text(fmtShortDate(session.startedAt),
                        style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                  ),
                  Expanded(
                    child: Text(sets.map((s) => SetTarget.of(s).describe(kind)).join(', '),
                        style: context.text.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
