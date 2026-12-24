import '../figures/exercise_figure.dart';
import '../figures/exercise_info_sheet.dart';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../alerts/alert_service.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/nutrition.dart';
import '../../domain/training.dart';
import '../../domain/training_types.dart';
import '../masters/exercise_scope.dart';
import '../meals/meal_controller.dart';
import '../meals/meal_sheets.dart';
import '../today/data/today_controller.dart';
import 'train_sheets.dart';
import 'train_widgets.dart';
import 'training_controller.dart';

/// Opens the workout in progress, or starts one: the plan scheduled by
/// [activityId], a given [plan], or else a choice of your workouts.
Future<void> openWorkout(BuildContext context, {String? activityId, WorkoutPlanRow? plan}) async {
  final training = TrainingScope.of(context);
  final today = TodayScope.of(context);
  final nav = Navigator.of(context);
  final live = training.active;
  if (live != null) {
    await nav.push(SessionScreen.route(live.id));
    return;
  }
  var p = plan ?? (activityId == null ? null : training.planForActivity(activityId));
  if (p == null && training.plans.isNotEmpty) {
    final choice = await showWorkoutPicker(context);
    if (choice == null) return;
    p = choice.$2;
  }
  HapticFeedback.mediumImpact();
  final id = await today.startWorkout(activityId: activityId, plan: p);
  await nav.push(SessionScreen.route(id));
}

Route<void> _fadeRoute(Widget page) => PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 450),
      reverseTransitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.05), end: Offset.zero).animate(curved),
            child: child,
          ),
        );
      },
    );

/// A workout in progress: every exercise and set, with last time's numbers,
/// targets that build on them, and a rest timer that starts on its own.
class SessionScreen extends StatefulWidget {
  const SessionScreen({super.key, required this.sessionId});

  final String sessionId;

  static Route<void> route(String sessionId) => _fadeRoute(SessionScreen(sessionId: sessionId));

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> {
  late final OjasClock _clock = ClockScope.of(context);
  late final TrainingController _training = TrainingScope.of(context);

  /// This screen sounds the end of a rest itself.
  late final AlertService? _alerts = AlertScope.maybeOf(context);
  int _lastTick = -1;
  DateTime? _goAt;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _clock.seconds.addListener(_onSecond);
    _alerts?.timerScreenShown();
  }

  @override
  void dispose() {
    _clock.seconds.removeListener(_onSecond);
    _alerts?.timerScreenHidden();
    super.dispose();
  }

  /// Counts down the last seconds of rest, then calls you back to work.
  void _onSecond() {
    if (!_training.resting) return;
    final left = (_training.restLeft(_clock.now).inMilliseconds / 1000).ceil();
    if (left <= 0) {
      _training.skipRest();
      HapticFeedback.heavyImpact();
      Future.delayed(const Duration(milliseconds: 180), HapticFeedback.heavyImpact);
      SystemSound.play(SystemSoundType.alert);
      setState(() => _goAt = _clock.now);
    } else if (left <= 3 && left != _lastTick) {
      _lastTick = left;
      HapticFeedback.selectionClick();
    }
  }

  SessionRow? get _session => _training.sessionById(widget.sessionId);

  Future<bool> _confirm(String title, String body, String action, {Color color = KColors.workout}) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep going')),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _finish() async {
    final sets = _training.setsOf(widget.sessionId);
    final done = sets.where((s) => s.done).length;
    final nav = Navigator.of(context);
    final today = TodayScope.of(context);
    if (done == 0) {
      if (await _confirm('Nothing logged yet', 'Discard this workout?', 'Discard', color: KColors.danger)) {
        await _discard();
      }
      return;
    }
    if (done < sets.length &&
        !await _confirm('Finish workout?', '${sets.length - done} sets not ticked off will be dropped.', 'Finish')) {
      return;
    }
    _leaving = true;
    await today.finishWorkout(widget.sessionId);
    HapticFeedback.heavyImpact();
    nav.pushReplacement(WorkoutSummaryScreen.route(widget.sessionId));
  }

  Future<void> _discard() async {
    final nav = Navigator.of(context);
    final messenger = context;
    _leaving = true;
    await _training.removeSession(widget.sessionId);
    if (!messenger.mounted) return;
    showKSnack(messenger, 'Workout discarded',
        icon: Icons.delete_outline_rounded, onAction: () => _training.restoreSession(widget.sessionId));
    nav.pop();
  }

  Future<void> _tick(SetLogRow set, SessionRow session) async {
    if (!set.done && set.kind == ExerciseKind.weighted && set.weightKg == null) {
      await _edit(set, session);
      return;
    }
    if (!set.done) {
      HapticFeedback.mediumImpact();
      // A record: better than anything before this workout and so far in it.
      final before = _training.bestBefore(set.exercise, session.startedAt);
      final today = _training.setsOf(session.id).where(
          (s) => s.done && s.id != set.id && exerciseKey(s.exercise) == exerciseKey(set.exercise));
      final best = [before ?? 0, ...today.map(setScore)].reduce(math.max);
      if (before != null && setScore(set) > best + 0.01 && mounted) {
        HapticFeedback.heavyImpact();
        showKSnack(context, 'New record · ${set.exercise} ${SetTarget.of(set).describe(set.kind)}',
            icon: Icons.star_rounded);
      }
    } else {
      HapticFeedback.selectionClick();
    }
    _lastTick = -1;
    await _training.toggleSet(set);
  }

  Future<void> _edit(SetLogRow set, SessionRow session) async {
    final last = _training.lastSetsFor(set.exercise, before: session.startedAt);
    final previous = last.isEmpty ? null : last[math.min(set.setIndex, last.length - 1)];
    final r = await showSetEditor(context, set: set, previous: previous);
    if (r == null) return;
    final (value, onlyThis, action) = r;
    await _training.updateSet(set, value, onlyThis: onlyThis);
    if (action == SetEditAction.saveAndTick) {
      final updated = _training.setsOf(session.id).where((s) => s.id == set.id).firstOrNull;
      if (updated != null && !updated.done) await _tick(updated, session);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: _training,
          builder: (context, _) {
            final session = _session;
            if (session == null || session.endedAt != null) {
              // Deleted or finished elsewhere: nothing left to show.
              if (!_leaving) {
                _leaving = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) Navigator.of(context).maybePop();
                });
              }
              return const SizedBox.shrink();
            }
            final exercises = _training.exercisesIn(session.id);
            final sets = [for (final e in exercises) ...e.sets];
            final done = sets.where((s) => s.done).length;
            final records = {for (final r in _training.recordsIn(session)) r.id};
            return Stack(
              children: [
                ListView(
                  physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                  padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 190),
                  children: [
                    _TopBar(session: session, onFinish: _finish, onDiscard: () async {
                      if (await _confirm('Discard workout?', 'Everything logged in it is removed.', 'Discard',
                          color: KColors.danger)) {
                        await _discard();
                      }
                    }),
                    const SizedBox(height: 14),
                    _Progress(done: done, total: sets.length, volume: volumeOf(sets)),
                    const SizedBox(height: 14),
                    if (exercises.isEmpty)
                      GlassCard(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          children: [
                            const IconBubble(icon: Icons.add_rounded, color: KColors.workout, size: 50),
                            const SizedBox(height: 10),
                            Text('Add your first exercise',
                                style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text('Sets, reps and rest are filled in for you.',
                                style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                          ],
                        ),
                      ),
                    for (final (i, e) in exercises.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: StaggeredEntrance(
                          index: math.min(i, 6),
                          child: _ExerciseCard(
                            key: ValueKey('ex-${e.position}'),
                            index: i,
                            exercise: e,
                            session: session,
                            records: records,
                            onTick: (s) => _tick(s, session),
                            onEdit: (s) => _edit(s, session),
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Center(
                      child: PillButton(
                        label: 'Add exercise',
                        icon: Icons.add_rounded,
                        color: KColors.workout,
                        onTap: () async {
                          final d = await showExercisePicker(context);
                          if (d != null) await _training.addExercise(session.id, d);
                        },
                      ),
                    ),
                  ],
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: pad.bottom + 12,
                  child: ValueListenableBuilder(
                    valueListenable: _clock.seconds,
                    builder: (context, now, _) {
                      final go = _goAt != null && now.difference(_goAt!).inSeconds < 4;
                      final Widget panel = _training.resting
                          ? _RestPanel(key: const ValueKey('rest'), now: now)
                          : go
                              ? const _GoPanel(key: ValueKey('go'))
                              : const SizedBox.shrink(key: ValueKey('none'));
                      return AnimatedSwitcher(
                        duration: const Duration(milliseconds: 320),
                        switchInCurve: Curves.easeOutBack,
                        transitionBuilder: (child, anim) => SlideTransition(
                          position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(anim),
                          child: FadeTransition(opacity: anim, child: child),
                        ),
                        child: panel,
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.session, required this.onFinish, required this.onDiscard});

  final SessionRow session;
  final VoidCallback onFinish;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final clock = ClockScope.of(context);
    return Row(
      children: [
        GlassCard(
          radius: 22,
          padding: const EdgeInsets.all(9),
          onTap: () => Navigator.pop(context),
          child: Icon(Icons.keyboard_arrow_down_rounded, color: k.ink, size: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(session.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              Row(
                children: [
                  const PulsingDot(color: KColors.workout, size: 7),
                  ValueListenableBuilder(
                    valueListenable: clock.seconds,
                    builder: (context, now, _) => Text(
                      fmtCountdown(now.difference(session.startedAt)),
                      style: numberStyle(context, 15, color: k.inkMuted),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        PopupMenuButton<String>(
          icon: Icon(Icons.more_horiz_rounded, color: k.ink),
          onSelected: (v) => v == 'discard' ? onDiscard() : null,
          itemBuilder: (_) => const [PopupMenuItem(value: 'discard', child: Text('Discard workout'))],
        ),
        PillButton(label: 'Finish', icon: Icons.flag_rounded, color: KColors.workout, filled: true, onTap: onFinish),
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.done, required this.total, required this.volume});

  final int done;
  final int total;
  final double volume;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Row(
            children: [
              Text('$done of $total sets', style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
              const Spacer(),
              if (volume > 0)
                Text('${fmtVolume(volume)} moved', style: context.text.labelLarge?.copyWith(color: context.k.inkMuted)),
            ],
          ),
          const SizedBox(height: 6),
          KProgressBar(value: total == 0 ? 0 : done / total, color: KColors.workout),
        ],
      );
}

class _ExerciseCard extends StatelessWidget {
  const _ExerciseCard({
    super.key,
    required this.index,
    required this.exercise,
    required this.session,
    required this.records,
    required this.onTick,
    required this.onEdit,
  });

  final int index;
  final SessionExercise exercise;
  final SessionRow session;
  final Set<String> records;
  final ValueChanged<SetLogRow> onTick;
  final ValueChanged<SetLogRow> onEdit;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final training = TrainingScope.of(context);
    final e = exercise;
    final last = training.lastSetsFor(e.name, before: session.startedAt);
    final p = training.progressionFor(e.name, e.kind, sets: e.sets.length, before: session.startedAt);
    final muscle = exercisesOf(context).muscleOf(e.name);
    final valueLabel = switch (e.kind) {
      ExerciseKind.weighted => 'KG × REPS',
      ExerciseKind.bodyweight => 'REPS',
      ExerciseKind.timed => 'TIME',
    };
    final label = context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1);

    return GlassCard(
      tint: e.isDone ? KColors.success : null,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: e.isDone ? KColors.success : KColors.workout.withValues(alpha: 0.16),
                ),
                child: e.isDone
                    ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
                    : Text('${index + 1}',
                        style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800, color: KColors.workout)),
              ),
              const SizedBox(width: 10),
              ExerciseThumb(exercise: e.name, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.name, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    Text('${muscle?.label ?? e.kind.label} · ${e.doneCount}/${e.sets.length} sets',
                        style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded, color: k.inkMuted),
                onSelected: (v) async {
                  switch (v) {
                    case 'how':
                      showExerciseInfo(context, e.name);
                    case 'history':
                      showExerciseHistory(context, e.name);
                    case 'remove':
                      final ids = await training.removeExercise(e);
                      if (!context.mounted) return;
                      showKSnack(context, 'Removed ${e.name}',
                          icon: Icons.delete_outline_rounded, onAction: () => training.restoreSets(ids));
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'how', child: Text('How to do it')),
                  PopupMenuItem(value: 'history', child: Text('Progress')),
                  PopupMenuItem(value: 'remove', child: Text('Remove exercise')),
                ],
              ),
            ],
          ),
          if (last.isNotEmpty || p.firstTime)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 6, 8, 4),
              child: Row(
                children: [
                  Icon(p.up ? Icons.trending_up_rounded : Icons.history_rounded,
                      size: 16, color: p.up ? KColors.workout : k.inkMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(p.reason,
                        style: context.text.bodySmall?.copyWith(
                          color: p.up ? k.ink : k.inkMuted,
                          fontWeight: p.up ? FontWeight.w600 : null,
                        )),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 6, 2),
            child: Row(
              children: [
                SizedBox(width: 32, child: Text('SET', style: label)),
                Expanded(flex: 4, child: Text('LAST TIME', style: label)),
                Expanded(flex: 5, child: Text(valueLabel, style: label)),
                const SizedBox(width: 44),
              ],
            ),
          ),
          for (final s in e.sets)
            Dismissible(
              key: ValueKey('set-${s.id}'),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(
                  color: KColors.danger.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
              ),
              onDismissed: (_) {
                training.removeSet(s);
                showKSnack(context, 'Set removed',
                    icon: Icons.delete_outline_rounded, onAction: () => training.restoreSets([s.id]));
              },
              child: _SetRow(
                set: s,
                previous: last.isEmpty ? null : last[math.min(s.setIndex, last.length - 1)],
                record: records.contains(s.id),
                onTick: () => onTick(s),
                onEdit: () => onEdit(s),
              ),
            ),
          TextButton.icon(
            onPressed: () {
              HapticFeedback.selectionClick();
              training.addSet(e, session.id);
            },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add set'),
          ),
        ],
      ),
    );
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow({
    required this.set,
    required this.previous,
    required this.record,
    required this.onTick,
    required this.onEdit,
  });

  final SetLogRow set;
  final SetLogRow? previous;
  final bool record;
  final VoidCallback onTick;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final s = set;
    final missing = s.kind == ExerciseKind.weighted && s.weightKg == null;
    final value = missing ? 'Set weight' : SetTarget.of(s).describe(s.kind);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: s.done ? KColors.success.withValues(alpha: 0.13) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: record
                  ? const Icon(Icons.star_rounded, key: ValueKey('pr'), color: KColors.protein, size: 22)
                  : Text('${s.setIndex + 1}',
                      key: const ValueKey('n'),
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            ),
          ),
          Expanded(
            flex: 4,
            child: Text(previous == null ? '—' : SetTarget.of(previous!).describe(s.kind),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ),
          Expanded(
            flex: 5,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Material(
                color: missing ? KColors.workout.withValues(alpha: 0.16) : k.track,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onEdit,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Text(value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: missing ? KColors.workout : k.ink,
                        )),
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: s.done ? 'Set ${s.setIndex + 1} done' : 'Tick off set ${s.setIndex + 1}',
            child: GestureDetector(
              onTap: onTick,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: s.done ? KColors.success : Colors.transparent,
                  border: Border.all(color: s.done ? KColors.success : k.inkMuted.withValues(alpha: 0.5), width: 2),
                ),
                child: Icon(Icons.check_rounded, color: s.done ? Colors.white : k.inkMuted, size: 22),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RestPanel extends StatelessWidget {
  const _RestPanel({super.key, required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final t = TrainingScope.of(context);
    final left = t.restLeft(now);
    final next = t.restNext;
    return GlassCard(
      tint: KColors.workout,
      blur: 30,
      radius: 26,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Row(
        children: [
          RestRing(
            fraction: left.inMilliseconds / (t.restTotalSec * 1000),
            child: Text(fmtCountdown(left + const Duration(milliseconds: 999)), style: numberStyle(context, 22)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('REST', style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
                if (next != null)
                  Text('Next: ${next.exercise} · set ${next.setIndex + 1}'
                      '${next.kind == ExerciseKind.weighted && next.weightKg == null ? '' : ' · ${SetTarget.of(next).describe(next.kind)}'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    PillButton(label: '−15', color: KColors.workout, onTap: () => t.adjustRest(-15)),
                    const SizedBox(width: 6),
                    PillButton(label: '+15', color: KColors.workout, onTap: () => t.adjustRest(15)),
                    const SizedBox(width: 6),
                    PillButton(label: 'Skip', color: KColors.workout, filled: true, onTap: t.skipRest),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GoPanel extends StatelessWidget {
  const _GoPanel({super.key});

  @override
  Widget build(BuildContext context) => GlassCard(
        tint: KColors.success,
        radius: 26,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Row(
          children: [
            const IconBubble(icon: Icons.bolt_rounded, color: KColors.success, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Rest over. Next set!',
                  style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
}

// ---- Summary ----

/// After the finish: what you did, your records, how it felt, a post-workout
/// meal and what to aim for next time.
class WorkoutSummaryScreen extends StatefulWidget {
  const WorkoutSummaryScreen({super.key, required this.sessionId});

  final String sessionId;

  static Route<void> route(String sessionId) => _fadeRoute(WorkoutSummaryScreen(sessionId: sessionId));

  @override
  State<WorkoutSummaryScreen> createState() => _WorkoutSummaryScreenState();
}

class _WorkoutSummaryScreenState extends State<WorkoutSummaryScreen> {
  bool _fed = false;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final training = TrainingScope.of(context);
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: training,
          builder: (context, _) {
            final session = training.sessionById(widget.sessionId);
            if (session == null) return const SizedBox.shrink();
            final sum = training.summaryOf(session);
            final plan = training.planById(session.planId);
            final ups = [
              if (plan != null)
                for (final e in training.exercisesOf(plan.id))
                  if (training.progressionFor(e.name, e.kind, target: e) case final p when p.up) (e, p),
            ];
            final meals = MealScope.of(context);
            final refuel = meals.suggestions(slot: 'Post-workout', count: 1).firstOrNull;
            // Refuelling only makes sense soon after the workout.
            final ended = session.endedAt;
            final fresh = ended != null && ClockScope.of(context).now.difference(ended) < const Duration(hours: 2);

            final sections = <Widget>[
              Column(
                children: [
                  const _Trophy(),
                  const SizedBox(height: 10),
                  Text('Workout complete', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
                  Text('${session.title} · ${fmtDuration(sum.duration)} · ${sum.exerciseCount} exercises',
                      style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                ],
              ),
              GlassCard(padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8), child: SummaryStats(summary: sum, large: true)),
              if (sum.records.isNotEmpty)
                GlassCard(
                  tint: KColors.protein,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('New records', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      for (final r in sum.records)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              const Icon(Icons.star_rounded, color: KColors.protein, size: 20),
                              const SizedBox(width: 8),
                              Expanded(child: Text(r.exercise, style: context.text.titleSmall)),
                              Text(SetTarget.of(r).describe(r.kind),
                                  style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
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
                    Text('How did it feel?', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var f = 1; f <= 5; f++)
                          InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              training.setFeel(session.id, f);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                              decoration: BoxDecoration(
                                color: session.feel == f ? KColors.workout.withValues(alpha: 0.18) : Colors.transparent,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Column(
                                children: [
                                  Icon(feelIcon(f), size: 30, color: session.feel == f ? KColors.workout : k.inkMuted),
                                  Text(feelLabels[f - 1], style: context.text.labelSmall),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (fresh)
                GlassCard(
                  tint: KColors.protein,
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const IconBubble(icon: Icons.bolt_rounded, color: KColors.protein, size: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_fed ? 'Refuelled' : 'Refuel within the hour',
                                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                            Text(
                              _fed
                                  ? 'Logged as your post-workout meal.'
                                  : refuel == null
                                      ? 'Protein now helps your muscles recover.'
                                      : '${refuel.values.description} · ${refuel.values.proteinG} g protein',
                              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                            ),
                          ],
                        ),
                      ),
                      if (!_fed)
                        PillButton(
                          label: refuel == null ? 'Log meal' : 'Log it',
                          color: KColors.protein,
                          filled: true,
                          onTap: () async {
                            if (refuel == null) {
                              await showMealEntrySheet(context,
                                  prefill: const MealValues(slot: 'Post-workout', description: '', proteinG: 0));
                              return;
                            }
                            HapticFeedback.lightImpact();
                            await TodayScope.of(context).addMeal(refuel.values.withSlot('Post-workout'));
                            setState(() => _fed = true);
                          },
                        ),
                    ],
                  ),
                ),
              if (ups.isNotEmpty)
                GlassCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.trending_up_rounded, color: KColors.workout),
                          const SizedBox(width: 8),
                          Text('Next time, go up', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (final (e, p) in ups)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(child: Text(e.name, style: context.text.bodyMedium)),
                              Text(p.target.describe(e.kind),
                                  style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: KColors.workout)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              Center(
                child: PillButton(
                  label: 'Done',
                  icon: Icons.check_rounded,
                  color: KColors.workout,
                  filled: true,
                  onTap: () => Navigator.pop(context),
                ),
              ),
            ];
            return Stack(
              children: [
                ListView(
                  padding: EdgeInsets.fromLTRB(18, pad.top + 24, 18, pad.bottom + 30),
                  children: [
                    for (final (i, s) in sections.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: StaggeredEntrance(index: i, child: s),
                      ),
                  ],
                ),
                const Positioned.fill(child: IgnorePointer(child: ConfettiBurst())),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Trophy extends StatefulWidget {
  const _Trophy();

  @override
  State<_Trophy> createState() => _TrophyState();
}

class _TrophyState extends State<_Trophy> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
        scale: CurvedAnimation(parent: _c, curve: Curves.elasticOut),
        child: Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(colors: [KColors.workout, KColors.protein]),
            boxShadow: [BoxShadow(color: KColors.workout.withValues(alpha: 0.45), blurRadius: 30, spreadRadius: 2)],
          ),
          child: const Icon(Icons.emoji_events_rounded, color: Colors.white, size: 52),
        ),
      );
}

/// A short burst of falling confetti.
class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({super.key});

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..forward();
  final _rnd = math.Random(7);
  late final _bits = [
    for (var i = 0; i < 60; i++)
      (
        x: _rnd.nextDouble(),
        vx: (_rnd.nextDouble() - 0.5) * 0.5,
        vy: 0.5 + _rnd.nextDouble() * 0.7,
        spin: _rnd.nextDouble() * 10,
        color: const [KColors.workout, KColors.protein, KColors.water, KColors.routine, KColors.success][i % 5],
      ),
  ];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(painter: _ConfettiPainter(_bits, _c.value)),
      );
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.bits, this.t);

  final List<({double x, double vx, double vy, double spin, Color color})> bits;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t >= 1) return;
    final fade = t < 0.75 ? 1.0 : (1 - t) / 0.25;
    for (final b in bits) {
      final x = (b.x + b.vx * t) * size.width;
      final y = (-0.05 + b.vy * t + 0.6 * t * t) * size.height * 0.8;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(b.spin * t * 3);
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -2.5, 8, 5), const Radius.circular(1.5)),
        Paint()..color = b.color.withValues(alpha: fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
