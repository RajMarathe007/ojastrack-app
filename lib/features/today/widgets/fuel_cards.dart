import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/bits.dart';
import '../../../core/widgets/glass_card.dart';
import '../../fuel/fuel_screen.dart' show FuelScreen, FuelView;
import '../../meals/meal_sheets.dart';
import '../../shell/home_shell.dart' show HomeTab, HomeTabs;
import '../data/today_controller.dart';
import '../data/today_models.dart';

/// Water and protein side by side, or one above the other when the phone
/// is narrow for the text size.
class FuelRow extends StatelessWidget {
  const FuelRow({super.key, required this.snap});

  final TodaySnapshot snap;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // Larger text needs more room under the bottle and the gauge.
    final height = 284.0 + 120.0 * math.max(0.0, scale - 1);
    return LayoutBuilder(
      builder: (context, c) {
        if ((c.maxWidth - 12) / 2 >= 136 * scale) {
          return SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _WaterCard(snap)),
                const SizedBox(width: 12),
                Expanded(child: _ProteinCard(snap)),
              ],
            ),
          );
        }
        return Column(
          children: [
            SizedBox(height: height, child: _WaterCard(snap)),
            const SizedBox(height: 12),
            SizedBox(height: height, child: _ProteinCard(snap)),
          ],
        );
      },
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle(this.icon, this.label, this.color, this.trailing);

  final IconData icon;
  final String label;
  final Color color;
  final String trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 4),
          Text(trailing, style: context.text.labelLarge?.copyWith(color: context.k.inkMuted)),
        ],
      );
}

class _WaterCard extends StatelessWidget {
  const _WaterCard(this.snap);

  final TodaySnapshot snap;

  @override
  Widget build(BuildContext context) {
    final ctrl = TodayScope.of(context);
    Future<void> add(int ml) async {
      HapticFeedback.lightImpact();
      final before = snap.waterMl;
      final id = await ctrl.addWater(ml);
      if (!context.mounted) return;
      final reached = before < snap.waterTargetMl && before + ml >= snap.waterTargetMl;
      showKSnack(
        context,
        reached ? 'Hydration goal reached!' : '+${fmtMl(ml)} · ${fmtMl(before + ml)} today',
        icon: reached ? Icons.celebration_rounded : Icons.water_drop_rounded,
        onAction: () => ctrl.removeWater(id),
      );
    }

    final amounts = ctrl.water.topAmounts(2);
    return GlassCard(
      tint: KColors.water,
      padding: const EdgeInsets.all(14),
      onTap: () {
        FuelScreen.view.value = FuelView.water;
        HomeTabs.go(context, HomeTab.fuel);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle(Icons.water_drop_rounded, 'Water', KColors.water,
              '${(snap.waterFrac * 100).round()}%'),
          const SizedBox(height: 8),
          Expanded(child: Center(child: WaterBottle(fraction: snap.waterFrac))),
          const SizedBox(height: 8),
          Text(fmtMl(snap.waterMl), style: numberStyle(context, 22)),
          Text('of ${fmtLitres(snap.waterTargetMl)}',
              style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (i, ml) in amounts.indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(child: PillButton(label: '+$ml', color: KColors.water, fit: true, onTap: () => add(ml))),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// A bottle whose liquid level rises smoothly and whose surface keeps waving.
class WaterBottle extends StatefulWidget {
  const WaterBottle({super.key, required this.fraction});

  final double fraction;

  @override
  State<WaterBottle> createState() => _WaterBottleState();
}

class _WaterBottleState extends State<WaterBottle> with SingleTickerProviderStateMixin {
  late final AnimationController _wave =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outline = context.k.ink.withValues(alpha: 0.25);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: widget.fraction),
      duration: const Duration(milliseconds: 1200),
      curve: Curves.easeOutCubic,
      builder: (context, level, _) => AspectRatio(
        aspectRatio: 0.6,
        child: CustomPaint(painter: _BottlePainter(_wave, level, outline)),
      ),
    );
  }
}

class _BottlePainter extends CustomPainter {
  _BottlePainter(this.wave, this.level, this.outline) : super(repaint: wave);

  final Animation<double> wave;
  final double level;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final capH = h * 0.07, neckH = h * 0.08;
    final bodyTop = capH + neckH;
    final body = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Rect.fromLTWH(0, bodyTop, w, h - bodyTop), Radius.circular(w * 0.28)));
    final neck = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.34, capH - 2, w * 0.32, neckH + w * 0.12), const Radius.circular(6)));
    final bottle = Path.combine(PathOperation.union, body, neck);

    // Cap.
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.30, 0, w * 0.40, capH), const Radius.circular(5)),
      Paint()..color = KColors.water.withValues(alpha: 0.85),
    );
    // Glass.
    canvas.drawPath(bottle, Paint()..color = KColors.water.withValues(alpha: 0.08));

    // Liquid with two layered waves.
    final lv = level.clamp(0.0, 1.0);
    if (lv > 0.005) {
      canvas.save();
      canvas.clipPath(bottle);
      final top = bodyTop + (h - bodyTop) * (1 - lv);
      final t = wave.value * 2 * math.pi;
      for (var layer = 0; layer < 2; layer++) {
        final amp = 4.5 - layer * 1.5;
        final shift = t + layer * math.pi * 0.7;
        final path = Path()..moveTo(0, h);
        for (double x = 0; x <= w; x += 2) {
          path.lineTo(x, top + math.sin(x / w * 2 * math.pi + shift) * amp);
        }
        path
          ..lineTo(w, h)
          ..close();
        canvas.drawPath(
          path,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: layer == 0
                  ? [KColors.water.withValues(alpha: 0.35), KColors.water.withValues(alpha: 0.5)]
                  : [KColors.water, KColors.waterDeep],
            ).createShader(Rect.fromLTWH(0, top - amp, w, h - top + amp)),
        );
      }
      canvas.restore();
    }

    // Shine.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.14, bodyTop + h * 0.08, w * 0.07, (h - bodyTop) * 0.5),
        const Radius.circular(20),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );
    canvas.drawPath(
      bottle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = outline,
    );
  }

  @override
  bool shouldRepaint(_BottlePainter oldDelegate) =>
      oldDelegate.level != level || oldDelegate.outline != outline;
}

class _ProteinCard extends StatelessWidget {
  const _ProteinCard(this.snap);

  final TodaySnapshot snap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final meals = snap.upcomingMeals;
    final left = snap.proteinLeft;
    final hint = left <= 0
        ? 'Target hit'
        : meals.isEmpty
            ? 'No meals left today'
            : 'Next: ${meals.first.item.title} · aim ${(left / meals.length).round()} g';
    return GlassCard(
      tint: KColors.protein,
      padding: const EdgeInsets.all(14),
      onTap: () {
        FuelScreen.view.value = FuelView.meals;
        HomeTabs.go(context, HomeTab.fuel);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle(Icons.restaurant_rounded, 'Protein', KColors.protein,
              '${(snap.proteinFrac * 100).round()}%'),
          const SizedBox(height: 8),
          Expanded(
            child: Center(
              child: ProteinGauge(value: snap.proteinG, target: snap.proteinTargetG),
            ),
          ),
          const SizedBox(height: 8),
          Text(left > 0 ? '$left g left' : 'Done for today',
              style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          Text(hint,
              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: PillButton(
              label: 'Log meal',
              icon: Icons.add_rounded,
              color: KColors.protein,
              onTap: () => showMealEntrySheet(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// 270° gauge with the grams in the middle.
class ProteinGauge extends StatelessWidget {
  const ProteinGauge({super.key, required this.value, required this.target});

  final int value;
  final int target;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final size = math.min(box.maxWidth, box.maxHeight);
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value.toDouble()),
            duration: const Duration(milliseconds: 1200),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => SizedBox.square(
              dimension: size,
              child: CustomPaint(
                painter: _GaugePainter((v / target).clamp(0.0, 1.0)),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${v.round()}', style: numberStyle(context, size * 0.24)),
                      Text('of $target g',
                          style: context.text.labelSmall?.copyWith(color: context.k.inkMuted)),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.fraction);

  final double fraction;

  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 11.0;
    final rect = (Offset.zero & size).deflate(stroke / 2 + 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, _start, _sweep, false,
        base..color = KColors.protein.withValues(alpha: 0.18));
    if (fraction > 0.001) {
      canvas.drawArc(
        rect,
        _start,
        _sweep * fraction,
        false,
        base
          ..color = KColors.protein
          ..shader = const SweepGradient(
            colors: [Color(0xFFFFC46B), KColors.protein, Color(0xFFFF7A1C)],
            transform: GradientRotation(math.pi * 0.75),
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePainter oldDelegate) => oldDelegate.fraction != fraction;
}
