import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/schedule_types.dart';
import '../../domain/water_sizes.dart';
import '../alerts/reminder_sheet.dart';
import '../body/weigh_in_sheet.dart';
import '../masters/masters_controller.dart';
import '../meals/meal_controller.dart';
import '../meals/meal_sheets.dart';
import '../plan/activity_editor.dart';
import '../prep/focus_screen.dart';
import '../prep/prep_controller.dart';
import '../today/data/today_controller.dart';
import '../train/session_screen.dart';
import '../train/training_controller.dart';
import '../voice/voice_sheet.dart' show showVoiceSheet;
import '../water/water_controller.dart';
import '../water/water_sheets.dart';

/// The round gradient (+) button next to the navigation bar.
class QuickAddButton extends StatefulWidget {
  const QuickAddButton({super.key});

  @override
  State<QuickAddButton> createState() => _QuickAddButtonState();
}

class _QuickAddButtonState extends State<QuickAddButton> {
  bool _open = false;

  Future<void> _openSheet() async {
    HapticFeedback.mediumImpact();
    setState(() => _open = true);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      // Tall enough for every tile on a phone; scrolls on a small screen.
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: const SingleChildScrollView(child: _QuickAddSheet()),
      ),
    );
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: KColors.routine.withValues(alpha: 0.45),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [KColors.routine, KColors.water],
              ),
            ),
            child: InkWell(
              onTap: _openSheet,
              child: SizedBox.square(
                dimension: 62,
                child: AnimatedRotation(
                  turns: _open ? 0.125 : 0,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutBack,
                  child: const Icon(Icons.add_rounded, color: Colors.white, size: 32,
                      semanticLabel: 'Quick add'),
                ),
              ),
            ),
          ),
        ),
      );
}

class _QuickAddSheet extends StatelessWidget {
  const _QuickAddSheet();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final ctrl = TodayScope.of(context);

    final training = TrainingScope.of(context);
    final live = training.active;
    final todayWorkout = [
      for (final p in ctrl.planOn(ctrl.day))
        if (p.activity.category == KCategory.workout && !p.isDone) p,
    ].firstOrNull;
    final todayPlan = todayWorkout == null ? null : training.planForActivity(todayWorkout.activity.id);
    final workoutHint = live != null
        ? 'Resume ${live.title}'
        : todayPlan != null
            ? '${todayPlan.name} is ready'
            : todayWorkout != null
                ? todayWorkout.activity.title
                : 'Pick a workout';

    final prep = PrepScope.of(context);
    final due = prep.dueLessons;
    final focusHint = prep.live != null
        ? 'Back to your block'
        : prep.nextUp == null
            ? 'Study with a timer'
            : prep.nextUp!.title;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.paddingOf(context).bottom),
      child: GlassCard(
        radius: 28,
        blur: 28,
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text('Quick add', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text('Log anything in one tap',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            const SizedBox(height: 16),
            Text('Water', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
            const SizedBox(height: 8),
            Row(
              children: [
                // Your water sizes first, then the amounts you log most.
                for (final ml in (MastersScope.maybeOf(context)?.waterSizes ?? WaterSizeBook.builtIn)
                    .quickAmounts(WaterScope.of(context).quickAmounts))

                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      // Shrinks to fit its share of the row when the text is
                      // large, as on Today's water card.
                      child: PillButton(
                        label: '+$ml',
                        color: KColors.water,
                        fit: true,
                        onTap: () async {
                          HapticFeedback.lightImpact();
                          final nav = Navigator.of(context);
                          final id = await ctrl.addWater(ml);
                          if (!context.mounted) return;
                          showKSnack(context, '${fmtMl(ml)} of water logged',
                              icon: Icons.water_drop_rounded, onAction: () => ctrl.removeWater(id));
                          nav.pop();
                        },
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: IconButton.filledTonal(
                    tooltip: 'Other amount or time',
                    onPressed: () {
                      final nav = Navigator.of(context);
                      nav.pop();
                      showWaterEntrySheet(nav.context);
                    },
                    icon: const Icon(Icons.tune_rounded, color: KColors.water),
                  ),
                ),
              ],
            ),
            ..._usualMeals(context),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _Tile(Icons.restaurant_rounded, 'Log a meal', 'Type what you ate', KColors.protein, () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    showMealEntrySheet(nav.context);
                  }),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Tile(Icons.event_available_rounded, 'Add activity', 'Daily, weekdays, custom',
                      KColors.routine, () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    showActivityEditor(nav.context);
                  }),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _Tile(Icons.fitness_center_rounded, live != null ? 'Workout live' : 'Start workout',
                      workoutHint, KColors.workout, () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    openWorkout(nav.context, activityId: todayWorkout?.activity.id);
                  }),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Tile(Icons.alarm_add_rounded, 'Remind me', 'One-off, with an alert', KColors.focus, () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    showReminderSheet(nav.context);
                  }),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _Tile(Icons.timer_rounded, prep.live != null ? 'Focus live' : 'Start focus', focusHint,
                      KColors.study, () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    openFocus(nav.context);
                  }),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: due.isNotEmpty && ctrl.openRevision != null
                      ? _Tile(Icons.replay_rounded, 'Revise', '${due.length} due · ~${fmtMins(prep.revisionMinutes(due))}',
                          KColors.study, () {
                          final nav = Navigator.of(context);
                          nav.pop();
                          ctrl.openRevision!(nav.context);
                        })
                      : _Tile(Icons.more_time_rounded, 'Log study', 'Time away from the timer', KColors.study, () {
                          final nav = Navigator.of(context);
                          nav.pop();
                          showLogStudySheet(nav.context);
                        }),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _Tile(Icons.monitor_weight_rounded, 'Weigh in', 'Trend and progress photos',
                      KColors.progress, () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    showWeighInSheet(nav.context);
                  }),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Tile(Icons.mic_rounded, 'Say it', 'Log by voice', KColors.routine, () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    showVoiceSheet(nav.context);
                  }),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Your usual meals for this time of day, one tap each.
List<Widget> _usualMeals(BuildContext context) {
  final slot = TodayScope.of(context).guessSlotNow();
  final usual = MealScope.of(context).suggestions(slot: slot, count: 2);
  if (usual.isEmpty) return const [];
  return [
    const SizedBox(height: 16),
    Text('Your usual ${slot.toLowerCase()}', style: context.text.labelLarge?.copyWith(color: context.k.inkMuted)),
    const SizedBox(height: 8),
    Row(
      children: [
        for (final (i, m) in usual.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: GlassCard(
              radius: 16,
              blur: 0,
              tint: KColors.protein,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              onTap: () async {
                final nav = Navigator.of(context);
                await quickLogMeal(context, m.values);
                nav.pop();
              },
              child: Row(
                children: [
                  Expanded(
                    child: Text(m.values.description,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                  ),
                  const SizedBox(width: 6),
                  Text('+${m.values.proteinG} g',
                      style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800, color: KColors.protein)),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  ];
}

class _Tile extends StatelessWidget {
  const _Tile(this.icon, this.title, this.subtitle, this.color, this.onTap);

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GlassCard(
        tint: color,
        radius: 20,
        blur: 0,
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(icon: icon, color: color, size: 40),
            const SizedBox(height: 12),
            Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            Text(subtitle,
                style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ],
        ),
      );
}
