import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/schedule.dart';
import '../../domain/schedule_types.dart';
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';

/// The next seven days woven side by side: each day is a vertical strip of
/// time with your activities as colored threads. Tap a day to open it.
class WeekLoom extends StatelessWidget {
  const WeekLoom({
    super.key,
    required this.days,
    required this.plans,
    required this.selected,
    required this.now,
    required this.wakeMin,
    required this.sleepMin,
    required this.onSelect,
  });

  final List<DateTime> days;
  final List<List<PlannedItem>> plans;
  final int selected;
  final DateTime now;
  final int wakeMin;
  final int sleepMin;
  final ValueChanged<int> onSelect;

  static const _axis = 34.0;
  static const _height = 230.0;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    // Time range: from your wake-up (or the earliest item) to bedtime (or the latest).
    final bed = sleepMin < 12 * 60 ? sleepMin + 1440 : sleepMin;
    var from = wakeMin, to = bed;
    for (final p in plans.expand((p) => p)) {
      from = math.min(from, p.startMin);
      to = math.max(to, p.endMin);
    }
    from = (from ~/ 60) * 60;
    to = math.min(((to + 59) ~/ 60) * 60, 24 * 60 + 6 * 60);

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 12),
            child: Row(
              children: [
                Text('Next 7 days', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text('Tap a day', style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          Row(
            children: [
              const SizedBox(width: _axis),
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(i),
                    child: _DayLabel(day: days[i], isToday: i == 0, selected: i == selected),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              final colW = (box.maxWidth - _axis) / 7;
              return GestureDetector(
                onTapUp: (d) {
                  final i = ((d.localPosition.dx - _axis) / colW).floor();
                  if (i >= 0 && i < 7) onSelect(i);
                },
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, _) => CustomPaint(
                    size: Size(box.maxWidth, _height),
                    painter: _LoomPainter(
                      plans: plans,
                      selected: selected,
                      nowMin: now.hour * 60 + now.minute,
                      from: from,
                      to: to,
                      progress: t,
                      track: k.track,
                      glow: k.glow,
                      muted: k.inkMuted,
                      axis: _axis,
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const SizedBox(width: _axis),
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Text(
                    '${plans[i].length}',
                    textAlign: TextAlign.center,
                    style: context.text.labelSmall?.copyWith(
                      color: i == selected ? k.ink : k.inkMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel({required this.day, required this.isToday, required this.selected});

  final DateTime day;
  final bool isToday;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      children: [
        Text(
          isToday ? 'Today' : DayMask.shortNames[day.weekday - 1],
          style: context.text.labelSmall?.copyWith(
            color: isToday ? k.ink : k.inkMuted,
            fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? k.glow : Colors.transparent,
            border: Border.all(color: isToday && !selected ? k.glow : Colors.transparent, width: 1.5),
            boxShadow: selected ? [BoxShadow(color: k.glow.withValues(alpha: 0.5), blurRadius: 12)] : null,
          ),
          child: Text(
            '${day.day}',
            style: context.text.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: selected ? Colors.white : k.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _LoomPainter extends CustomPainter {
  _LoomPainter({
    required this.plans,
    required this.selected,
    required this.nowMin,
    required this.from,
    required this.to,
    required this.progress,
    required this.track,
    required this.glow,
    required this.muted,
    required this.axis,
  });

  final List<List<PlannedItem>> plans;
  final int selected;
  final int nowMin;
  final int from;
  final int to;
  final double progress;
  final Color track;
  final Color glow;
  final Color muted;
  final double axis;

  @override
  void paint(Canvas canvas, Size size) {
    final colW = (size.width - axis) / 7;
    double y(int m) => (m - from) / (to - from) * size.height;

    // Columns.
    for (var i = 0; i < 7; i++) {
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(axis + i * colW + 4, 0, colW - 8, size.height),
        const Radius.circular(12),
      );
      canvas.drawRRect(r, Paint()..color = i == selected ? glow.withValues(alpha: 0.16) : track);
      if (i == selected) {
        canvas.drawRRect(
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = glow.withValues(alpha: 0.7),
        );
      }
    }

    // Hour guides every three hours, with labels on the left.
    final firstGuide = ((from + 179) ~/ 180) * 180;
    for (var m = firstGuide; m < to; m += 180) {
      final gy = y(m);
      canvas.drawLine(
        Offset(axis, gy),
        Offset(size.width, gy),
        Paint()
          ..color = muted.withValues(alpha: 0.15)
          ..strokeWidth = 1,
      );
      final h = (m ~/ 60) % 24;
      final label = h == 0 ? '12a' : h == 12 ? '12p' : h < 12 ? '${h}a' : '${h - 12}p';
      final tp = TextPainter(
        text: TextSpan(text: label, style: TextStyle(color: muted, fontSize: 10, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(axis - tp.width - 6, gy - tp.height / 2));
    }

    // Activities as threads, growing in from the top on first show.
    for (var i = 0; i < 7; i++) {
      final x = axis + i * colW + 8;
      final w = colW - 16;
      for (final p in plans[i]) {
        final status = i == 0 ? TodayController.statusOf(p, nowMin) : null;
        final alpha = switch (status) {
          ItemStatus.done => 1.0,
          ItemStatus.missed => 0.3,
          _ => 0.8,
        };
        final top = y(p.startMin) * progress;
        final h = math.max(4.0, (y(p.endMin) - y(p.startMin)) * progress - 1.5);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, top, w, h), const Radius.circular(4)),
          Paint()..color = p.activity.category.color.withValues(alpha: alpha),
        );
      }
    }

    // Now line on today's strip.
    if (nowMin >= from && nowMin <= to) {
      final ny = y(nowMin);
      final paint = Paint()
        ..color = glow
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(axis + 4, ny), Offset(axis + colW - 4, ny), paint);
      canvas.drawCircle(Offset(axis + 4, ny), 3.5, paint);
    }
  }

  @override
  bool shouldRepaint(_LoomPainter old) =>
      old.plans != plans ||
      old.selected != selected ||
      old.nowMin != nowMin ||
      old.progress != progress ||
      old.track != track ||
      old.glow != glow;
}
