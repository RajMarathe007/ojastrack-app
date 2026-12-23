import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../domain/progress.dart';
import '../../domain/schedule_types.dart';
import '../../domain/week_review.dart';
import '../progress/progress_charts.dart';

/// The review's accent: the Progress tab's colour.
const reviewAccent = KColors.progress;

/// A deeper shade of [reviewAccent] that white text reads on (6:1).
const reviewDeep = Color(0xFFA21CAF);

/// Faces for how a week felt, 1 (rough) to 5 (great).
IconData feelIcon(int rating) => switch (rating) {
      1 => Icons.sentiment_very_dissatisfied_rounded,
      2 => Icons.sentiment_dissatisfied_rounded,
      3 => Icons.sentiment_neutral_rounded,
      4 => Icons.sentiment_satisfied_rounded,
      _ => Icons.sentiment_very_satisfied_rounded,
    };

/// Icon for a line about the week.
IconData lineIcon(WeekLineKind kind) => switch (kind) {
      WeekLineKind.perfect => Icons.verified_rounded,
      WeekLineKind.up => Icons.trending_up_rounded,
      WeekLineKind.down => Icons.trending_down_rounded,
      WeekLineKind.streak => Icons.local_fire_department_rounded,
      WeekLineKind.score => Icons.insights_rounded,
      WeekLineKind.best => Icons.emoji_events_rounded,
      WeekLineKind.study => Icons.school_rounded,
      WeekLineKind.workouts => Icons.fitness_center_rounded,
      WeekLineKind.weekend => Icons.weekend_rounded,
      WeekLineKind.weak => Icons.flag_rounded,
      WeekLineKind.missed => Icons.event_busy_rounded,
      WeekLineKind.steady => Icons.spa_rounded,
    };

/// A number that counts up from zero when it first shows.
class CountUp extends StatelessWidget {
  const CountUp({
    super.key,
    required this.value,
    required this.format,
    this.style,
    this.duration = const Duration(milliseconds: 1100),
    this.semanticsLabel,
  });

  final double value;
  final String Function(double) format;
  final TextStyle? style;
  final Duration duration;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => Text(
          format(v),
          style: style,
          maxLines: 1,
          semanticsLabel: semanticsLabel ?? format(value),
        ),
      );
}

/// The week's Day Scores as seven bars, Monday to Sunday, coloured like the
/// consistency heatmap. Bars rise one after another; today is ringed and the
/// best day wears a star.
class WeekStrip extends StatefulWidget {
  const WeekStrip({super.key, required this.weekStart, required this.days, this.best, this.height = 92});

  final DateTime weekStart;

  /// Monday first; null before you started or still to come.
  final List<DayRecord?> days;
  final DayRecord? best;
  final double height;

  @override
  State<WeekStrip> createState() => _WeekStripState();
}

class _WeekStripState extends State<WeekStrip> with SingleTickerProviderStateMixin {
  late final AnimationController _rise =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..forward();

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final best = widget.best;
    return LayoutBuilder(builder: (context, c) {
      const gap = 6.0;
      final colW = (c.maxWidth - gap * 6) / 7;
      final barW = math.min(colW, 30.0);
      return AnimatedBuilder(
        animation: _rise,
        builder: (context, _) => Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 7; i++) ...[
              if (i > 0) const SizedBox(width: gap),
              () {
                final r = i < widget.days.length ? widget.days[i] : null;
                final day = DateTime(widget.weekStart.year, widget.weekStart.month, widget.weekStart.day + i);
                final t = Curves.easeOutCubic.transform(
                  ((_rise.value - i * 0.06) / 0.58).clamp(0.0, 1.0),
                );
                final isBest = r != null && best != null && dateKey(best.day) == dateKey(r.day);
                final fill = heatColor(context, r);
                final label = r == null
                    ? '${DayMask.longNames[i]}: not tracked'
                    : '${DayMask.longNames[i]}: Day Score ${r.score}${r.isToday ? ' so far' : ''}${isBest ? ', best day' : ''}';
                return SizedBox(
                  width: colW,
                  child: Semantics(
                    label: label,
                    excludeSemantics: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 16,
                          child: isBest
                              ? Opacity(
                                  opacity: t,
                                  child: const Icon(Icons.star_rounded, size: 16, color: KColors.streak),
                                )
                              : null,
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            r == null ? '–' : '${(r.score * t).round()}',
                            style: numberStyle(context, 15, weight: FontWeight.w800, color: r == null ? k.inkMuted : k.ink),
                          ),
                        ),
                        const SizedBox(height: 5),
                        SizedBox(
                          height: widget.height,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: barW,
                              height: r == null ? 4 : math.max(6.0, widget.height * (r.score / 100) * t),
                              decoration: BoxDecoration(
                                color: r == null ? k.track : fill,
                                borderRadius: BorderRadius.circular(8),
                                border: r?.isToday ?? false ? Border.all(color: k.ink, width: 2) : null,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          DayMask.letters[day.weekday - 1],
                          style: context.text.labelSmall?.copyWith(
                            color: r?.isToday ?? false ? k.ink : k.inkMuted,
                            fontWeight: r?.isToday ?? false ? FontWeight.w900 : FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }(),
            ],
          ],
        ),
      );
    });
  }
}

/// An area's week as seven dots, Monday to Sunday: filled where the target
/// was met, a ring where it was missed, a soft ring for today until it's
/// met, and a small dash where it didn't apply. Shapes differ, not only
/// colours.
class MarkDots extends StatelessWidget {
  const MarkDots({super.key, required this.marks, required this.color, this.size = 12, this.gap = 5});

  final List<DayMark> marks;
  final Color color;
  final double size;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, m) in marks.indexed) ...[
          if (i > 0) SizedBox(width: gap),
          SizedBox.square(
            dimension: size,
            child: Center(
              child: switch (m) {
                DayMark.hit => Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                DayMark.missed => Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: k.inkMuted.withValues(alpha: 0.55), width: 1.6),
                    ),
                  ),
                DayMark.open => Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color.withValues(alpha: 0.14),
                      border: Border.all(color: color.withValues(alpha: 0.75), width: 1.6),
                    ),
                  ),
                DayMark.none => Container(
                    width: size * 0.5,
                    height: 2,
                    decoration: BoxDecoration(color: k.track, borderRadius: BorderRadius.circular(1)),
                  ),
              },
            ),
          ),
        ],
      ],
    );
  }
}

/// Day letters lined up over [MarkDots] of the same size and gap.
class DayLetters extends StatelessWidget {
  const DayLetters({super.key, this.size = 12, this.gap = 5});

  final double size;
  final double gap;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        // The letters only label the dots under them, which keep their
        // size, so they grow only a little with large text to stay apart.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, l) in DayMask.letters.indexed) ...[
                if (i > 0) SizedBox(width: gap),
                SizedBox(
                  width: size,
                  child: Text(
                    l,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.visible,
                    softWrap: false,
                    style: context.text.labelSmall
                        ?.copyWith(color: context.k.inkMuted, fontSize: 10, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
}

/// How a week felt as five dots, filled up to the rating.
class RatingDots extends StatelessWidget {
  const RatingDots({super.key, required this.rating, this.size = 8, this.color = reviewAccent});

  final int? rating;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final r = rating ?? 0;
    return Semantics(
      label: rating == null ? 'Not rated' : 'Felt ${feelWord(rating)!.toLowerCase()}, $r of 5',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++) ...[
            if (i > 1) SizedBox(width: size * 0.5),
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i <= r ? color : k.track,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A big rounded button for the review's steps, at least 52 px tall.
class ReviewButton extends StatelessWidget {
  const ReviewButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.iconAfter = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  /// Filled with the review's colour; otherwise glass.
  final bool primary;

  /// The icon goes after the label ("Next →").
  final bool iconAfter;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final fg = primary ? Colors.white : k.ink;
    final iconWidget = icon == null ? null : Icon(icon, size: 20, color: fg);
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: Material(
        color: primary ? reviewDeep : k.glassFill,
        shape: StadiumBorder(side: primary ? BorderSide.none : BorderSide(color: k.glassBorder)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52, minWidth: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (iconWidget != null && !iconAfter) ...[iconWidget, const SizedBox(width: 8)],
                  // Short of room (very large text), the label shrinks to fit
                  // rather than lose its end.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: context.text.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  if (iconWidget != null && iconAfter) ...[const SizedBox(width: 8), iconWidget],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A suggestion to tap into a text field, at least 44 px tall.
class IdeaChip extends StatelessWidget {
  const IdeaChip({super.key, required this.label, required this.onTap, this.color = reviewAccent, this.icon = Icons.add_rounded});

  final String label;
  final VoidCallback onTap;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Add: $label',
        excludeSemantics: true,
        child: Material(
          color: color.withValues(alpha: 0.14),
          shape: StadiumBorder(side: BorderSide(color: color.withValues(alpha: 0.28))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: color),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        style: context.text.labelLarge?.copyWith(color: context.k.ink, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

/// A small label with an area's icon and name, tinted with its colour.
class AreaTag extends StatelessWidget {
  const AreaTag({super.key, required this.area});

  final Area area;

  @override
  Widget build(BuildContext context) {
    final color = areaColor(context, area);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(areaIcon(area), size: 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              area.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}
