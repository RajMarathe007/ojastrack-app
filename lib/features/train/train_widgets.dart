import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../domain/training_types.dart';

IconData muscleIcon(Muscle? m) => switch (m) {
      Muscle.chest => Icons.fitness_center_rounded,
      Muscle.back => Icons.rowing_rounded,
      Muscle.shoulders => Icons.sports_handball_rounded,
      Muscle.arms => Icons.sports_mma_rounded,
      Muscle.legs => Icons.directions_walk_rounded,
      Muscle.core => Icons.self_improvement_rounded,
      Muscle.cardio => Icons.directions_run_rounded,
      Muscle.fullBody => Icons.accessibility_new_rounded,
      null => Icons.fitness_center_rounded,
    };

IconData kindIcon(ExerciseKind k) => switch (k) {
      ExerciseKind.weighted => Icons.fitness_center_rounded,
      ExerciseKind.bodyweight => Icons.accessibility_new_rounded,
      ExerciseKind.timed => Icons.timer_rounded,
    };

/// How a workout felt, 1 (rough) to 5 (great).
const feelLabels = ['Rough', 'Hard', 'OK', 'Good', 'Great'];

IconData feelIcon(int feel) => switch (feel) {
      1 => Icons.sentiment_very_dissatisfied_rounded,
      2 => Icons.sentiment_dissatisfied_rounded,
      3 => Icons.sentiment_neutral_rounded,
      4 => Icons.sentiment_satisfied_rounded,
      _ => Icons.sentiment_very_satisfied_rounded,
    };

/// A number with − and + buttons; tap the number to type it. Optional quick
/// steps (such as +2.5 / +5 kg) sit underneath.
class ValueStepper extends StatelessWidget {
  const ValueStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.step = 1,
    this.min = 0,
    this.max = 999,
    this.unit = '',
    this.typeUnit,
    this.format,
    this.quick = const [],
    this.color = KColors.workout,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final double step;
  final double min;
  final double max;
  final String unit;

  /// The unit the number is typed in when [format] writes its own ("1h 30m"
  /// is typed as 90 min, "1:30" as 90 s); [unit] when null.
  final String? typeUnit;
  final String Function(double)? format;
  final List<double> quick;
  final Color color;

  /// [v] as it is typed: 90, 1000 or 2.5, without a format's units or commas.
  static String _plain(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  String _text(double v) => format?.call(v) ?? _plain(v);

  void _set(double v) {
    HapticFeedback.selectionClick();
    onChanged(double.parse(v.clamp(min, max).toStringAsFixed(2)));
  }

  Future<void> _type(BuildContext context) async {
    final v = await showDialog<double>(
      context: context,
      builder: (_) => _TypeValue(label: label, text: _plain(value), unit: typeUnit ?? unit),
    );
    if (v != null) _set(v);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
        Row(
          children: [
            RoundIconButton(Icons.remove_rounded, () => _set(value - step), label: 'Less $label'),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _type(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Center(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: _text(value), style: numberStyle(context, 36)),
                      if (unit.isNotEmpty)
                        TextSpan(text: ' $unit', style: context.text.titleMedium?.copyWith(color: k.inkMuted)),
                    ])),
                  ),
                ),
              ),
            ),
            RoundIconButton(Icons.add_rounded, () => _set(value + step), label: 'More $label'),
          ],
        ),
        if (quick.isNotEmpty) ...[
          const SizedBox(height: 6),
          // Wraps when the steps are long ("+24.66") or the text is large.
          Center(
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final q in quick)
                  ActionChip(
                    label: Text('${q > 0 ? '+' : '−'}${_text(q.abs())}'),
                    side: BorderSide.none,
                    backgroundColor: color.withValues(alpha: 0.14),
                    labelStyle: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: k.ink),
                    onPressed: () => _set(value + q),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Typing a stepper's number: it starts as the plain number, all of it
/// selected so that typing replaces it, with the unit beside it.
class _TypeValue extends StatefulWidget {
  const _TypeValue({required this.label, required this.text, required this.unit});

  final String label;
  final String text;
  final String unit;

  @override
  State<_TypeValue> createState() => _TypeValueState();
}

class _TypeValueState extends State<_TypeValue> {
  // Lives as long as the dialog, which still shows while it closes.
  late final _c = TextEditingController(text: widget.text)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.text.length);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, double.tryParse(_c.text));

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.label),
        content: TextField(
          controller: _c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(suffixText: widget.unit.isEmpty ? null : widget.unit),
          onSubmitted: (_) => _done(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: _done, child: const Text('Set')),
        ],
      );
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton(this.icon, this.onTap, {super.key, this.size = 20, this.label});

  final IconData icon;
  final VoidCallback onTap;
  final double size;

  /// What it does, such as "More Sets": its tooltip and what TalkBack reads.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: context.k.track,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        // At least 48 across, so that it is easy to hit.
        child: SizedBox.square(
          dimension: math.max(48, size + 20),
          child: Icon(icon, size: size, color: context.k.ink),
        ),
      ),
    );
    final label = this.label;
    if (label == null) return button;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: button,
      ),
    );
  }
}

/// A small rounded label, e.g. "6 exercises" or "↑ 2 ready".
class InfoChip extends StatelessWidget {
  const InfoChip(this.label, {super.key, this.icon, this.color});

  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.k.inkMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: (color ?? context.k.ink).withValues(alpha: color == null ? 0.07 : 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: c),
            const SizedBox(width: 4),
          ],
          Text(label,
              style: context.text.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: color ?? context.k.ink,
              )),
        ],
      ),
    );
  }
}

/// A circular countdown that drains as rest runs out.
class RestRing extends StatelessWidget {
  const RestRing({super.key, required this.fraction, required this.child, this.size = 92});

  /// Rest left, 1 → 0.
  final double fraction;
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(fraction.clamp(0.0, 1.0), context.k.track),
          child: Center(child: child),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.f, this.track);

  final double f;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 8.0;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - stroke / 2);
    canvas.drawArc(rect, 0, 2 * math.pi, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = track);
    if (f <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * f,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(
          colors: [Color(0xFFFF8FA3), KColors.workout],
          transform: GradientRotation(-math.pi / 2),
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.f != f || old.track != track;
}

/// A small line chart of values over time (oldest first) with the best one marked.
class TrendLine extends StatelessWidget {
  const TrendLine({super.key, required this.values, this.height = 120, this.color = KColors.workout});

  final List<double> values;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _TrendPainter(values, color, context.k.track, context.k.ink)),
      );
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.values, this.color, this.track, this.ink);

  final List<double> values;
  final Color color;
  final Color track;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    final span = math.max(hi - lo, hi * 0.1 + 1);
    const pad = 10.0;
    Offset at(int i) => Offset(
          values.length == 1 ? size.width / 2 : pad + (size.width - 2 * pad) * i / (values.length - 1),
          pad + (size.height - 2 * pad) * (1 - (values[i] - lo + span * 0.1) / (span * 1.2)),
        );
    for (var g = 0; g < 3; g++) {
      final y = pad + (size.height - 2 * pad) * g / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = track..strokeWidth = 1);
    }
    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      line.lineTo(at(i).dx, at(i).dy);
    }
    final fill = Path.from(line)
      ..lineTo(at(values.length - 1).dx, size.height)
      ..lineTo(at(0).dx, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    final best = values.indexOf(hi);
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(at(i), i == best ? 6 : 3.5, Paint()..color = i == best ? color : ink.withValues(alpha: 0.7));
      if (i == best) canvas.drawCircle(at(i), 10, Paint()..color = color.withValues(alpha: 0.22));
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) => true;
}
