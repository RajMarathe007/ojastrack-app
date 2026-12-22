import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../domain/body.dart';
import '../progress/progress_charts.dart' show chartSurface, dayMonth, shortDay;

/// The weight line's colour: the Progress magenta stepped for charts, on the
/// Day Score line's steps. Checked with the data-viz palette validator: 3:1
/// or better on the Living Sky day and dawn surfaces, Paper, and the navy and
/// black ones. At dusk the sky itself turns magenta, so the numbers above
/// each chart and the weigh-in list carry the values as well.
Color bodyLineColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFFCF5FE0) : const Color(0xFFA21CAF);

/// A calm vertical scale around [lo]..[hi]: at least [minSpan] tall, so a few
/// hundred grams never look like a cliff, on round steps (1, 2 or 5 times a
/// power of ten) with at most five gaps between gridlines.
({double lo, double hi, double step}) niceScale(double lo, double hi, {double minSpan = 2}) {
  if (hi - lo < minSpan) {
    final mid = (lo + hi) / 2;
    lo = mid - minSpan / 2;
    hi = mid + minSpan / 2;
  }
  const steps = [0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0];
  for (final s in steps) {
    final a = (lo / s + 1e-9).floor() * s;
    final b = (hi / s - 1e-9).ceil() * s;
    if ((b - a) / s <= 5 + 1e-9) return (lo: a, hi: b, step: s);
  }
  return (lo: lo, hi: hi, step: hi - lo);
}

/// A gridline's number: whole numbers on whole steps, else one decimal.
String _tick(double v, double step) =>
    step == step.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

/// Draws [text] right-aligned against [right], centred on [y].
void _paintTick(Canvas canvas, String text, TextStyle? style, double right, double y) {
  final tp = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr)..layout();
  tp.paint(canvas, Offset(right - tp.width, y - tp.height / 2));
}

/// Small text for axes, with even-width digits so ticks line up.
TextStyle? axisStyle(BuildContext context) => context.text.labelSmall?.copyWith(
      color: context.k.inkMuted,
      fontSize: 10,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );

/// Daily weigh-ins as small dots under the smooth trend line, from [start]
/// to [end], with round gridlines on the left. Touch or drag to read a day.
class WeightChart extends StatefulWidget {
  const WeightChart({super.key, required this.trend, required this.start, required this.end, this.height = 176});

  /// All of it, oldest first; the chart shows what falls in its days.
  final List<TrendPoint> trend;
  final DateTime start;
  final DateTime end;
  final double height;

  /// Room on the left for the gridline numbers.
  static const gutter = 30.0;

  @override
  State<WeightChart> createState() => _WeightChartState();
}

class _WeightChartState extends State<WeightChart> {
  int? _at;
  Timer? _hide;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _pick(Offset p, double width, List<TrendPoint> points, int a, int b) {
    if (points.isEmpty) return;
    final plot = width - WeightChart.gutter - 8;
    final day = a + ((p.dx - WeightChart.gutter) / plot).clamp(0.0, 1.0) * (b - a);
    var best = 0;
    for (var i = 1; i < points.length; i++) {
      if ((dayNumber(points[i].day) - day).abs() < (dayNumber(points[best].day) - day).abs()) best = i;
    }
    _hide?.cancel();
    if (best != _at) HapticFeedback.selectionClick();
    setState(() => _at = best);
  }

  void _release() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _at = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final a = dayNumber(widget.start), b = dayNumber(widget.end);
    final points = [
      for (final p in widget.trend)
        if (dayNumber(p.day) >= a && dayNumber(p.day) <= b) p,
    ];
    if (points.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text('No weigh-ins in this stretch.', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
        ),
      );
    }
    // The trend enters from the left edge where it stood on the first day.
    final before = widget.trend.lastWhere((p) => dayNumber(p.day) < a, orElse: () => points.first);
    double? entry;
    if (dayNumber(before.day) < a) {
      final x0 = dayNumber(before.day), x1 = dayNumber(points.first.day);
      entry = before.trendKg + (points.first.trendKg - before.trendKg) * (a - x0) / (x1 - x0);
    }
    final values = [for (final p in points) ...[p.weightKg, p.trendKg], ?entry];
    final scale = niceScale(values.reduce(math.min), values.reduce(math.max));
    final at = _at != null && _at! < points.length ? _at : null;
    final picked = at == null ? null : points[at];
    final color = bodyLineColor(context);

    return LayoutBuilder(builder: (context, c) {
      final width = c.maxWidth;
      final plotW = width - WeightChart.gutter - 8;
      final xFrac = picked == null ? 0.0 : (dayNumber(picked.day) - a) / (b - a);
      final bubbleX = (WeightChart.gutter + xFrac * plotW) / width * 2 - 1;
      return Semantics(
        label: 'Weight from ${dayMonth(widget.start)} to ${dayMonth(widget.end)}: ${points.length} '
            '${points.length == 1 ? 'weigh-in' : 'weigh-ins'}, trend ${fmtKg(points.last.trendKg)}',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _pick(d.localPosition, width, points, a, b),
          onTapUp: (_) => _release(),
          onTapCancel: _release,
          onHorizontalDragStart: (d) => _pick(d.localPosition, width, points, a, b),
          onHorizontalDragUpdate: (d) => _pick(d.localPosition, width, points, a, b),
          onHorizontalDragEnd: (_) => _release(),
          onHorizontalDragCancel: _release,
          child: SizedBox(
            height: widget.height + 28,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  top: 28,
                  child: CustomPaint(
                    painter: _WeightPainter(
                      points: points,
                      entry: entry,
                      a: a,
                      b: b,
                      lo: scale.lo,
                      hi: scale.hi,
                      step: scale.step,
                      color: color,
                      grid: k.track,
                      muted: k.inkMuted,
                      surface: chartSurface(context),
                      tickStyle: axisStyle(context),
                      at: at,
                    ),
                  ),
                ),
                if (picked != null)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: Align(
                      alignment: Alignment(bubbleX.clamp(-1.0, 1.0), -1),
                      child: ChartBubble(
                        value: fmtKg(picked.weightKg),
                        label: '${shortDay(picked.day)} · trend ${picked.trendKg.toStringAsFixed(1)}',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _WeightPainter extends CustomPainter {
  _WeightPainter({
    required this.points,
    required this.entry,
    required this.a,
    required this.b,
    required this.lo,
    required this.hi,
    required this.step,
    required this.color,
    required this.grid,
    required this.muted,
    required this.surface,
    required this.tickStyle,
    required this.at,
  });

  final List<TrendPoint> points;
  final double? entry;
  final int a;
  final int b;
  final double lo;
  final double hi;
  final double step;
  final Color color;
  final Color grid;
  final Color muted;
  final Color surface;
  final TextStyle? tickStyle;
  final int? at;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(WeightChart.gutter, 6, size.width - 8, size.height - 6);
    double x(int day) => plot.left + (day - a) / math.max(1, b - a) * plot.width;
    double y(double v) => plot.bottom - (v - lo) / (hi - lo) * plot.height;

    // Gridlines: solid hairlines with their numbers in the gutter.
    final hair = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var v = lo; v <= hi + step / 2; v += step) {
      final gy = y(v);
      canvas.drawLine(Offset(plot.left, gy), Offset(plot.right, gy), hair);
      _paintTick(canvas, _tick(v, step), tickStyle, plot.left - 6, gy);
    }

    final days = b - a + 1;
    final r = days <= 45 ? 3.2 : (days <= 120 ? 2.6 : 2.0);

    // The trend line, with a light wash fading under it.
    final line = Path();
    final first = points.first;
    if (entry != null) {
      line.moveTo(plot.left, y(entry!));
      line.lineTo(x(dayNumber(first.day)), y(first.trendKg));
    } else {
      line.moveTo(x(dayNumber(first.day)), y(first.trendKg));
    }
    for (final p in points.skip(1)) {
      line.lineTo(x(dayNumber(p.day)), y(p.trendKg));
    }
    final hasLine = entry != null || points.length > 1;
    if (hasLine) {
      final lastX = x(dayNumber(points.last.day));
      final startX = entry != null ? plot.left : x(dayNumber(first.day));
      final wash = Path.from(line)
        ..lineTo(lastX, plot.bottom)
        ..lineTo(startX, plot.bottom)
        ..close();
      canvas.drawPath(
        wash,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, plot.top),
            Offset(0, plot.bottom),
            [color.withValues(alpha: 0.16), color.withValues(alpha: 0)],
          ),
      );
    }

    // Each day's reading: a small dot, lighter than the line it feeds.
    final dot = Paint()..color = color.withValues(alpha: at == null ? 0.42 : 0.28);
    for (final p in points) {
      canvas.drawCircle(Offset(x(dayNumber(p.day)), y(p.weightKg)), r, dot);
    }

    if (hasLine) {
      canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }

    void ringDot(Offset o, double radius, Color fill) {
      canvas.drawCircle(o, radius + 2, Paint()..color = surface);
      canvas.drawCircle(o, radius, Paint()..color = fill);
    }

    final i = at;
    if (i != null) {
      final p = points[i];
      final px = x(dayNumber(p.day));
      canvas.drawLine(Offset(px, plot.top - 6), Offset(px, plot.bottom), hair..color = muted.withValues(alpha: 0.5));
      ringDot(Offset(px, y(p.trendKg)), 3.5, color);
      ringDot(Offset(px, y(p.weightKg)), 5, color);
    } else {
      final last = points.last;
      ringDot(Offset(x(dayNumber(last.day)), y(last.trendKg)), 4, color);
    }
  }

  @override
  bool shouldRepaint(_WeightPainter old) =>
      old.points != points ||
      old.at != at ||
      old.color != color ||
      old.lo != lo ||
      old.hi != hi ||
      old.a != a ||
      old.b != b ||
      old.surface != surface ||
      old.grid != grid;
}

/// A value over its label for the point being read: the value leads.
class ChartBubble extends StatelessWidget {
  const ChartBubble({super.key, required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: chartSurface(context),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: k.glassBorder),
      ),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(text: '  $label', style: TextStyle(color: k.inkMuted)),
        ]),
        maxLines: 1,
        style: context.text.labelSmall?.copyWith(color: k.ink),
      ),
    );
  }
}

/// The key under the weight chart: a dot for weigh-ins, a line for the trend.
class WeightKey extends StatelessWidget {
  const WeightKey({super.key, this.hint});

  /// Shown on the right, such as "Touch to read a day".
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final color = bodyLineColor(context);
    final style = context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w600);
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.42), shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text('Weigh-ins', style: style),
        const SizedBox(width: 14),
        Container(
          width: 16,
          height: 2.5,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 5),
        Text('Trend', style: style),
        if (hint != null) ...[
          const SizedBox(width: 10),
          Expanded(
            child: Text(hint!, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
        ],
      ],
    );
  }
}

/// The trend from [start] to [end] as a small line with no axes, for cards.
class TrendSparkline extends StatelessWidget {
  const TrendSparkline({super.key, required this.trend, required this.start, required this.end, this.height = 52});

  final List<TrendPoint> trend;
  final DateTime start;
  final DateTime end;
  final double height;

  @override
  Widget build(BuildContext context) {
    final a = dayNumber(start), b = dayNumber(end);
    final points = [
      for (final p in trend)
        if (dayNumber(p.day) >= a && dayNumber(p.day) <= b) p,
    ];
    final before = trend.where((p) => dayNumber(p.day) < a).lastOrNull;
    double? entry;
    if (before != null && points.isNotEmpty) {
      final x0 = dayNumber(before.day), x1 = dayNumber(points.first.day);
      entry = before.trendKg + (points.first.trendKg - before.trendKg) * (a - x0) / (x1 - x0);
    } else if (before != null) {
      entry = before.trendKg;
    }
    return SizedBox(
      height: height,
      child: CustomPaint(
        size: Size.infinite,
        painter: _SparkPainter(
          points: points,
          entry: entry,
          a: a,
          b: b,
          color: bodyLineColor(context),
          surface: chartSurface(context),
          grid: context.k.track,
        ),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter({
    required this.points,
    required this.entry,
    required this.a,
    required this.b,
    required this.color,
    required this.surface,
    required this.grid,
  });

  final List<TrendPoint> points;
  final double? entry;
  final int a;
  final int b;
  final Color color;
  final Color surface;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(2, 6, size.width - 6, size.height - 4);
    canvas.drawLine(Offset(plot.left, plot.bottom + 2), Offset(plot.right, plot.bottom + 2), Paint()
      ..color = grid
      ..strokeWidth = 1);
    if (points.isEmpty && entry == null) return;
    final values = [for (final p in points) ...[p.trendKg, p.weightKg], ?entry];
    final s = niceScale(values.reduce(math.min), values.reduce(math.max), minSpan: 1.5);
    double x(int day) => plot.left + (day - a) / math.max(1, b - a) * plot.width;
    double y(double v) => plot.bottom - (v - s.lo) / (s.hi - s.lo) * plot.height;

    final dot = Paint()..color = color.withValues(alpha: 0.30);
    for (final p in points) {
      canvas.drawCircle(Offset(x(dayNumber(p.day)), y(p.weightKg)), 1.8, dot);
    }

    final path = Path();
    if (entry != null) {
      path.moveTo(plot.left, y(entry!));
      if (points.isEmpty) path.lineTo(plot.right, y(entry!));
    }
    for (final (i, p) in points.indexed) {
      final o = Offset(x(dayNumber(p.day)), y(p.trendKg));
      i == 0 && entry == null ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    if (points.isNotEmpty) {
      final last = points.last;
      final o = Offset(x(dayNumber(last.day)), y(last.trendKg));
      canvas.drawCircle(o, 6, Paint()..color = surface);
      canvas.drawCircle(o, 4, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.points != points || old.entry != entry || old.color != color || old.a != a || old.surface != surface;
}

/// Occasional measurements (waist, body fat) from [start] to [end]: each
/// reading a dot, joined by a line, the latest ringed.
class MeasureChart extends StatelessWidget {
  const MeasureChart({
    super.key,
    required this.points,
    required this.start,
    required this.end,
    this.minSpan = 4,
    this.height = 64,
    this.semanticLabel,
  });

  /// Oldest first.
  final List<(DateTime, double)> points;
  final DateTime start;
  final DateTime end;
  final double minSpan;
  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
        label: semanticLabel,
        child: SizedBox(
          height: height,
          child: CustomPaint(
            size: Size.infinite,
            painter: _MeasurePainter(
              points: points,
              a: dayNumber(start),
              b: dayNumber(end),
              minSpan: minSpan,
              color: bodyLineColor(context),
              surface: chartSurface(context),
              grid: context.k.track,
              tickStyle: axisStyle(context),
            ),
          ),
        ),
      );
}

class _MeasurePainter extends CustomPainter {
  _MeasurePainter({
    required this.points,
    required this.a,
    required this.b,
    required this.minSpan,
    required this.color,
    required this.surface,
    required this.grid,
    required this.tickStyle,
  });

  final List<(DateTime, double)> points;
  final int a;
  final int b;
  final double minSpan;
  final Color color;
  final Color surface;
  final Color grid;
  final TextStyle? tickStyle;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    // Lined up with the weight chart: the same gutter, numbers on the
    // lowest and highest gridlines only.
    final plot = Rect.fromLTRB(WeightChart.gutter, 7, size.width - 8, size.height - 7);
    final values = [for (final (_, v) in points) v];
    final s = niceScale(values.reduce(math.min), values.reduce(math.max), minSpan: minSpan);
    double x(DateTime d) => plot.left + (dayNumber(d) - a) / math.max(1, b - a) * plot.width;
    double y(double v) => plot.bottom - (v - s.lo) / (s.hi - s.lo) * plot.height;
    final hair = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in [s.lo, s.hi]) {
      canvas.drawLine(Offset(plot.left, y(v)), Offset(plot.right, y(v)), hair);
      _paintTick(canvas, _tick(v, s.step), tickStyle, plot.left - 6, y(v));
    }

    if (points.length > 1) {
      final path = Path();
      for (final (i, (d, v)) in points.indexed) {
        i == 0 ? path.moveTo(x(d), y(v)) : path.lineTo(x(d), y(v));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
    for (final (i, (d, v)) in points.indexed) {
      final o = Offset(x(d), y(v));
      final last = i == points.length - 1;
      canvas.drawCircle(o, last ? 6 : 5, Paint()..color = surface);
      canvas.drawCircle(o, last ? 4 : 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_MeasurePainter old) =>
      old.points != points ||
      old.color != color ||
      old.a != a ||
      old.b != b ||
      old.surface != surface ||
      old.grid != grid;
}
