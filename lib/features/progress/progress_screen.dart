import '../health/health_trends.dart';
import '../review/review_cards.dart' show ReviewHistory;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../domain/progress.dart';
import '../../state/app_state.dart';
import '../body/body_cards.dart';
import '../dev/time_preview_sheet.dart' show devInitialScroll, kShowTimePreview;
import '../prep/prep_widgets.dart' show sectionLabel;
import '../profile/profile_inputs.dart' show PillChoice;
import '../shell/home_shell.dart';
import '../today/data/today_controller.dart';
import 'day_sheet.dart';
import 'progress_charts.dart';
import 'progress_data.dart';

/// How you're doing across everything: the Day Score over time, what stands
/// out, a consistency heatmap, each area's hit rate and streak, trends and
/// your recent days.
class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  final _scroll = ScrollController(initialScrollOffset: devInitialScroll());
  ProgressData? _data;

  /// Debug builds can pick the range from the URL: `?range=year`.
  ProgressRange _range = kShowTimePreview
      ? ProgressRange.values.where((r) => r.name == Uri.base.queryParameters['range']).firstOrNull ?? ProgressRange.month
      : ProgressRange.month;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _data ??= ProgressData(AppScope.read(context), TodayScope.of(context), ClockScope.of(context));
    if (kShowTimePreview && Uri.base.queryParameters['open'] == 'day') {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        final d = _data!;
        final t = d.todayDay;
        final r = d.recordOn(DateTime(t.year, t.month, t.day - 1));
        if (r != null && mounted) showDaySheet(context, r);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.watch(context);
    final today = TodayScope.of(context);
    if (app.profile == null) return const SizedBox.shrink();
    final top = MediaQuery.paddingOf(context).top;
    return ListenableBuilder(
      listenable: today,
      builder: (context, _) {
        if (!today.loaded) return const SizedBox.shrink();
        final data = _data!;
        final range = _range;
        final t = data.todayDay;
        final yesterday = DateTime(t.year, t.month, t.day - 1);
        final dates = daysEnding(yesterday, range.days);
        final records = data.finished(range.days);
        final (now, before) = data.summaries(range);
        final streaks = data.streaks();
        final todayRecord = data.recordOn(t);
        final tracked = [for (final r in records) ?r];
        final sections = <(String, Widget)>[
          ('header', _Header(days: data.daysTracked, since: data.startDay)),
          ('range', PillChoice<ProgressRange>(
            options: ProgressRange.values,
            selected: range,
            label: (r) => r.label,
            color: KColors.progress,
            onSelected: (r) => setState(() => _range = r),
          )),
          ('hero', _ScoreCard(range: range, now: now, before: before, days: tracked)),
          if (now.count >= 3)
            ('insights', _InsightsCard(insights: insightsFor(now, before, streaks, range: range))),
          ('heat', _HeatCard(
            range: range,
            days: [for (final (i, d) in dates.indexed) (d, records[i]), (t, todayRecord)],
          )),
          ('areas', _AreasCard(range: range, now: now, before: before, streaks: streaks)),
          ('body', const BodyCard()),
          if (HealthProgressSection.shows(context))
            ('health', HealthProgressSection(days: range == ProgressRange.week ? 7 : 30)),
          ('reviews', const ReviewHistory()),
          if (tracked.isNotEmpty)
            ('trends', _TrendsCard(
              range: range,
              dates: dates,
              records: records,
              summary: now,
              proteinTargetG: app.targets()?.proteinG ?? 140,
              studyTargetMin: data.studyTargetMin,
            )),
          ('recent', _RecentCard(records: [?todayRecord, ...records.reversed.take(13).nonNulls])),
        ];
        return ListView(
          controller: _scroll,
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.fromLTRB(20, top + 12, 20, 120),
          children: [
            for (final (i, (key, s)) in sections.indexed)
              Padding(
                key: ValueKey(key),
                padding: const EdgeInsets.only(bottom: 14),
                child: StaggeredEntrance(index: math.min(i, 8), child: s),
              ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.days, required this.since});

  final int days;
  final DateTime since;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Progress', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            days <= 1 ? 'Your history starts today' : '$days days tracked · since ${fmtShortDate(since)}',
            style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted),
          ),
        ],
      );
}

/// The average Day Score, how it compares with the stretch before, and the
/// day-by-day line.
class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.range, required this.now, required this.before, required this.days});

  final ProgressRange range;
  final PeriodSummary now;
  final PeriodSummary before;
  final List<DayRecord> days;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final avg = now.averageScore;
    final prev = before.averageScore;
    final delta = avg == null || prev == null || before.count < 3 ? null : (avg - prev).round();
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionLabel(context, 'DAY SCORE · LAST ${range.noun.toUpperCase()}'),
          const SizedBox(height: 6),
          if (avg == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Your first full day shows up here tomorrow. Today’s score is on the Today tab.',
                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${avg.round()}', style: heroStyle(context, 56)),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Text('average', style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: delta == null
                      ? Text('${now.count} ${now.count == 1 ? 'day' : 'days'}',
                          style: context.text.labelLarge?.copyWith(color: k.inkMuted))
                      : _Delta(delta: delta, against: 'vs previous ${range.noun}'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${now.strongDays} strong ${now.strongDays == 1 ? 'day' : 'days'} (80+)'
              '${now.best == null ? '' : ' · best ${now.best!.score} on ${shortDay(now.best!.day)}'}',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
            ),
            const SizedBox(height: 12),
            ScoreLine(days: days, average: avg),
            if (days.length >= 2) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(dayMonth(days.first.day), style: TrendAxis.styleOf(context)),
                  const Spacer(),
                  RefKey('avg ${avg.round()}'),
                  const Spacer(),
                  Text(dayMonth(days.last.day), style: TrendAxis.styleOf(context)),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Up or down against the stretch before: arrow, number and words, never
/// colour alone.
class _Delta extends StatelessWidget {
  const _Delta({required this.delta, required this.against});

  final int delta;
  final String against;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final up = delta > 0, flat = delta == 0;
    final color = flat ? k.inkMuted : (up ? KColors.success : KColors.danger);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(flat ? Icons.trending_flat_rounded : (up ? Icons.trending_up_rounded : Icons.trending_down_rounded),
                size: 18, color: color),
            const SizedBox(width: 4),
            Text(flat ? 'Same' : '${up ? '+' : '−'}${delta.abs()}',
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          ],
        ),
        Text(against, style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
      ],
    );
  }
}

/// What stands out, found in the numbers.
class _InsightsCard extends StatelessWidget {
  const _InsightsCard({required this.insights});

  final List<Insight> insights;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      tint: KColors.progress,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionLabel(context, 'WHAT STANDS OUT'),
          const SizedBox(height: 8),
          if (insights.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('Steady so far: nothing stands out yet. Patterns show up as the days add up.',
                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            ),
          for (final i in insights)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: (i.area == null ? scoreColor(context) : areaColor(context, i.area!)).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(_icon(i.kind), size: 19, color: i.area == null ? scoreColor(context) : areaColor(context, i.area!)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(i.title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(i.body, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static IconData _icon(InsightKind k) => switch (k) {
        InsightKind.up => Icons.trending_up_rounded,
        InsightKind.down => Icons.trending_down_rounded,
        InsightKind.pattern => Icons.event_repeat_rounded,
        InsightKind.streak => Icons.local_fire_department_rounded,
        InsightKind.record => Icons.emoji_events_rounded,
        InsightKind.study => Icons.school_rounded,
      };
}

class _HeatCard extends StatelessWidget {
  const _HeatCard({required this.range, required this.days});

  final ProgressRange range;
  final List<(DateTime, DayRecord?)> days;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                sectionLabel(context, 'CONSISTENCY'),
                const Spacer(),
                Text('Tap a day', style: context.text.labelSmall?.copyWith(color: context.k.inkMuted)),
              ],
            ),
            const SizedBox(height: 12),
            ScoreHeatmap(days: days, onTap: (r) => showDaySheet(context, r)),
            const SizedBox(height: 10),
            const HeatLegend(),
          ],
        ),
      );
}

/// Each area: how often its target was met, its streak, and the change.
class _AreasCard extends StatelessWidget {
  const _AreasCard({required this.range, required this.now, required this.before, required this.streaks});

  final ProgressRange range;
  final PeriodSummary now;
  final PeriodSummary before;
  final Map<Area, Streak> streaks;

  static int _tab(Area a) => switch (a) {
        Area.activities => HomeTab.plan,
        Area.water || Area.protein => HomeTab.fuel,
        Area.study => HomeTab.prep,
        Area.workout => HomeTab.train,
      };

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionLabel(context, 'TARGETS MET · STREAKS'),
          const SizedBox(height: 10),
          for (final a in Area.values)
            () {
              final (hit, counted) = now.rate(a);
              final f = counted == 0 ? null : hit / counted;
              final p = before.fraction(a);
              final s = streaks[a] ?? Streak.none;
              final color = areaColor(context, a);
              final delta = f == null || p == null || before.rate(a).$2 < 3 ? null : ((f - p) * 100).round();
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => HomeTabs.go(context, _tab(a)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(areaIcon(a), size: 18, color: f == null ? k.inkMuted : color),
                          const SizedBox(width: 8),
                          Text(a.label, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                          const Spacer(),
                          Text(
                            f == null ? 'Not tracked' : '$hit of $counted days',
                            style: context.text.bodyMedium?.copyWith(color: f == null ? k.inkMuted : k.ink),
                          ),
                          if (f != null) ...[
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 40,
                              child: Text('${(f * 100).round()}%',
                                  textAlign: TextAlign.right,
                                  style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ],
                      ),
                      if (f != null) ...[
                        const SizedBox(height: 6),
                        Meter(value: f, color: color),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            if (s.current > 0) ...[
                              const Icon(Icons.local_fire_department_rounded, size: 14, color: KColors.streak),
                              const SizedBox(width: 3),
                              Text('${s.current}-day streak', style: context.text.labelSmall?.copyWith(color: k.ink)),
                              Text(' · best ${s.best}', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                            ] else
                              Text(s.best > 0 ? 'Best streak: ${s.best} ${s.best == 1 ? 'day' : 'days'}' : 'No streak yet',
                                  style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                            const Spacer(),
                            if (delta != null && delta != 0)
                              Text('${delta > 0 ? '▲' : '▼'} ${delta.abs()} pts vs previous',
                                  style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

/// Small multiples: each area's amount over the range against its target.
class _TrendsCard extends StatelessWidget {
  const _TrendsCard({
    required this.range,
    required this.dates,
    required this.records,
    required this.summary,
    required this.proteinTargetG,
    required this.studyTargetMin,
  });

  final ProgressRange range;
  final List<DateTime> dates;
  final List<DayRecord?> records;
  final PeriodSummary summary;
  final int proteinTargetG;
  final int studyTargetMin;

  /// [a]'s bars: a value a day, or each week's daily average (for workouts,
  /// the week's count), with what each bar is.
  (List<double?>, List<String>) _series(Area a) {
    double? valueOf(DayRecord? r) {
      if (r == null) return null;
      if (a == Area.protein) return r.mealsLogged ? r.amount(a) : null;
      if (a == Area.workout) return r.trained ? 1 : (r.counts(a) ? 0 : null);
      return r.counts(a) ? r.amount(a) : null;
    }

    if (!range.weekly) {
      return ([for (final r in records) valueOf(r)], [for (final d in dates) shortDay(d)]);
    }
    final weeks = <DateTime, List<double>>{};
    final order = <DateTime>[];
    for (final (i, d) in dates.indexed) {
      final w = weekStart(d);
      if (!weeks.containsKey(w)) {
        weeks[w] = [];
        order.add(w);
      }
      final v = valueOf(records[i]);
      if (v != null) weeks[w]!.add(v);
    }
    return (
      [
        for (final w in order)
          weeks[w]!.isEmpty
              ? null
              : (a == Area.workout ? weeks[w]!.fold<double>(0, (n, v) => n + v) : weeks[w]!.fold<double>(0, (n, v) => n + v) / weeks[w]!.length),
      ],
      [for (final w in order) 'Week of ${dayMonth(w)}'],
    );
  }

  List<String> _axis(List<String> labels) {
    if (labels.isEmpty) return const [];
    String short(String l) => l.replaceFirst(RegExp(r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) '), '').replaceFirst('Week of ', '');
    if (labels.length <= 2) return [short(labels.first), if (labels.length == 2) short(labels.last)];
    return [short(labels.first), short(labels[labels.length ~/ 2]), short(labels.last)];
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final tracked = records.nonNulls.toList();
    final waterTarget = tracked.isEmpty
        ? 3000.0
        : (tracked.fold(0, (n, r) => n + r.waterTargetMl) / tracked.length / 100).round() * 100.0;
    final perDay = range.weekly ? ' · daily average by week' : '';
    final plannedWorkouts = tracked.where((r) => r.workoutPlanned).length;
    final weeks = math.max(1, (records.length / 7).round());

    final charts = <Widget>[];
    void add(Area a, String figure, {double? target, String? targetLabel, required String Function(double) format, String? note}) {
      final (values, labels) = _series(a);
      if (values.every((v) => v == null || v == 0)) return;
      final color = areaColor(context, a);
      if (charts.isNotEmpty) charts.add(Divider(color: k.glassBorder, height: 26));
      charts.addAll([
        Row(
          children: [
            Icon(areaIcon(a), size: 18, color: color),
            const SizedBox(width: 8),
            Text(a.label, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(figure, style: context.text.bodyMedium?.copyWith(color: k.ink, fontWeight: FontWeight.w600)),
          ],
        ),
        if (note != null || targetLabel != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                if (note != null)
                  Expanded(child: Text(note, style: context.text.labelSmall?.copyWith(color: k.inkMuted)))
                else
                  const Spacer(),
                if (targetLabel != null) ...[const SizedBox(width: 8), RefKey(targetLabel)],
              ],
            ),
          ),
        const SizedBox(height: 4),
        TrendBars(values: values, labels: labels, color: color, target: target, targetLabel: targetLabel, format: format),
        const SizedBox(height: 4),
        TrendAxis(labels: _axis(labels)),
      ]);
    }

    if (summary.average(Area.water) case final w?) {
      add(Area.water, '${litres(w)} a day',
          target: waterTarget,
          targetLabel: 'Target ${fmtLitres(waterTarget.round())}',
          format: litres,
          note: perDay.isEmpty ? null : perDay.substring(3));
    }
    if (summary.average(Area.protein) case final p?) {
      add(Area.protein, '${p.round()} g a day',
          target: proteinTargetG.toDouble(),
          targetLabel: 'Target $proteinTargetG g',
          format: (v) => '${v.round()} g',
          note: perDay.isEmpty ? 'On days with meals logged' : 'On days with meals logged$perDay');
    }
    if (summary.studyMin > 0) {
      add(Area.study, '${fmtMins(summary.studyMin)} in all',
          target: studyTargetMin > 0 ? studyTargetMin.toDouble() : null,
          targetLabel: 'Target ${fmtMins(studyTargetMin)}',
          format: minutesText,
          note: perDay.isEmpty ? null : perDay.substring(3));
    }
    if (summary.average(Area.activities) case final a?) {
      add(Area.activities, '${a.round()}% done',
          target: 80,
          targetLabel: 'Goal 80%',
          format: (v) => '${v.round()}%',
          note: perDay.isEmpty ? null : perDay.substring(3));
    }
    if (summary.workouts > 0) {
      add(Area.workout, '${summary.workouts} ${summary.workouts == 1 ? 'workout' : 'workouts'}',
          target: range.weekly && plannedWorkouts > 0 ? (plannedWorkouts / weeks).roundToDouble() : null,
          targetLabel: 'Plan ${(plannedWorkouts / weeks).round()} a week',
          format: (v) => range.weekly ? '${v.round()} ${v.round() == 1 ? 'workout' : 'workouts'}' : (v > 0 ? 'Done' : 'Missed'),
          note: range.weekly ? 'Workouts per week' : null);
    }
    if (charts.isEmpty) return const SizedBox.shrink();
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              sectionLabel(context, 'TRENDS'),
              const Spacer(),
              Text('Tap a bar', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
            ],
          ),
          const SizedBox(height: 12),
          ...charts,
        ],
      ),
    );
  }
}

/// The last two weeks, day by day: a table of what each day held.
class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.records});

  final List<DayRecord> records;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionLabel(context, 'RECENT DAYS'),
          const SizedBox(height: 6),
          for (final r in records)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => showDaySheet(context, r),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: heatColor(context, r), borderRadius: BorderRadius.circular(8)),
                      child: Text('${r.score}',
                          style: context.text.labelLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scoreBin(r.score) == 0 ? k.inkMuted : inkOn(heatColor(context, r)),
                          )),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(r.isToday ? 'Today' : shortDay(r.day),
                          style: context.text.bodyMedium?.copyWith(fontWeight: r.isToday ? FontWeight.w800 : FontWeight.w500)),
                    ),
                    for (final a in Area.values)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: SizedBox(
                          width: 20,
                          child: !r.counts(a)
                              ? null
                              : Semantics(
                                  label: '${a.label}: ${r.hit(a) ? 'target met' : 'not met'}',
                                  child: Icon(
                                    areaIcon(a),
                                    size: 18,
                                    color: r.hit(a) ? areaColor(context, a) : k.inkMuted.withValues(alpha: 0.35),
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text('A coloured icon means that target was met. Tap a day for its details.',
                style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
          ),
        ],
      ),
    );
  }
}
