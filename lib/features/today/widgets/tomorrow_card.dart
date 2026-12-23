import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/bits.dart';
import '../../../core/widgets/glass_card.dart';
import '../data/today_models.dart';

/// Shown at night: a calm preview of tomorrow from your plan.
class TomorrowCard extends StatelessWidget {
  const TomorrowCard({
    super.key,
    required this.now,
    required this.items,
    required this.wakeMin,
    required this.sleepMin,
    required this.proteinTargetG,
    required this.waterTargetMl,
  });

  final DateTime now;
  final List<TimelineItem> items;
  final int wakeMin;
  final int sleepMin;
  final int proteinTargetG;

  /// Includes the training bonus when tomorrow has a workout.
  final int waterTargetMl;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final tomorrow = now.add(const Duration(days: 1));
    final workouts = items.where((i) => i.category == KCategory.workout).toList();
    final first = items.firstOrNull;

    // Sleep you get if lights go out at bedtime (or now, if that is later).
    final nowMin = now.hour * 60 + now.minute;
    final plannedBed = sleepMin < 12 * 60 ? sleepMin + 1440 : sleepMin; // after midnight
    final bed = nowMin > 12 * 60 && nowMin > plannedBed ? nowMin : plannedBed;
    final sleepMins = (wakeMin - bed) % 1440;
    final sleepText = (sleepMins / 60).toStringAsFixed(sleepMins % 60 == 0 ? 0 : 1);

    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.wb_twilight, color: k.glow, size: 20),
              const SizedBox(width: 8),
              // The count moves under the title when they don't fit side by side.
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    Text('Tomorrow · ${weekdayName(tomorrow)}',
                        style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text('${items.length} planned',
                        style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _Row(Icons.alarm_rounded, KColors.routine,
              first == null ? 'Wake up' : first.title, fmtMinutes(first?.startMin ?? wakeMin)),
          if (workouts.isEmpty)
            const _Row(Icons.self_improvement_rounded, KColors.workout, 'Rest day', 'Recover')
          else
            for (final w in workouts)
              _Row(w.displayIcon, KColors.workout, w.title, fmtMinutes(w.startMin)),
          _Row(Icons.restaurant_rounded, KColors.protein, 'Protein target', '$proteinTargetG g'),
          _Row(Icons.water_drop_rounded, KColors.water, 'Water target', fmtLitres(waterTargetMl)),
          const SizedBox(height: 8),
          Text(
            'Lights out by ${fmtMinutes(bed)} gets you $sleepText h of sleep before ${fmtMinutes(wakeMin)}.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.color, this.label, this.value);

  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            IconBubble(icon: icon, color: color, size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label,
                  style: context.text.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            Text(value, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
      );
}
