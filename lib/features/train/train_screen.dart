import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/exercise_book.dart';
import '../../domain/schedule.dart' show PlannedItem;
import '../../domain/schedule_types.dart';
import '../../domain/training.dart';
import '../../domain/training_types.dart';
import '../../state/app_state.dart';
import '../dev/time_preview_sheet.dart' show devInitialScroll;
import '../masters/exercise_scope.dart';
import '../masters/masters_controller.dart';
import '../masters/workout_plans_screen.dart';
import '../today/data/today_controller.dart';
import 'session_screen.dart';
import 'train_sheets.dart';
import 'train_widgets.dart';
import 'training_controller.dart';
import 'workout_editor.dart';

/// Workouts: today's (ready, live or done), the week, muscle balance, your
/// workout plans and recent sessions.
class TrainScreen extends StatefulWidget {
  const TrainScreen({super.key});

  @override
  State<TrainScreen> createState() => _TrainScreenState();
}

class _TrainScreenState extends State<TrainScreen> {
  final _scroll = ScrollController(initialScrollOffset: devInitialScroll());

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = ClockScope.of(context);
    final training = TrainingScope.of(context);
    final ctrl = TodayScope.of(context);
    final masters = MastersScope.maybeOf(context);
    final app = AppScope.watch(context);
    if (app.profile == null) return const SizedBox.shrink();
    final top = MediaQuery.paddingOf(context).top;

    return ValueListenableBuilder(
      valueListenable: clock.minutes,
      builder: (context, now, _) => ListenableBuilder(
        listenable: Listenable.merge([training, ctrl, ?masters]),
        builder: (context, _) {
          // Your exercises first, then the library.
          final book = masters?.exerciseBook ?? ExerciseBook.builtIn;
          final today = dayOf(now);
          final nowMin = now.hour * 60 + now.minute;
          final monday = today.subtract(Duration(days: today.weekday - 1));
          final week = [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
          List<PlannedItem> workoutsOn(DateTime d) =>
              [for (final p in ctrl.planOn(d)) if (p.activity.category == KCategory.workout) p];
          final todayWorkouts = workoutsOn(today);
          final live = training.active;
          final doneToday = training.finishedOn(today);
          final linked = training.linkedActivityIds;
          final generic = [
            for (final a in ctrl.activities)
              if (a.category == KCategory.workout && a.repeat == RepeatKind.days && !linked.contains(a.id)) a,
          ];

          // The next workout after today, for rest days.
          (DateTime, PlannedItem)? upNext;
          for (var i = 1; i <= 7 && upNext == null; i++) {
            final d = today.add(Duration(days: i));
            final w = workoutsOn(d).firstOrNull;
            if (w != null) upNext = (d, w);
          }

          final weekDays = [
            for (final d in week)
              _DayStatus.of(
                day: d,
                today: today,
                planned: workoutsOn(d),
                sessions: training.finishedOn(d).length,
                live: live != null && live.day == dateKey(d),
              ),
          ];
          final weekPlanned = weekDays.fold(0, (n, d) => n + d.planned);
          final weekDone = weekDays.fold(0, (n, d) => n + d.done);
          final weekVolume = volumeOf([
            for (final s in training.sessions)
              if (s.endedAt != null && s.day.compareTo(dateKey(monday)) >= 0)
                ...training.setsOf(s.id),
          ]);
          final monthKey = dateKey(today).substring(0, 7);
          final monthCount = training.finished.where((s) => s.day.startsWith(monthKey)).length;

          // Muscles the next few days' workouts will train.
          final coming = <Muscle, String>{};
          for (var i = 0; i < 3; i++) {
            final d = today.add(Duration(days: i));
            final when = switch (i) { 0 => 'today', 1 => 'tomorrow', _ => weekdayName(d) };
            for (final w in workoutsOn(d)) {
              final plan = w.isDone ? null : training.planForActivity(w.activity.id);
              if (plan == null) continue;
              for (final e in training.exercisesOf(plan.id)) {
                if (book.muscleOf(e.name) case final m?) coming.putIfAbsent(m, () => '${plan.name} $when');
              }
            }
          }

          final next = todayWorkouts.where((p) => !p.isDone).firstOrNull;
          final nextPlan = next == null ? null : training.planForActivity(next.activity.id);
          final Widget hero;
          if (live != null) {
            hero = _LiveCard(session: live);
          } else if (doneToday.isNotEmpty) {
            hero = _DoneCard(session: doneToday.last);
          } else if (next != null) {
            hero = nextPlan != null ? _ReadyCard(item: next, plan: nextPlan, nowMin: nowMin) : _AdoptCard(item: next);
          } else if (training.plans.isEmpty && generic.isEmpty) {
            hero = const _StarterCard();
          } else {
            hero = _RestCard(upNext: upNext, doneEarlier: todayWorkouts.any((p) => p.isDone));
          }

          final sections = <Widget>[
            _Header(weekDone: weekDone, weekPlanned: weekPlanned, weekVolume: weekVolume),
            hero,
            _WeekCard(days: weekDays, weekDone: weekDone, weekPlanned: weekPlanned, monthCount: monthCount, weekVolume: weekVolume),
            _BalanceCard(sets: training.setsInLast(7), coming: coming),
            _PlansCard(generic: generic),
            _HistoryCard(sessions: training.finished.take(8).toList(), today: today),
          ];
          return ListView(
            controller: _scroll,
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            padding: EdgeInsets.fromLTRB(20, top + 12, 20, 120),
            children: [
              for (final (i, s) in sections.indexed)
                Padding(
                  padding: EdgeInsets.only(bottom: i == 0 ? 18 : 16),
                  child: StaggeredEntrance(index: i, child: s),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.weekDone, required this.weekPlanned, required this.weekVolume});

  final int weekDone;
  final int weekPlanned;
  final double weekVolume;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Train', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            [
              weekPlanned == 0 ? '$weekDone workouts this week' : '$weekDone of $weekPlanned workouts this week',
              if (weekVolume > 0) '${fmtVolume(weekVolume, short: true)} moved',
            ].join(' · '),
            style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted),
          ),
        ],
      );
}

Widget _label(BuildContext context, String text) => Text(text,
    style: context.text.labelMedium?.copyWith(color: context.k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.4));

class _ReadyCard extends StatelessWidget {
  const _ReadyCard({required this.item, required this.plan, required this.nowMin});

  final PlannedItem item;
  final WorkoutPlanRow plan;
  final int nowMin;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final training = TrainingScope.of(context);
    final exercises = training.exercisesOf(plan.id);
    final targets = [for (final e in exercises) (e, training.progressionFor(e.name, e.kind, target: e))];
    final ups = targets.where((t) => t.$2.up).length;
    final sets = exercises.fold(0, (n, e) => n + e.sets);
    final when = nowMin >= item.startMin && nowMin < item.endMin
        ? 'NOW'
        : nowMin >= item.endMin
            ? 'TODAY · WAS ${fmtMinutes(item.startMin)}'
            : 'TODAY · ${fmtMinutes(item.startMin)}';
    return GlassCard(
      tint: KColors.workout,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (when == 'NOW') ...[const PulsingDot(color: KColors.workout, size: 7), const SizedBox(width: 2)],
              // Wraps before the chip when the text is large.
              Expanded(child: _label(context, when)),
              InfoChip('~${estimateMinutes(training.draftsOf(plan.id))} min', icon: Icons.timer_rounded),
            ],
          ),
          const SizedBox(height: 4),
          Text(plan.name, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              InfoChip('${exercises.length} exercises'),
              InfoChip('$sets sets'),
              if (ups > 0) InfoChip('$ups ready to go up', icon: Icons.trending_up_rounded, color: KColors.workout),
            ],
          ),
          const SizedBox(height: 12),
          if (exercises.isEmpty)
            Text('No exercises yet. Add some, or start and add them as you go.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          for (final (e, p) in targets.take(6))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(muscleIcon(exercisesOf(context).muscleOf(e.name)), size: 16, color: KColors.workout),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(e.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
                  ),
                  if (p.up) const Icon(Icons.arrow_upward_rounded, size: 14, color: KColors.workout),
                  Text(
                    e.kind == ExerciseKind.weighted && p.target.weightKg == null
                        ? '${e.sets} × ${p.target.reps ?? e.reps ?? '?'}'
                        : '${e.sets} × ${p.target.describe(e.kind)}',
                    style: context.text.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: p.up ? KColors.workout : k.ink,
                    ),
                  ),
                ],
              ),
            ),
          if (exercises.length > 6)
            Text('+${exercises.length - 6} more', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 14),
          // Edit moves under Start when they don't fit side by side.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                PillButton(
                  label: 'Start workout',
                  icon: Icons.play_arrow_rounded,
                  color: KColors.workout,
                  filled: true,
                  onTap: () => openWorkout(context, activityId: item.activity.id, plan: plan),
                ),
                TextButton.icon(
                  onPressed: () => openWorkoutEditor(context, plan: plan),
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: const Text('Edit'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveCard extends StatelessWidget {
  const _LiveCard({required this.session});

  final SessionRow session;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final clock = ClockScope.of(context);
    final training = TrainingScope.of(context);
    final sets = training.setsOf(session.id);
    final done = sets.where((s) => s.done).length;
    final current = training.exercisesIn(session.id).where((e) => !e.isDone).firstOrNull;
    return GlassCard(
      tint: KColors.workout,
      padding: const EdgeInsets.all(18),
      onTap: () => openWorkout(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const PulsingDot(color: KColors.workout, size: 7),
              const SizedBox(width: 2),
              Expanded(child: _label(context, 'IN PROGRESS')),
              ValueListenableBuilder(
                valueListenable: clock.seconds,
                builder: (context, now, _) => Text(
                  training.resting
                      ? 'Rest ${fmtCountdown(training.restLeft(now) + const Duration(milliseconds: 999))}'
                      : fmtCountdown(now.difference(session.startedAt)),
                  style: numberStyle(context, 18, color: training.resting ? KColors.workout : k.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(session.title, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(current == null ? 'Every set is done. Finish when you are ready.' : 'Now: ${current.name}',
              style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 12),
          KProgressBar(value: sets.isEmpty ? 0 : done / sets.length, color: KColors.workout),
          const SizedBox(height: 12),
          // Resume moves under the count when they don't fit side by side.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text('$done of ${sets.length} sets',
                    style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                PillButton(
                  label: 'Resume',
                  icon: Icons.play_arrow_rounded,
                  color: KColors.workout,
                  filled: true,
                  onTap: () => openWorkout(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DoneCard extends StatelessWidget {
  const _DoneCard({required this.session});

  final SessionRow session;

  @override
  Widget build(BuildContext context) {
    final training = TrainingScope.of(context);
    final sum = training.summaryOf(session);
    return GlassCard(
      tint: KColors.success,
      padding: const EdgeInsets.all(18),
      onTap: () => showSessionDetail(context, session),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: KColors.success, size: 18),
              const SizedBox(width: 6),
              Expanded(child: _label(context, 'DONE TODAY · ${fmtTime(session.startedAt)}')),
              if (session.feel != null) Icon(feelIcon(session.feel!), color: KColors.workout, size: 22),
            ],
          ),
          const SizedBox(height: 4),
          Text(session.title, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          SummaryStats(summary: sum),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text('Rest and refuel. Your next targets are ready.',
                    style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
              ),
              TextButton(onPressed: () => showSessionDetail(context, session), child: const Text('See workout')),
            ],
          ),
        ],
      ),
    );
  }
}

class _AdoptCard extends StatelessWidget {
  const _AdoptCard({required this.item});

  final PlannedItem item;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final a = item.activity;
    return GlassCard(
      tint: KColors.workout,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(context, 'TODAY · ${fmtMinutes(item.startMin)}'),
          const SizedBox(height: 4),
          Text(a.title, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('This workout has no exercises yet. Add them once and every session is laid out for you, '
              'with targets that grow as you get stronger.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PillButton(
                label: 'Add exercises',
                icon: Icons.add_rounded,
                color: KColors.workout,
                filled: true,
                onTap: () => openWorkoutEditor(context, fromActivity: a),
              ),
              PillButton(
                label: 'Pick a split',
                icon: Icons.auto_awesome_rounded,
                color: KColors.workout,
                onTap: () => showSplitPicker(context),
              ),
              PillButton(
                label: 'Start empty',
                icon: Icons.play_arrow_rounded,
                color: KColors.workout,
                onTap: () => openWorkout(context, activityId: a.id),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RestCard extends StatelessWidget {
  const _RestCard({required this.upNext, required this.doneEarlier});

  final (DateTime, PlannedItem)? upNext;
  final bool doneEarlier;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final next = upNext;
    final training = TrainingScope.of(context);
    final plan = next == null ? null : training.planForActivity(next.$2.activity.id);
    final today = training.today;
    final when = next == null
        ? null
        : next.$1 == today.add(const Duration(days: 1))
            ? 'tomorrow'
            : weekdayName(next.$1);
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          IconBubble(
            icon: doneEarlier ? Icons.check_circle_rounded : Icons.self_improvement_rounded,
            color: doneEarlier ? KColors.success : KColors.workout,
            size: 52,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(doneEarlier ? 'Workout ticked off' : 'Rest day',
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(
                  next == null
                      ? 'Recovery is when muscles grow. A walk or a stretch keeps you moving.'
                      : 'Up next: ${plan?.name ?? next.$2.activity.title}, $when at ${fmtMinutes(next.$2.startMin)}.',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                ),
                const SizedBox(height: 10),
                PillButton(
                  label: 'Train anyway',
                  icon: Icons.play_arrow_rounded,
                  color: KColors.workout,
                  onTap: () => openWorkout(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StarterCard extends StatelessWidget {
  const _StarterCard();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final app = AppScope.read(context);
    final split = recommendedSplit(app.profile!.activityLevel);
    return GlassCard(
      tint: KColors.workout,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, size: 16, color: KColors.workout),
              const SizedBox(width: 6),
              Flexible(child: _label(context, 'BUILD YOUR TRAINING WEEK')),
            ],
          ),
          const SizedBox(height: 6),
          Text(split.name, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          Text(
            '${split.description} Suggested for ${app.profile!.activityLevel.label.toLowerCase()} people.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 12),
          WeekDots(mask: split.plans.fold(0, (m, p) => m | p.daysMask)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PillButton(
                label: 'Choose a split',
                icon: Icons.auto_awesome_rounded,
                color: KColors.workout,
                filled: true,
                onTap: () => showSplitPicker(context),
              ),
              PillButton(
                label: 'Make my own',
                icon: Icons.edit_rounded,
                color: KColors.workout,
                onTap: () => openWorkoutEditor(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One day of the week strip.
class _DayStatus {
  const _DayStatus(this.day, this.planned, this.done, this.state, this.name);

  final DateTime day;
  final int planned;
  final int done;
  final _State state;
  final String? name;

  factory _DayStatus.of({
    required DateTime day,
    required DateTime today,
    required List<PlannedItem> planned,
    required int sessions,
    required bool live,
  }) {
    final ticked = planned.where((p) => p.isDone).length;
    final done = planned.isEmpty ? sessions : (ticked > sessions ? ticked : sessions).clamp(0, planned.length);
    final state = live
        ? _State.live
        : planned.isEmpty
            ? (sessions > 0 ? _State.done : _State.rest)
            : done >= planned.length
                ? _State.done
                : day.isBefore(today)
                    ? _State.missed
                    : _State.planned;
    final name = planned.firstOrNull?.activity.title.split(' ').first;
    return _DayStatus(day, planned.length, planned.isEmpty ? sessions : done, state, name);
  }
}

enum _State { rest, planned, live, done, missed }

class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.days,
    required this.weekDone,
    required this.weekPlanned,
    required this.monthCount,
    required this.weekVolume,
  });

  final List<_DayStatus> days;
  final int weekDone;
  final int weekPlanned;
  final int monthCount;
  final double weekVolume;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final today = TrainingScope.of(context).today;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 14),
            // The count moves under the title when they don't fit side by side.
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 2,
                children: [
                  Text('This week', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  Text(weekPlanned == 0 ? 'nothing planned' : '$weekDone of $weekPlanned done',
                      style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
          ),
          Row(
            children: [
              for (final d in days)
                Expanded(
                  child: Column(
                    children: [
                      Text(DayMask.letters[d.day.weekday - 1],
                          style: context.text.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: d.day == today ? k.ink : k.inkMuted,
                          )),
                      const SizedBox(height: 6),
                      _DayDot(state: d.state, isToday: d.day == today),
                      const SizedBox(height: 4),
                      Text(d.name ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontSize: 10)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _Stat('this week', weekPlanned == 0 ? '$weekDone' : '$weekDone / $weekPlanned'),
              _Stat('this month', '$monthCount'),
              _Stat('moved this week', weekVolume > 0 ? fmtVolume(weekVolume, short: true) : '—'),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.state, required this.isToday});

  final _State state;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final (Color fill, Color border, IconData? icon, Color iconColor) = switch (state) {
      _State.done => (KColors.workout, KColors.workout, Icons.check_rounded, Colors.white),
      _State.live => (KColors.workout.withValues(alpha: 0.25), KColors.workout, Icons.bolt_rounded, KColors.workout),
      _State.planned => (Colors.transparent, KColors.workout, Icons.fitness_center_rounded, KColors.workout),
      _State.missed => (Colors.transparent, KColors.danger.withValues(alpha: 0.7), Icons.close_rounded, KColors.danger),
      _State.rest => (k.track, Colors.transparent, null, k.inkMuted),
    };
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: Border.all(color: border, width: 2),
        boxShadow: isToday ? [BoxShadow(color: KColors.workout.withValues(alpha: 0.35), blurRadius: 12)] : null,
      ),
      child: icon == null
          ? Center(child: Container(width: 5, height: 5, decoration: BoxDecoration(color: k.inkMuted, shape: BoxShape.circle)))
          : Icon(icon, size: 16, color: iconColor),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          children: [
            Text(value, style: numberStyle(context, 18)),
            Text(label, style: context.text.labelSmall?.copyWith(color: context.k.inkMuted)),
          ],
        ),
      );
}

/// Sets per muscle over the last 7 days against the 10–20 sets that build muscle.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.sets, required this.coming});

  final List<SetLogRow> sets;
  final Map<Muscle, String> coming;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final b = muscleBalance(sets, book: exercisesOf(context));
    final total = b.sets.values.fold(0, (a, n) => a + n);
    final tip = balanceTip(b.sets, coming: coming);
    final scale = [24, ...b.sets.values].reduce((a, n) => a > n ? a : n).toDouble();
    // The name and count columns grow with the text, so "Shoulders" and
    // "12" stay on one line when the text is large.
    final grow = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The note moves under the title when they don't fit side by side.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 2,
              children: [
                Text('Muscle balance', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text('sets · last 7 days', style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (total == 0 && b.cardioMinutes == 0)
            Text('Finish a workout to see which muscles you trained this week.',
                style: context.text.bodyMedium?.copyWith(color: k.inkMuted))
          else ...[
            for (final m in Muscle.strength)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(muscleIcon(m), size: 16, color: k.inkMuted),
                    const SizedBox(width: 8),
                    SizedBox(width: 74 * grow, child: Text(m.label, style: context.text.labelLarge)),
                    Expanded(child: _MuscleBar(sets: b.sets[m] ?? 0, scale: scale)),
                    SizedBox(
                      width: 30 * grow,
                      child: Text('${b.sets[m] ?? 0}',
                          textAlign: TextAlign.right,
                          style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Row(
              children: [
                Container(
                  width: 14,
                  height: 8,
                  decoration: BoxDecoration(
                    color: KColors.success.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '10–20 sets a week builds muscle'
                    '${b.cardioMinutes > 0 ? ' · cardio ${b.cardioMinutes} min' : ''}',
                    style: context.text.labelSmall?.copyWith(color: k.inkMuted),
                  ),
                ),
              ],
            ),
            if (tip != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.lightbulb_rounded, size: 16, color: KColors.protein),
                  const SizedBox(width: 6),
                  Expanded(child: Text(tip, style: context.text.bodySmall)),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _MuscleBar extends StatelessWidget {
  const _MuscleBar({required this.sets, required this.scale});

  final int sets;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final color = sets >= 10
        ? sets > 20
            ? KColors.protein
            : KColors.success
        : KColors.workout;
    return LayoutBuilder(
      builder: (context, c) => SizedBox(
        height: 12,
        child: Stack(
          children: [
            Container(decoration: BoxDecoration(color: context.k.track, borderRadius: BorderRadius.circular(6))),
            Positioned(
              left: c.maxWidth * 10 / scale,
              width: c.maxWidth * 10 / scale,
              top: 0,
              bottom: 0,
              child: Container(color: KColors.success.withValues(alpha: 0.18)),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              width: c.maxWidth * (sets / scale).clamp(0.0, 1.0),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                gradient: LinearGradient(colors: [color.withValues(alpha: 0.6), color]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlansCard extends StatelessWidget {
  const _PlansCard({required this.generic});

  /// Workouts in your schedule that have no exercises yet.
  final List<ActivityRow> generic;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final training = TrainingScope.of(context);
    final ctrl = TodayScope.of(context);
    final today = training.today;
    final book = exercisesOf(context);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('My workouts',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              if (training.plans.isNotEmpty) ...[
                Text('${training.plans.length}', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
                // Reorder, copy or delete them in Masters.
                TextButton(
                  onPressed: () => Navigator.of(context).push(WorkoutPlansScreen.route()),
                  child: const Text('Manage'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          if (training.plans.isEmpty && generic.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text('Pick a split or make your own workout. Each one goes in your plan on the days you choose.',
                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            ),
          for (final p in training.plans)
            Builder(builder: (context) {
              final a = ctrl.activityById(p.activityId ?? '');
              final when = a == null ? 'Any day' : '${a.ruleText} · ${fmtMinutes(a.startMin)}';
              final last = training.lastDone(p.id);
              return InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => openWorkoutEditor(context, plan: p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      // A workout named after an exercise of yours shows
                      // that exercise's muscle group.
                      EmojiArt(workoutPicture(p.name, kind: WorkoutKind.strength, muscle: book.exact(p.name)?.muscle),
                          size: 40, backdrop: KColors.workout, fallback: Icons.fitness_center_rounded),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            Text('$when · ${training.exercisesOf(p.id).length} exercises',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                            Text(last == null ? 'Not done yet' : 'Last done ${agoLabel(today, last)}',
                                style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Start ${p.name}',
                        onPressed: () => openWorkout(context, plan: p, activityId: p.activityId),
                        icon: const Icon(Icons.play_circle_fill_rounded, color: KColors.workout, size: 34),
                      ),
                    ],
                  ),
                ),
              );
            }),
          for (final a in generic)
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => openWorkoutEditor(context, fromActivity: a),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    IconBubble(icon: Icons.add_rounded, color: k.inkMuted, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                          Text('${a.ruleText} · ${fmtMinutes(a.startMin)} · no exercises yet',
                              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                        ],
                      ),
                    ),
                    Text('Add', style: context.text.labelLarge?.copyWith(color: KColors.workout, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 10),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PillButton(
                label: 'New workout',
                icon: Icons.add_rounded,
                color: KColors.workout,
                onTap: () => openWorkoutEditor(context),
              ),
              PillButton(
                label: 'Training splits',
                icon: Icons.auto_awesome_rounded,
                color: KColors.workout,
                onTap: () => showSplitPicker(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

extension on ActivityRow {
  String get ruleText => repeat == RepeatKind.once ? 'Once' : daysLabel(daysMask);
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.sessions, required this.today});

  final List<SessionRow> sessions;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final training = TrainingScope.of(context);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The count moves under the title when they don't fit side by side.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 2,
              children: [
                Text('Recent workouts', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                if (training.finished.isNotEmpty)
                  Text('${training.finished.length} in total',
                      style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (sessions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Your finished workouts show up here, with every set and record.',
                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            ),
          for (final s in sessions)
            Builder(builder: (context) {
              final sum = training.summaryOf(s);
              return InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => showSessionDetail(context, s),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      // At least 44 square, and larger with large text.
                      Container(
                        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        decoration: BoxDecoration(
                          color: KColors.workout.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('${s.startedAt.day}', style: numberStyle(context, 17)),
                            Text(weekdayName(s.startedAt).substring(0, 3).toUpperCase(),
                                style: context.text.labelSmall?.copyWith(fontSize: 9, color: k.inkMuted)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            Text(
                              [
                                fmtDuration(sum.duration),
                                '${sum.setCount} sets',
                                if (sum.volume > 0) fmtVolume(sum.volume),
                              ].join(' · '),
                              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                            ),
                          ],
                        ),
                      ),
                      if (sum.records.isNotEmpty)
                        InfoChip('${sum.records.length} PR', icon: Icons.star_rounded, color: KColors.protein),
                      if (s.feel != null) ...[
                        const SizedBox(width: 6),
                        Icon(feelIcon(s.feel!), size: 20, color: k.inkMuted),
                      ],
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
