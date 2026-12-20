import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/profile_enums.dart';
import '../../domain/targets.dart';

IconData goalIcon(Goal g) => switch (g) {
      Goal.loseFat => Icons.local_fire_department_rounded,
      Goal.maintain => Icons.balance_rounded,
      Goal.buildMuscle => Icons.fitness_center_rounded,
    };

IconData activityIcon(ActivityLevel a) => switch (a) {
      ActivityLevel.sedentary => Icons.weekend_rounded,
      ActivityLevel.light => Icons.directions_walk_rounded,
      ActivityLevel.moderate => Icons.directions_run_rounded,
      ActivityLevel.active => Icons.sports_martial_arts_rounded,
      ActivityLevel.athlete => Icons.bolt_rounded,
    };

/// Big number with − / + buttons and a slider.
class NumberSlider extends StatelessWidget {
  const NumberSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.unit,
    required this.onChanged,
    this.color = KColors.routine,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final double step;
  final String unit;
  final Color color;
  final ValueChanged<double> onChanged;

  String get _text => step < 1 ? value.toStringAsFixed(1) : value.round().toString();

  void _nudge(double delta) {
    HapticFeedback.selectionClick();
    onChanged((value + delta).clamp(min, max).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
          Row(
            children: [
              _RoundIcon(Icons.remove_rounded, () => _nudge(-step)),
              Expanded(
                child: Center(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: _text, style: numberStyle(context, 40)),
                      TextSpan(
                        text: ' $unit',
                        style: context.text.titleMedium?.copyWith(color: k.inkMuted),
                      ),
                    ]),
                  ),
                ),
              ),
              _RoundIcon(Icons.add_rounded, () => _nudge(step)),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: color,
              thumbColor: color,
              inactiveTrackColor: k.track,
              overlayColor: color.withValues(alpha: 0.12),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: ((max - min) / step).round(),
              onChanged: (v) => onChanged((v / step).round() * step),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon(this.icon, this.onTap);

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: context.k.track,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(icon, size: 20, color: context.k.ink),
          ),
        ),
      );
}

/// A vertical list of selectable glass tiles.
class ChoiceList<T> extends StatelessWidget {
  const ChoiceList({
    super.key,
    required this.options,
    required this.selected,
    required this.title,
    required this.onSelected,
    this.subtitle,
    this.icon,
    this.color = KColors.routine,
    this.dense = false,
  });

  final List<T> options;
  final T selected;
  final String Function(T) title;
  final String Function(T)? subtitle;
  final IconData Function(T)? icon;
  final Color color;
  final bool dense;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      children: [
        for (final o in options)
          Padding(
            padding: EdgeInsets.only(bottom: dense ? 8 : 10),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: o == selected ? color : Colors.transparent,
                  width: 2,
                ),
              ),
              child: GlassCard(
                radius: 18,
                tint: o == selected ? color : null,
                padding: EdgeInsets.all(dense ? 12 : 14),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onSelected(o);
                },
                child: Row(
                  children: [
                    if (icon != null) ...[
                      IconBubble(icon: icon!(o), color: color, size: dense ? 36 : 42),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title(o),
                              style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                          if (subtitle != null)
                            Text(subtitle!(o),
                                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                        ],
                      ),
                    ),
                    AnimatedScale(
                      scale: o == selected ? 1 : 0,
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOutBack,
                      child: Icon(Icons.check_circle_rounded, color: color),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Horizontal wrap of pill choices.
class PillChoice<T> extends StatelessWidget {
  const PillChoice({
    super.key,
    required this.options,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.color = KColors.routine,
  });

  final List<T> options;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;
  final Color color;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final o in options)
            PillButton(
              label: label(o),
              color: color,
              filled: o == selected,
              icon: o == selected ? Icons.check_rounded : null,
              onTap: () {
                HapticFeedback.selectionClick();
                onSelected(o);
              },
            ),
        ],
      );
}

/// Tile showing a time; tap to pick a new one.
class TimeTile extends StatelessWidget {
  const TimeTile({
    super.key,
    required this.label,
    required this.icon,
    required this.minute,
    required this.onChanged,
    this.color = KColors.routine,
  });

  final String label;
  final IconData icon;
  final int minute;
  final ValueChanged<int> onChanged;
  final Color color;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.all(14),
        onTap: () async {
          final picked = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
          );
          if (picked != null) onChanged(picked.hour * 60 + picked.minute);
        },
        child: Row(
          children: [
            IconBubble(icon: icon, color: color, size: 40),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: context.text.titleSmall)),
            Text(fmtMinutes(minute), style: numberStyle(context, 22)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: context.k.inkMuted),
          ],
        ),
      );
}

/// Three animated target tiles: protein, water, calories.
class TargetsPreview extends StatelessWidget {
  const TargetsPreview({super.key, required this.targets, this.large = false});

  final DailyTargets targets;
  final bool large;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: _Stat(Icons.restaurant_rounded, KColors.protein, targets.proteinG, 'g protein', large)),
          const SizedBox(width: 8),
          Expanded(child: _Stat(Icons.water_drop_rounded, KColors.water, targets.baseWaterMl, 'ml water', large)),
          const SizedBox(width: 8),
          Expanded(child: _Stat(Icons.local_fire_department_rounded, KColors.workout, targets.caloriesKcal ?? 0, 'kcal', large)),
        ],
      );
}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.color, this.value, this.unit, this.large);

  final IconData icon;
  final Color color;
  final int value;
  final String unit;
  final bool large;

  @override
  Widget build(BuildContext context) => GlassCard(
        tint: color,
        radius: 18,
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: large ? 18 : 10),
        child: Column(
          children: [
            Icon(icon, color: color, size: large ? 26 : 18),
            SizedBox(height: large ? 8 : 4),
            TweenAnimationBuilder<double>(
              tween: Tween(end: value.toDouble()),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => FittedBox(
                child: Text(_group(v.round()), style: numberStyle(context, large ? 30 : 20)),
              ),
            ),
            Text(unit,
                style: context.text.labelSmall?.copyWith(color: context.k.inkMuted),
                maxLines: 1),
          ],
        ),
      );
}

String _group(int n) => fmtMl(n).replaceAll(' ml', '');

/// Animated Kadence mark: four orbiting arcs in the tracking colors.
class KadenceLogo extends StatefulWidget {
  const KadenceLogo({super.key, this.size = 120});

  final double size;

  @override
  State<KadenceLogo> createState() => _KadenceLogoState();
}

class _KadenceLogoState extends State<KadenceLogo> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 8))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(painter: _LogoPainter(_c, context.k.glow)),
      );
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.anim, this.glow) : super(repaint: anim);

  final Animation<double> anim;
  final Color glow;

  static const _colors = [KColors.routine, KColors.water, KColors.protein, KColors.workout];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final t = anim.value * 2 * math.pi;
    canvas.drawCircle(
      c,
      size.width * 0.5,
      Paint()
        ..shader = RadialGradient(colors: [glow.withValues(alpha: 0.4), glow.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: size.width * 0.5)),
    );
    for (var i = 0; i < 4; i++) {
      final r = size.width * (0.42 - i * 0.08);
      final dir = i.isEven ? 1 : -1;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        t * dir * (1 + i * 0.25) + i,
        math.pi * (1.1 + 0.15 * math.sin(t + i)),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.045
          ..strokeCap = StrokeCap.round
          ..color = _colors[i],
      );
    }
    canvas.drawCircle(c, size.width * 0.06, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_LogoPainter oldDelegate) => false;
}
