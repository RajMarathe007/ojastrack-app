import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/bits.dart';
import '../../../core/widgets/glass_card.dart';

/// Shown at night: a calm preview of tomorrow. (Sample content for now.)
class TomorrowCard extends StatelessWidget {
  const TomorrowCard({super.key, required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final tomorrow = now.add(const Duration(days: 1));
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.wb_twilight, color: k.glow, size: 20),
              const SizedBox(width: 8),
              Text('Tomorrow · ${weekdayName(tomorrow)}',
                  style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 14),
          const _Row(Icons.alarm_rounded, KColors.routine, 'Wake up', '6:00 AM'),
          const _Row(Icons.fitness_center_rounded, KColors.workout, 'Pull day · Back & biceps', '5:30 PM'),
          const _Row(Icons.restaurant_rounded, KColors.protein, 'Protein target', '140 g'),
          const _Row(Icons.water_drop_rounded, KColors.water, 'Water target', '3 L'),
          const SizedBox(height: 8),
          Text('Alarms are set. Lights out by 10:30 PM gets you 7.5 h of sleep.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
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
            Expanded(child: Text(label, style: context.text.bodyMedium)),
            Text(value, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
      );
}
