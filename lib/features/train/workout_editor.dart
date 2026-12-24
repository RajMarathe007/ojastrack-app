import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/training.dart';
import '../../domain/training_types.dart';
import '../figures/exercise_figure.dart';
import '../masters/exercise_scope.dart';
import '../plan/activity_editor.dart' show DayToggles;
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart' show activityIcons;
import 'train_sheets.dart';
import 'train_widgets.dart';
import 'training_controller.dart';

/// Opens the editor for [plan], for a workout already in your schedule
/// ([fromActivity], such as "Strength training"), or for a new workout.
Future<void> openWorkoutEditor(BuildContext context, {WorkoutPlanRow? plan, ActivityRow? fromActivity}) {
  final training = TrainingScope.of(context);
  final today = TodayScope.of(context);
  final draft = plan != null
      ? training.draftOf(plan, today.activityById(plan.activityId ?? ''))
      : fromActivity != null
          ? PlanDraft.fromActivity(fromActivity)
          : const PlanDraft(name: '');
  return Navigator.of(context).push(WorkoutEditorScreen.route(draft, plan: plan));
}

/// A workout's name, its days and time in your plan, and its exercises.
class WorkoutEditorScreen extends StatefulWidget {
  const WorkoutEditorScreen({super.key, required this.draft, this.plan});

  final PlanDraft draft;
  final WorkoutPlanRow? plan;

  static Route<void> route(PlanDraft draft, {WorkoutPlanRow? plan}) => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => WorkoutEditorScreen(draft: draft, plan: plan),
        transitionsBuilder: (_, anim, _, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved),
              child: child,
            ),
          );
        },
      );

  @override
  State<WorkoutEditorScreen> createState() => _WorkoutEditorScreenState();
}

class _WorkoutEditorScreenState extends State<WorkoutEditorScreen> {
  late PlanDraft _d = widget.draft;
  late final _name = TextEditingController(text: widget.draft.name);
  bool _saving = false;

  bool get _isNew => widget.draft.id == null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _set(PlanDraft d) => setState(() => _d = d);

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    HapticFeedback.mediumImpact();
    final training = TrainingScope.of(context);
    final today = TodayScope.of(context);
    final nav = Navigator.of(context);
    final name = _name.text.trim().isEmpty ? 'Workout' : _name.text.trim();
    final taken = await training.savePlan(_d.copyWith(name: name), activities: today.activities);
    if (!mounted) return;
    showKSnack(
      context,
      taken.isEmpty ? 'Saved "$name"' : 'Saved "$name". It takes over from "${taken.first}" on its days.',
      icon: Icons.fitness_center_rounded,
    );
    nav.pop();
  }

  Future<void> _delete() async {
    final plan = widget.plan!;
    final training = TrainingScope.of(context);
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${plan.name}"?'),
        content: const Text('Its exercises and its days in your plan are removed. Past workouts stay in your history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: KColors.danger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final at = await training.deletePlan(plan);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted "${plan.name}"',
      icon: Icons.delete_outline_rounded,
      onAction: () => training.restorePlan(plan, at),
    );
    nav.pop();
  }

  Future<void> _editExercise(int i) async {
    final e = await showExerciseEditor(context, _d.exercises[i]);
    if (e == null) return;
    _set(_d.copyWith(exercises: [..._d.exercises]..[i] = e));
  }

  void _move(int i, int delta) {
    final list = [..._d.exercises];
    final j = (i + delta).clamp(0, list.length - 1);
    if (j == i) return;
    HapticFeedback.selectionClick();
    final e = list.removeAt(i);
    list.insert(j, e);
    _set(_d.copyWith(exercises: list));
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    final training = TrainingScope.of(context);
    final today = TodayScope.of(context);
    final est = estimateMinutes(_d.exercises);
    final linked = training.linkedActivityIds..remove(_d.activityId);
    final taken = takeOverDays(
      mask: _d.daysMask,
      ownActivityId: _d.activityId,
      activities: today.activities,
      linkedActivityIds: linked,
    );
    final book = exercisesOf(context);
    final perMuscle = <Muscle, int>{};
    for (final e in _d.exercises) {
      final m = e.muscleIn(book);
      if (m != null) perMuscle[m] = (perMuscle[m] ?? 0) + e.sets;
    }
    final label = context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.2);

    final sections = <Widget>[
      Row(
        children: [
          Semantics(
            button: true,
            label: 'Back',
            child: GlassCard(
              radius: 22,
              padding: const EdgeInsets.all(9),
              onTap: () => Navigator.pop(context),
              child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 22),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(_isNew ? 'New workout' : 'Edit workout',
                style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          PillButton(label: 'Save', icon: Icons.check_rounded, color: KColors.workout, filled: true, onTap: _save),
        ],
      ),
      GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: TextField(
          controller: _name,
          autofocus: _isNew && _d.name.isEmpty,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          decoration: const InputDecoration(
            labelText: 'Workout name',
            hintText: 'e.g. Push day',
            counterText: '',
            border: InputBorder.none,
          ),
        ),
      ),
      GlassCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ICON', style: label),
            const SizedBox(height: 4),
            Text('Shows with it in your plan.', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final e in activityIcons.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _IconChoice(
                        name: e.key,
                        icon: e.value,
                        selected: e.key == _d.iconKey,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _set(_d.copyWith(iconKey: e.key));
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      GlassCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('WHEN', style: label),
                const Spacer(),
                Text(_d.daysMask == 0 ? 'Any day' : daysLabel(_d.daysMask),
                    style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 10),
            DayToggles(
              mask: _d.daysMask,
              color: KColors.workout,
              onChanged: (m) => _set(_d.copyWith(daysMask: m)),
            ),
            const SizedBox(height: 12),
            if (_d.daysMask == 0)
              Text('Not in your plan: start it whenever you like. Pick days to schedule it.',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted))
            else ...[
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: _d.startMin ~/ 60, minute: _d.startMin % 60),
                  );
                  if (t != null) _set(_d.copyWith(startMin: t.hour * 60 + t.minute));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      const IconBubble(icon: Icons.schedule_rounded, color: KColors.workout, size: 36),
                      const SizedBox(width: 12),
                      Expanded(child: Text('Starts at', style: context.text.titleSmall)),
                      Text(fmtMinutes(_d.startMin), style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      Icon(Icons.chevron_right_rounded, color: k.inkMuted),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final m in const [30, 45, 60, 75, 90, 120])
                    PillButton(
                      label: fmtMins(m),
                      color: KColors.workout,
                      filled: _d.durationMin == m,
                      onTap: () => _set(_d.copyWith(durationMin: m)),
                    ),
                ],
              ),
              if (_d.exercises.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('These exercises take about $est min with rest.',
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
              ],
              for (final (a, rest) in taken)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.swap_horiz_rounded, size: 18, color: KColors.workout),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          rest == 0
                              ? 'Replaces "${a.title}" in your plan.'
                              : '"${a.title}" stays on ${daysLabel(rest)}; this takes its other days.',
                          style: context.text.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Row(
              children: [
                Text('EXERCISES', style: label),
                const Spacer(),
                if (_d.exercises.isNotEmpty)
                  Text('${_d.exercises.length} · about $est min', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          if (_d.exercises.isEmpty)
            GlassCard(
              padding: const EdgeInsets.all(16),
              child: Text('Add exercises from the library or type your own. Sets, reps and rest are filled in for you.',
                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            ),
          for (final (i, e) in _d.exercises.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GlassCard(
                radius: 18,
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                onTap: () => _editExercise(i),
                child: Row(
                  children: [
                    ExerciseThumb(exercise: e.name, size: 38),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                          Text(e.summary, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_vert_rounded, color: k.inkMuted),
                      onSelected: (v) {
                        switch (v) {
                          case 'up':
                            _move(i, -1);
                          case 'down':
                            _move(i, 1);
                          case 'remove':
                            _set(_d.copyWith(exercises: [..._d.exercises]..removeAt(i)));
                        }
                      },
                      itemBuilder: (_) => [
                        if (i > 0) const PopupMenuItem(value: 'up', child: Text('Move up')),
                        if (i < _d.exercises.length - 1) const PopupMenuItem(value: 'down', child: Text('Move down')),
                        const PopupMenuItem(value: 'remove', child: Text('Remove')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              PillButton(
                label: 'Add exercise',
                icon: Icons.add_rounded,
                color: KColors.workout,
                onTap: () async {
                  final e = await showExercisePicker(context);
                  if (e != null) _set(_d.copyWith(exercises: [..._d.exercises, e]));
                },
              ),
            ],
          ),
          if (perMuscle.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in Muscle.values)
                  if (perMuscle[m] case final n?) InfoChip('${m.label} $n sets', icon: muscleIcon(m)),
              ],
            ),
          ],
        ],
      ),
      if (!_isNew && widget.plan != null)
        Align(
          alignment: Alignment.centerLeft,
          child: PillButton(
            label: 'Delete workout',
            icon: Icons.delete_outline_rounded,
            color: KColors.danger,
            onTap: _delete,
          ),
        ),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.fromLTRB(18, pad.top + 12, 18, pad.bottom + 40),
          children: [
            for (final (i, s) in sections.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: StaggeredEntrance(index: i, child: s),
              ),
          ],
        ),
      ),
    );
  }
}

/// One icon to pick for the workout, as in the activity editor.
class _IconChoice extends StatelessWidget {
  const _IconChoice({required this.name, required this.icon, required this.selected, required this.onTap});

  /// The icon's key, read out by screen readers.
  final String name;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: '${name[0].toUpperCase()}${name.substring(1)} icon',
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 48,
            decoration: BoxDecoration(
              color: selected ? KColors.workout.withValues(alpha: 0.25) : context.k.track,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? KColors.workout : Colors.transparent, width: 2),
            ),
            child: Icon(icon, size: 22, color: selected ? KColors.workout : context.k.inkMuted),
          ),
        ),
      );
}
