import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/glass_card.dart';
import '../data/today_models.dart';

/// Concentric rings (activities, water, protein, workout and, if you study,
/// study time) around one score.
class DayScoreCard extends StatelessWidget {
  const DayScoreCard({super.key, required this.snap, required this.isReview});

  final TodaySnapshot snap;

  /// At night the card becomes a review of the day.
  final bool isReview;

  String get _verdict => switch (snap.score) {
        >= 85 => 'On fire',
        >= 60 => 'On track',
        >= 30 => 'Building up',
        _ => 'Just getting started',
      };

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final workout = snap.workout;
    final workoutLabel = switch (workout?.status) {
      null => snap.trainedToday ? 'Done' : 'Rest day',
      ItemStatus.done => 'Done',
      ItemStatus.now => 'Live',
      ItemStatus.missed => 'Missed',
      ItemStatus.upcoming => fmtMinutes(workout!.item.startMin),
    };
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          // The verdict moves under the title when they don't fit side by side.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 2,
              children: [
                Text(isReview ? "Today's review" : 'Day score',
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text(_verdict, style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              final orb = ScoreOrb(
                values: [
                  snap.activityFrac,
                  snap.waterFrac,
                  snap.proteinFrac,
                  snap.workoutFrac,
                  if (snap.studyShown) snap.studyFrac,
                ],
                colors: [
                  KColors.routine,
                  KColors.water,
                  KColors.protein,
                  KColors.workout,
                  if (snap.studyShown) KColors.study,
                ],
                score: snap.score,
              );
              final legend = Column(
                children: [
                  _Legend(Icons.check_circle_rounded, 'Activities', '${snap.doneCount} / ${snap.total}', KColors.routine),
                  _Legend(Icons.water_drop_rounded, 'Water',
                      '${(snap.waterMl / 1000).toStringAsFixed(1)} / ${fmtLitres(snap.waterTargetMl)}', KColors.water),
                  _Legend(Icons.restaurant_rounded, 'Protein', '${snap.proteinG} / ${snap.proteinTargetG} g', KColors.protein),
                  _Legend(Icons.fitness_center_rounded, 'Workout', workoutLabel, KColors.workout),
                  if (snap.studyShown)
                    _Legend(Icons.school_rounded, 'Study', '${snap.studyMin} / ${snap.studyTargetMin} min', KColors.study),
                ],
              );
              // Side by side while the legend has room next to the orb;
              // under it on a narrow phone or with large text.
              final scale = MediaQuery.textScalerOf(context).scale(1);
              if (c.maxWidth - 150 - 18 >= 112 * scale) {
                return Row(children: [orb, const SizedBox(width: 18), Expanded(child: legend)]);
              }
              return Column(children: [orb, const SizedBox(height: 14), legend]);
            },
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.icon, this.label, this.value, this.color);

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted)),
            ),
            const SizedBox(width: 8),
            Text(value, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

class ScoreOrb extends StatefulWidget {
  const ScoreOrb({
    super.key,
    required this.values,
    required this.colors,
    required this.score,
    this.size = 150,
  });

  final List<double> values;
  final List<Color> colors;
  final int score;
  final double size;

  @override
  State<ScoreOrb> createState() => _ScoreOrbState();
}

class _ScoreOrbState extends State<ScoreOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..forward();
  late List<double> _from = List.filled(widget.values.length, 0);
  late List<double> _to = widget.values;
  int _fromScore = 0;

  double get _t => Curves.easeOutCubic.transform(_c.value);

  List<double> _valuesAt(double t) =>
      [for (var i = 0; i < _to.length; i++) ui.lerpDouble(_from[i], _to[i], t)!];

  @override
  void didUpdateWidget(ScoreOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.values, widget.values)) {
      final t = _t;
      final at = _valuesAt(t);
      // A ring that appears grows from empty.
      _from = [for (var i = 0; i < widget.values.length; i++) i < at.length ? at[i] : 0];
      _fromScore = ui.lerpDouble(_fromScore, oldWidget.score, t)!.round();
      _to = widget.values;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final size = widget.size;
    return SizedBox.square(
      dimension: size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _t;
          final score = ui.lerpDouble(_fromScore, widget.score, t)!.round();
          final values = _valuesAt(t);
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: size * 0.45,
                height: size * 0.45,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: k.glow.withValues(alpha: 0.45), blurRadius: 40, spreadRadius: 6),
                  ],
                ),
              ),
              CustomPaint(
                size: Size.square(size),
                painter: _RingsPainter(values, widget.colors.take(values.length).toList()),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$score', style: numberStyle(context, 30)),
                  Text('score', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.values, this.colors);

  final List<double> values;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    // Five rings are a little thinner, so the score still fits inside.
    final stroke = values.length > 4 ? 7.0 : 8.0;
    final gap = values.length > 4 ? 3.0 : 4.0;
    final center = size.center(Offset.zero);
    for (var i = 0; i < values.length; i++) {
      final r = size.width / 2 - stroke / 2 - i * (stroke + gap);
      final rect = Rect.fromCircle(center: center, radius: r);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = colors[i].withValues(alpha: 0.16),
      );
      final v = values[i].clamp(0.0, 1.0);
      if (v <= 0.001) continue;
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * v,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            colors: [colors[i].withValues(alpha: 0.55), colors[i]],
            stops: [0, v],
            transform: const GradientRotation(-math.pi / 2),
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter oldDelegate) => true;
}
