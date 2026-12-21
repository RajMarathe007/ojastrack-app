import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/profile_enums.dart';
import '../../domain/targets.dart';
import '../../state/app_state.dart';
import '../profile/profile_inputs.dart';

/// The protein & macro calculator, or (with [manual]) your own targets.
Future<void> showNutritionTargetsSheet(BuildContext context, {bool manual = false}) {
  final app = AppScope.read(context);
  if (app.profile == null) return Future.value();
  return showGlassSheet<void>(
    context,
    tall: true,
    tint: KColors.protein,
    builder: (_) => _TargetsSheet(startManual: manual),
  );
}

class _TargetsSheet extends StatefulWidget {
  const _TargetsSheet({required this.startManual});

  final bool startManual;

  @override
  State<_TargetsSheet> createState() => _TargetsSheetState();
}

class _TargetsSheetState extends State<_TargetsSheet> {
  late bool _manual = widget.startManual;

  // Calculator inputs, starting from the profile.
  late double _weightKg;
  bool _lb = false;
  late Goal _goal;
  late ActivityLevel _activity;
  late bool _withCalories;
  late double _heightCm;
  late double _age;
  Sex? _sex;

  // Manual targets; null means "auto".
  int? _protein, _kcal, _carbs, _fat;

  @override
  void initState() {
    super.initState();
    final p = AppScope.read(context).profile!;
    _weightKg = p.weightKg;
    _goal = p.goal;
    _activity = p.activityLevel;
    _withCalories = p.heightCm != null && p.birthYear != null;
    _heightCm = p.heightCm ?? 170;
    _age = p.birthYear == null ? 28 : (DateTime.now().year - p.birthYear!).toDouble();
    _sex = p.sex;
    _protein = p.proteinOverrideG;
    _kcal = p.caloriesOverride;
    _carbs = p.carbsOverrideG;
    _fat = p.fatOverrideG;
  }

  DailyTargets get _calculated => TargetCalculator.compute(
        weightKg: _weightKg,
        heightCm: _withCalories ? _heightCm : null,
        age: _withCalories ? _age.round() : null,
        sex: _sex,
        goal: _goal,
        activity: _activity,
      );

  /// What the profile gives with no manual targets.
  DailyTargets get _auto {
    final p = AppScope.read(context).profile!;
    return TargetCalculator.compute(
      weightKg: p.weightKg,
      heightCm: p.heightCm,
      age: p.birthYear == null ? null : DateTime.now().year - p.birthYear!,
      sex: p.sex,
      goal: p.goal,
      activity: p.activityLevel,
    );
  }

  Future<void> _applyCalculated() async {
    HapticFeedback.mediumImpact();
    final app = AppScope.read(context);
    final t = _calculated;
    await app.updateProfile(ProfilesCompanion(
      weightKg: Value(_weightKg),
      goal: Value(_goal),
      activityLevel: Value(_activity),
      heightCm: _withCalories ? Value(_heightCm) : const Value.absent(),
      birthYear: _withCalories ? Value(DateTime.now().year - _age.round()) : const Value.absent(),
      sex: _withCalories ? Value(_sex) : const Value.absent(),
      proteinOverrideG: const Value(null),
      caloriesOverride: const Value(null),
      carbsOverrideG: const Value(null),
      fatOverrideG: const Value(null),
    ));
    if (!mounted) return;
    showKSnack(context, 'Targets updated · ${t.proteinG} g protein a day', icon: Icons.restaurant_rounded);
    Navigator.pop(context);
  }

  Future<void> _saveManual() async {
    HapticFeedback.mediumImpact();
    await AppScope.read(context).updateProfile(ProfilesCompanion(
      proteinOverrideG: Value(_protein),
      caloriesOverride: Value(_kcal),
      carbsOverrideG: Value(_carbs),
      fatOverrideG: Value(_fat),
    ));
    if (!mounted) return;
    showKSnack(context, 'Your targets are saved', icon: Icons.tune_rounded);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('Protein & macro targets', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          GlassCard(
            radius: 20,
            blur: 0,
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                for (final (manual, label, icon) in const [
                  (false, 'Calculator', Icons.calculate_rounded),
                  (true, 'Set manually', Icons.tune_rounded),
                ])
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _manual = manual);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          color: _manual == manual ? KColors.protein.withValues(alpha: 0.22) : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 17, color: _manual == manual ? KColors.protein : k.inkMuted),
                            const SizedBox(width: 6),
                            Text(label,
                                style: context.text.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: _manual == manual ? k.ink : k.inkMuted,
                                )),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _manual ? _manualForm(context) : _calculator(context),
          ),
        ],
      ),
    );
  }

  Widget _label(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(text, style: context.text.labelLarge?.copyWith(color: context.k.inkMuted)),
      );

  Widget _calculator(BuildContext context) {
    final k = context.k;
    final t = _calculated;
    final factor = TargetCalculator.proteinFactor(goal: _goal, activity: _activity);
    final (lo, hi) = TargetCalculator.proteinRange[_goal]!;
    final shownWeight = _lb ? _weightKg / kgPerLb : _weightKg;
    return Column(
      key: const ValueKey('calc'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Body weight', style: context.text.labelLarge?.copyWith(color: k.inkMuted))),
            PillChoice<bool>(
              options: const [false, true],
              selected: _lb,
              label: (lb) => lb ? 'lb' : 'kg',
              color: KColors.protein,
              onSelected: (lb) => setState(() => _lb = lb),
            ),
          ],
        ),
        const SizedBox(height: 8),
        NumberSlider(
          label: _lb ? 'Weight in pounds' : 'Weight in kilograms',
          value: _lb ? shownWeight.roundToDouble() : shownWeight,
          min: _lb ? 66 : 30,
          max: _lb ? 440 : 200,
          step: _lb ? 1 : 0.5,
          unit: _lb ? 'lb' : 'kg',
          color: KColors.protein,
          onChanged: (v) => setState(() => _weightKg = _lb ? double.parse((v * kgPerLb).toStringAsFixed(1)) : v),
        ),
        _label(context, 'Goal'),
        PillChoice<Goal>(
          options: Goal.values,
          selected: _goal,
          label: (g) => g.label,
          color: KColors.protein,
          onSelected: (g) => setState(() => _goal = g),
        ),
        _label(context, 'Activity / workouts'),
        PillChoice<ActivityLevel>(
          options: ActivityLevel.values,
          selected: _activity,
          label: (a) => a.label,
          color: KColors.protein,
          onSelected: (a) => setState(() => _activity = a),
        ),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _withCalories,
          activeThumbColor: KColors.protein,
          onChanged: (v) => setState(() => _withCalories = v),
          title: const Text('Calories, carbs & fat'),
          subtitle: const Text('Needs your height and age'),
        ),
        if (_withCalories) ...[
          NumberSlider(
            label: 'Height',
            value: _heightCm,
            min: 120,
            max: 220,
            step: 1,
            unit: 'cm',
            color: KColors.protein,
            onChanged: (v) => setState(() => _heightCm = v),
          ),
          const SizedBox(height: 10),
          NumberSlider(
            label: 'Age',
            value: _age,
            min: 13,
            max: 90,
            step: 1,
            unit: 'years',
            color: KColors.protein,
            onChanged: (v) => setState(() => _age = v),
          ),
          _label(context, 'Sex (for the calorie formula)'),
          PillChoice<Sex?>(
            options: const [Sex.male, Sex.female, null],
            selected: _sex,
            label: (s) => s?.label ?? 'Prefer not to say',
            color: KColors.protein,
            onSelected: (s) => setState(() => _sex = s),
          ),
        ],
        const SizedBox(height: 16),
        GlassCard(
          tint: KColors.protein,
          blur: 0,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: t.proteinG.toDouble()),
                    duration: const Duration(milliseconds: 500),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => Text('${v.round()}', style: numberStyle(context, 44)),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 6, bottom: 8),
                    child: Text('g protein a day', style: context.text.titleMedium?.copyWith(color: k.inkMuted)),
                  ),
                ],
              ),
              Text(
                '${factor.toStringAsFixed(1)} g per kg × ${_num(_weightKg)} kg. '
                '${_goal.label} uses $lo–$hi g/kg; more active people sit higher.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
              const SizedBox(height: 12),
              _Projection(targets: t),
              if (!_withCalories) ...[
                const SizedBox(height: 8),
                Text('Turn on calories to also get carbs and fat.',
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text('Saves these to your profile and clears manual targets.',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            ),
            const SizedBox(width: 10),
            PillButton(
              label: 'Use these',
              icon: Icons.check_rounded,
              color: KColors.protein,
              filled: true,
              onTap: _applyCalculated,
            ),
          ],
        ),
      ],
    );
  }

  Widget _manualForm(BuildContext context) {
    final k = context.k;
    final auto = _auto;
    Widget row(String label, String unit, int? value, int? autoValue, double min, double max, double step,
            int fallback, ValueChanged<int?> set) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              NumberSlider(
                label: value == null
                    ? '$label · auto${autoValue == null ? ' (needs height & age)' : ''}'
                    : '$label · your own',
                value: (value ?? autoValue ?? fallback).toDouble(),
                min: min,
                max: max,
                step: step,
                unit: unit,
                color: KColors.protein,
                onChanged: (v) => setState(() => set(v.round())),
              ),
              if (value != null)
                TextButton.icon(
                  onPressed: () => setState(() => set(null)),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                  label: Text(autoValue == null ? 'Clear' : 'Back to auto ($autoValue $unit)'),
                ),
            ],
          ),
        );

    final p = _protein ?? auto.proteinG;
    final kcal = _kcal ?? auto.caloriesKcal;
    final fat = _fat ?? (kcal == null ? null : (kcal * 0.25 / 9).round());
    final carbs = _carbs ?? (kcal == null || fat == null ? null : ((kcal - p * 4 - fat * 9) / 4).round().clamp(0, 2000));
    final sum = carbs == null || fat == null ? null : p * 4 + carbs * 4 + fat * 9;
    return Column(
      key: const ValueKey('manual'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Move a slider to set your own number. Anything left on auto follows your profile.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
        const SizedBox(height: 12),
        row('Protein', 'g', _protein, auto.proteinG, 40, 300, 5, 120, (v) => _protein = v),
        row('Calories', 'kcal', _kcal, auto.caloriesKcal, 1000, 5000, 10, 2000, (v) => _kcal = v),
        row('Carbs', 'g', _carbs, auto.carbsG, 0, 600, 5, 250, (v) => _carbs = v),
        row('Fat', 'g', _fat, auto.fatG, 20, 250, 5, 70, (v) => _fat = v),
        if (sum != null && kcal != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Protein, carbs and fat add up to ${fmtInt(sum)} kcal'
              '${(sum - kcal).abs() > 100 ? ', ${sum > kcal ? 'more' : 'less'} than your ${fmtInt(kcal)} kcal target' : ''}.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Text('Week: ${fmtInt(p * 7)} g · month: ${fmtInt(p * 30)} g protein',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            ),
            PillButton(
              label: 'Save',
              icon: Icons.check_rounded,
              color: KColors.protein,
              filled: true,
              onTap: _saveManual,
            ),
          ],
        ),
      ],
    );
  }
}

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// Daily, weekly (×7) and monthly (×30) targets side by side.
class _Projection extends StatelessWidget {
  const _Projection({required this.targets});

  final DailyTargets targets;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final rows = [
      ('Protein', targets.proteinG, 'g'),
      if (targets.caloriesKcal != null) ('Calories', targets.caloriesKcal!, 'kcal'),
      if (targets.carbsG != null) ('Carbs', targets.carbsG!, 'g'),
      if (targets.fatG != null) ('Fat', targets.fatG!, 'g'),
    ];
    TextStyle? head = context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800);
    return Table(
      columnWidths: const {0: FlexColumnWidth(1.2)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(children: [
          const SizedBox.shrink(),
          for (final h in const ['DAY', 'WEEK', 'MONTH'])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(h, textAlign: TextAlign.right, style: head),
            ),
        ]),
        for (final (label, v, unit) in rows)
          TableRow(children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(label, style: context.text.bodyMedium),
            ),
            for (final n in [1, 7, 30])
              Text('${fmtInt(v * n)} $unit',
                  textAlign: TextAlign.right,
                  style: context.text.bodyMedium?.copyWith(fontWeight: n == 1 ? FontWeight.w800 : FontWeight.w500)),
          ]),
      ],
    );
  }
}
