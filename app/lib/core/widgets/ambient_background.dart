import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/colors.dart';
import '../theme/tokens.dart';

/// Time-of-day gradient with slowly drifting light blobs behind the content.
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key, required this.child});

  final Widget child;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift =
      AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: k.gradient,
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _BlobPainter(_drift, [k.glow, KColors.routine, KColors.water]),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.drift, this.colors) : super(repaint: drift);

  final Animation<double> drift;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final t = drift.value * 2 * math.pi;
    final w = size.width, h = size.height;
    final blobs = [
      (Offset(w * (0.12 + 0.10 * math.sin(t)), h * (0.10 + 0.04 * math.cos(t))), w * 0.80, colors[0]),
      (Offset(w * (0.95 + 0.06 * math.cos(t)), h * (0.42 + 0.05 * math.sin(t))), w * 0.70, colors[1]),
      (Offset(w * (0.25 + 0.08 * math.sin(t + 2)), h * (0.90 + 0.03 * math.cos(t))), w * 0.85, colors[2]),
    ];
    for (final (center, radius, color) in blobs) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: 0.30), color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_BlobPainter oldDelegate) => true;
}
