import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/art/emoji_art.dart';
import '../../../core/art/pictures.dart';
import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/bits.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/motion.dart';
import '../data/today_controller.dart';
import '../data/today_models.dart';
import 'item_sheet.dart';

/// The day's schedule as a vertical timeline. Swipe right or tap to complete.
class TimelineCard extends StatelessWidget {
  const TimelineCard({super.key, required this.snap});

  final TodaySnapshot snap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final items = snap.items;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(12, 18, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 2,
                children: [
                  Text("Today's rhythm",
                      style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  Text('${snap.doneCount} / ${snap.total} done',
                      style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 6, top: 2, bottom: 12),
            child: Text('Swipe right to complete · left to move · tap for more',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ),
          for (final (i, v) in items.indexed)
            _TimelineRow(
              view: v,
              nowMin: snap.nowMin,
              isFirst: i == 0,
              isLast: i == items.length - 1,
            ),
        ],
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.view,
    required this.nowMin,
    required this.isFirst,
    required this.isLast,
  });

  final ItemView view;
  final int nowMin;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final ctrl = TodayScope.of(context);
    final item = view.item;
    final status = view.status;
    final color = item.category.color;
    final isNow = status == ItemStatus.now;
    final isDone = status == ItemStatus.done;

    void toggle() {
      HapticFeedback.mediumImpact();
      final before = ctrl.outcomeToday(item.id);
      ctrl.toggleDone(item);
      if (!isDone) {
        showKSnack(context, '"${item.title}" done',
            icon: Icons.check_circle_rounded, onAction: () => ctrl.restoreOutcome(item.id, before));
      }
    }

    final meta = [
      fmtMins(item.durationMin),
      if (item.proteinG > 0) '${item.proteinG} g protein',
      if (item.movedFrom != null) 'moved from ${fmtMinutes(item.movedFrom!)}',
      item.subtitle ?? item.category.label,
    ].join(' · ');

    final card = Material(
      color: isNow ? color.withValues(alpha: 0.14) : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showItemSheet(context, view),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              EmojiArt(activityPicture(item.title, item.category, iconKey: item.iconKey), size: 38, backdrop: color, fallback: item.displayIcon),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 250),
                      style: context.text.titleSmall!.copyWith(
                        fontWeight: FontWeight.w600,
                        color: isDone ? k.inkMuted : k.ink,
                        decoration: isDone ? TextDecoration.lineThrough : TextDecoration.none,
                        decorationColor: k.inkMuted,
                      ),
                      child: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(height: 2),
                    Text(meta,
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              if (status == ItemStatus.missed) ...[
                const SizedBox(width: 6),
                PillButton(
                  label: 'Move',
                  color: KColors.danger,
                  onTap: () => moveToFreeSlot(context, item),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 58,
            child: Padding(
              padding: const EdgeInsets.only(top: 21),
              child: Text(
                fmtMinutes(item.startMin),
                textAlign: TextAlign.right,
                style: context.text.labelSmall?.copyWith(
                  color: isNow ? k.ink : k.inkMuted,
                  fontWeight: isNow ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 32,
            child: CustomPaint(
              painter: _RailPainter(
                color: k.track,
                isFirst: isFirst,
                isLast: isLast,
                nodeY: _nodeY,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: _nodeY - 13),
                  child: SizedBox.square(
                    dimension: 26,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                        child: _Node(key: ValueKey(status), status: status, color: color),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Dismissible(
                key: ValueKey('swipe-${item.id}'),
                dismissThresholds: const {
                  DismissDirection.startToEnd: 0.3,
                  DismissDirection.endToStart: 0.3,
                },
                confirmDismiss: (direction) async {
                  if (direction == DismissDirection.startToEnd) {
                    toggle();
                  } else {
                    HapticFeedback.selectionClick();
                    showItemSheet(context, view);
                  }
                  return false;
                },
                secondaryBackground: Container(
                  decoration: BoxDecoration(
                    color: KColors.focus.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 16),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text('Move', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      SizedBox(width: 6),
                      Icon(Icons.update_rounded, color: Colors.white),
                    ],
                  ),
                ),
                background: Container(
                  decoration: BoxDecoration(
                    color: (isDone ? k.inkMuted : KColors.success).withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.only(left: 16),
                  child: Row(
                    children: [
                      Icon(isDone ? Icons.undo_rounded : Icons.check_rounded, color: Colors.white),
                      const SizedBox(width: 6),
                      Text(isDone ? 'Undo' : 'Done',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                child: card,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const double _nodeY = 29;
}

class _Node extends StatelessWidget {
  const _Node({super.key, required this.status, required this.color});

  final ItemStatus status;
  final Color color;

  @override
  Widget build(BuildContext context) => switch (status) {
        ItemStatus.done => Container(
            width: 20,
            height: 20,
            decoration: const BoxDecoration(color: KColors.success, shape: BoxShape.circle),
            child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
          ),
        ItemStatus.now => PulsingDot(color: color, size: 10),
        ItemStatus.missed => Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: KColors.danger, width: 2),
            ),
            child: const Icon(Icons.priority_high_rounded, size: 11, color: KColors.danger),
          ),
        ItemStatus.upcoming => Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: context.k.inkMuted.withValues(alpha: 0.6), width: 2),
            ),
          ),
      };
}

class _RailPainter extends CustomPainter {
  _RailPainter({
    required this.color,
    required this.isFirst,
    required this.isLast,
    required this.nodeY,
  });

  final Color color;
  final bool isFirst;
  final bool isLast;
  final double nodeY;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x, isFirst ? nodeY : 0), Offset(x, isLast ? nodeY : size.height), paint);
  }

  @override
  bool shouldRepaint(_RailPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.isFirst != isFirst || oldDelegate.isLast != isLast;
}
