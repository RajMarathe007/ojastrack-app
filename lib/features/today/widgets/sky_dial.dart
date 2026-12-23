import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/time/ojas_clock.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../domain/sun.dart';
import '../data/today_models.dart';

const _sunGold = Color(0xFFFFB547);

/// The sun's real path across today, aligned with a 24-hour ribbon of your
/// schedule. The sun (or moon) sits exactly above "now".
class SkyDialCard extends StatelessWidget {
  const SkyDialCard({
    super.key,
    required this.now,
    required this.items,
    required this.wakeMin,
    required this.sleepMin,
  });

  final DateTime now;
  final List<ItemView> items;
  final int wakeMin;
  final int sleepMin;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final clock = ClockScope.of(context);
    final sun = clock.solarDay(now);
    final midnight = DateTime(now.year, now.month, now.day);
    final samples = [
      for (var i = 0; i <= 96; i++) clock.sunElevation(midnight.add(Duration(minutes: i * 15))),
    ];
    final elevation = clock.sunElevation(now);
    final nowMin = now.hour * 60 + now.minute + now.second / 60;
    final golden = goldenHourStart(clock, sun);

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, c) {
              final status = Text(
                skyStatus(now, sun, golden),
                textAlign: TextAlign.center,
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              );
              final sunrise = _SunTime(Icons.north_east_rounded, 'Sunrise', fmtTime(sun.sunrise));
              final sunset = _SunTime(Icons.south_east_rounded, 'Sunset', fmtTime(sun.sunset), alignEnd: true);
              // On a narrow phone or with large text the status gets a line
              // of its own, above sunrise and sunset.
              if (c.maxWidth < 240 * MediaQuery.textScalerOf(context).scale(1)) {
                return Column(
                  children: [
                    SizedBox(width: double.infinity, child: status),
                    const SizedBox(height: 6),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [sunrise, sunset]),
                  ],
                );
              }
              return Row(children: [sunrise, Expanded(child: status), sunset]);
            },
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 92,
            child: CustomPaint(
              size: Size.infinite,
              painter: _SkyCurvePainter(
                samples: samples,
                nowMin: nowMin,
                elevation: elevation,
                ink: k.ink,
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 18,
            child: CustomPaint(
              size: Size.infinite,
              painter: _RibbonPainter(
                items: items,
                nowMin: nowMin,
                wakeMin: wakeMin,
                sleepMin: sleepMin,
                ink: k.ink,
                track: k.track,
              ),
            ),
          ),
          const SizedBox(height: 4),
          // Small axis labels grow only a little with large text, so the five
          // still fit apart on a narrow phone.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final label in const ['12 AM', '6 AM', '12 PM', '6 PM', '12 AM'])
                  Text(label, style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontSize: 10)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// When the evening sun drops below 6°: the warm, soft "golden hour".
DateTime goldenHourStart(OjasClock clock, SolarDay sun) {
  var t = sun.sunset;
  while (t.isAfter(sun.solarNoon) && clock.sunElevation(t) < 6) {
    t = t.subtract(const Duration(minutes: 5));
  }
  return t;
}

String skyStatus(DateTime now, SolarDay sun, DateTime golden) {
  if (now.isBefore(sun.sunrise)) return 'Sunrise in ${fmtDuration(sun.sunrise.difference(now))}';
  if (now.isAfter(sun.sunset)) return 'Night · stars are out';
  if (now.isAfter(golden)) return 'Golden hour · sunset in ${fmtDuration(sun.sunset.difference(now))}';
  return '${fmtDuration(sun.sunset.difference(now))} of daylight left';
}

class _SunTime extends StatelessWidget {
  const _SunTime(this.icon, this.label, this.time, {this.alignEnd = false});

  final IconData icon;
  final String label;
  final String time;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: _sunGold),
              const SizedBox(width: 3),
              Text(label, style: context.text.labelSmall?.copyWith(color: context.k.inkMuted)),
            ],
          ),
          Text(time, style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
        ],
      );
}

class _SkyCurvePainter extends CustomPainter {
  _SkyCurvePainter({
    required this.samples,
    required this.nowMin,
    required this.elevation,
    required this.ink,
  });

  /// Sun elevation every 15 minutes from midnight to midnight (97 values).
  final List<double> samples;
  final double nowMin;
  final double elevation;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final horizon = h * 0.66;
    final maxUp = math.max(1.0, samples.reduce(math.max));
    final maxDown = math.max(1.0, -samples.reduce(math.min));
    double yFor(double e) =>
        e >= 0 ? horizon - e / maxUp * (horizon - 10) : horizon - e / maxDown * (h - horizon - 4);
    double xFor(double minute) => minute / 1440 * w;

    final curve = Path();
    for (var i = 0; i < samples.length; i++) {
      final p = Offset(i / (samples.length - 1) * w, yFor(samples[i]));
      i == 0 ? curve.moveTo(p.dx, p.dy) : curve.lineTo(p.dx, p.dy);
    }

    // Daylight glow above the horizon.
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0, 0, w, horizon));
    final fill = Path.from(curve)
      ..lineTo(w, horizon)
      ..lineTo(0, horizon)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_sunGold.withValues(alpha: 0.35), _sunGold.withValues(alpha: 0.02)],
        ).createShader(Rect.fromLTRB(0, 0, w, horizon)),
    );
    canvas.restore();

    // Horizon.
    canvas.drawLine(
      Offset(0, horizon),
      Offset(w, horizon),
      Paint()
        ..color = ink.withValues(alpha: 0.18)
        ..strokeWidth = 1,
    );

    // Path already travelled (solid) and still to come (faint).
    final nowX = xFor(nowMin);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0, 0, nowX, h));
    canvas.drawPath(curve, stroke..strokeWidth = 2.5..color = ink.withValues(alpha: 0.55));
    canvas.restore();
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(nowX, 0, w, h));
    canvas.drawPath(curve, stroke..strokeWidth = 1.5..color = ink.withValues(alpha: 0.22));
    canvas.restore();

    // Line down to the ribbon.
    final body = Offset(nowX, yFor(elevation));
    canvas.drawLine(
      body,
      Offset(nowX, h),
      Paint()
        ..color = ink.withValues(alpha: 0.18)
        ..strokeWidth = 1,
    );

    if (elevation > -0.833) {
      // Sun with a soft halo.
      canvas.drawCircle(
        body,
        24,
        Paint()
          ..shader = RadialGradient(
            colors: [_sunGold.withValues(alpha: 0.55), _sunGold.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: body, radius: 24)),
      );
      canvas.drawCircle(body, 8, Paint()..color = _sunGold);
      canvas.drawCircle(body, 4, Paint()..color = Colors.white.withValues(alpha: 0.9));
    } else {
      // Crescent moon.
      const moon = Color(0xFFE8ECFF);
      canvas.drawCircle(
        body,
        16,
        Paint()
          ..shader = RadialGradient(
            colors: [moon.withValues(alpha: 0.35), moon.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: body, radius: 16)),
      );
      final crescent = Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: body, radius: 7)),
        Path()..addOval(Rect.fromCircle(center: body.translate(3.5, -2.5), radius: 6)),
      );
      canvas.drawPath(crescent, Paint()..color = moon);
    }
  }

  @override
  bool shouldRepaint(_SkyCurvePainter oldDelegate) =>
      oldDelegate.nowMin != nowMin || oldDelegate.ink != ink || oldDelegate.samples != samples;
}

class _RibbonPainter extends CustomPainter {
  _RibbonPainter({
    required this.items,
    required this.nowMin,
    required this.wakeMin,
    required this.sleepMin,
    required this.ink,
    required this.track,
  });

  final List<ItemView> items;
  final double nowMin;
  final int wakeMin;
  final int sleepMin;
  final Color ink;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    const barTop = 5.0, barH = 9.0;
    double x(num minute) => minute / 1440 * w;
    final bar = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, barTop, w, barH),
      const Radius.circular(barH / 2),
    );

    canvas.save();
    canvas.clipRRect(bar);
    canvas.drawRRect(bar, Paint()..color = track);
    // Sleep hours, slightly darker.
    final sleepPaint = Paint()..color = ink.withValues(alpha: 0.10);
    canvas.drawRect(Rect.fromLTRB(0, barTop, x(wakeMin), barTop + barH), sleepPaint);
    canvas.drawRect(Rect.fromLTRB(x(sleepMin), barTop, w, barTop + barH), sleepPaint);
    for (final v in items) {
      final color = switch (v.status) {
        ItemStatus.done => v.item.category.color,
        ItemStatus.now => v.item.category.color,
        ItemStatus.upcoming => v.item.category.color.withValues(alpha: 0.4),
        ItemStatus.missed => KColors.danger.withValues(alpha: 0.6),
      };
      final left = x(v.item.startMin);
      final right = math.max(left + 3, x(v.item.endMin));
      canvas.drawRect(Rect.fromLTRB(left, barTop, right, barTop + barH), Paint()..color = color);
    }
    canvas.restore();

    // "Now" needle.
    final nx = x(nowMin);
    final needle = Paint()..color = ink;
    canvas.drawPath(
      Path()
        ..moveTo(nx - 4, 0)
        ..lineTo(nx + 4, 0)
        ..lineTo(nx, 5)
        ..close(),
      needle,
    );
    canvas.drawRect(Rect.fromLTWH(nx - 1, barTop - 1, 2, barH + 2), needle);
  }

  @override
  bool shouldRepaint(_RibbonPainter oldDelegate) => true;
}
