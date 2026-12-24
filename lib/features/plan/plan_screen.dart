import 'package:flutter/services.dart';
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
import '../../domain/routines.dart' show itemsOfDay;
import '../../domain/schedule.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../masters/masters_controller.dart';
import '../masters/routines_screen.dart';
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';
import 'activity_editor.dart';
import 'starter_card.dart';
import 'week_loom.dart';

/// Your week at a glance, each day's plan, and every activity by its day rule.
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final ctrl = TodayScope.of(context);
    final clock = ClockScope.of(context);
    final profile = AppScope.watch(context).profile;
    if (profile == null) return const SizedBox.shrink();
    final top = MediaQuery.paddingOf(context).top;

    return ValueListenableBuilder(
      valueListenable: clock.minutes,
      builder: (context, now, _) => ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          final today = dayOf(now);
          final days = [for (var i = 0; i < 7; i++) today.add(Duration(days: i))];
          final plans = [for (final d in days) ctrl.planOn(d)];
          final empty = ctrl.loaded && !ctrl.hasActivities;

          final children = <Widget>[
            _Header(plans: plans, days: days, count: ctrl.activities.length),
            if (empty)
              const StarterRoutineCard()
            else ...[
              WeekLoom(
                days: days,
                plans: plans,
                selected: _selected,
                now: now,
                wakeMin: profile.wakeMin,
                sleepMin: profile.sleepMin,
                onSelect: (i) {
                  HapticFeedback.selectionClick();
                  setState(() => _selected = i);
                },
              ),
              _DayAgenda(day: days[_selected], plan: plans[_selected], now: now),
              _Routines(activities: ctrl.activities, today: today),
            ],
          ];

          return ListView(
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            padding: EdgeInsets.fromLTRB(20, top + 12, 20, 120),
            children: [
              for (final (i, c) in children.indexed)
                Padding(
                  padding: EdgeInsets.only(bottom: i == 0 ? 20 : 16),
                  child: StaggeredEntrance(index: i, child: c),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.plans, required this.days, required this.count});

  final List<List<PlannedItem>> plans;
  final List<DateTime> days;
  final int count;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final minutes = [for (final p in plans) p.fold(0, (s, i) => s + i.activity.durationMin)];
    final total = minutes.fold(0, (a, b) => a + b);
    String insight;
    if (count == 0) {
      insight = 'Nothing planned yet';
    } else {
      var busiest = 0, lightest = 0;
      for (var i = 1; i < 7; i++) {
        if (minutes[i] > minutes[busiest]) busiest = i;
        if (minutes[i] < minutes[lightest]) lightest = i;
      }
      insight = '${fmtMins(total)} planned this week · busiest ${weekdayName(days[busiest])}';
      if (minutes[lightest] < minutes[busiest]) {
        insight += ', lightest ${weekdayName(days[lightest])}';
      }
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Plan', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                count == 0 ? insight : '$count activities · $insight',
                style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        // Routines live in Masters; the Plan tab is where they are used.
        if (MastersScope.maybeOf(context) != null) ...[
          Tooltip(
            message: 'Routines',
            // The icon already says it to screen readers.
            excludeFromSemantics: true,
            child: Material(
              color: KColors.routine.withValues(alpha: 0.2),
              shape: const CircleBorder(),
              elevation: 0,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.of(context).push(RoutinesScreen.route()),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Icon(Icons.view_day_rounded, color: k.ink, semanticLabel: 'Routines'),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Material(
          color: KColors.focus,
          shape: const CircleBorder(),
          elevation: 0,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => showActivityEditor(context),
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(Icons.add_rounded, color: Colors.white, semanticLabel: 'New activity'),
            ),
          ),
        ),
      ],
    );
  }
}

/// The selected day's plan, in time order.
class _DayAgenda extends StatelessWidget {
  const _DayAgenda({required this.day, required this.plan, required this.now});

  final DateTime day;
  final List<PlannedItem> plan;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final ctrl = TodayScope.of(context);
    final diff = day.difference(dayOf(now)).inDays;
    final title = switch (diff) {
      0 => 'Today',
      1 => 'Tomorrow',
      _ => weekdayName(day),
    };
    final minutes = plan.fold(0, (s, p) => s + p.activity.durationMin);
    final nowMin = now.hour * 60 + now.minute;

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Text(fmtShortDate(day), style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
              const Spacer(),
              Text(plan.isEmpty ? 'Free day' : '${plan.length} · ${fmtMins(minutes)}',
                  style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
            ],
          ),
          const SizedBox(height: 10),
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(
              key: ValueKey(dateKey(day)),
              children: [
                if (plan.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text('Nothing planned. Enjoy the space, or add something.',
                        style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                  ),
                for (final p in plan)
                  _AgendaRow(
                    item: p,
                    status: diff == 0 ? TodayController.statusOf(p, nowMin) : null,
                    onTap: () => showActivityEditor(context, activity: ctrl.activityById(p.activity.id)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PillButton(
                label: diff == 0 ? 'Add to today' : 'Add to $title',
                icon: Icons.add_rounded,
                color: KColors.focus,
                onTap: () => showActivityEditor(context, onDay: day),
              ),
              if (plan.isNotEmpty && MastersScope.maybeOf(context) != null)
                PillButton(
                  label: 'Save as routine',
                  icon: Icons.bookmark_add_rounded,
                  color: KColors.routine,
                  onTap: () => saveDayAsRoutine(context, day, itemsOfDay(plan)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AgendaRow extends StatelessWidget {
  const _AgendaRow({required this.item, required this.status, required this.onTap});

  final PlannedItem item;

  /// Only for today.
  final ItemStatus? status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final a = item.activity;
    final color = a.category.color;
    final done = status == ItemStatus.done;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        child: Row(
          children: [
            SizedBox(
              width: 64,
              child: Text(fmtMinutes(item.startMin),
                  style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w600)),
            ),
            EmojiArt(activityPicture(a.title, a.category, iconKey: a.iconKey),
                size: 34, backdrop: color, fallback: activityIcons[a.iconKey] ?? a.category.icon),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: done ? k.inkMuted : k.ink,
                      decoration: done ? TextDecoration.lineThrough : null,
                      decorationColor: k.inkMuted,
                    ),
                  ),
                  Text('${fmtMins(a.durationMin)} · ${a.ruleLabel}',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
            switch (status) {
              ItemStatus.done => const Icon(Icons.check_circle_rounded, color: KColors.success, size: 20),
              ItemStatus.missed => const Icon(Icons.error_outline_rounded, color: KColors.danger, size: 20),
              ItemStatus.now => PulsingDot(color: color, size: 8),
              _ => Icon(Icons.chevron_right_rounded, color: k.inkMuted),
            },
          ],
        ),
      ),
    );
  }
}

/// Every activity, grouped by how it repeats.
class _Routines extends StatelessWidget {
  const _Routines({required this.activities, required this.today});

  final List<ActivityRow> activities;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final active = activities.where((a) => a.active).toList();
    final todayKey = dateKey(today);
    final groups = <(String, IconData, List<ActivityRow>)>[
      ('Every day', Icons.all_inclusive_rounded,
          active.where((a) => a.repeat == RepeatKind.days && a.daysMask == DayMask.everyDay).toList()),
      ('Weekdays', Icons.work_outline_rounded,
          active.where((a) => a.repeat == RepeatKind.days && a.daysMask == DayMask.weekdays).toList()),
      ('Weekends', Icons.weekend_outlined,
          active.where((a) => a.repeat == RepeatKind.days && a.daysMask == DayMask.weekends).toList()),
      (
        'Custom days',
        Icons.tune_rounded,
        active
            .where((a) =>
                a.repeat == RepeatKind.days &&
                a.daysMask != DayMask.everyDay &&
                a.daysMask != DayMask.weekdays &&
                a.daysMask != DayMask.weekends)
            .toList()
      ),
      (
        'One-time',
        Icons.event_outlined,
        active.where((a) => a.repeat == RepeatKind.once && a.onceDay!.compareTo(todayKey) >= 0).toList()
          ..sort((a, b) => '${a.onceDay}${a.startMin}'.compareTo('${b.onceDay}${b.startMin}'))
      ),
      ('Paused', Icons.pause_circle_outline_rounded, activities.where((a) => !a.active).toList()),
    ];

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Not "Routines": that is the day templates the round button opens.
          Text('How your activities repeat', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          Text('Tap any activity to change its time, days or details',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          for (final (label, icon, list) in groups)
            if (list.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 4),
                child: Row(
                  children: [
                    Icon(icon, size: 16, color: k.inkMuted),
                    const SizedBox(width: 6),
                    Text(label.toUpperCase(),
                        style: context.text.labelMedium?.copyWith(
                            color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                    const SizedBox(width: 6),
                    Text('${list.length}', style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              for (final a in list) _RoutineRow(activity: a),
            ],
        ],
      ),
    );
  }
}

class _RoutineRow extends StatelessWidget {
  const _RoutineRow({required this.activity});

  final ActivityRow activity;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final a = activity;
    final color = a.category.color;
    return Opacity(
      opacity: a.active ? 1 : 0.55,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showActivityEditor(context, activity: a),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: Row(
            children: [
              EmojiArt(activityPicture(a.title, a.category, iconKey: a.iconKey),
                  size: 38, backdrop: color, fallback: activityIcons[a.iconKey] ?? a.category.icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                    Text(
                      '${fmtMinutes(a.startMin)} · ${fmtMins(a.durationMin)}',
                      style: numberStyle(context, 12, weight: FontWeight.w500, color: k.inkMuted),
                    ),
                  ],
                ),
              ),
              if (a.repeat == RepeatKind.once)
                Text(fmtShortDate(parseDateKey(a.onceDay!)),
                    style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700))
              else
                DayDots(mask: a.daysMask, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// Seven tiny day letters, lit for the days an activity happens.
class DayDots extends StatelessWidget {
  const DayDots({super.key, required this.mask, required this.color});

  final int mask;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var d = 1; d <= 7; d++)
            Container(
              width: 17,
              height: 17,
              margin: const EdgeInsets.only(left: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: DayMask.has(mask, d) ? color.withValues(alpha: 0.85) : context.k.track,
              ),
              child: Text(
                DayMask.letters[d - 1],
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: DayMask.has(mask, d) ? Colors.white : context.k.inkMuted,
                ),
              ),
            ),
        ],
      );
}
