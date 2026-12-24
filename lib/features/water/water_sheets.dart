import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/schedule_types.dart';
import '../../domain/targets.dart';
import '../../domain/water_sizes.dart';
import '../../state/app_state.dart';
import '../masters/masters_controller.dart';
import '../masters/water_sizes_screen.dart';
import '../profile/profile_inputs.dart';
import '../today/data/today_controller.dart';
import '../today/widgets/fuel_cards.dart' show WaterBottle;
import 'water_controller.dart';

/// Logs a custom amount on [day] (today by default), or edits [entry].
Future<void> showWaterEntrySheet(BuildContext context, {DateTime? day, WaterLogRow? entry}) =>
    showGlassSheet<void>(
      context,
      tint: KColors.water,
      builder: (_) => _WaterEntrySheet(day: day, entry: entry),
    );

class _WaterEntrySheet extends StatefulWidget {
  const _WaterEntrySheet({this.day, this.entry});

  final DateTime? day;
  final WaterLogRow? entry;

  @override
  State<_WaterEntrySheet> createState() => _WaterEntrySheetState();
}

class _WaterEntrySheetState extends State<_WaterEntrySheet> {
  late int _ml;

  /// Null means "now" (only for today).
  int? _minute;
  late DateTime _day;
  late bool _isToday;

  @override
  void initState() {
    super.initState();
    final water = WaterScope.of(context);
    final e = widget.entry;
    _day = e != null ? parseDateKey(e.day) : dayOf(widget.day ?? water.today);
    _isToday = _day == water.today;
    _ml = e?.ml ?? water.usual;
    _minute = e != null
        ? e.loggedAt.hour * 60 + e.loggedAt.minute
        : _isToday
            ? null
            : 12 * 60;
  }

  void _setMl(int ml) {
    HapticFeedback.selectionClick();
    setState(() => _ml = ml.clamp(50, 2000));
  }

  Future<void> _save() async {
    HapticFeedback.mediumImpact();
    final today = TodayScope.of(context);
    final water = WaterScope.of(context);
    final e = widget.entry;
    if (e != null) {
      await water.update(e, ml: _ml, minute: _minute!);
      if (mounted) showKSnack(context, 'Entry updated', icon: Icons.water_drop_rounded);
    } else {
      // Logging "now" today goes through Today, which also ticks off hydration items.
      final id = _isToday && _minute == null
          ? await today.addWater(_ml)
          : await water.add(_ml, day: _day, minute: _minute);
      if (mounted) {
        showKSnack(
          context,
          '+${fmtMl(_ml)}${_isToday ? '' : ' on ${fmtShortDate(_day)}'}',
          icon: Icons.water_drop_rounded,
          onAction: () => water.remove(id),
        );
      }
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final water = WaterScope.of(context);
    final e = widget.entry!;
    await water.remove(e.id);
    if (!mounted) return;
    showKSnack(context, 'Removed ${fmtMl(e.ml)}',
        icon: Icons.delete_outline_rounded, onAction: () => water.restore(e.id));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    // Your water sizes, in your order; the built-in ones without Masters.
    final masters = MastersScope.maybeWatch(context);
    final sizes = masters?.waterSizes ?? WaterSizeBook.builtIn;
    final isEdit = widget.entry != null;
    final title = isEdit
        ? 'Edit entry'
        : _isToday
            ? 'Log water'
            : 'Log water · ${fmtShortDate(_day)}';
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          Row(
            children: [
              SizedBox(height: 120, child: WaterBottle(fraction: _ml / 1000)),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sizes.labelFor(_ml), style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
                    Row(
                      children: [
                        _Round(Icons.remove_rounded, 'Less water', () => _setMl(_ml - 50)),
                        Expanded(
                          child: Center(
                            child: Text.rich(TextSpan(children: [
                              TextSpan(text: '$_ml', style: numberStyle(context, 40)),
                              TextSpan(
                                  text: ' ml',
                                  style: context.text.titleMedium?.copyWith(color: k.inkMuted)),
                            ])),
                          ),
                        ),
                        _Round(Icons.add_rounded, 'More water', () => _setMl(_ml + 50)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: KColors.water,
              thumbColor: KColors.water,
              inactiveTrackColor: k.track,
            ),
            child: Slider(
              value: _ml.clamp(50, 1500).toDouble(),
              min: 50,
              max: 1500,
              divisions: 29,
              onChanged: (v) => setState(() => _ml = v.round()),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // A long name of your own goes onto more lines.
              for (final s in sizes.visible)
                PillButton(
                  label: s.label,
                  color: KColors.water,
                  filled: s.ml == _ml,
                  wrap: true,
                  onTap: () => _setMl(s.ml),
                ),
            ],
          ),
          if (masters != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(WaterSizesScreen.route()),
                icon: const Icon(Icons.tune_rounded, size: 18, color: KColors.water),
                label: Text(
                  'Edit sizes',
                  style: context.text.labelLarge?.copyWith(color: k.ink, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          const SizedBox(height: 16),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              final now = ClockScope.of(context).now;
              final m = _minute ?? now.hour * 60 + now.minute;
              final t = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
              );
              if (t != null) setState(() => _minute = t.hour * 60 + t.minute);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Row(
                children: [
                  IconBubble(icon: Icons.schedule_rounded, color: KColors.water, size: 36),
                  const SizedBox(width: 12),
                  Expanded(child: Text('When', style: context.text.titleSmall)),
                  Text(_minute == null ? 'Now' : fmtMinutes(_minute!),
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  Icon(Icons.chevron_right_rounded, color: k.inkMuted),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (isEdit)
                PillButton(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  color: KColors.danger,
                  onTap: _delete,
                ),
              const Spacer(),
              PillButton(
                label: isEdit ? 'Save' : 'Log ${fmtMl(_ml)}',
                icon: Icons.check_rounded,
                color: KColors.water,
                filled: true,
                onTap: _save,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round(this.icon, this.label, this.onTap);

  final IconData icon;

  /// What it does, such as "More water": its tooltip and what TalkBack reads.
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(
          container: true,
          button: true,
          label: label,
          onTap: onTap,
          excludeSemantics: true,
          child: Material(
            color: context.k.track,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, size: 20, color: context.k.ink)),
            ),
          ),
        ),
      );
}

/// Sets your base daily water target, or puts it back on auto.
Future<void> showWaterTargetSheet(BuildContext context) {
  final app = AppScope.read(context);
  final p = app.profile;
  if (p == null) return Future.value();
  final auto = TargetCalculator.water(weightKg: p.weightKg);
  var value = (p.waterOverrideMl ?? auto).toDouble();
  return showGlassSheet<void>(
    context,
    tint: KColors.water,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text('Daily water target',
                style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              'Auto is 35 ml per kg (at least 2 L): ${fmtMl(auto)} for ${p.weightKg.toStringAsFixed(p.weightKg % 1 == 0 ? 0 : 1)} kg. '
              'Training days add about 500 ml per hour of workout on top.',
              style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
            ),
            const SizedBox(height: 14),
            NumberSlider(
              label: 'Base target',
              value: value,
              min: 1000,
              max: 6000,
              step: 250,
              unit: 'ml',
              color: KColors.water,
              onChanged: (v) => setState(() => value = v),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                PillButton(
                  label: 'Use auto (${fmtLitres(auto)})',
                  icon: Icons.auto_awesome_rounded,
                  color: KColors.water,
                  onTap: () async {
                    await app.updateProfile(const ProfilesCompanion(waterOverrideMl: Value(null)));
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
                const Spacer(),
                PillButton(
                  label: 'Save',
                  icon: Icons.check_rounded,
                  color: KColors.water,
                  filled: true,
                  onTap: () async {
                    final v = value.round();
                    await app.updateProfile(ProfilesCompanion(waterOverrideMl: Value(v == auto ? null : v)));
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
