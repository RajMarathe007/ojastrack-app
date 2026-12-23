import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../domain/health_stats.dart';

/// [metric]'s icon everywhere in the app.
IconData healthIcon(HealthMetric metric) => switch (metric) {
      HealthMetric.steps => Icons.directions_walk_rounded,
      HealthMetric.sleep => Icons.bedtime_rounded,
    };

/// [metric]'s accent for icons and card tints.
Color healthAccent(HealthMetric metric) => switch (metric) {
      HealthMetric.steps => KColors.success,
      HealthMetric.sleep => KColors.focus,
    };

/// [metric]'s colour for bars and charts, stepped for light and dark
/// surfaces. Checked with the data-viz palette validator: inside the
/// lightness band, above the chroma floor, apart from each other for
/// colour-blind readers and at 3:1 or more on the Living Sky, Aurora, AMOLED
/// and Paper surfaces (dusk, the one mid-tone sky, keeps its figures in
/// text beside the bars).
Color healthChartColor(BuildContext context, HealthMetric metric) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (metric) {
    HealthMetric.steps => dark ? const Color(0xFF1FB457) : const Color(0xFF15803D),
    HealthMetric.sleep => dark ? const Color(0xFF7F89FF) : const Color(0xFF4F46E5),
  };
}

/// An amount of [metric] in words: "8,240" steps, "7h 12m" of sleep.
String healthAmount(HealthMetric metric, num value) =>
    metric == HealthMetric.steps ? fmtInt(value.round()) : fmtMins(value.round());

/// "5-day streak", "1-night streak".
String streakText(HealthMetric metric, int days) => '$days-${metric.per} streak';

/// "12 days", "1 night".
String countText(HealthMetric metric, int n) => '$n ${metric.per}${n == 1 ? '' : 's'}';

/// A small caps label over a section or a figure.
Widget healthLabel(BuildContext context, String text) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.text.labelMedium?.copyWith(
        color: context.k.inkMuted,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.4,
      ),
    );
