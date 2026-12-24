import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/hydration.dart';
import '../../domain/schedule_types.dart';
import '../../domain/water_sizes.dart';
import '../../state/app_state.dart';
import '../masters/masters_controller.dart';
import '../masters/water_size_editor.dart' show waterIconOf, waterSizeIcon;
import '../today/data/today_controller.dart';
import '../today/widgets/fuel_cards.dart' show WaterBottle;
import 'water_charts.dart';
import 'water_controller.dart';
import 'water_sheets.dart';

/// Icon for a drink of [ml]: the picture of the size it goes by in
/// [sizes], the one whose name the day list shows, else the one its
/// amount suggests.
IconData drinkIcon(int ml, [WaterSizeBook? sizes]) {
  final size = sizes?.sizeFor(ml);
  return size != null ? waterSizeIcon(size) : waterIconOf(null, ml);
}

/// Hydration: today's bottle and pace, quick add, the last week, any day's
/// curve and entries, and the month.
class HydrationView extends StatefulWidget {
  const HydrationView({super.key});

  @override
  State<HydrationView> createState() => _HydrationViewState();
}

class _HydrationViewState extends State<HydrationView> {
  DateTime? _selected;
  DateTime? _month;
  final _dayKey = GlobalKey();

  void _select(DateTime day, {bool scroll = false}) {
    setState(() => _selected = day);
    if (scroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _dayKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx,
              duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic, alignment: 0.05);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final clock = ClockScope.of(context);
    final water = WaterScope.of(context);
    final ctrl = TodayScope.of(context);
    final app = AppScope.watch(context);
    final profile = app.profile;
    if (profile == null) return const SizedBox.shrink();

    return ValueListenableBuilder(
      valueListenable: clock.minutes,
      builder: (context, now, _) => ListenableBuilder(
        listenable: Listenable.merge([water, ctrl]),
        builder: (context, _) {
          final today = water.today;
          final selected = _selected ?? today;
          final month = _month ?? today;
          final window = DrinkWindow.fromRhythm(wakeMin: profile.wakeMin, sleepMin: profile.sleepMin);
          final nowMin = now.hour * 60 + now.minute;

          int workoutMinutes(DateTime d) => ctrl
              .planOn(d)
              .where((p) => p.activity.category == KCategory.workout)
              .fold(0, (s, p) => s + p.activity.durationMin);
          final targetCache = <String, int>{};
          int targetFor(DateTime d) => targetCache.putIfAbsent(
              dateKey(d), () => app.targets(workoutMinutes: workoutMinutes(d))!.waterMl);
          final todayTargets = app.targets(workoutMinutes: workoutMinutes(today))!;

          // Stats only count days since you started logging.
          final firstKey = water.totals.keys.fold<String?>(
              null, (min, k) => min == null || k.compareTo(min) < 0 ? k : min);
          final firstDay = firstKey == null ? today : parseDateKey(firstKey);
          List<DateTime> since(List<DateTime> days) =>
              [for (final d in days) if (!d.isBefore(firstDay) && !d.isAfter(today)) d];

          final week = [for (var i = 6; i >= 0; i--) today.subtract(Duration(days: i))];
          final streak = hydrationStreak(today: today, totals: water.totals, targetFor: targetFor);

          final sections = <Widget>[
            _Hero(
              ml: water.todayMl,
              targets: todayTargets.waterMl,
              bonus: todayTargets.trainingBonusMl,
              isCustom: todayTargets.waterIsCustom,
              nowMin: nowMin,
              window: window,
              sip: water.usual,
            ),
            _QuickAdd(
              amounts: (MastersScope.maybeWatch(context)?.waterSizes ?? WaterSizeBook.builtIn).quickAmounts(water.quickAmounts),
              usual: water.usual,
            ),
            _WeekCard(
              days: week,
              totals: water.totals,
              targetFor: targetFor,
              selected: selected,
              today: today,
              summary: summarize(since(week), water.totals, targetFor),
              streak: streak,
              onSelect: (d) => _select(d, scroll: true),
            ),
            _DayCard(
              key: _dayKey,
              day: selected,
              today: today,
              logs: water.logsOn(selected),
              targetMl: targetFor(selected),
              window: window,
              nowMin: nowMin,
              onBackToToday: () => _select(today),
            ),
            _MonthCard(
              month: month,
              today: today,
              totals: water.totals,
              targetFor: targetFor,
              selected: selected,
              summaryDays: since([
                for (var d = 1; d <= DateTime(month.year, month.month + 1, 0).day; d++)
                  DateTime(month.year, month.month, d),
              ]),
              onSelect: (d) => _select(d, scroll: true),
              onMonth: (m) => setState(() => _month = m),
            ),
          ];
          return Column(
            children: [
              for (final (i, s) in sections.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: StaggeredEntrance(index: i + 1, child: s),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.ml,
    required this.targets,
    required this.bonus,
    required this.isCustom,
    required this.nowMin,
    required this.window,
    required this.sip,
  });

  final int ml;
  final int targets;
  final int bonus;
  final bool isCustom;
  final int nowMin;
  final DrinkWindow window;
  final int sip;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final target = targets;
    final pace = paceAt(nowMin, ml, target, window);
    final next = nextSipAt(nowMin, ml, target, window, sip);
    final windowOver = window.place(nowMin) >= window.endMin;
    final (paceText, paceColor) = switch (pace.state) {
      PaceState.reached => ('Goal reached', KColors.success),
      _ when windowOver => ('${fmtMl(target - ml)} short', k.inkMuted),
      PaceState.ahead => ('Ahead by ${fmtMl(pace.deltaMl)}', KColors.water),
      PaceState.onPace => ('On pace', KColors.water),
      PaceState.behind => ('${fmtMl(-pace.deltaMl)} behind', KColors.streak),
    };
    final hint = pace.state == PaceState.reached
        ? 'Sip as you need from here.'
        : windowOver
            ? 'Small sips only this close to bed.'
            : next == null
                ? ''
                : next <= nowMin
                    ? 'Have ${fmtMl(sip)} now to catch up.'
                    : 'Next ${fmtMl(sip)} around ${fmtMinutes(next)}.';

    return GlassCard(
      tint: KColors.water,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          SizedBox(height: 196, child: WaterBottle(fraction: target == 0 ? 0 : ml / target)),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('TODAY',
                    style: context.text.labelMedium
                        ?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
                const SizedBox(height: 2),
                TweenAnimationBuilder<double>(
                  tween: Tween(end: ml.toDouble()),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (context, v, _) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: fmtMl(v.round()).replaceAll(' ml', ''), style: numberStyle(context, 40)),
                      TextSpan(text: ' ml', style: context.text.titleMedium?.copyWith(color: k.inkMuted)),
                    ])),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => showWaterTargetSheet(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Wraps beside the bottle when the text is large.
                        Flexible(
                          child: Text('of ${fmtLitres(target)}${isCustom ? '' : ' · auto'}',
                              style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.edit_rounded, size: 14, color: k.inkMuted),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: paceColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(paceText,
                      style: context.text.labelLarge?.copyWith(color: paceColor, fontWeight: FontWeight.w800)),
                ),
                if (hint.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(hint, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                ],
                if (bonus > 0) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.bolt_rounded, size: 15, color: KColors.workout),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text('Includes +${fmtMl(bonus)} for training',
                            style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAdd extends StatelessWidget {
  const _QuickAdd({required this.amounts, required this.usual});

  final List<int> amounts;
  final int usual;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final today = TodayScope.of(context);
    final water = WaterScope.of(context);
    final sizes = MastersScope.maybeWatch(context)?.waterSizes ?? WaterSizeBook.builtIn;

    Future<void> add(int ml) async {
      HapticFeedback.lightImpact();
      final before = water.todayMl;
      final id = await today.addWater(ml);
      if (!context.mounted) return;
      showKSnack(context, '+${fmtMl(ml)} · ${fmtMl(before + ml)} today',
          icon: Icons.water_drop_rounded, onAction: () => water.remove(id));
    }

    // Your own sizes come first; the rest are the amounts you log most.
    final yours = amounts.any((ml) => sizes.entries.any((e) => !e.hidden && e.isYourSize && e.ml == ml));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          // The hint moves under the title when they don't fit side by side.
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 2,
              children: [
                Text('Quick add', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 14, color: k.inkMuted),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(yours ? 'Your sizes, then what you log most' : 'Learns your usual amounts',
                          style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            for (final ml in amounts) ...[
              Expanded(
                child: _AmountTile(
                  icon: drinkIcon(ml, sizes),
                  value: '$ml',
                  label: ml == usual ? 'usual' : sizes.labelFor(ml),
                  highlight: ml == usual,
                  onTap: () => add(ml),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: _AmountTile(
                icon: Icons.tune_rounded,
                value: 'Other',
                label: 'any amount',
                onTap: () => showWaterEntrySheet(context),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AmountTile extends StatelessWidget {
  const _AmountTile({
    required this.icon,
    required this.value,
    required this.label,
    required this.onTap,
    this.highlight = false,
  });

  final IconData icon;
  final String value;
  final String label;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) => GlassCard(
        radius: 18,
        tint: highlight ? KColors.water : null,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        onTap: onTap,
        child: Column(
          children: [
            Icon(icon, color: KColors.water, size: 24),
            const SizedBox(height: 6),
            FittedBox(child: Text(value, style: numberStyle(context, 17))),
            FittedBox(
              child: Text(
                label,
                style: context.text.labelSmall?.copyWith(
                  color: highlight ? KColors.waterDeep : context.k.inkMuted,
                  fontWeight: highlight ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          children: [
            Text(value, style: numberStyle(context, 18)),
            Text(label, style: context.text.labelSmall?.copyWith(color: context.k.inkMuted)),
          ],
        ),
      );
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.days,
    required this.totals,
    required this.targetFor,
    required this.selected,
    required this.today,
    required this.summary,
    required this.streak,
    required this.onSelect,
  });

  final List<DateTime> days;
  final Map<String, int> totals;
  final int Function(DateTime) targetFor;
  final DateTime selected;
  final DateTime today;
  final HydrationSummary summary;
  final int streak;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 14),
            child: Row(
              children: [
                Text('Last 7 days', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text('Tap a day', style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          WeekBars(
            days: days,
            totals: totals,
            targetFor: targetFor,
            selected: selected,
            today: today,
            onSelect: onSelect,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _Stat('daily average', fmtLitres(roundToStep(summary.averageMl, 100))),
              _Stat('goal hit', '${summary.hitDays} / ${summary.days}'),
              _Stat('streak', streak == 1 ? '1 day' : '$streak days'),
            ],
          ),
        ],
      ),
    );
  }
}

int roundToStep(int v, int step) => (v / step).round() * step;

class _DayCard extends StatelessWidget {
  const _DayCard({
    super.key,
    required this.day,
    required this.today,
    required this.logs,
    required this.targetMl,
    required this.window,
    required this.nowMin,
    required this.onBackToToday,
  });

  final DateTime day;
  final DateTime today;
  final List<WaterLogRow> logs;
  final int targetMl;
  final DrinkWindow window;
  final int nowMin;
  final VoidCallback onBackToToday;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final water = WaterScope.of(context);
    final sizes = MastersScope.maybeWatch(context)?.waterSizes ?? WaterSizeBook.builtIn;
    final isToday = day == today;
    final total = logs.fold(0, (s, l) => s + l.ml);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The total moves under the title when they don't fit side by side.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 2,
              children: [
                Text(isToday ? "Today's curve" : fmtShortDate(day),
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text('${fmtMl(total)} / ${fmtLitres(targetMl)}',
                    style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text('Solid line: what you drank · dashed: an even pace to your target',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 14),
          HydrationCurve(logs: logs, targetMl: targetMl, window: window, nowMin: isToday ? nowMin : null),
          const SizedBox(height: 12),
          if (logs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(isToday ? 'Nothing logged yet today.' : 'Nothing logged on this day.',
                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            ),
          for (final l in logs.reversed)
            Dismissible(
              key: ValueKey('water-${l.id}'),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(
                  color: KColors.danger.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
              ),
              onDismissed: (_) {
                water.remove(l.id);
                showKSnack(context, 'Removed ${fmtMl(l.ml)}',
                    icon: Icons.delete_outline_rounded, onAction: () => water.restore(l.id));
              },
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => showWaterEntrySheet(context, entry: l),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 70,
                        child: Text(fmtTime(l.loggedAt),
                            style: context.text.labelMedium
                                ?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w600)),
                      ),
                      IconBubble(icon: drinkIcon(l.ml, sizes), color: KColors.water, size: 32),
                      const SizedBox(width: 10),
                      Expanded(child: Text(sizes.labelFor(l.ml), style: context.text.bodyMedium)),
                      Text(fmtMl(l.ml), style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      Icon(Icons.chevron_right_rounded, color: k.inkMuted, size: 20),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              PillButton(
                label: isToday ? 'Log water' : 'Add to ${fmtShortDate(day)}',
                icon: Icons.add_rounded,
                color: KColors.water,
                onTap: () => showWaterEntrySheet(context, day: day),
              ),
              const Spacer(),
              if (!isToday)
                TextButton(onPressed: onBackToToday, child: const Text('Back to today')),
            ],
          ),
        ],
      ),
    );
  }
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.month,
    required this.today,
    required this.totals,
    required this.targetFor,
    required this.selected,
    required this.summaryDays,
    required this.onSelect,
    required this.onMonth,
  });

  final DateTime month;
  final DateTime today;
  final Map<String, int> totals;
  final int Function(DateTime) targetFor;
  final DateTime selected;
  final List<DateTime> summaryDays;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<DateTime> onMonth;

  static const _names = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final earliest = today.subtract(const Duration(days: WaterController.historyDays - 1));
    final canBack = DateTime(month.year, month.month).isAfter(DateTime(earliest.year, earliest.month));
    final canForward = DateTime(month.year, month.month).isBefore(DateTime(today.year, today.month));
    final s = summarize(summaryDays, totals, targetFor);
    final stats = s.days == 0
        ? 'No entries this month.'
        : 'Average ${fmtLitres(roundToStep(s.averageMl, 100))} a day · goal hit ${s.hitDays} of ${s.days} days'
            '${s.bestDay == null ? '' : ' · best ${fmtLitres(roundToStep(s.bestMl, 100))} on ${fmtShortDate(s.bestDay!)}'}';

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: canBack ? () => onMonth(DateTime(month.year, month.month - 1)) : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Center(
                  child: Text('${_names[month.month - 1]} ${month.year}',
                      style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: canForward ? () => onMonth(DateTime(month.year, month.month + 1)) : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 4),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: MonthGrid(
              key: ValueKey('${month.year}-${month.month}'),
              month: month,
              totals: totals,
              targetFor: targetFor,
              selected: selected,
              today: today,
              onSelect: onSelect,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(stats, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ),
        ],
      ),
    );
  }
}
