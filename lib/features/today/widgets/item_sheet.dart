import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/art/emoji_art.dart';
import '../../../core/art/pictures.dart';
import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/time/ojas_clock.dart';
import '../../../core/widgets/bits.dart';
import '../../../core/widgets/glass_sheet.dart';
import '../../../domain/schedule.dart';
import '../../../domain/schedule_types.dart';
import '../../plan/activity_editor.dart';
import '../../train/session_screen.dart';
import '../../train/training_controller.dart';
import '../data/today_controller.dart';
import '../data/today_models.dart';

/// Marks today's item done or missed, and moves it to another time or day.
Future<void> showItemSheet(BuildContext context, ItemView view) => showGlassSheet<void>(
      context,
      tint: view.item.category.color,
      builder: (_) => _ItemSheet(view: view),
    );

/// Moves [item] to the next free slot today, with Undo.
void moveToFreeSlot(BuildContext context, TimelineItem item) {
  final ctrl = TodayScope.of(context);
  final clock = ClockScope.of(context);
  final nowMin = clock.now.hour * 60 + clock.now.minute;
  final slot = ctrl.findFreeSlot(nowMin, item.durationMin, excludeId: item.id);
  if (slot == null) {
    showKSnack(context, 'No free slot left today. Try tomorrow.', icon: Icons.event_busy_rounded);
    return;
  }
  final before = ctrl.outcomeToday(item.id);
  HapticFeedback.mediumImpact();
  ctrl.reschedule(item, slot);
  showKSnack(
    context,
    'Moved "${item.title}" to ${fmtMinutes(slot)}',
    icon: Icons.update_rounded,
    onAction: () => ctrl.restoreOutcome(item.id, before),
  );
}

class _ItemSheet extends StatelessWidget {
  const _ItemSheet({required this.view});

  final ItemView view;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final ctrl = TodayScope.of(context);
    final clock = ClockScope.of(context);
    final item = view.item;
    final status = view.status;
    final color = item.category.color;
    final activity = ctrl.activityById(item.id);
    final now = clock.now;
    final nowMin = now.hour * 60 + now.minute;
    final slot = ctrl.findFreeSlot(nowMin, item.durationMin, excludeId: item.id);
    final tomorrow = dayOf(now).add(const Duration(days: 1));
    final hasOutcome = ctrl.outcomeToday(item.id) != null;

    void done(String message, {IconData icon = Icons.check_circle_rounded, VoidCallback? undo}) {
      showKSnack(context, message, icon: icon, onAction: undo);
      Navigator.pop(context);
    }

    Future<void> moveTo(DateTime day, int startMin) async {
      await ctrl.moveToDay(item, day, startMin);
      if (!context.mounted) return;
      final when = day == tomorrow ? 'tomorrow' : fmtShortDate(day);
      done('Moved "${item.title}" to $when, ${fmtMinutes(startMin)}', icon: Icons.event_repeat_rounded);
    }

    final before = ctrl.outcomeToday(item.id);
    void undo() => ctrl.restoreOutcome(item.id, before);

    final statusLabel = switch (status) {
      ItemStatus.done => ('Done', KColors.success),
      ItemStatus.now => ('Happening now', color),
      ItemStatus.missed => ('Missed', KColors.danger),
      ItemStatus.upcoming => ('Upcoming', k.inkMuted),
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 16),
          Row(
            children: [
              EmojiArt(activityPicture(item.title, item.category, iconKey: item.iconKey), size: 52, backdrop: color, fallback: item.displayIcon),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                      [
                        '${fmtMinutes(item.startMin)} – ${fmtMinutes(item.endMin)}',
                        if (activity != null) activity.ruleLabel,
                      ].join(' · '),
                      style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: statusLabel.$2.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(statusLabel.$1,
                    style: context.text.labelMedium
                        ?.copyWith(color: statusLabel.$2, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          if (item.subtitle != null) ...[
            const SizedBox(height: 10),
            Text(item.subtitle!, style: context.text.bodyMedium),
          ],
          if (item.movedFrom != null) ...[
            const SizedBox(height: 6),
            Text('Moved from ${fmtMinutes(item.movedFrom!)} today',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ],
          if (item.category == KCategory.workout && status != ItemStatus.done) ...[
            const SizedBox(height: 18),
            Builder(builder: (context) {
              final training = TrainingScope.of(context);
              final plan = training.planForActivity(item.id);
              final live = training.active;
              return _BigAction(
                icon: Icons.play_arrow_rounded,
                label: live != null
                    ? 'Resume ${live.title}'
                    : plan == null
                        ? 'Start workout'
                        : 'Start ${plan.name} · ${training.exercisesOf(plan.id).length} exercises',
                color: KColors.workout,
                filled: true,
                onTap: () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  openWorkout(nav.context, activityId: item.id);
                },
              );
            }),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _BigAction(
                  icon: status == ItemStatus.done ? Icons.undo_rounded : Icons.check_rounded,
                  label: status == ItemStatus.done ? 'Not done' : 'Done',
                  color: KColors.success,
                  filled: status != ItemStatus.done,
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    ctrl.toggleDone(item);
                    done(status == ItemStatus.done ? 'Marked as not done' : '"${item.title}" done',
                        undo: undo);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _BigAction(
                  icon: Icons.close_rounded,
                  label: 'Missed',
                  color: KColors.danger,
                  onTap: status == ItemStatus.missed && before?.status == OccurrenceStatus.missed
                      ? null
                      : () {
                          ctrl.markMissed(item);
                          done('Marked as missed', icon: Icons.do_not_disturb_on_rounded, undo: undo);
                        },
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text('MOVE',
              style: context.text.labelMedium
                  ?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
          const SizedBox(height: 6),
          if (slot != null)
            _ActionRow(
              icon: Icons.auto_awesome_rounded,
              color: color,
              title: 'Next free slot',
              trailing: fmtMinutes(slot),
              onTap: () {
                moveToFreeSlot(context, item);
                Navigator.pop(context);
              },
            ),
          _ActionRow(
            icon: Icons.schedule_rounded,
            color: color,
            title: 'Pick a time today',
            onTap: () async {
              final t = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: item.startMin ~/ 60, minute: item.startMin % 60),
              );
              if (t == null) return;
              final m = t.hour * 60 + t.minute;
              await ctrl.reschedule(item, m);
              if (context.mounted) done('Moved to ${fmtMinutes(m)}', icon: Icons.update_rounded, undo: undo);
            },
          ),
          _ActionRow(
            icon: Icons.wb_twilight,
            color: color,
            title: 'Tomorrow',
            trailing: fmtMinutes(activity?.startMin ?? item.startMin),
            onTap: () => moveTo(tomorrow, activity?.startMin ?? item.startMin),
          ),
          _ActionRow(
            icon: Icons.event_rounded,
            color: color,
            title: 'Pick a day',
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: tomorrow,
                firstDate: tomorrow,
                lastDate: tomorrow.add(const Duration(days: 365)),
              );
              if (d != null) await moveTo(dayOf(d), activity?.startMin ?? item.startMin);
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (hasOutcome)
                TextButton.icon(
                  onPressed: () {
                    ctrl.resetToday(item);
                    done('Back to the plan', icon: Icons.restart_alt_rounded, undo: undo);
                  },
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Reset today'),
                ),
              const Spacer(),
              if (activity != null)
                TextButton.icon(
                  onPressed: () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    showActivityEditor(nav.context, activity: activity);
                  },
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: const Text('Edit activity'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BigAction extends StatelessWidget {
  const _BigAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = filled ? Colors.white : context.k.ink;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: Material(
        color: filled ? color : color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: filled ? Colors.white : color, size: 20),
                const SizedBox(width: 8),
                Text(label,
                    style: context.text.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          child: Row(
            children: [
              IconBubble(icon: icon, color: color, size: 34),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: context.text.titleSmall)),
              if (trailing != null)
                Text(trailing!,
                    style: context.text.labelLarge
                        ?.copyWith(color: context.k.inkMuted, fontWeight: FontWeight.w700)),
              Icon(Icons.chevron_right_rounded, color: context.k.inkMuted),
            ],
          ),
        ),
      );
}
