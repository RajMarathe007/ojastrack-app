import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/settings.dart';
import '../../state/app_state.dart';
import '../theme/colors.dart';
import '../theme/sky.dart';
import '../theme/tokens.dart';
import '../time/kadence_clock.dart';

/// The living backdrop behind every screen. Each theme pack has its own.
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key, required this.child});

  final Widget child;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift =
      AnimationController(vsync: this, duration: const Duration(seconds: 24));

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // AMOLED stays perfectly still and black to save battery.
    if (AppScope.watch(context).settings.pack == ThemePack.amoled) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pack = AppScope.watch(context).settings.pack;
    final backdrop = switch (pack) {
      ThemePack.livingSky => _LivingSky(drift: _drift),
      ThemePack.aurora => _Aurora(drift: _drift),
      ThemePack.amoled => const ColoredBox(color: Colors.black),
      ThemePack.paper => _Gradient(
          colors: context.k.gradient,
          blobs: _BlobPainter(_drift, [KColors.protein, KColors.routine, KColors.water], 0.12),
        ),
    };
    return Stack(
      children: [
        Positioned.fill(child: RepaintBoundary(child: backdrop)),
        widget.child,
      ],
    );
  }
}

class _Gradient extends StatelessWidget {
  const _Gradient({required this.colors, required this.blobs, this.duration = Duration.zero});

  final List<Color> colors;
  final CustomPainter blobs;
  final Duration duration;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: duration,
        curve: Curves.easeInOut,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ),
        ),
        child: CustomPaint(painter: blobs, size: Size.infinite),
      );
}

/// Sky colors computed from the real sun elevation at the chosen place.
class _LivingSky extends StatelessWidget {
  const _LivingSky({required this.drift});

  final Animation<double> drift;

  @override
  Widget build(BuildContext context) {
    final clock = ClockScope.of(context);
    final glow = context.k.glow;
    return ValueListenableBuilder(
      valueListenable: clock.minutes,
      builder: (context, now, _) {
        final morning = now.isBefore(clock.solarDay(now).solarNoon);
        final colors = SkyPalette.gradient(clock.sunElevation(now), morning: morning);
        return _Gradient(
          colors: colors,
          duration: const Duration(milliseconds: 1500),
          blobs: _BlobPainter(drift, [glow, KColors.routine, KColors.water], 0.30),
        );
      },
    );
  }
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.drift, this.colors, this.alpha) : super(repaint: drift);

  final Animation<double> drift;
  final List<Color> colors;
  final double alpha;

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
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: alpha), color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_BlobPainter oldDelegate) => true;
}

/// Flowing northern-lights ribbons over a starfield.
class _Aurora extends StatelessWidget {
  const _Aurora({required this.drift});

  final Animation<double> drift;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: context.k.gradient,
          ),
        ),
        child: CustomPaint(painter: _AuroraPainter(drift), size: Size.infinite),
      );
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.drift) : super(repaint: drift);

  final Animation<double> drift;

  static final _stars = List.generate(70, (i) {
    final r = math.Random(i * 7919);
    return (r.nextDouble(), r.nextDouble() * 0.7, 0.4 + r.nextDouble() * 1.2, r.nextDouble());
  });

  static const _bands = [
    (Color(0xFF2EE6C5), 0.16, 1.0, 0.0),
    (Color(0xFF3DDC84), 0.26, 1.4, 1.7),
    (Color(0xFF8B5CF6), 0.36, 0.8, 3.1),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final t = drift.value * 2 * math.pi;

    for (final (x, y, radius, phase) in _stars) {
      final twinkle = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * 3 + phase * 6.28));
      canvas.drawCircle(
        Offset(x * w, y * h),
        radius,
        Paint()..color = Colors.white.withValues(alpha: 0.55 * twinkle),
      );
    }

    for (final (color, base, speed, shift) in _bands) {
      final path = Path();
      for (double x = -20; x <= w + 20; x += 6) {
        final y = h * base +
            math.sin(x / w * 2.6 * math.pi + t * speed + shift) * h * 0.04 +
            math.sin(x / w * 5.3 * math.pi - t * speed * 0.7) * h * 0.015;
        x == -20 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = h * 0.09
          ..color = color.withValues(alpha: 0.22 + 0.08 * math.sin(t + shift))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.04),
      );
    }
  }

  @override
  bool shouldRepaint(_AuroraPainter oldDelegate) => true;
}
