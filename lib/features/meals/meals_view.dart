import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/body_types.dart';
import '../../domain/nutrition.dart';
import '../../domain/schedule_types.dart';
import '../../domain/targets.dart';
import '../../state/app_state.dart';
import '../masters/masters_controller.dart';
import '../masters/my_meals_screen.dart';
import '../photos/photo_widgets.dart';
import '../today/data/today_controller.dart';
import '../today/widgets/fuel_cards.dart' show ProteinGauge;
import '../water/water_charts.dart';
import 'meal_controller.dart';
import 'meal_sheets.dart';
import 'targets_sheet.dart';

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Meals & protein: today's protein and macros, one-tap logging of your usual
/// meals, any day's meals by slot, the week, targets for day/week/month, the
/// month and your saved meals.
class MealsView extends StatefulWidget {
  const MealsView({super.key});

  @override
  State<MealsView> createState() => _MealsViewState();
}

class _MealsViewState extends State<MealsView> {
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
    final meals = MealScope.of(context);
    final ctrl = TodayScope.of(context);
    final app = AppScope.watch(context);
    if (app.profile == null) return const SizedBox.shrink();

    return ValueListenableBuilder(
      valueListenable: clock.minutes,
      builder: (context, now, _) => ListenableBuilder(
        listenable: Listenable.merge([meals, ctrl]),
        builder: (context, _) {
          final today = meals.today;
          final selected = _selected ?? today;
          final month = _month ?? today;
          final targets = app.targets(workoutMinutes: ctrl.plannedWorkoutMinutes)!;
          final target = targets.proteinG;
          int targetFor(DateTime _) => target;
          final protein = {for (final e in meals.byDay.entries) e.key: e.value.proteinG};
          final nowMin = now.hour * 60 + now.minute;

          // Stats only count days since you started logging.
          final firstKey = meals.byDay.keys.fold<String?>(
              null, (min, k) => min == null || k.compareTo(min) < 0 ? k : min);
          final firstDay = firstKey == null ? today : parseDateKey(firstKey);
          List<DateTime> since(List<DateTime> days) =>
              [for (final d in days) if (!d.isBefore(firstDay) && !d.isAfter(today)) d];
          List<DateTime> lastDays(int n) => [for (var i = n - 1; i >= 0; i--) today.subtract(Duration(days: i))];

          final week = lastDays(7);
          final streak = targetStreak(
            today: today,
            valueFor: (d) => protein[dateKey(d)] ?? 0,
            targetFor: targetFor,
          );
          final upcomingMeals = [
            for (final p in ctrl.planOn(today))
              if (p.activity.category == KCategory.meal && !p.isDone && p.endMin > nowMin) p.activity.title,
          ];

          final sections = <Widget>[
            _Hero(
              totals: meals.todayTotals,
              targets: targets,
              upcomingMeals: upcomingMeals,
            ),
            _QuickLog(
              slot: ctrl.guessSlotNow(),
              suggestions: meals.suggestions(slot: ctrl.guessSlotNow(), count: 3),
            ),
            _DayMeals(
              key: _dayKey,
              day: selected,
              today: today,
              logs: meals.logsOn(selected),
              onBackToToday: () => _select(today),
            ),
            _WeekCard(
              days: week,
              protein: protein,
              target: target,
              selected: selected,
              today: today,
              summary: summarizeNutrition(since(week), meals.byDay, targetFor),
              streak: streak,
              onSelect: (d) => _select(d, scroll: true),
            ),
            _TargetsCard(
              targets: targets,
              periods: {
                for (final n in const [1, 7, 30]) n: summarizeNutrition(lastDays(n), meals.byDay, targetFor),
              },
            ),
            _MonthCard(
              month: month,
              today: today,
              protein: protein,
              target: target,
              selected: selected,
              summary: summarizeNutrition(
                since([
                  for (var d = 1; d <= DateTime(month.year, month.month + 1, 0).day; d++)
                    DateTime(month.year, month.month, d),
                ]),
                meals.byDay,
                targetFor,
              ),
              onSelect: (d) => _select(d, scroll: true),
              onMonth: (m) => setState(() => _month = m),
            ),
            _SavedMeals(saved: meals.saved),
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
  const _Hero({required this.totals, required this.targets, required this.upcomingMeals});

  final DayNutrition totals;
  final DailyTargets targets;
  final List<String> upcomingMeals;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final target = targets.proteinG;
    final left = target - totals.proteinG;
    final (chip, chipColor) = left <= 0 ? ('Target hit', KColors.success) : ('$left g to go', KColors.protein);
    final hint = left <= 0
        ? 'Everything from here is a bonus.'
        : upcomingMeals.isNotEmpty
            ? 'Aim for ~${(left / upcomingMeals.length).round()} g at ${upcomingMeals.first.toLowerCase()}'
                '${upcomingMeals.length > 1 ? ' and each meal after' : ''}.'
            : totals.entries == 0
                ? 'Log your first meal to start the day.'
                : 'No meals left in your plan. A protein-rich snack closes the gap.';
    final macros = [
      if (targets.carbsG != null || totals.carbsG > 0) ('Carbs', totals.carbsG, targets.carbsG, 'g'),
      if (targets.fatG != null || totals.fatG > 0) ('Fat', totals.fatG, targets.fatG, 'g'),
      if (targets.caloriesKcal != null || totals.kcal > 0) ('Calories', totals.kcal, targets.caloriesKcal, 'kcal'),
    ];

    return GlassCard(
      tint: KColors.protein,
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(width: 136, height: 136, child: ProteinGauge(value: totals.proteinG, target: target)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('PROTEIN TODAY',
                        style: context.text.labelMedium
                            ?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => showNutritionTargetsSheet(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Wraps beside the gauge when the text is large.
                            Flexible(
                              child: Text('Target $target g${targets.proteinIsCustom ? '' : ' · auto'}',
                                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                            ),
                            const SizedBox(width: 4),
                            Icon(Icons.edit_rounded, size: 14, color: k.inkMuted),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: chipColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(chip,
                          style: context.text.labelLarge?.copyWith(color: chipColor, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(height: 8),
                    Text(hint, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
            ],
          ),
          if (macros.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                for (final (i, (label, value, goal, unit)) in macros.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                        Text(goal == null ? '${fmtInt(value)} $unit' : '${fmtInt(value)} / ${fmtInt(goal)}',
                            style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 5),
                        KProgressBar(
                          value: goal == null || goal == 0 ? 0 : value / goal,
                          color: KColors.protein,
                          height: 6,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickLog extends StatelessWidget {
  const _QuickLog({required this.slot, required this.suggestions});

  final String slot;
  final List<MealSuggestion> suggestions;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    if (suggestions.isEmpty) {
      return GlassCard(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            const IconBubble(icon: Icons.auto_awesome_rounded, color: KColors.protein, size: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Log your first meal', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('Type it like you would say it: "3 eggs and 2 toast". OjasTrack estimates the protein '
                      'and learns your usual meals.',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  const SizedBox(height: 10),
                  PillButton(
                    label: 'Log $slot',
                    icon: Icons.add_rounded,
                    color: KColors.protein,
                    filled: true,
                    onTap: () => showMealEntrySheet(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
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
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text('Quick log', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 8),
                    Icon(slotIcon(slot), size: 16, color: KColors.protein),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(slot,
                          style: context.text.labelLarge?.copyWith(color: KColors.protein, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 14, color: k.inkMuted),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text('Learns your meals', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in suggestions) ...[
                Expanded(child: _MealTile(s)),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: GlassCard(
                  radius: 18,
                  padding: const EdgeInsets.all(12),
                  onTap: () => showMealEntrySheet(context),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.edit_note_rounded, color: KColors.protein, size: 26),
                      const SizedBox(height: 6),
                      Text('Type a meal',
                          textAlign: TextAlign.center,
                          style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MealTile extends StatelessWidget {
  const _MealTile(this.s);

  final MealSuggestion s;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Log ${s.values.description}, ${s.values.proteinG} grams of protein',
        child: GestureDetector(
          onLongPress: () => showMealEntrySheet(context, prefill: s.values),
          child: GlassCard(
            radius: 18,
            tint: KColors.protein,
            padding: const EdgeInsets.all(12),
            onTap: () => quickLogMeal(context, s.values),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Shrinks to fit the tile when the text is large, as
                    // Quick add's water amounts do.
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${s.values.proteinG}', style: numberStyle(context, 22)),
                            Text(' g', style: context.text.labelLarge?.copyWith(color: context.k.inkMuted)),
                          ],
                        ),
                      ),
                    ),
                    if (s.isSaved) const Icon(Icons.star_rounded, size: 16, color: KColors.protein),
                  ],
                ),
                const SizedBox(height: 4),
                Text(s.values.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      );
}

class _DayMeals extends StatelessWidget {
  const _DayMeals({
    super.key,
    required this.day,
    required this.today,
    required this.logs,
    required this.onBackToToday,
  });

  final DateTime day;
  final DateTime today;
  final List<MealLogRow> logs;
  final VoidCallback onBackToToday;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final meals = MealScope.of(context);
    final isToday = day == today;
    final total = logs.fold(0, (s, l) => s + l.proteinG);
    final groups = groupBySlot(logs);
    // Meal photos, by meal, for the thumbnails.
    return PhotosByRef(
      kind: PhotoKind.meal,
      builder: (context, photos) => GlassCard(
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
                Text(isToday ? "Today's meals" : fmtShortDate(day),
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text('$total g protein', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          if (logs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(isToday ? 'Nothing logged yet today.' : 'Nothing logged on this day.',
                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            ),
          for (final (slot, entries) in groups) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                IconBubble(icon: slotIcon(slot), color: KColors.protein, size: 30),
                const SizedBox(width: 10),
                Text(slot, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(width: 8),
                Text(fmtTime(entries.first.loggedAt), style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                const Spacer(),
                Text('${entries.fold(0, (s, l) => s + l.proteinG)} g',
                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: KColors.protein)),
              ],
            ),
            for (final l in entries)
              Dismissible(
                key: ValueKey('meal-${l.id}'),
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
                  meals.remove(l.id);
                  showKSnack(context, 'Removed "${l.description}"',
                      icon: Icons.delete_outline_rounded, onAction: () => meals.restore(l.id));
                },
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => showMealEntrySheet(context, entry: l),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 6, 2, 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 30,
                          child: Center(
                            child: EmojiArt(foodPicture(l.description, foods: MastersScope.maybeOf(context)?.foodBook),
                                size: 24, fallback: slotIcon(slot)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (photos[l.id]?.firstOrNull case final photo?) ...[
                          PhotoThumb(id: photo.id, size: 40, radius: 10, hero: false),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(l.description, style: context.text.bodyMedium),
                              if (l.carbsG != null || l.fatG != null || l.kcal != null)
                                Text(
                                  [
                                    if (l.carbsG != null) '${l.carbsG} g carbs',
                                    if (l.fatG != null) '${l.fatG} g fat',
                                    if (l.kcal != null) '${l.kcal} kcal',
                                  ].join(' · '),
                                  style: context.text.labelSmall?.copyWith(color: k.inkMuted),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('${l.proteinG} g', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        Icon(Icons.chevron_right_rounded, color: k.inkMuted, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              PillButton(
                label: isToday ? 'Log a meal' : 'Add to ${fmtShortDate(day)}',
                icon: Icons.add_rounded,
                color: KColors.protein,
                onTap: () => showMealEntrySheet(context, day: day),
              ),
              const Spacer(),
              if (!isToday) TextButton(onPressed: onBackToToday, child: const Text('Back to today')),
            ],
          ),
        ],
      ),
      ),
    );
  }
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

String _grams(int g) => '$g g protein';

class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.days,
    required this.protein,
    required this.target,
    required this.selected,
    required this.today,
    required this.summary,
    required this.streak,
    required this.onSelect,
  });

  final List<DateTime> days;
  final Map<String, int> protein;
  final int target;
  final DateTime selected;
  final DateTime today;
  final NutritionSummary summary;
  final int streak;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 14),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    Text('Last 7 days', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text('grams of protein', style: context.text.labelMedium?.copyWith(color: context.k.inkMuted)),
                  ],
                ),
              ),
            ),
            WeekBars(
              days: days,
              totals: protein,
              targetFor: (_) => target,
              selected: selected,
              today: today,
              onSelect: onSelect,
              color: KColors.protein,
              deepColor: const Color(0xFFE07800),
              valueLabel: (g) => '$g',
              describe: _grams,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _Stat('daily average', '${summary.avgProteinG} g'),
                _Stat('target hit', '${summary.hitDays} / ${summary.days}'),
                _Stat('streak', streak == 1 ? '1 day' : '$streak days'),
              ],
            ),
          ],
        ),
      );
}

/// Target against what you ate, for today, the last 7 days or the last 30.
class _TargetsCard extends StatefulWidget {
  const _TargetsCard({required this.targets, required this.periods});

  final DailyTargets targets;

  /// Summaries for 1, 7 and 30 days.
  final Map<int, NutritionSummary> periods;

  @override
  State<_TargetsCard> createState() => _TargetsCardState();
}

class _TargetsCardState extends State<_TargetsCard> {
  var _days = 1;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final t = widget.targets;
    final s = widget.periods[_days]!;
    final app = AppScope.read(context);
    final p = app.profile!;
    final rows = [
      ('Protein', s.total.proteinG, t.proteinG, 'g', t.proteinIsCustom),
      if (t.caloriesKcal != null || s.total.kcal > 0) ('Calories', s.total.kcal, t.caloriesKcal, 'kcal', t.caloriesIsCustom),
      if (t.carbsG != null || s.total.carbsG > 0) ('Carbs', s.total.carbsG, t.carbsG, 'g', t.carbsIsCustom),
      if (t.fatG != null || s.total.fatG > 0) ('Fat', s.total.fatG, t.fatG, 'g', t.fatIsCustom),
    ];
    final factor = TargetCalculator.proteinFactor(goal: p.goal, activity: p.activityLevel);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The Day, Week and Month pills move under the title when they don't
          // fit side by side.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [
                Text('Targets', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (n, label) in const [(1, 'Day'), (7, 'Week'), (30, 'Month')])
                      PillButton(
                        label: label,
                        color: KColors.protein,
                        filled: _days == n,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _days = n);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _days == 1
                ? 'Today against your daily targets.'
                : 'Last $_days days against $_days × your daily targets · '
                    'average ${s.avgProteinG} g protein a day, target hit ${s.hitDays} of $_days days.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 12),
          for (final (label, value, daily, unit, custom) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(label, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                            ),
                            if (daily != null) ...[
                              const SizedBox(width: 6),
                              Text(custom ? 'your own' : 'auto',
                                  style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                            ],
                          ],
                        ),
                        Text(
                          daily == null
                              ? '${fmtInt(value)} $unit'
                              : '${fmtInt(value)} / ${fmtInt(daily * _days)} $unit',
                          style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  KProgressBar(
                    value: daily == null || daily == 0 ? 0 : value / (daily * _days),
                    color: KColors.protein,
                  ),
                ],
              ),
            ),
          Text(
            t.proteinIsCustom
                ? 'Protein is your own target.'
                : 'Protein: ${factor.toStringAsFixed(1)} g/kg × ${_num(p.weightKg)} kg · ${p.goal.label} · '
                    '${p.activityLevel.label.toLowerCase()}.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PillButton(
                label: 'Calculator',
                icon: Icons.calculate_rounded,
                color: KColors.protein,
                onTap: () => showNutritionTargetsSheet(context),
              ),
              PillButton(
                label: 'Set manually',
                icon: Icons.tune_rounded,
                color: KColors.protein,
                onTap: () => showNutritionTargetsSheet(context, manual: true),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.month,
    required this.today,
    required this.protein,
    required this.target,
    required this.selected,
    required this.summary,
    required this.onSelect,
    required this.onMonth,
  });

  final DateTime month;
  final DateTime today;
  final Map<String, int> protein;
  final int target;
  final DateTime selected;
  final NutritionSummary summary;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<DateTime> onMonth;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final earliest = today.subtract(const Duration(days: MealController.historyDays - 1));
    final canBack = DateTime(month.year, month.month).isAfter(DateTime(earliest.year, earliest.month));
    final canForward = DateTime(month.year, month.month).isBefore(DateTime(today.year, today.month));
    final s = summary;
    final stats = s.loggedDays == 0
        ? 'No meals logged this month.'
        : 'Average ${s.avgProteinG} g protein a day · target hit ${s.hitDays} of ${s.days} days'
            '${s.bestDay == null ? '' : ' · best ${s.bestProteinG} g on ${fmtShortDate(s.bestDay!)}'}'
            '${s.total.kcal > 0 ? ' · ${fmtInt(s.avgKcal)} kcal a day' : ''}';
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
                  child: Text('${_monthNames[month.month - 1]} ${month.year}',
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
              totals: protein,
              targetFor: (_) => target,
              selected: selected,
              today: today,
              onSelect: onSelect,
              color: KColors.protein,
              describe: _grams,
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

class _SavedMeals extends StatelessWidget {
  const _SavedMeals({required this.saved});

  final List<SavedMealRow> saved;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final meals = MealScope.of(context);
    final masters = MastersScope.maybeOf(context);
    // With large text the log pill goes under the words, which keeps the
    // name wide enough to read.
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // The count moves under the title when they don't fit side by
              // side.
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    Text('My meals', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    if (saved.isNotEmpty)
                      Text('${saved.length} saved', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              if (masters != null)
                TextButton(
                  onPressed: () => Navigator.of(context).push(MyMealsScreen.route()),
                  child: const Text('Manage'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (saved.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Turn on "Save to my meals" when you log something you eat often. It shows up here '
                  'for one-tap logging.',
                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            ),
          for (final s in saved)
            Dismissible(
              key: ValueKey('saved-${s.id}'),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(
                  color: KColors.danger.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.star_outline_rounded, color: Colors.white),
              ),
              onDismissed: (_) async {
                if (masters == null) {
                  meals.unsave(s.id);
                  showKSnack(context, 'Removed from my meals',
                      icon: Icons.star_outline_rounded, onAction: () => meals.resave(s.id));
                  return;
                }
                // Through Masters, a meal made of foods goes with its parts.
                final at = await masters.deleteSavedMeal(s.id);
                if (!context.mounted) return;
                showKSnack(context, 'Removed from my meals',
                    icon: Icons.star_outline_rounded, onAction: () => masters.restoreSavedMeal(s.id, at));
              },
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => showMealEntrySheet(context, prefill: MealValues.ofSaved(s, slot: TodayScope.of(context).guessSlotNow())),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                  child: Row(
                    children: [
                      EmojiArt(s.picture ?? foodPicture(s.description, foods: masters?.foodBook),
                          size: 34, backdrop: KColors.protein, fallback: slotIcon(s.slot ?? '')),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.description,
                                maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
                            Text(macroLine(MealValues.ofSaved(s)),
                                style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                            if (large) ...[
                              const SizedBox(height: 6),
                              _logPill(context, s),
                            ],
                          ],
                        ),
                      ),
                      if (!large) ...[
                        const SizedBox(width: 8),
                        _logPill(context, s),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Logs the meal now. Screen readers say which meal it logs.
  Widget _logPill(BuildContext context, SavedMealRow s) => PillButton(
        label: '+ ${s.proteinG} g',
        semanticLabel: 'Log ${s.description}, ${s.proteinG} g protein',
        color: KColors.protein,
        onTap: () => quickLogMeal(context, MealValues.ofSaved(s)),
      );
}
