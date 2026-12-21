import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/schedule.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';
import 'activity_editor.dart';

/// Shown while the schedule is empty: offers a routine built from your
/// wake-up time, bedtime and activity level, or a blank start.
class StarterRoutineCard extends StatelessWidget {
  const StarterRoutineCard({super.key});

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final profile = AppScope.watch(context).profile;
    if (profile == null) return const SizedBox.shrink();
    final routine = starterRoutine(
      wakeMin: profile.wakeMin,
      sleepMin: profile.sleepMin,
      activity: profile.activityLevel,
    );
    final workoutDays = routine
        .where((a) => a.category.value == KCategory.workout)
        .fold(0, (n, a) => n + DayMask.weekdaysIn(a.daysMask.value).length);

    return GlassCard(
      tint: k.glow,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBubble(icon: Icons.auto_awesome_rounded, color: k.glow, size: 46),
              const SizedBox(width: 14),
              Expanded(
                child: Text('Build your rhythm',
                    style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Start with a routine shaped around your ${fmtMinutes(profile.wakeMin)} wake-up and '
            '${fmtMinutes(profile.sleepMin)} bedtime, with $workoutDays workouts a week to match '
            'your activity level. Change anything later.',
            style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in routine)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: a.category.value.color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(activityIcons[a.iconKey.value] ?? a.category.value.icon,
                          size: 14, color: a.category.value.color),
                      const SizedBox(width: 5),
                      Text('${a.title.value} · ${fmtMinutes(a.startMin.value)}',
                          style: context.text.labelMedium),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: PillButton(
                  label: 'Use this routine',
                  icon: Icons.check_rounded,
                  color: k.glow,
                  filled: true,
                  onTap: () async {
                    HapticFeedback.mediumImpact();
                    await TodayScope.of(context).addStarterRoutine(
                      wakeMin: profile.wakeMin,
                      sleepMin: profile.sleepMin,
                      activity: profile.activityLevel,
                    );
                    if (context.mounted) {
                      showKSnack(context, '${routine.length} activities added. Tap any to adjust.',
                          icon: Icons.auto_awesome_rounded);
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PillButton(
                  label: 'Start blank',
                  icon: Icons.add_rounded,
                  color: k.glow,
                  onTap: () => showActivityEditor(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
