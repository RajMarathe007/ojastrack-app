import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../data/db/database.dart';
import '../../domain/hydration.dart';
import '../../domain/schedule_types.dart';

/// A day's intake as a rising curve against the even-pace line, from
/// waking up to bedtime. The last two hours before bed are shaded.
class HydrationCurve extends StatelessWidget {
  const HydrationCurve({
    super.key,
    required this.logs,
    required this.targetMl,
    required this.window,
    this.nowMin,
    this.height = 170,
  });

  final List<WaterLogRow> logs;
  final int targetMl;
  final DrinkWindow window;

  /// Set for today: draws the "now" marker and stops the curve there.
  final int? nowMin;
  final double height;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final from = window.startMin, bed = window.endMin + 120;
    final ticks = [from, from + (bed - from) ~/ 2, bed];
    return Column(
      children: [
        TweenAnimationBuilder<double>(
          key: ValueKey('${logs.length}-$targetMl-${nowMin != null}'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => CustomPaint(
            size: Size(double.infinity, height),
            painter: _CurvePainter(
              points: [
                for (final l in logs) (window.place(l.loggedAt.hour * 60 + l.loggedAt.minute), l.ml),
              ]..sort((a, b) => a.$1.compareTo(b.$1)),
              targetMl: targetMl,
              window: window,
              now: nowMin == null ? null : window.place(nowMin!),
              reveal: t,
              ink: k.ink,
              muted: k.inkMuted,
              track: k.track,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final m in ticks)
              Text(fmtMinutes(m), style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
          ],
        ),
      ],
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.points,
    required this.targetMl,
    required this.window,
    required this.now,
    required this.reveal,
    required this.ink,
    required this.muted,
    required this.track,
  });

  /// (minute on the window's timeline, ml), in time order.
  final List<(int, int)> points;
  final int targetMl;
  final DrinkWindow window;
  final int? now;
  final double reveal;
  final Color ink;
  final Color muted;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final from = window.startMin, bed = window.endMin + 120;
    final total = points.fold(0, (s, p) => s + p.$2);
    final top = math.max(targetMl, total) * 1.12;
    double x(int m) => ((m - from) / (bed - from)).clamp(0.0, 1.0) * size.width;
    double y(num ml) => size.height - ml / top * size.height;

    // Wind-down zone before bed: a soft fade with a small label.
    final zone = Rect.fromLTRB(x(window.endMin), 0, size.width, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(zone, const Radius.circular(8)),
      Paint()
        ..shader = LinearGradient(
          colors: [muted.withValues(alpha: 0.04), muted.withValues(alpha: 0.14)],
        ).createShader(zone),
    );
    final zoneLabel = TextPainter(
      text: TextSpan(
        text: 'wind-down',
        style: TextStyle(color: muted, fontSize: 9.5, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    if (zoneLabel.width < zone.width - 4) {
      zoneLabel.paint(canvas, Offset(zone.center.dx - zoneLabel.width / 2, size.height - zoneLabel.height - 4));
    }

    // Target line.
    _dashed(canvas, Offset(0, y(targetMl)), Offset(size.width, y(targetMl)),
        Paint()
          ..color = KColors.water.withValues(alpha: 0.6)
          ..strokeWidth = 1.5);
    final label = TextPainter(
      text: TextSpan(
        text: fmtLitres(targetMl),
        style: const TextStyle(color: KColors.water, fontSize: 11, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(4, y(targetMl) - label.height - 2));

    // Even-pace line.
    _dashed(canvas, Offset(x(from), y(0)), Offset(x(window.endMin), y(targetMl)),
        Paint()
          ..color = muted.withValues(alpha: 0.55)
          ..strokeWidth = 1.5);

    // Actual intake as steps, revealed left to right.
    final end = now ?? bed;
    final clipW = x(end) * reveal;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, math.max(clipW, 0.1), size.height));
    final line = Path()..moveTo(x(from), y(0));
    var sum = 0;
    for (final (m, ml) in points) {
      line.lineTo(x(m), y(sum));
      sum += ml;
      line.lineTo(x(m), y(sum));
    }
    line.lineTo(x(end), y(sum));
    final area = Path.from(line)
      ..lineTo(x(end), size.height)
      ..lineTo(x(from), size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [KColors.water.withValues(alpha: 0.35), KColors.water.withValues(alpha: 0.02)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = KColors.water,
    );
    sum = 0;
    for (final (m, ml) in points) {
      sum += ml;
      canvas.drawCircle(Offset(x(m), y(sum)), 4, Paint()..color = KColors.water);
      canvas.drawCircle(Offset(x(m), y(sum)), 2, Paint()..color = Colors.white);
    }
    canvas.restore();

    // Now marker.
    if (now != null) {
      final nx = x(now!);
      canvas.drawLine(Offset(nx, 0), Offset(nx, size.height),
          Paint()
            ..color = ink.withValues(alpha: 0.5)
            ..strokeWidth = 1.5);
      canvas.drawCircle(Offset(nx, y(total)), 6, Paint()..color = KColors.water.withValues(alpha: 0.3));
      canvas.drawCircle(Offset(nx, y(total)), 3.5, Paint()..color = KColors.waterDeep);
    }
  }

  static void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    final d = b - a;
    final len = d.distance;
    if (len == 0) return;
    final step = d / len;
    for (double s = 0; s < len; s += 9) {
      canvas.drawLine(a + step * s, a + step * math.min(s + 5, len), paint);
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.points.length != points.length ||
      old.targetMl != targetMl ||
      old.now != now ||
      old.reveal != reveal ||
      old.ink != ink;
}

/// The last seven days as bars, each with its own target tick.
class WeekBars extends StatelessWidget {
  const WeekBars({
    super.key,
    required this.days,
    required this.totals,
    required this.targetFor,
    required this.selected,
    required this.today,
    required this.onSelect,
    this.color = KColors.water,
    this.deepColor = KColors.waterDeep,
    this.valueLabel = _litres,
    this.describe = fmtMl,
  });

  final List<DateTime> days;
  final Map<String, int> totals;
  final int Function(DateTime) targetFor;
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onSelect;
  final Color color;
  final Color deepColor;

  /// Short label above each bar.
  final String Function(int) valueLabel;

  /// Spoken amount for screen readers.
  final String Function(int) describe;

  static String _litres(int ml) => (ml / 1000).toStringAsFixed(1);

  static const _barArea = 130.0;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final values = [for (final d in days) totals[dateKey(d)] ?? 0];
    final targets = [for (final d in days) targetFor(d)];
    final top = [...values, ...targets].fold(1, math.max) * 1.1;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < days.length; i++)
          Expanded(
            child: Semantics(
              button: true,
              label: '${weekdayName(days[i])}: ${describe(values[i])} of ${describe(targets[i])}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onSelect(days[i]);
                },
                child: _Bar(
                  color: color,
                  deepColor: deepColor,
                  valueText: values[i] == 0 ? '–' : valueLabel(values[i]),
                  value: values[i],
                  target: targets[i],
                  top: top,
                  area: _barArea,
                  selected: days[i] == selected,
                  label: days[i] == today ? 'Today' : DayMask.shortNames[days[i].weekday - 1],
                  muted: k.inkMuted,
                  ink: k.ink,
                  track: k.track,
                  glow: k.glow,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.color,
    required this.deepColor,
    required this.valueText,
    required this.value,
    required this.target,
    required this.top,
    required this.area,
    required this.selected,
    required this.label,
    required this.muted,
    required this.ink,
    required this.track,
    required this.glow,
  });

  final Color color;
  final Color deepColor;
  final String valueText;
  final int value;
  final int target;
  final double top;
  final double area;
  final bool selected;
  final String label;
  final Color muted;
  final Color ink;
  final Color track;
  final Color glow;

  @override
  Widget build(BuildContext context) {
    final hit = value > 0 && value >= target;
    final h = value / top * area;
    final targetY = target / top * area;
    return Column(
      children: [
        Text(
          valueText,
          style: context.text.labelSmall?.copyWith(
            color: hit ? deepColor : muted,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: area,
          child: Stack(
            alignment: Alignment.bottomCenter,
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 26,
                decoration: BoxDecoration(
                  color: selected ? glow.withValues(alpha: 0.18) : track,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: selected ? glow : Colors.transparent, width: 1.5),
                ),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: h),
                duration: const Duration(milliseconds: 800),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => Container(
                  width: 26,
                  height: v,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: hit
                          ? [deepColor, color]
                          : [color.withValues(alpha: 0.35), color.withValues(alpha: 0.6)],
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: targetY - 1,
                child: Container(width: 34, height: 2, color: ink.withValues(alpha: 0.35)),
              ),
              if (hit)
                const Positioned(
                  bottom: 4,
                  child: Icon(Icons.check_rounded, size: 14, color: Colors.white),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: context.text.labelSmall?.copyWith(
            color: selected ? ink : muted,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// One month as a calendar; each day fills with water by how close it got
/// to its target.
class MonthGrid extends StatelessWidget {
  const MonthGrid({
    super.key,
    required this.month,
    required this.totals,
    required this.targetFor,
    required this.selected,
    required this.today,
    required this.onSelect,
    this.color = KColors.water,
    this.describe = fmtMl,
  });

  final Color color;

  /// Spoken amount for screen readers.
  final String Function(int) describe;

  /// Any day in the month to show.
  final DateTime month;
  final Map<String, int> totals;
  final int Function(DateTime) targetFor;
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final first = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday - 1; // Monday first
    final cells = lead + daysInMonth;
    final rows = (cells / 7).ceil();
    return Column(
      children: [
        Row(
          children: [
            for (final l in DayMask.letters)
              Expanded(
                child: Center(
                  child: Text(l,
                      style: context.text.labelSmall
                          ?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(2.5),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: () {
                        final n = r * 7 + c - lead + 1;
                        if (n < 1 || n > daysInMonth) return const SizedBox.shrink();
                        final day = DateTime(month.year, month.month, n);
                        return _DayCell(
                          color: color,
                          describe: describe,
                          day: day,
                          ml: totals[dateKey(day)] ?? 0,
                          target: targetFor(day),
                          isToday: day == today,
                          isFuture: day.isAfter(today),
                          selected: day == selected,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            onSelect(day);
                          },
                        );
                      }(),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.color,
    required this.describe,
    required this.day,
    required this.ml,
    required this.target,
    required this.isToday,
    required this.isFuture,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String Function(int) describe;
  final DateTime day;
  final int ml;
  final int target;
  final bool isToday;
  final bool isFuture;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final frac = target == 0 ? 0.0 : (ml / target).clamp(0.0, 1.0);
    final hit = ml > 0 && ml >= target;
    final fill = isFuture || ml == 0
        ? k.track
        : hit
            ? color
            : color.withValues(alpha: 0.12 + 0.5 * frac);
    return Semantics(
      button: !isFuture,
      label: '${fmtShortDate(day)}: ${describe(ml)}',
      child: GestureDetector(
        onTap: isFuture ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isFuture ? Colors.transparent : fill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? k.glow
                  : isToday
                      ? color
                      : isFuture
                          ? k.track
                          : Colors.transparent,
              width: selected || isToday ? 2 : 1,
            ),
          ),
          child: Text(
            '${day.day}',
            style: context.text.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: hit ? Colors.white : (isFuture ? k.inkMuted.withValues(alpha: 0.6) : k.ink),
            ),
          ),
        ),
      ),
    );
  }
}
