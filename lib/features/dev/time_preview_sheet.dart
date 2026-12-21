import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../domain/nutrition.dart';
import '../../domain/profile_enums.dart';
import '../../domain/schedule.dart';
import '../../domain/schedule_types.dart';
import '../../domain/settings.dart';
import '../../state/app_state.dart';
import '../meals/meal_sheets.dart';
import '../meals/targets_sheet.dart';
import '../plan/activity_editor.dart';
import '../profile/profile_settings_screen.dart';
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';
import '../today/widgets/item_sheet.dart';
import '../water/water_sheets.dart';

import '../../core/format.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';

/// The time-preview tool is for development only; release builds hide it.
const kShowTimePreview = !kReleaseMode;

/// Debug builds can open a screen scrolled down: `?scroll=900`.
double devInitialScroll() =>
    kShowTimePreview ? double.tryParse(Uri.base.queryParameters['scroll'] ?? '') ?? 0 : 0;

/// Debug-only URL parameters for the Chrome preview:
/// `?time=18:20` preview a time, `?demo=1` create a sample profile with a
/// routine and some history (`?demo=empty`: profile only),
/// `?pack=aurora` pick a theme, `?open=settings`
/// open Profile & Settings, `?open=new` open the activity editor,
/// `?open=item` open today's first missed item, `?open=meal` the meal sheet,
/// `?open=targets` the protein calculator.
/// Onboarding also reads `?step=3`; the home screen reads `?tab=plan`, and
/// Fuel reads `?view=meals`.
void applyDevUrlParams(
  AppState app,
  OjasClock clock,
  GlobalKey<NavigatorState> navigator,
  TodayController today,
) {
  if (!kShowTimePreview) return;
  final q = Uri.base.queryParameters;
  final time = q['time']?.split(':');
  if (time != null && time.length == 2) {
    final h = int.tryParse(time[0]), m = int.tryParse(time[1]);
    if (h != null && m != null) clock.previewAt((h * 60 + m).clamp(0, 1439));
  }

  var done = false;
  Future<void> onLoaded() async {
    if (done || !app.loaded || !today.loaded) return;
    done = true;
    app.removeListener(onLoaded);
    today.removeListener(onLoaded);
    if (q['demo'] != null) await _seedDemo(app, today, clock.now, withRoutine: q['demo'] != 'empty');
    final pack = ThemePack.values.where((p) => p.name == q['pack']).firstOrNull;
    if (pack != null) await app.setThemePack(pack);
    final open = q['open'];
    if (open != null) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (open == 'settings') navigator.currentState?.push(ProfileSettingsScreen.route());
      final ctx = navigator.currentState?.overlay?.context;
      if (open == 'new' && ctx != null && ctx.mounted) showActivityEditor(ctx);
      if (open == 'water' && ctx != null && ctx.mounted) showWaterEntrySheet(ctx);
      if (open == 'meal' && ctx != null && ctx.mounted) showMealEntrySheet(ctx);
      if (open == 'targets' && ctx != null && ctx.mounted) showNutritionTargetsSheet(ctx);
      if (open == 'item' && ctx != null && ctx.mounted) {
        // The first missed item, or else the first item of the day.
        final items = today.snapshot(clock.now).items;
        final view = items.where((v) => v.status == ItemStatus.missed).firstOrNull ?? items.firstOrNull;
        if (view != null) showItemSheet(ctx, view);
      }
    }
  }

  app.addListener(onLoaded);
  today.addListener(onLoaded);
}

/// A sample profile, plus the starter routine and ten days of history
/// unless [withRoutine] is false (`?demo=empty`).
Future<void> _seedDemo(AppState app, TodayController today, DateTime now, {bool withRoutine = true}) async {
  if (app.needsOnboarding) {
    await app.createProfile(ProfilesCompanion.insert(
      name: 'Raj',
      weightKg: 72,
      heightCm: const Value(175),
      birthYear: Value(now.year - 29),
      sex: const Value(Sex.male),
      goal: Goal.buildMuscle,
      activityLevel: ActivityLevel.moderate,
    ));
  }
  if (!withRoutine || today.hasActivities) return;
  final created = DateTime(now.year, now.month, now.day - 10);
  await today.schedule.addAll([
    for (final a in starterRoutine(wakeMin: 390, sleepMin: 1350, activity: ActivityLevel.moderate))
      a.copyWith(createdAt: Value(created), updatedAt: Value(created)),
  ]);
  await _until(today, () => today.hasActivities);

  // Five good days in a row, then a weaker one before that.
  for (var i = 1; i <= 9; i++) {
    final day = DateTime(now.year, now.month, now.day - i);
    final plan = today.planOn(day);
    final skip = i == 6 ? plan.length ~/ 2 : (i.isEven ? 1 : 0);
    for (final p in plan.skip(skip)) {
      await today.schedule.setOutcome(p.activity.id, dateKey(day), status: OccurrenceStatus.done);
    }
  }
  // Today: everything that has ended is done, except one item left to miss.
  final nowMin = now.hour * 60 + now.minute;
  final past = today.planOn(now).where((p) => p.endMin <= nowMin).toList();
  for (final (i, p) in past.indexed) {
    if (i == 1) continue;
    await today.schedule.setOutcome(p.activity.id, today.todayKey, status: OccurrenceStatus.done);
  }
  // Water: today so far, and three weeks of mostly good days.
  const drinks = [500, 250, 250, 350, 500, 250, 250, 500, 350, 250];
  final water = today.water;
  var i = 0;
  for (var m = 400; m <= nowMin; m += 105) {
    await water.add(drinks[i++ % drinks.length], minute: m);
  }
  const pattern = [1.05, 0.9, 1.1, 1.0, 0.75, 1.15, 0.6, 1.0, 0.95, 1.05, 0.5, 1.0, 1.1, 0.85, 1.0, 0.7, 1.05, 0.9, 1.0, 0.8];
  for (var d = 1; d <= pattern.length; d++) {
    final day = DateTime(now.year, now.month, now.day - d);
    final goal = (2500 * pattern[d - 1]).round();
    var total = 0, j = d;
    for (var m = 400; total < goal && m < 1300; m += 95) {
      final ml = drinks[j++ % drinks.length];
      await water.add(ml, day: day, minute: m);
      total += ml;
    }
  }
  await _seedMeals(today, now);
}

/// Three weeks of typical meals (some days short of the protein target) and
/// a few saved meals.
Future<void> _seedMeals(TodayController today, DateTime now) async {
  MealValues meal(String slot, String text, int p, int c, int f, int kcal) =>
      MealValues(slot: slot, description: text, proteinG: p, carbsG: c, fatG: f, kcal: kcal);
  final menu = <(int, List<MealValues>)>[
    (450, [
      meal('Breakfast', 'Oats with milk and 1 scoop whey', 38, 45, 10, 420),
      meal('Breakfast', '3 eggs and 2 slices whole wheat toast', 26, 28, 15, 370),
      meal('Breakfast', '2 besan chilla with curd', 21, 50, 18, 430),
    ]),
    (790, [
      meal('Lunch', '2 roti, dal and paneer sabzi', 33, 75, 30, 690),
      meal('Lunch', '150g grilled chicken and rice', 51, 42, 6, 440),
      meal('Lunch', 'Rajma chawal with curd', 21, 75, 8, 470),
    ]),
    (1000, [
      meal('Snack', 'Greek yogurt + 10 almonds', 17, 8, 8, 180),
      meal('Snack', 'Roasted chana and buttermilk', 12, 30, 5, 220),
    ]),
    (1155, [meal('Post-workout', 'Whey shake', 24, 3, 2, 120)]),
    (1225, [
      meal('Dinner', 'Chicken curry with 2 roti', 37, 40, 22, 520),
      meal('Dinner', 'Paneer bhurji and 2 roti', 31, 38, 26, 510),
      meal('Dinner', 'Dal khichdi with curd', 17, 60, 10, 390),
    ]),
  ];
  final meals = today.meals;
  final nowMin = now.hour * 60 + now.minute;
  for (var d = 20; d >= 0; d--) {
    final day = DateTime(now.year, now.month, now.day - d);
    final training = const {1, 3, 5}.contains(day.weekday);
    for (final (i, (minute, options)) in menu.indexed) {
      if (d == 0 && minute > nowMin) break;
      if (options.first.slot == 'Post-workout' && !training) continue;
      if (d % 7 == 3 && i == 2) continue; // a skipped snack now and then
      await meals.add(options[(d + i) % options.length], day: day, minute: minute + (d * 7) % 20);
    }
  }
  for (final text in ['Oats with milk and 1 scoop whey', 'Whey shake', '150g grilled chicken and rice']) {
    final v = menu.expand((m) => m.$2).firstWhere((m) => m.description == text);
    await meals.save(v);
  }
}

/// Completes once [test] passes, checking whenever [l] notifies.
Future<void> _until(Listenable l, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  l.addListener(check);
  await done.future;
  l.removeListener(check);
}

void showTimePreviewSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.2),
      builder: (_) => const _TimePreviewSheet(),
    );

class _TimePreviewSheet extends StatefulWidget {
  const _TimePreviewSheet();

  @override
  State<_TimePreviewSheet> createState() => _TimePreviewSheetState();
}

class _TimePreviewSheetState extends State<_TimePreviewSheet> {
  static const _maxMinute = 1425.0; // 11:45 PM, so the slider steps by 15 min.
  static const _presets = [
    ('Dawn', 400),
    ('Morning', 615),
    ('Afternoon', 905),
    ('Dusk', 1085),
    ('Night', 1335),
  ];

  late double _minute;

  @override
  void initState() {
    super.initState();
    final now = ClockScope.of(context).now;
    _minute = (now.hour * 60 + now.minute).toDouble().clamp(0, _maxMinute);
  }

  void _set(int minute) {
    setState(() => _minute = minute.toDouble());
    ClockScope.of(context).previewAt(minute);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final m = _minute.round();
    final clock = ClockScope.of(context);
    final real = DateTime.now();
    final phase = clock.phaseAt(DateTime(real.year, real.month, real.day, m ~/ 60, m % 60));
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.paddingOf(context).bottom),
      child: GlassCard(
        radius: 28,
        blur: 28,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text('Preview time of day',
                style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text('See how OjasTrack adapts through the day. Debug builds only.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            const SizedBox(height: 18),
            Row(
              children: [
                Icon(phase.icon, color: k.glow),
                const SizedBox(width: 8),
                Text(phase.label, style: context.text.titleMedium),
                const Spacer(),
                Text(fmtMinutes(m), style: numberStyle(context, 26)),
              ],
            ),
            Slider(
              value: _minute,
              max: _maxMinute,
              divisions: 95,
              onChanged: (v) => _set(v.round()),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, minute) in _presets)
                  PillButton(label: label, color: k.glow, onTap: () => _set(minute)),
                PillButton(
                  label: 'Back to live',
                  icon: Icons.restart_alt_rounded,
                  color: k.glow,
                  filled: true,
                  onTap: () {
                    ClockScope.of(context).resetPreview();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
