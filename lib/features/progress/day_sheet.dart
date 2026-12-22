import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../domain/progress.dart';
import 'progress_charts.dart';

/// How long ago [day] was, from [today]: "Yesterday", "3 days ago",
/// "Last week", "5 weeks ago", "4 months ago".
String daysAgo(DateTime day, DateTime today) {
  // Hours, rounded to whole days, so a clock change doesn't shift it.
  final hours = DateTime(today.year, today.month, today.day)
      .difference(DateTime(day.year, day.month, day.day))
      .inHours;
  final n = (hours + 12) ~/ 24;
  if (n <= 0) return 'Today';
  if (n == 1) return 'Yesterday';
  if (n < 7) return '$n days ago';
  if (n < 14) return 'Last week';
  if (n < 60) return '${n ~/ 7} weeks ago';
  return '${n ~/ 30} months ago';
}

/// One day in full: its Day Score and how each area went.
Future<void> showDaySheet(BuildContext context, DayRecord r) => showGlassSheet<void>(
      context,
      builder: (_) => _DaySheet(record: r),
    );

class _DaySheet extends StatelessWidget {
  const _DaySheet({required this.record});

  final DayRecord record;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final r = record;
    final fill = heatColor(context, r);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.isToday ? 'Today so far' : daysAgo(r.day, ClockScope.of(context).now),
                        style: context.text.labelLarge?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
                    Text(fmtShortDate(r.day), style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(18)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${r.score}', style: heroStyle(context, 26, color: scoreBin(r.score) == 0 ? k.ink : inkOn(fill))),
                    Text('score',
                        style: context.text.labelSmall?.copyWith(
                            color: scoreBin(r.score) == 0 ? k.inkMuted : inkOn(fill), fontSize: 10)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _row(
            context,
            Area.activities,
            r.planned == 0 ? 'Nothing planned' : '${r.done} of ${r.planned} done',
            r.planned == 0 ? null : r.done / r.planned,
            note: r.missedTitles.isEmpty ? null : '${r.isToday ? 'Not done yet' : 'Missed'}: ${r.missedTitles.join(', ')}',
          ),
          _row(context, Area.water, '${litres(r.waterMl.toDouble())} of ${fmtLitres(r.waterTargetMl)}',
              r.waterMl / r.waterTargetMl),
          _row(
            context,
            Area.protein,
            !r.proteinTracked ? 'Not tracked yet' : (r.mealsLogged ? '${r.proteinG} of ${r.proteinTargetG} g' : 'No meals logged'),
            r.proteinTracked ? r.proteinG / r.proteinTargetG : null,
          ),
          _row(
            context,
            Area.study,
            r.counts(Area.study) ? '${fmtMins(r.studyMin)} of ${fmtMins(r.studyTargetMin)}' : 'No study planned',
            r.counts(Area.study) && r.studyTargetMin > 0 ? r.studyMin / r.studyTargetMin : null,
          ),
          _row(
            context,
            Area.workout,
            r.trained ? 'Done' : (r.workoutPlanned ? (r.isToday ? 'Still to do' : 'Planned, not done') : 'Rest day'),
            r.counts(Area.workout) ? (r.trained ? 1 : 0) : null,
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Area a, String figure, double? frac, {String? note}) {
    final k = context.k;
    final r = record;
    final applies = r.counts(a);
    final hit = applies && r.hit(a);
    final color = areaColor(context, a);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(areaIcon(a), size: 18, color: applies ? color : k.inkMuted),
              const SizedBox(width: 8),
              Text(a.label, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(figure, style: context.text.bodyMedium?.copyWith(color: applies ? k.ink : k.inkMuted)),
              if (hit) ...[
                const SizedBox(width: 6),
                Icon(Icons.check_circle_rounded, size: 16, color: k.ink),
              ],
            ],
          ),
          if (frac != null) ...[
            const SizedBox(height: 6),
            Meter(value: frac, color: color, height: 6),
          ],
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(note, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ],
        ],
      ),
    );
  }
}
