import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/body.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../prep/prep_widgets.dart' show sectionLabel;
import '../progress/progress_charts.dart' show dayMonth, heroStyle;
import 'body_charts.dart';
import 'body_controller.dart';
import 'body_widgets.dart';
import 'progress_photos.dart';
import 'weigh_in_sheet.dart';
import 'weigh_ins_screen.dart';

/// Your weight over time, calmly: the trend through the daily ups and downs,
/// the weekly pace against your goal, measurements, progress photos and
/// every weigh-in.
class BodyScreen extends StatefulWidget {
  const BodyScreen({super.key});

  static Route<void> route() => bodyRoute((_) => const BodyScreen());

  @override
  State<BodyScreen> createState() => _BodyScreenState();
}

class _BodyScreenState extends State<BodyScreen> {
  BodyRange _range = BodyRange.month;

  @override
  Widget build(BuildContext context) {
    final body = BodyScope.of(context);
    AppScope.watch(context); // goal and height feed the status and BMI
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: body,
          builder: (context, _) {
            final today = body.today;
            final start = _range.startFor(today, body.days.firstOrNull?.day);
            final measured = body.lastWaist != null || body.lastBodyFat != null;
            final sections = <(String, Widget)>[
              ('top', const BodyTopBar(title: 'Body')),
              ('hero', const _HeroCard()),
              if (body.days.isNotEmpty) ...[
                ('range', Segmented<BodyRange>(
                  options: BodyRange.values,
                  selected: _range,
                  label: (r) => r.label,
                  semanticPrefix: 'Show ',
                  onSelected: (r) => setState(() => _range = r),
                )),
                ('weight', _WeightCard(range: _range, start: start, end: today)),
                if (measured) ('measures', _MeasuresCard(start: start, end: today)),
              ],
              ('photos', const ProgressPhotosCard()),
              if (body.logs.isNotEmpty) ('history', const _HistoryCard()),
            ];
            return ListView(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 32),
              children: [
                for (final (i, (key, w)) in sections.indexed)
                  Padding(
                    key: ValueKey(key),
                    padding: const EdgeInsets.only(bottom: 16),
                    child: StaggeredEntrance(index: math.min(i, 8), child: w),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "today", "yesterday" or "on Mon 21 Dec", to sit inside a sentence.
String _dayPhrase(DateTime day, DateTime today) {
  final gap = daysBetween(day, today);
  if (gap == 0) return 'today';
  if (gap == 1) return 'yesterday';
  return 'on ${fmtShortDate(day)}';
}

/// The trend weight, its 7 and 30-day changes, the pace against your goal
/// and the last weigh-in.
class _HeroCard extends StatelessWidget {
  const _HeroCard();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    // Watched: this card is const, so the screen rebuilding does not reach it.
    final body = BodyScope.watch(context);
    final latest = body.latest;
    final trend = body.trendKg;
    if (latest == null || trend == null) return const _EmptyHero();
    final rate = body.weeklyRateKg;
    final status = body.status;
    final (icon, color) = paceLook(status, rate);
    final c7 = body.change(7), c30 = body.change(30);
    final bmi = body.bmi;
    final muted = context.text.bodySmall?.copyWith(color: k.inkMuted);
    return GlassCard(
      tint: bodyColor,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: sectionLabel(context, 'TREND WEIGHT', maxLines: 1)),
              SizedBox(
                height: 44,
                child: PillButton(
                  label: 'Weigh in',
                  icon: Icons.add_rounded,
                  color: bodyColor,
                  filled: true,
                  onTap: () => showWeighInSheet(context),
                ),
              ),
            ],
          ),
          Semantics(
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
                  Text(trend.toStringAsFixed(1), style: heroStyle(context, 60)),
                  const SizedBox(width: 6),
                  Text('kg', style: context.text.titleLarge?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
          ),
          if (c7 != null || c30 != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (c7 != null) ChangeChip(change: c7, label: '7 days'),
                if (c30 != null) ChangeChip(change: c30, label: '30 days'),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBubble(icon: icon, color: color, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(status.title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(status.line, style: muted?.copyWith(height: 1.35)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(height: 1, color: k.track),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Last weigh-in '),
                  TextSpan(
                    text: fmtKg(latest.weightKg),
                    style: TextStyle(color: k.ink, fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: ' ${_dayPhrase(latest.day, body.today)} at ${fmtTime(latest.log.loggedAt)}'),
                ]),
                style: muted,
              ),
              if (latest.fromHealth) const HealthMark(),
              if (bmi != null) Text('BMI ${bmi.toStringAsFixed(1)}', style: muted),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyHero extends StatelessWidget {
  const _EmptyHero();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      tint: bodyColor,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconBubble(icon: Icons.monitor_weight_rounded, color: bodyColor, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('No weigh-ins yet', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      'Weigh in a few mornings a week. The trend line smooths out the daily ups and downs, '
                      'so you see real change.',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted, height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              height: 44,
              child: PillButton(
                label: 'Weigh in',
                icon: Icons.add_rounded,
                color: bodyColor,
                filled: true,
                onTap: () => showWeighInSheet(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The weight chart for the chosen range, with the change over it and the
/// lowest and highest readings.
class _WeightCard extends StatelessWidget {
  const _WeightCard({required this.range, required this.start, required this.end});

  final BodyRange range;
  final DateTime start;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final body = BodyScope.of(context);
    final lh = lowHigh(body.days, start, end);
    final days = range.days;
    final first = body.trend.firstOrNull;
    final change = days != null
        ? body.change(days)
        : (body.trend.length >= 2 ? body.trend.last.trendKg - first!.trendKg : null);
    final over = switch (range) {
      BodyRange.month => 'in 30 days',
      BodyRange.quarter => 'in 3 months',
      BodyRange.year => 'in a year',
      BodyRange.all => first == null ? '' : 'since ${dayMonth(first.day)}',
    };
    final mid = DateTime(start.year, start.month, start.day + daysBetween(start, end) ~/ 2);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionLabel(context, 'WEIGHT · ${range.noun.toUpperCase()}', maxLines: 1),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.end,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: change == null ? 'Not enough yet' : fmtKgChange(change),
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  if (change != null)
                    TextSpan(text: '  $over', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                ]),
              ),
              if (lh != null)
                Text(
                  'Low ${lh.low.weightKg.toStringAsFixed(1)} · High ${lh.high.weightKg.toStringAsFixed(1)}',
                  style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: 4),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: WeightChart(key: ValueKey(range), trend: body.trend, start: start, end: end),
          ),
          Padding(
            padding: const EdgeInsets.only(left: WeightChart.gutter, top: 2, right: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(dayMonth(start), style: axisStyle(context)),
                Text(dayMonth(mid), style: axisStyle(context)),
                Text('Today', style: axisStyle(context)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const WeightKey(hint: 'Touch to read a day'),
        ],
      ),
    );
  }
}

/// Small charts for waist and body fat, when you have measured them.
class _MeasuresCard extends StatelessWidget {
  const _MeasuresCard({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final body = BodyScope.of(context);
    final a = dayNumber(start), b = dayNumber(end);
    // One value a day (the latest), oldest first.
    List<(DateTime, double)> series(double? Function(BodyLogRow) read) {
      final byDay = <String, double>{};
      for (final l in body.logs) {
        final v = read(l);
        final n = dayNumber(parseDateKey(l.day));
        if (v != null && n >= a && n <= b) byDay[l.day] = v;
      }
      return [for (final e in byDay.entries) (parseDateKey(e.key), e.value)]..sort((x, y) => x.$1.compareTo(y.$1));
    }

    final waist = body.lastWaist;
    final fat = body.lastBodyFat;
    final waistPoints = series((l) => l.waistCm);
    final fatPoints = series((l) => l.bodyFatPct);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionLabel(context, 'MEASUREMENTS'),
          if (waist != null) ...[
            const SizedBox(height: 12),
            _Measure(
              title: 'Waist',
              unit: 'cm',
              last: waist.waistCm!,
              lastDay: waist.loggedAt,
              points: waistPoints,
              start: start,
              end: end,
              minSpan: 4,
            ),
          ],
          if (fat != null) ...[
            const SizedBox(height: 16),
            _Measure(
              title: 'Body fat',
              unit: '%',
              last: fat.bodyFatPct!,
              lastDay: fat.loggedAt,
              points: fatPoints,
              start: start,
              end: end,
              minSpan: 2,
            ),
          ],
          if (waistPoints.isNotEmpty || fatPoints.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: WeightChart.gutter, top: 2, right: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(dayMonth(start), style: axisStyle(context)),
                  Text('Today', style: axisStyle(context)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Measure extends StatelessWidget {
  const _Measure({
    required this.title,
    required this.unit,
    required this.last,
    required this.lastDay,
    required this.points,
    required this.start,
    required this.end,
    required this.minSpan,
  });

  final String title;
  final String unit;
  final double last;
  final DateTime lastDay;
  final List<(DateTime, double)> points;
  final DateTime start;
  final DateTime end;
  final double minSpan;

  String _v(double v) => '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)}${unit == '%' ? '%' : ' $unit'}';

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final change = points.length >= 2 ? points.last.$2 - points.first.$2 : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
            Text(_v(points.isEmpty ? last : points.last.$2),
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            if (change != null) ...[
              const SizedBox(width: 8),
              Text(fmtKgChange(change, unit: unit),
                  style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w600)),
            ],
          ],
        ),
        const SizedBox(height: 6),
        if (points.isEmpty)
          Text('None in this stretch. Last ${_v(last)} on ${dayMonth(lastDay)}.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted))
        else
          MeasureChart(
            points: points,
            start: start,
            end: end,
            minSpan: minSpan,
            semanticLabel: '$title: ${points.length} readings, latest ${_v(points.last.$2)}',
          ),
      ],
    );
  }
}

/// The latest weigh-ins, with the rest a tap away.
class _HistoryCard extends StatelessWidget {
  const _HistoryCard();

  static const _shown = 8;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    // Watched: this card is const, so the screen rebuilding does not reach it.
    final body = BodyScope.watch(context);
    final recent = body.logs.reversed.take(_shown).toList();
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: sectionLabel(context, 'WEIGH-INS', maxLines: 1)),
              Text('Tap to edit · swipe to delete', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
            ],
          ),
          const SizedBox(height: 6),
          for (final l in recent) WeighInRow(log: l),
          if (body.logs.length > _shown) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: PillButton(
                label: 'All ${body.logs.length} weigh-ins',
                icon: Icons.list_rounded,
                color: bodyColor,
                onTap: () => Navigator.push(context, WeighInsScreen.route()),
              ),
            ),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}
