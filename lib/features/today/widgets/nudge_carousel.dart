import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/widgets/bits.dart';
import '../../../core/widgets/glass_card.dart';
import '../data/today_models.dart';

/// Smart suggestions that rotate by themselves every few seconds.
class NudgeCarousel extends StatefulWidget {
  const NudgeCarousel({super.key, required this.nudges});

  final List<Nudge> nudges;

  @override
  State<NudgeCarousel> createState() => _NudgeCarouselState();
}

class _NudgeCarouselState extends State<NudgeCarousel> {
  final _pc = PageController(viewportFraction: 0.92);
  Timer? _auto;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _auto = Timer.periodic(const Duration(seconds: 6), (_) {
      final n = widget.nudges.length;
      if (!_pc.hasClients || n < 2) return;
      _pc.animateToPage((_page + 1) % n,
          duration: const Duration(milliseconds: 650), curve: Curves.easeOutCubic);
    });
  }

  @override
  void dispose() {
    _auto?.cancel();
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final nudges = widget.nudges;
    final page = _page.clamp(0, nudges.isEmpty ? 0 : nudges.length - 1);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Column(
      children: [
        SizedBox(
          // Taller with larger text, so the title and two lines still fit.
          height: 104 + 44 * math.max(0.0, scale - 1),
          child: PageView.builder(
            controller: _pc,
            padEnds: false,
            itemCount: nudges.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.only(right: 10),
              child: _NudgeCard(nudges[i]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < nudges.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == page ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == page ? k.ink.withValues(alpha: 0.75) : k.track,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _NudgeCard extends StatelessWidget {
  const _NudgeCard(this.nudge);

  final Nudge nudge;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      tint: nudge.color,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          IconBubble(icon: nudge.icon, color: nudge.color, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nudge.title,
                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 3),
                Text(nudge.body,
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted, height: 1.35),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          if (nudge.actionLabel != null) ...[
            const SizedBox(width: 8),
            PillButton(
              label: nudge.actionLabel!,
              color: nudge.color,
              filled: true,
              onTap: () {
                HapticFeedback.selectionClick();
                if (nudge.onOpen != null) {
                  nudge.onOpen!(context);
                } else {
                  nudge.onAction?.call();
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}
