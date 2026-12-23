import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/health_stats.dart';
import 'health_look.dart';
import 'health_screen.dart';
import 'health_service.dart';
import 'health_trends.dart';

/// Samsung Health on Today: steps and last night's sleep while it's on, the
/// invitation to connect until that's done or put away, and otherwise
/// nothing.
class HealthTodaySection extends StatelessWidget {
  const HealthTodaySection({super.key});

  /// Whether there is anything to show, so Today can leave the section (and
  /// its gap) out when there isn't. Rebuilds the caller when that changes.
  static bool shows(BuildContext context) {
    final h = HealthScope.maybeWatch(context);
    return h != null && (h.on || h.showInvite);
  }

  @override
  Widget build(BuildContext context) {
    final h = HealthScope.maybeWatch(context);
    final (key, child) = h == null
        ? ('none', const SizedBox.shrink())
        : h.on
            ? ('cards', const HealthRow())
            : h.showInvite
                ? ('invite', const ConnectHealthCard())
                : ('none', const SizedBox.shrink());
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: KeyedSubtree(key: ValueKey(key), child: child),
      ),
    );
  }
}

/// Steps and sleep side by side and as tall as each other (one above the
/// other with large text, so nothing is cut short), with a line under them
/// when the last read went wrong.
class HealthRow extends StatelessWidget {
  const HealthRow({super.key});

  @override
  Widget build(BuildContext context) {
    final error = HealthScope.watch(context).error;
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (large) ...const [
          StepsCard(),
          SizedBox(height: 12),
          SleepCard(),
        ] else
          const IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: StepsCard()),
                SizedBox(width: 12),
                Expanded(child: SleepCard()),
              ],
            ),
          ),
        if (error != null) ...[
          const SizedBox(height: 10),
          _ProblemLine(error),
        ],
      ],
    );
  }
}

/// Today's steps against the goal, what's left and the streak. Tap for the
/// last days.
class StepsCard extends StatelessWidget {
  const StepsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final h = HealthScope.watch(context);
    const metric = HealthMetric.steps;
    final steps = h.dayOn(h.today)?.steps;
    final goal = h.stepsGoal;
    final left = goal - (steps ?? 0);
    return _MetricCard(
      metric: metric,
      percent: steps == null ? null : (steps / goal * 100).round(),
      value: steps == null ? '–' : fmtInt(steps),
      of: 'of ${fmtInt(goal)}',
      visual: KProgressBar(value: (steps ?? 0) / goal, color: healthChartColor(context, metric)),
      detail: steps == null
          ? (h.reading ? 'Reading…' : 'No steps read yet')
          : left > 0
              ? '${fmtInt(left)} to go'
              : 'Goal met',
      streak: h.streakOf(metric),
    );
  }
}

/// Last night's sleep against the goal, its window from evening to morning
/// and the streak. Tap for the last nights.
class SleepCard extends StatelessWidget {
  const SleepCard({super.key});

  @override
  Widget build(BuildContext context) {
    final h = HealthScope.watch(context);
    const metric = HealthMetric.sleep;
    final night = h.dayOn(h.today);
    final minutes = night?.valueOf(metric);
    final goal = h.sleepGoalMin;
    final window = night != null && night.hasWindow ? (night.sleepStart!, night.sleepEnd!) : null;
    return _MetricCard(
      metric: metric,
      percent: minutes == null ? null : (minutes / goal * 100).round(),
      value: minutes == null ? '–' : fmtMins(minutes),
      of: 'of ${fmtMins(goal)}',
      visual: SleepWindowBar(
        start: night?.sleepStart,
        end: night?.sleepEnd,
        color: healthChartColor(context, metric),
      ),
      detail: window != null
          ? '${fmtTime(window.$1)} – ${fmtTime(window.$2)}'
          : (h.reading ? 'Reading…' : 'No sleep read yet'),
      streak: h.streakOf(metric),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.metric,
    required this.percent,
    required this.value,
    required this.of,
    required this.visual,
    required this.detail,
    required this.streak,
  });

  final HealthMetric metric;
  final int? percent;
  final String value;
  final String of;
  final Widget visual;
  final String detail;
  final HealthStreak streak;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final accent = healthAccent(metric);
    return GlassCard(
      tint: accent,
      padding: const EdgeInsets.all(14),
      onTap: () {
        HapticFeedback.selectionClick();
        showHealthTrendSheet(context, metric);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        // Next to each other the cards are as tall as the taller one; the
        // streak sits at the bottom of both.
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(healthIcon(metric), size: 18, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      metric.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (percent case final p?)
                    Text('$p%', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
                ],
              ),
              const SizedBox(height: 10),
              Text(value, maxLines: 1, style: numberStyle(context, 22)),
              Text(
                of,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
              const SizedBox(height: 10),
              visual,
              const SizedBox(height: 8),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodySmall?.copyWith(color: k.ink, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 8),
          StreakLine(metric: metric, streak: streak),
        ],
      ),
    );
  }
}

/// A flame and the days in a row at the goal; the best run when there's no
/// run now.
class StreakLine extends StatelessWidget {
  const StreakLine({super.key, required this.metric, required this.streak});

  final HealthMetric metric;
  final HealthStreak streak;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final running = streak.current > 0;
    final text = running
        ? streakText(metric, streak.current)
        : streak.best > 0
            ? 'Best run: ${countText(metric, streak.best)}'
            : 'No streak yet';
    return Row(
      children: [
        Icon(
          running ? Icons.local_fire_department_rounded : Icons.flag_rounded,
          size: 15,
          color: running ? KColors.streak : k.inkMuted,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.labelMedium?.copyWith(
              color: running ? k.ink : k.inkMuted,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// Last night on a bar from 6 PM to noon: where sleep started and ended,
/// with marks at midnight and 6 AM. With [hours], the hours sit under it.
class SleepWindowBar extends StatelessWidget {
  const SleepWindowBar({
    super.key,
    required this.start,
    required this.end,
    required this.color,
    this.height = 8,
    this.hours = false,
  });

  final DateTime? start;
  final DateTime? end;
  final Color color;
  final double height;
  final bool hours;

  /// The bar's length in minutes: 6 PM to noon.
  static const span = 18 * 60;

  /// Where a sleep from [start] to [end] lies along the bar, from 0 (6 PM)
  /// to 1 (noon). Both are the same when none of it falls between 6 PM and
  /// noon, such as an afternoon nap.
  static ({double from, double to}) place(DateTime start, DateTime end) {
    var from = minutesFromEvening(start);
    final to = minutesFromEvening(end);
    if (to < from) from = 0; // Fell asleep before 6 PM and woke after it.
    return (from: math.min(from, span) / span, to: math.min(to, span) / span);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final s = start, e = end;
    final known = s != null && e != null && e.isAfter(s);
    final at = known ? place(s, e) : (from: 0.0, to: 0.0);
    final bar = SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _WindowPainter(
          from: at.from,
          to: at.to,
          color: color,
          track: k.track,
          tick: k.inkMuted,
        ),
      ),
    );
    return Semantics(
      container: true,
      label: known ? 'Asleep from ${fmtTime(s)} to ${fmtTime(e)}' : 'No sleep read',
      child: ExcludeSemantics(
        child: !hours
            ? bar
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bar,
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final h in const ['6 PM', '12 AM', '6 AM', '12 PM'])
                        Text(h, style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontSize: 10)),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class _WindowPainter extends CustomPainter {
  _WindowPainter({required this.from, required this.to, required this.color, required this.track, required this.tick});

  /// Where sleep starts and ends along the bar, 0 to 1.
  final double from;
  final double to;
  final Color color;
  final Color track;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = track);
    // Midnight and 6 AM, a little taller than the bar.
    final marks = Paint()
      ..color = tick.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    for (final f in const [1 / 3, 2 / 3]) {
      final x = size.width * f;
      canvas.drawLine(Offset(x, -2), Offset(x, size.height + 2), marks);
    }
    if (to > from) {
      final left = size.width * from;
      final right = math.min(size.width, math.max(left + size.height, size.width * to));
      canvas.drawRRect(RRect.fromLTRBR(left, 0, right, size.height, r), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_WindowPainter old) =>
      old.from != from || old.to != to || old.color != color || old.track != track || old.tick != tick;
}

/// Why the last read failed, under the cards; tap to sort it out.
class _ProblemLine extends StatelessWidget {
  const _ProblemLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => GlassCard(
        tint: KColors.protein,
        radius: 18,
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        onTap: () => Navigator.push(context, HealthScreen.route()),
        child: Row(
          children: [
            const Icon(Icons.sync_problem_rounded, size: 18, color: KColors.protein),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodySmall?.copyWith(color: context.k.ink),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: context.k.inkMuted),
          ],
        ),
      );
}

/// Invites you to bring in Samsung Health, once: Connect, or see how it
/// works, or put it away for good with the cross.
class ConnectHealthCard extends StatelessWidget {
  const ConnectHealthCard({super.key});

  @override
  Widget build(BuildContext context) {
    final h = HealthScope.watch(context);
    final k = context.k;
    return GlassCard(
      tint: KColors.success,
      padding: const EdgeInsets.fromLTRB(16, 14, 4, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconBubble(icon: Icons.monitor_heart_rounded, color: KColors.success, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bring in Samsung Health',
                        style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'See your steps and last night’s sleep here, with their own goals and streaks. '
                        'Read only, and never shared.',
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Not now',
                onPressed: () {
                  HapticFeedback.selectionClick();
                  h.dismissInvite();
                },
                icon: Icon(Icons.close_rounded, size: 20, color: k.inkMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 56, right: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PillButton(
                  label: 'Connect',
                  icon: Icons.add_link_rounded,
                  color: KColors.success,
                  filled: true,
                  onTap: () => connectHealth(context),
                ),
                PillButton(
                  label: 'How it works',
                  color: KColors.success,
                  onTap: () => Navigator.push(context, HealthScreen.route()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
