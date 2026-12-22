import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/body.dart';
import '../prep/prep_widgets.dart' show sectionLabel;
import '../progress/progress_charts.dart' show heroStyle;
import 'body_charts.dart';
import 'body_controller.dart';
import 'body_screen.dart';
import 'body_widgets.dart';
import 'weigh_in_sheet.dart';

/// Weight on the Progress tab: the trend weight, the weekly pace, the status
/// against your goal and a 30-day sparkline. Tap for the Body screen.
class BodyCard extends StatelessWidget {
  const BodyCard({super.key});

  @override
  Widget build(BuildContext context) {
    final body = BodyScope.maybeOf(context);
    if (body == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: body,
      builder: (context, _) {
        final k = context.k;
        final trend = body.trendKg;
        void open() => Navigator.push(context, BodyScreen.route());
        if (trend == null) {
          return GlassCard(
            padding: const EdgeInsets.all(16),
            onTap: open,
            child: Row(
              children: [
                const IconBubble(icon: Icons.monitor_weight_rounded, color: bodyColor, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Weight', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text('Weigh in to start your trend. It smooths out the daily ups and downs.',
                          style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PillButton(
                  label: 'Weigh in',
                  color: bodyColor,
                  filled: true,
                  onTap: () => showWeighInSheet(context),
                ),
              ],
            ),
          );
        }
        final today = body.today;
        final rate = body.weeklyRateKg;
        final status = body.status;
        final (icon, color) = paceLook(status, rate);
        return GlassCard(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          onTap: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: sectionLabel(context, 'WEIGHT · LAST 30 DAYS', maxLines: 1)),
                  Icon(Icons.chevron_right_rounded, color: k.inkMuted, size: 20),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Semantics(
                      label: 'Trend weight ${fmtKg(trend)}',
                      excludeSemantics: true,
                      // Shrinks rather than overflow with very large text.
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(trend.toStringAsFixed(1), style: heroStyle(context, 44)),
                            const SizedBox(width: 5),
                            Text('kg trend', style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(rate == null ? '–' : fmtKgChange(rate),
                          style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      Text('a week', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TrendSparkline(
                trend: body.trend,
                start: DateTime(today.year, today.month, today.day - 29),
                end: today,
                height: 54,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(icon, size: 18, color: color),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: status.title, style: TextStyle(color: k.ink, fontWeight: FontWeight.w800)),
                        TextSpan(text: ' · ${status.line}'),
                      ]),
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted, height: 1.35),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A small card for Today when a weigh-in is due: none yet today and you
/// usually weigh in, or a week has gone by (see [shouldNudgeWeighIn]).
/// Shows nothing otherwise. One tap opens the weigh-in sheet.
class WeighInNudgeCard extends StatelessWidget {
  const WeighInNudgeCard({super.key});

  @override
  Widget build(BuildContext context) {
    final body = BodyScope.maybeOf(context);
    if (body == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: body,
      builder: (context, _) {
        if (!body.shouldNudge) return const SizedBox.shrink();
        final k = context.k;
        final last = body.latest;
        final gap = last == null ? 0 : daysBetween(last.day, body.today);
        final usual = usualWeighInMinute(body.logs);
        final (title, text) = gap >= 7
            ? ('It’s been $gap days', 'One reading brings your trend up to date.')
            : (
                'No weigh-in yet today',
                usual == null
                    ? 'A quick reading keeps your trend fresh.'
                    : 'You usually weigh in around ${fmtMinutes((usual / 5).round() * 5)}.',
              );
        return Semantics(
          container: true,
          button: true,
          label: '$title. $text Weigh in.',
          excludeSemantics: true,
          onTap: () => showWeighInSheet(context),
          child: GlassCard(
            tint: bodyColor,
            padding: const EdgeInsets.all(14),
            onTap: () => showWeighInSheet(context),
            child: Row(
              children: [
                const IconBubble(icon: Icons.monitor_weight_rounded, color: bodyColor, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodySmall?.copyWith(color: k.inkMuted, height: 1.35)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PillButton(
                  label: 'Weigh in',
                  color: bodyColor,
                  filled: true,
                  onTap: () => showWeighInSheet(context),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
