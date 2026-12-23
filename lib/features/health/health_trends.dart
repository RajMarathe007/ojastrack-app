import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../domain/health_stats.dart';
import '../../domain/schedule_types.dart';
import '../profile/profile_inputs.dart' show PillChoice;
import '../progress/progress_charts.dart' show RefKey, TrendAxis, TrendBars, dayMonth, heroStyle, shortDay;
import 'health_cards.dart' show SleepWindowBar;
import 'health_look.dart';
import 'health_screen.dart';
import 'health_service.dart';

/// Steps on Progress: a bar a day for the last [days] days against the
/// goal, the average, the streak and the best day.
class StepsTrend extends StatelessWidget {
  const StepsTrend({super.key, this.days = 7});

  /// 7 or 30.
  final int days;

  @override
  Widget build(BuildContext context) => HealthTrendCard(metric: HealthMetric.steps, days: days);
}

/// Sleep on Progress: a bar a night for the last [days] nights against the
/// goal, the average, the streak and how steady bedtimes are.
class SleepTrend extends StatelessWidget {
  const SleepTrend({super.key, this.days = 7});

  /// 7 or 30.
  final int days;

  @override
  Widget build(BuildContext context) => HealthTrendCard(metric: HealthMetric.sleep, days: days);
}

/// Steps and sleep, one card each, for Progress while Samsung Health is on.
class HealthProgressSection extends StatelessWidget {
  const HealthProgressSection({super.key, this.days = 30});

  /// 7 or 30.
  final int days;

  /// Whether Progress has Samsung Health to show: it's on and something has
  /// been read. Rebuilds the caller when that changes.
  static bool shows(BuildContext context) {
    final h = HealthScope.maybeWatch(context);
    return h != null && h.on && h.rows.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepsTrend(days: days),
          const SizedBox(height: 14),
          SleepTrend(days: days),
        ],
      );
}

/// A [HealthTrend] on a glass card.
class HealthTrendCard extends StatelessWidget {
  const HealthTrendCard({super.key, required this.metric, this.days = 7});

  final HealthMetric metric;
  final int days;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: HealthTrend(metric: metric, days: days),
      );
}

/// [metric] over the last [days] whole days (steps up to yesterday, sleep up
/// to last night): the average, a bar a day against the dashed goal, then
/// the streak, the days at the goal, the other average (7 or 30 days) and,
/// for steps, the best day and today so far; for sleep, the usual bedtime
/// and how steady it is, the usual wake-up and the longest night.
class HealthTrend extends StatelessWidget {
  const HealthTrend({super.key, required this.metric, required this.days});

  final HealthMetric metric;
  final int days;

  @override
  Widget build(BuildContext context) {
    final h = HealthScope.watch(context);
    final k = context.k;
    final steps = metric == HealthMetric.steps;
    final all = h.days;
    final today = h.today;
    final last = lastFullDay(metric, today);
    final dates = [for (var i = days - 1; i >= 0; i--) DateTime(last.year, last.month, last.day - i)];
    final byDay = healthByDay(all);
    final values = [for (final d in dates) byDay[dateKey(d)]?.valueOf(metric)?.toDouble()];
    final goal = h.goalOf(metric);
    String amount(num v) => healthAmount(metric, v);
    final goalText = 'Goal ${amount(goal)}';

    final average = healthAverage(all, metric, today, days);
    final otherDays = days == 7 ? 30 : 7;
    final other = healthAverage(all, metric, today, otherDays);
    final streak = h.streakOf(metric);
    final met = healthGoalDays(all, metric, goal, from: dates.first, to: dates.last);
    final best = healthBest(all, metric, from: dates.first, to: dates.last);
    final nothing = values.every((v) => v == null);
    final unit = steps ? 'days' : 'nights';

    final first = [
      _Figure(
        'Streak',
        streak.current > 0 ? countText(metric, streak.current) : 'None now',
        streak.best > streak.current ? 'Best ${countText(metric, streak.best)}' : null,
      ),
      _Figure('At goal', '${met.met} of ${met.read}', '$unit read'),
      _Figure('$otherDays-${steps ? 'day' : 'night'} average', other == null ? '–' : amount(other.value), null),
    ];
    final List<_Figure> second;
    if (steps) {
      final total = values.whereType<double>().fold<double>(0, (s, v) => s + v);
      final now = h.dayOn(today)?.steps;
      second = [
        _Figure('Best day', best == null ? '–' : amount(best.steps!), best == null ? null : shortDay(best.day)),
        _Figure('Total', amount(total), 'in $days days'),
        _Figure('Today so far', now == null ? '–' : amount(now), now == null ? null : '${(now / goal * 100).round()}% of goal'),
      ];
    } else {
      final rhythm = sleepRhythm(all, today, days);
      second = [
        _Figure(
          'Bedtime',
          rhythm == null ? '–' : fmtMinutes(rhythm.bedMin),
          // A no-break space keeps "±33 min" together when the note wraps.
          rhythm == null ? 'After 3 nights' : '${rhythm.steadiness.label}, ±${rhythm.spreadMin}\u00A0min',
        ),
        _Figure('Wake-up', rhythm == null ? '–' : fmtMinutes(rhythm.wakeMin), rhythm == null ? null : 'On average'),
        _Figure('Longest', best == null ? '–' : amount(best.sleepMin!), best == null ? null : shortDay(best.day)),
      ];
    }

    Widget row(List<_Figure> figures) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, f) in figures.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: f),
            ],
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(healthIcon(metric), size: 18, color: healthAccent(metric)),
            const SizedBox(width: 8),
            Expanded(child: healthLabel(context, '${metric.label.toUpperCase()} · LAST $days ${unit.toUpperCase()}')),
            const SizedBox(width: 8),
            Text('Tap a bar', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: average == null ? '–' : amount(average.value), style: heroStyle(context, 32)),
                  TextSpan(
                    text: steps ? '  a day' : '  a night',
                    style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            Padding(padding: const EdgeInsets.only(bottom: 6), child: RefKey(goalText)),
          ],
        ),
        const SizedBox(height: 6),
        TrendBars(
          // A bar picked among 30 must not outlive a switch to 7.
          key: ValueKey(days),
          values: values,
          labels: [for (final d in dates) shortDay(d)],
          color: healthChartColor(context, metric),
          format: amount,
          target: goal.toDouble(),
          targetLabel: goalText,
        ),
        const SizedBox(height: 4),
        TrendAxis(labels: [dayMonth(dates.first), dayMonth(dates[dates.length ~/ 2]), dayMonth(dates.last)]),
        if (nothing)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Nothing read for these $unit yet.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
            ),
          ),
        Divider(color: k.glassBorder, height: 26),
        row(first),
        const SizedBox(height: 12),
        row(second),
      ],
    );
  }
}

/// A small figure: what it is, the number, and a note under it.
class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, this.note);

  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelSmall?.copyWith(color: k.inkMuted),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (note case final n?)
          Text(
            n,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.labelSmall?.copyWith(color: k.inkMuted),
          ),
      ],
    );
  }
}

/// [metric]'s last 7 or 30 days in a sheet: today (or last night) first,
/// then the trend, and a way to the goals and Samsung Health settings.
Future<void> showHealthTrendSheet(BuildContext context, HealthMetric metric) => showGlassSheet<void>(
      context,
      tall: true,
      tint: healthAccent(metric),
      builder: (context) => _TrendSheet(metric: metric),
    );

class _TrendSheet extends StatefulWidget {
  const _TrendSheet({required this.metric});

  final HealthMetric metric;

  @override
  State<_TrendSheet> createState() => _TrendSheetState();
}

class _TrendSheetState extends State<_TrendSheet> {
  int _days = 7;

  @override
  Widget build(BuildContext context) {
    final h = HealthScope.watch(context);
    final k = context.k;
    final metric = widget.metric;
    final steps = metric == HealthMetric.steps;
    final accent = healthAccent(metric);
    final day = h.dayOn(h.today);
    final goal = h.goalOf(metric);
    final last = h.lastRead;
    final read = last == null ? 'Not read yet' : 'Read ${readAgo(last, ClockScope.of(context).now)}';

    final Widget now;
    if (steps) {
      final n = day?.steps;
      now = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          healthLabel(context, 'TODAY'),
          const SizedBox(height: 6),
          Text(
            n == null ? 'No steps read yet' : '${fmtInt(n)} of ${fmtInt(goal)}',
            style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          KProgressBar(value: (n ?? 0) / goal, color: healthChartColor(context, metric)),
        ],
      );
    } else {
      final window = day != null && day.hasWindow ? (day.sleepStart!, day.sleepEnd!) : null;
      final minutes = day?.valueOf(metric);
      now = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          healthLabel(context, 'LAST NIGHT'),
          const SizedBox(height: 6),
          Text(
            window == null
                ? 'No sleep read yet'
                : '${fmtTime(window.$1)} – ${fmtTime(window.$2)}'
                    '${minutes == null ? '' : ' · ${fmtMins(minutes)} asleep'}',
            style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          SleepWindowBar(
            start: window?.$1,
            end: window?.$2,
            color: healthChartColor(context, metric),
            height: 10,
            hours: true,
          ),
        ],
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Row(
            children: [
              IconBubble(icon: healthIcon(metric), color: accent, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(metric.label, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                      'Goal ${healthAmount(metric, goal)} ${steps ? 'a day' : 'a night'} · $read',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          now,
          const SizedBox(height: 18),
          PillChoice<int>(
            options: const [7, 30],
            selected: _days,
            label: (d) => '$d ${steps ? 'days' : 'nights'}',
            color: accent,
            onSelected: (d) => setState(() => _days = d),
          ),
          const SizedBox(height: 16),
          HealthTrend(metric: metric, days: _days),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () {
                final nav = Navigator.of(context);
                nav.pop();
                nav.push(HealthScreen.route());
              },
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: const Text('Goals and Samsung Health'),
            ),
          ),
        ],
      ),
    );
  }
}
