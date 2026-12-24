import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/schedule_types.dart';
import '../../domain/training.dart';
import '../interviews/interview_widgets.dart' show TallPill;
import '../prep/track_screen.dart' show prepRoute;
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart' show activityIcons;
import '../train/train_sheets.dart' show agoLabel;
import '../train/training_controller.dart';
import '../train/workout_editor.dart';
import 'masters_widgets.dart';

/// Your workouts in the order Train lists them. Tap one to open it in the
/// workout editor, press and hold to move, copy or delete it, or swipe it
/// away (Undo brings it back with its exercises and its days in your plan).
/// The built-in splits stay on Train.
class WorkoutPlansScreen extends StatefulWidget {
  const WorkoutPlansScreen({super.key});

  static Route<void> route() => prepRoute(const WorkoutPlansScreen());

  @override
  State<WorkoutPlansScreen> createState() => _WorkoutPlansScreenState();
}

class _WorkoutPlansScreenState extends State<WorkoutPlansScreen> {
  late final TrainingController _training = TrainingScope.of(context);

  /// Workouts swiped away, left out until the list catches up.
  final _gone = <String>{};

  TodayController? get _today => context.getInheritedWidgetOfExactType<TodayScope>()?.notifier;

  void _add() => openWorkoutEditor(context);

  Future<void> _delete(WorkoutPlanRow p) async {
    setState(() => _gone.add(p.id));
    final training = _training;
    final at = await training.deletePlan(p);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted "${p.name}"',
      icon: Icons.delete_outline_rounded,
      onAction: () {
        _gone.remove(p.id);
        training.restorePlan(p, at);
      },
    );
  }

  Future<void> _duplicate(WorkoutPlanRow p) async {
    final training = _training;
    final id = await training.duplicatePlan(p);
    if (!mounted) return;
    showKSnack(
      context,
      'Copied "${p.name}". The copy has no days in your plan yet.',
      icon: Icons.copy_rounded,
      onAction: () => training.repo.deletePlan(id),
    );
  }

  Future<void> _move(WorkoutPlanRow p, int delta) async {
    HapticFeedback.selectionClick();
    await _training.movePlan(p, delta);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final today = _today;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: Listenable.merge([_training, ?today]),
          builder: (context, _) {
            _gone.removeWhere((id) => _training.planById(id) == null);
            final plans = [for (final p in _training.plans) if (!_gone.contains(p.id)) p];
            final scheduled = plans.where((p) => _activityOf(today, p) != null).length;
            final items = <Widget>[
              MasterHeader(
                title: 'Workout plans',
                subtitle: plans.isEmpty
                    ? 'Your own workouts, in your order'
                    : '${plans.length} ${plans.length == 1 ? 'workout' : 'workouts'} · $scheduled in your plan',
                onAdd: _add,
                addLabel: 'Add a workout',
              ),
              if (plans.isEmpty)
                MasterEmpty(
                  icon: Icons.fitness_center_rounded,
                  color: KColors.workout,
                  title: 'No workouts yet',
                  body: 'Make one here, or pick a ready split on Train. Each one can go in your plan on its days.',
                  action: 'New workout',
                  onAction: _add,
                )
              else ...[
                GlassCard(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Column(
                    children: [
                      for (final (i, p) in plans.indexed)
                        MasterSwipe(
                          key: ValueKey('plan-${p.id}'),
                          id: p.id,
                          onDelete: () => _delete(p),
                          child: _PlanRow(
                            plan: p,
                            activity: _activityOf(today, p),
                            training: _training,
                            onActions: () => _actions(p, first: i == 0, last: i == plans.length - 1),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    'Train lists them in this order. Press and hold one to move, copy or delete it.',
                    style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
                  ),
                ),
              ],
            ];
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
              itemCount: items.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: StaggeredEntrance(index: i, child: items[i]),
              ),
            );
          },
        ),
      ),
    );
  }

  /// The plan's days and time in your schedule, if it has any.
  static ActivityRow? _activityOf(TodayController? today, WorkoutPlanRow p) {
    final id = p.activityId;
    if (id == null || today == null) return null;
    final a = today.activityById(id);
    return a == null || a.deletedAt != null ? null : a;
  }

  /// Quick changes from a long press: move, edit, copy and delete.
  void _actions(WorkoutPlanRow p, {required bool first, required bool last}) {
    HapticFeedback.mediumImpact();
    final host = context;
    showGlassSheet<void>(
      context,
      tint: KColors.workout,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text(
              p.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!first)
                  TallPill(
                    label: 'Move up',
                    icon: Icons.arrow_upward_rounded,
                    color: KColors.focus,
                    onTap: () {
                      Navigator.pop(context);
                      _move(p, -1);
                    },
                  ),
                if (!last)
                  TallPill(
                    label: 'Move down',
                    icon: Icons.arrow_downward_rounded,
                    color: KColors.focus,
                    onTap: () {
                      Navigator.pop(context);
                      _move(p, 1);
                    },
                  ),
                TallPill(
                  label: 'Edit',
                  icon: Icons.edit_rounded,
                  color: KColors.workout,
                  onTap: () {
                    Navigator.pop(context);
                    openWorkoutEditor(host, plan: p);
                  },
                ),
                TallPill(
                  label: 'Duplicate',
                  icon: Icons.copy_rounded,
                  color: KColors.study,
                  onTap: () {
                    Navigator.pop(context);
                    _duplicate(p);
                  },
                ),
                TallPill(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  color: KColors.danger,
                  onTap: () {
                    Navigator.pop(context);
                    _delete(p);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One workout in the list: its icon, name, days and time, how many
/// exercises, and when you last did it.
class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.plan, required this.activity, required this.training, required this.onActions});

  final WorkoutPlanRow plan;
  final ActivityRow? activity;
  final TrainingController training;
  final VoidCallback onActions;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final p = plan;
    final a = activity;
    final when = a == null
        ? 'Any day'
        : '${a.repeat == RepeatKind.once ? 'Once' : daysLabel(a.daysMask)} · ${fmtMinutes(a.startMin)}';
    final count = training.exercisesOf(p.id).length;
    final last = training.lastDone(p.id);
    return Semantics(
      onLongPressHint: 'Move, copy or delete',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openWorkoutEditor(context, plan: p),
        onLongPress: onActions,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              IconBubble(
                icon: activityIcons[p.iconKey] ?? Icons.fitness_center_rounded,
                color: KColors.workout,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      '$when · $count ${count == 1 ? 'exercise' : 'exercises'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                    Text(
                      last == null ? 'Not done yet' : 'Last done ${agoLabel(training.today, last)}',
                      style: context.text.labelSmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: k.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}
