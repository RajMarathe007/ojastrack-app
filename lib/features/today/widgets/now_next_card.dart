import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/art/emoji_art.dart';
import '../../../core/art/pictures.dart';
import '../../../core/format.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/time/ojas_clock.dart';
import '../../../core/widgets/bits.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/motion.dart';
import '../data/today_controller.dart';
import '../data/today_models.dart';

DateTime _onDay(DateTime day, int minuteOfDay) =>
    DateTime(day.year, day.month, day.day).add(Duration(minutes: minuteOfDay));

/// Live card: what is happening now (with countdown) and what comes next.
class NowNextCard extends StatelessWidget {
  const NowNextCard({super.key, required this.snap, this.tomorrowFirst});

  final TodaySnapshot snap;

  /// Tomorrow's first item, shown once today is over.
  final TimelineItem? tomorrowFirst;

  @override
  Widget build(BuildContext context) {
    final current = snap.current;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SizeTransition(sizeFactor: anim, alignment: Alignment.topCenter, child: child),
      ),
      child: current == null
          ? _FreeTime(
              key: ValueKey('free-${snap.next?.item.id}'),
              next: snap.next?.item,
              emptyDay: snap.total == 0,
              tomorrowFirst: tomorrowFirst,
            )
          : _Now(key: ValueKey('now-${current.item.id}'), item: current.item, next: snap.next?.item),
    );
  }
}

class _Now extends StatelessWidget {
  const _Now({super.key, required this.item, required this.next});

  final TimelineItem item;
  final TimelineItem? next;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final clock = ClockScope.of(context);
    final ctrl = TodayScope.of(context);
    final color = item.category.color;
    // A workout being logged right now: carry on with it rather than tick it.
    final live = ctrl.training.active;
    final resume = live != null && live.activityId == item.id && ctrl.openWorkout != null;
    return GlassCard(
      tint: color,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PulsingDot(color: color, size: 8),
              const SizedBox(width: 4),
              Text(
                'NOW',
                style: context.text.labelMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.6,
                ),
              ),
              const Spacer(),
              ValueListenableBuilder(
                valueListenable: clock.seconds,
                builder: (context, t, _) => Text(
                  'ends in ${fmtCountdown(_onDay(t, item.endMin).difference(t))}',
                  style: numberStyle(context, 15, weight: FontWeight.w600, color: k.inkMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              EmojiArt(activityPicture(item.title, item.category, iconKey: item.iconKey), size: 50, backdrop: color, fallback: item.displayIcon),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title,
                        style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    if (item.subtitle != null)
                      Text(item.subtitle!,
                          style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ValueListenableBuilder(
            valueListenable: clock.seconds,
            builder: (context, t, _) {
              final elapsed = t.difference(_onDay(t, item.startMin)).inSeconds;
              return KProgressBar(value: elapsed / (item.durationMin * 60), color: color);
            },
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: next == null
                    ? Text('Last item of the day',
                        style: context.text.bodyMedium?.copyWith(color: k.inkMuted))
                    : Text.rich(
                        TextSpan(
                          style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                          children: [
                            const TextSpan(text: 'Next  '),
                            TextSpan(
                              text: next!.title,
                              style: TextStyle(color: k.ink, fontWeight: FontWeight.w600),
                            ),
                            TextSpan(text: '  ·  ${fmtMinutes(next!.startMin)}'),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              const SizedBox(width: 8),
              if (resume)
                PillButton(
                  label: 'Resume',
                  icon: Icons.play_arrow_rounded,
                  color: color,
                  filled: true,
                  onTap: () => ctrl.openWorkout?.call(context, item.id),
                )
              else
                PillButton(
                  label: 'Done',
                  icon: Icons.check_rounded,
                  color: color,
                  filled: true,
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    final before = ctrl.outcomeToday(item.id);
                    ctrl.markDone(item);
                    showKSnack(context, '"${item.title}" done',
                        icon: Icons.check_circle_rounded,
                        onAction: () => ctrl.restoreOutcome(item.id, before));
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FreeTime extends StatelessWidget {
  const _FreeTime({super.key, required this.next, required this.emptyDay, this.tomorrowFirst});

  final TimelineItem? next;
  final bool emptyDay;
  final TimelineItem? tomorrowFirst;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final clock = ClockScope.of(context);
    final n = next;
    if (n == null) {
      return GlassCard(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            IconBubble(icon: Icons.bedtime_rounded, color: k.glow, size: 50),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(emptyDay ? 'A free day' : 'Nothing left today',
                      style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  Text(
                    tomorrowFirst == null
                        ? 'Rest well.'
                        : 'Tomorrow starts with ${tomorrowFirst!.title.toLowerCase()} '
                            'at ${fmtMinutes(tomorrowFirst!.startMin)}.',
                    style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final color = n.category.color;
    return GlassCard(
      tint: color,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'FREE TIME · NEXT UP IN',
                  style: context.text.labelMedium?.copyWith(
                    color: k.inkMuted,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                ValueListenableBuilder(
                  valueListenable: clock.seconds,
                  builder: (context, t, _) => Text(
                    fmtCountdown(_onDay(t, n.startMin).difference(t)),
                    style: numberStyle(context, 36),
                  ),
                ),
                const SizedBox(height: 6),
                Text.rich(
                  TextSpan(
                    style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                    children: [
                      TextSpan(
                        text: n.title,
                        style: TextStyle(color: k.ink, fontWeight: FontWeight.w600),
                      ),
                      TextSpan(text: '  ·  ${fmtMinutes(n.startMin)}'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          EmojiArt(activityPicture(n.title, n.category, iconKey: n.iconKey), size: 56, backdrop: color, fallback: n.displayIcon),
        ],
      ),
    );
  }
}
