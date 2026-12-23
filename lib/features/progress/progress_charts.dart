import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../domain/progress.dart';
import '../../domain/schedule_types.dart';

// ---- Chart colours ----
//
// Each area keeps its own hue, stepped for charts so the five stay apart for
// colour-blind readers and clear the surface: checked with the data-viz
// palette validator (lightness band, chroma, CVD ΔE ≥ 8, contrast ≥ 3:1) on
// the dark navy and black surfaces and on the Paper and Living Sky day
// surfaces. Order: activities, water, protein, study, workouts.

bool _dark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

/// [a]'s colour in charts.
Color areaColor(BuildContext context, Area a) {
  final dark = _dark(context);
  return switch (a) {
    Area.activities => dark ? const Color(0xFF7C5CFF) : const Color(0xFF6D4BF0),
    Area.water => dark ? const Color(0xFF0EA5E9) : const Color(0xFF0284C7),
    Area.protein => dark ? const Color(0xFFE07F00) : const Color(0xFFC2660A),
    Area.study => dark ? const Color(0xFF0FA595) : const Color(0xFF0A8F80),
    Area.workout => dark ? const Color(0xFFFF4D6D) : const Color(0xFFE11D48),
  };
}

IconData areaIcon(Area a) => switch (a) {
      Area.activities => Icons.check_circle_rounded,
      Area.water => Icons.water_drop_rounded,
      Area.protein => Icons.restaurant_rounded,
      Area.study => Icons.school_rounded,
      Area.workout => Icons.fitness_center_rounded,
    };

/// The Day Score's sequential ramp, low to high (bins 1–4): one hue, dim to
/// bright on dark surfaces, light to dark on light ones. Validated as ordinal.
List<Color> scoreRamp(BuildContext context) => _dark(context)
    ? const [Color(0xFF7E2A8C), Color(0xFFA63BB8), Color(0xFFCF5FE0), Color(0xFFF0A8FB)]
    : const [Color(0xFFDE7DEE), Color(0xFFC548DB), Color(0xFFA21CAF), Color(0xFF701A75)];

/// The Day Score's line colour.
Color scoreColor(BuildContext context) => _dark(context) ? const Color(0xFFCF5FE0) : const Color(0xFFA21CAF);

/// A heat cell's colour for [r]: nothing yet, or its score bin.
Color heatColor(BuildContext context, DayRecord? r) {
  final k = context.k;
  if (r == null) return k.track.withValues(alpha: k.track.a * 0.4);
  final bin = scoreBin(r.score);
  return bin == 0 ? k.track : scoreRamp(context)[bin - 1];
}

/// The colour behind a chart: the glass card over the background.
Color chartSurface(BuildContext context) {
  final k = context.k;
  return Color.alphaBlend(k.glassFill, k.gradient[k.gradient.length ~/ 2]);
}

/// White or near-black, whichever reads on [fill].
Color inkOn(Color fill) => fill.computeLuminance() > 0.4 ? const Color(0xFF1A1020) : Colors.white;

const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// "Tue 15 Dec".
/// "21 Dec"
String dayMonth(DateTime d) => '${d.day} ${_monthShort[d.month - 1]}';

String shortDay(DateTime d) => '${const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1]} ${d.day} ${_monthShort[d.month - 1]}';

// ---- Consistency heatmap ----

/// Days coloured by Day Score. Up to about six weeks it's a calendar (a row
/// per week); longer, a column per week like a contribution graph, which
/// scrolls sideways for a year. Tap a day for its details.
class ScoreHeatmap extends StatelessWidget {
  const ScoreHeatmap({super.key, required this.days, required this.onTap});

  /// Oldest first; null before you started.
  final List<(DateTime, DayRecord?)> days;
  final ValueChanged<DayRecord> onTap;

  @override
  Widget build(BuildContext context) => days.length <= 42 ? _calendar(context) : _graph(context);

  Widget _cell(BuildContext context, DateTime day, DayRecord? r, double size, {bool number = false}) {
    final k = context.k;
    final fill = heatColor(context, r);
    final today = r?.isToday ?? false;
    final label = r == null
        ? '${shortDay(day)}: not tracked'
        : '${shortDay(day)}: Day Score ${r.score}${today ? ', so far' : ''}';
    return Semantics(
      label: label,
      button: r != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: r == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap(r);
              },
        child: Tooltip(
          message: label,
          triggerMode: TooltipTriggerMode.longPress,
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: r == null ? null : fill,
              borderRadius: BorderRadius.circular(size >= 20 ? 6 : 3),
              // Today is ringed; days before you started are only outlined.
              border: today
                  ? Border.all(color: k.ink, width: 2)
                  : (r == null ? Border.all(color: k.track, width: 1) : null),
            ),
            child: number
                ? Text('${day.day}',
                    style: context.text.labelSmall?.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: r == null || scoreBin(r.score) == 0 ? k.inkMuted : inkOn(fill),
                    ))
                : null,
          ),
        ),
      ),
    );
  }

  Widget _calendar(BuildContext context) {
    final k = context.k;
    final first = weekStart(days.first.$1);
    final byKey = {for (final (d, r) in days) dateKey(d): r};
    final inRange = {for (final (d, _) in days) dateKey(d)};
    final weeks = (days.last.$1.difference(first).inDays ~/ 7) + 1;
    return LayoutBuilder(builder: (context, c) {
      const gap = 4.0;
      final size = math.min(40.0, (c.maxWidth - gap * 6) / 7);
      return Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (i, l) in _dayLetters.indexed) ...[
                if (i > 0) const SizedBox(width: gap),
                SizedBox(
                  width: size,
                  child: Text(l,
                      textAlign: TextAlign.center,
                      style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          for (var w = 0; w < weeks; w++)
            Padding(
              padding: const EdgeInsets.only(bottom: gap),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 7; i++) ...[
                    if (i > 0) const SizedBox(width: gap),
                    () {
                      final d = DateTime(first.year, first.month, first.day + w * 7 + i);
                      final key = dateKey(d);
                      return inRange.contains(key)
                          ? _cell(context, d, byKey[key], size, number: true)
                          : SizedBox(width: size, height: size);
                    }(),
                  ],
                ],
              ),
            ),
        ],
      );
    });
  }

  Widget _graph(BuildContext context) {
    final k = context.k;
    final first = weekStart(days.first.$1);
    final byKey = {for (final (d, r) in days) dateKey(d): r};
    final inRange = {for (final (d, _) in days) dateKey(d)};
    final weeks = (days.last.$1.difference(first).inDays ~/ 7) + 1;
    return LayoutBuilder(builder: (context, c) {
      const gap = 3.0, labelW = 16.0;
      // Fit the width, but keep cells big enough to tap; a year scrolls.
      final size = math.max(13.0, math.min(26.0, (c.maxWidth - labelW - gap * weeks) / weeks));
      final width = weeks * (size + gap);
      final grid = SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Month names over the week each month starts in.
            SizedBox(
              height: 16,
              child: Stack(
                children: [
                  for (final (w, m) in _monthLabels(first, weeks))
                    Positioned(
                      left: w * (size + gap),
                      child: Text(_monthShort[m - 1],
                          style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            for (var i = 0; i < 7; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: gap),
                child: Row(
                  children: [
                    for (var w = 0; w < weeks; w++)
                      Padding(
                        padding: const EdgeInsets.only(right: gap),
                        child: () {
                          final d = DateTime(first.year, first.month, first.day + w * 7 + i);
                          final key = dateKey(d);
                          return inRange.contains(key) ? _cell(context, d, byKey[key], size) : SizedBox(width: size, height: size);
                        }(),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
      final labels = Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          children: [
            for (var i = 0; i < 7; i++)
              SizedBox(
                width: labelW,
                height: size + gap,
                child: i.isEven
                    ? Text(_dayLetters[i], style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontSize: 10))
                    : null,
              ),
          ],
        ),
      );
      if (width + labelW <= c.maxWidth) return Row(children: [labels, grid]);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          labels,
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true, // starts at the latest weeks
              child: grid,
            ),
          ),
        ],
      );
    });
  }

  /// Which weeks get a month name: where a month starts, and the first week
  /// unless the next month starts too soon after it for both to fit.
  static List<(int, int)> _monthLabels(DateTime first, int weeks) {
    final out = <(int, int)>[];
    for (var w = 0; w < weeks; w++) {
      if (_monthStarts(first, w) case final m?) out.add((w, m));
    }
    if (out.length > 1 && out[0].$1 == 0 && out[1].$1 < 3) out.removeAt(0);
    return out;
  }

  /// The month that starts in week [w] (or in the first week shown).
  static int? _monthStarts(DateTime first, int w) {
    final start = DateTime(first.year, first.month, first.day + w * 7);
    if (w == 0) return start.month;
    final end = DateTime(start.year, start.month, start.day + 6);
    return end.month != start.month || start.day == 1 ? end.month : null;
  }
}

/// "Less ■■■■ More", and how today is marked.
class HeatLegend extends StatelessWidget {
  const HeatLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final style = context.text.labelSmall?.copyWith(color: k.inkMuted);
    Widget swatch(Color c, {Border? border}) => Container(
          width: 12,
          height: 12,
          margin: const EdgeInsets.only(right: 3),
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3), border: border),
        );
    return Row(
      children: [
        Text('Less', style: style),
        const SizedBox(width: 6),
        swatch(k.track),
        for (final c in scoreRamp(context)) swatch(c),
        const SizedBox(width: 3),
        Text('More', style: style),
        const Spacer(),
        swatch(Colors.transparent, border: Border.all(color: k.ink, width: 2)),
        Text('Today', style: style),
      ],
    );
  }
}

// ---- Day Score line ----

/// Daily Day Scores as a line, with the average as a dashed reference.
/// Drag or tap to read any day.
class ScoreLine extends StatefulWidget {
  const ScoreLine({super.key, required this.days, required this.average, this.height = 110});

  /// Oldest first, finished days only.
  final List<DayRecord> days;
  final double? average;
  final double height;

  @override
  State<ScoreLine> createState() => _ScoreLineState();
}

class _ScoreLineState extends State<ScoreLine> {
  int? _at;

  @override
  void didUpdateWidget(covariant ScoreLine old) {
    super.didUpdateWidget(old);
    // Another range has other days: forget the one picked in the old range.
    if (old.days.length != widget.days.length) _at = null;
  }

  void _pick(Offset p, double width) {
    final n = widget.days.length;
    if (n == 0) return;
    final i = n == 1 ? 0 : (p.dx / width * (n - 1)).round().clamp(0, n - 1);
    if (i != _at) HapticFeedback.selectionClick();
    setState(() => _at = i);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final days = widget.days;
    if (days.length < 2) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text('The line fills in as the days go by.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
        ),
      );
    }
    final at = _at;
    final picked = at == null ? null : days[at];
    return LayoutBuilder(builder: (context, c) {
      return GestureDetector(
        onTapDown: (d) => _pick(d.localPosition, c.maxWidth),
        onHorizontalDragUpdate: (d) => _pick(d.localPosition, c.maxWidth),
        onHorizontalDragEnd: (_) => setState(() => _at = null),
        onTapUp: (_) => Future.delayed(const Duration(seconds: 2), () {
          if (mounted) setState(() => _at = null);
        }),
        child: Semantics(
          label: 'Day Score by day, ${days.length} days, average ${widget.average?.round() ?? '-'}',
          child: SizedBox(
            height: widget.height + 18,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  top: 18,
                  child: CustomPaint(
                    painter: _LinePainter(
                      values: [for (final d in days) d.score.toDouble()],
                      average: widget.average,
                      color: scoreColor(context),
                      grid: k.track,
                      muted: k.inkMuted,
                      surface: chartSurface(context),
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
                      alignment: Alignment(days.length == 1 ? 0 : (at! / (days.length - 1)) * 2 - 1, -1),
                      child: _Bubble(value: '${picked.score}', label: shortDay(picked.day)),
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

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.values,
    required this.average,
    required this.color,
    required this.grid,
    required this.muted,
    required this.surface,
    required this.at,
  });

  final List<double> values;
  final double? average;
  final Color color;
  final Color grid;
  final Color muted;
  final Color surface;
  final int? at;

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    double x(int i) => n == 1 ? size.width / 2 : i * size.width / (n - 1);
    double y(double v) => size.height - (v / 100) * size.height;

    // Baseline and top, as hairlines.
    final hair = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), hair);
    canvas.drawLine(Offset.zero, Offset(size.width, 0), hair);

    final path = Path()..moveTo(x(0), y(values[0]));
    for (var i = 1; i < n; i++) {
      path.lineTo(x(i), y(values[i]));
    }
    // A light wash under the line.
    final area = Path.from(path)
      ..lineTo(x(n - 1), size.height)
      ..lineTo(x(0), size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.10));

    // The average, dashed; its key sits under the chart (RefKey).
    if (average case final a?) {
      final dash = Paint()
        ..color = muted
        ..strokeWidth = 1.5;
      final ay = y(a);
      for (var dx = 0.0; dx < size.width; dx += 10) {
        canvas.drawLine(Offset(dx, ay), Offset(math.min(dx + 6, size.width), ay), dash);
      }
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

    // The picked day, or the last one: a dot with a surface ring.
    final i = at ?? n - 1;
    if (at != null) {
      canvas.drawLine(Offset(x(i), 0), Offset(x(i), size.height), hair..color = muted.withValues(alpha: 0.5));
    }
    final p = Offset(x(i), y(values[i]));
    canvas.drawCircle(p, 6, Paint()..color = surface);
    canvas.drawCircle(p, 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values || old.at != at || old.color != color || old.average != average;
}

/// A value over its label, for the picked point.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: chartSurface(context),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: k.glassBorder),
      ),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(text: '  $label', style: TextStyle(color: k.inkMuted)),
        ]),
        style: context.text.labelSmall?.copyWith(color: k.ink),
      ),
    );
  }
}

// ---- Trend bars ----

/// One area's amount per day (or per week), as bars against its target,
/// which is a dashed line with its name and number. Bars that reach the
/// target are solid; the rest are lighter. Tap a bar for its value.
class TrendBars extends StatefulWidget {
  const TrendBars({
    super.key,
    required this.values,
    required this.labels,
    required this.color,
    required this.format,
    this.target,
    this.targetLabel,
    this.height = 96,
  });

  /// Oldest first; null where there's nothing to show.
  final List<double?> values;

  /// What each bar is, for its bubble ("Tue 15 Dec", "Week of 7 Dec").
  final List<String> labels;
  final Color color;
  final String Function(double) format;
  final double? target;
  final String? targetLabel;
  final double height;

  @override
  State<TrendBars> createState() => _TrendBarsState();
}

class _TrendBarsState extends State<TrendBars> {
  int? _at;

  @override
  void didUpdateWidget(covariant TrendBars old) {
    super.didUpdateWidget(old);
    // Another range has other bars: forget the one picked in the old range.
    if (old.values.length != widget.values.length) _at = null;
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final n = widget.values.length;
    final at = _at;
    final v = at == null ? null : widget.values[at];
    return LayoutBuilder(builder: (context, c) {
      void pick(Offset p) {
        final i = (p.dx / c.maxWidth * n).floor().clamp(0, n - 1);
        HapticFeedback.selectionClick();
        setState(() => _at = i == _at ? null : i);
      }

      return GestureDetector(
        onTapDown: (d) => pick(d.localPosition),
        child: Semantics(
          label: '${widget.values.whereType<double>().length} values'
              '${widget.target == null ? '' : ', ${widget.targetLabel}'}',
          child: SizedBox(
            height: widget.height + 20,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  top: 20,
                  child: CustomPaint(
                    painter: _BarsPainter(
                      values: widget.values,
                      target: widget.target,
                      color: widget.color,
                      grid: k.track,
                      muted: k.inkMuted,
                      at: at,
                    ),
                  ),
                ),
                if (at != null)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: Align(
                      alignment: Alignment(n == 1 ? 0 : ((at + 0.5) / n) * 2 - 1, -1),
                      child: _Bubble(value: v == null ? '–' : widget.format(v), label: widget.labels[at]),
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

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.values,
    required this.target,
    required this.color,
    required this.grid,
    required this.muted,
    required this.at,
  });

  final List<double?> values;
  final double? target;
  final Color color;
  final Color grid;
  final Color muted;
  final int? at;

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    if (n == 0) return;
    final top = [...values.whereType<double>(), if (target != null) target! * 1.15].fold<double>(0, math.max);
    final max = top <= 0 ? 1.0 : top;
    final slot = size.width / n;
    // Bars are at most 24 wide and leave at least a 2 px gap.
    final w = math.max(1.5, math.min(24.0, slot - math.max(2.0, slot * 0.3)));

    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()
      ..color = grid
      ..strokeWidth = 1);

    for (var i = 0; i < n; i++) {
      final v = values[i];
      if (v == null || v <= 0) continue;
      final h = math.max(2.0, v / max * size.height);
      final left = i * slot + (slot - w) / 2;
      final reached = target == null || v >= target!;
      final r = math.min(4.0, w / 2);
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, size.height - h, w, h),
        topLeft: Radius.circular(r),
        topRight: Radius.circular(r),
      );
      final alpha = at == null ? (reached ? 1.0 : 0.45) : (i == at ? 1.0 : (reached ? 0.55 : 0.25));
      canvas.drawRRect(rect, Paint()..color = color.withValues(alpha: alpha));
    }

    // The target: dashed, over the bars. Its name and number are in a
    // RefKey beside the chart, so no label ever covers a bar.
    if (target case final t?) {
      final ty = size.height - t / max * size.height;
      final dash = Paint()
        ..color = muted
        ..strokeWidth = 1.5;
      for (var dx = 0.0; dx < size.width; dx += 10) {
        canvas.drawLine(Offset(dx, ty), Offset(math.min(dx + 6, size.width), ty), dash);
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.values != values || old.at != at || old.color != color || old.target != target;
}

/// The key for a dashed reference line: a short dash and its name and
/// number ("Target 2.7 L", "avg 79").
class RefKey extends StatelessWidget {
  const RefKey(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(size: const Size(16, 2), painter: _DashPainter(k.inkMuted)),
        const SizedBox(width: 5),
        Text(text, style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    final y = size.height / 2;
    for (var dx = 0.0; dx < size.width; dx += 10) {
      canvas.drawLine(Offset(dx, y), Offset(math.min(dx + 6, size.width), y), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// Short labels under a trend: a few dates spread across it.
class TrendAxis extends StatelessWidget {
  const TrendAxis({super.key, required this.labels});

  final List<String> labels;

  static TextStyle? styleOf(BuildContext context) =>
      context.text.labelSmall?.copyWith(color: context.k.inkMuted, fontSize: 10);

  @override
  Widget build(BuildContext context) {
    final style = styleOf(context);
    return Row(
      mainAxisAlignment: labels.length == 1 ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
      children: [for (final l in labels) Text(l, style: style)],
    );
  }
}

// ---- Meter ----

/// A ratio against its whole: a name, a thin bar and a figure.
class Meter extends StatelessWidget {
  const Meter({super.key, required this.value, required this.color, this.height = 8});

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(height),
        ),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value.clamp(0.0, 1.0),
          child: Container(
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height)),
          ),
        ),
      );
}

/// A big number for a figure that stands alone: proportional digits.
TextStyle heroStyle(BuildContext context, double size, {Color? color}) =>
    numberStyle(context, size, weight: FontWeight.w700, color: color).copyWith(fontFeatures: const []);

/// 2400 → "2.4 L".
String litres(double ml) => '${(ml / 1000).toStringAsFixed(1)} L';

/// Minutes → "1h 20m".
String minutesText(double m) => fmtMins(m.round());
