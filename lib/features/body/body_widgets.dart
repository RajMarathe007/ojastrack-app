import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/body.dart';
import '../../domain/body_types.dart';

/// The Body area's accent, shared with the Progress tab.
const bodyColor = KColors.progress;

/// An icon for each progress photo pose.
IconData poseIcon(BodyPose pose) => switch (pose) {
      BodyPose.front => Icons.accessibility_new_rounded,
      BodyPose.side => Icons.directions_walk_rounded,
      BodyPose.back => Icons.person_rounded,
    };

/// Icon and colour for a pace: green on track, amber when faster than
/// planned, the Body accent otherwise. Never colour alone: a title and a
/// line always come with it.
(IconData, Color) paceLook(BodyStatus status, double? rate) => switch (status.kind) {
      PaceKind.onTrack => (Icons.check_circle_rounded, KColors.success),
      PaceKind.faster => (Icons.speed_rounded, KColors.protein),
      PaceKind.slower => (Icons.hourglass_bottom_rounded, bodyColor),
      PaceKind.steady => (Icons.trending_flat_rounded, bodyColor),
      PaceKind.away => ((rate ?? 0) < 0 ? Icons.trending_down_rounded : Icons.trending_up_rounded, bodyColor),
      PaceKind.unknown => (Icons.timeline_rounded, bodyColor),
    };

/// "Today", "Yesterday" or "Mon 21 Dec".
String dayLabel(DateTime day, DateTime today) {
  final gap = daysBetween(day, today);
  if (gap == 0) return 'Today';
  if (gap == 1) return 'Yesterday';
  return fmtShortDate(day);
}

/// A page's top row: a round back button and the title.
class BodyTopBar extends StatelessWidget {
  const BodyTopBar({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        RoundAction(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.pop(context)),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// A round glass button with an icon, 44 px across, named for screen readers.
class RoundAction extends StatelessWidget {
  const RoundAction({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: label,
        excludeSemantics: true,
        // The card's own tap is excluded with its semantics, so it is given here.
        onTap: onTap,
        child: GlassCard(
          radius: 22,
          padding: const EdgeInsets.all(11),
          onTap: onTap,
          child: Icon(icon, color: context.k.ink, size: 22),
        ),
      );
}

/// A row of equal choices with a sliding highlight, 44 px tall.
class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.options,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.color = bodyColor,
    this.semanticPrefix = '',
  });

  final List<T> options;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;
  final Color color;

  /// Read before each choice by screen readers, such as "Show".
  final String semanticPrefix;

  void _choose(T option) {
    if (option == selected) return;
    HapticFeedback.selectionClick();
    onSelected(option);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final index = options.indexOf(selected).clamp(0, options.length - 1);
    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: k.glassFill,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: k.glassBorder),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment(options.length == 1 ? 0 : -1 + 2 * index / (options.length - 1), 0),
            child: FractionallySizedBox(
              widthFactor: 1 / options.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(19)),
              ),
            ),
          ),
          Row(
            children: [
              for (final o in options)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: o == selected,
                    label: '$semanticPrefix${label(o)}',
                    excludeSemantics: true,
                    onTap: () => _choose(o),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(19),
                      onTap: () => _choose(o),
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: (context.text.labelLarge ?? const TextStyle()).copyWith(
                            fontWeight: FontWeight.w700,
                            color: o == selected ? Colors.white : k.ink,
                          ),
                          child: Text(label(o), maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
                        ),
                      ),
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

/// The small mark on readings that came from Samsung Health.
class HealthMark extends StatelessWidget {
  const HealthMark({super.key});

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: k.track, borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.favorite_rounded, size: 11, color: k.inkMuted),
          const SizedBox(width: 4),
          Text(
            'Samsung Health',
            style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700, fontSize: 10.5),
          ),
        ],
      ),
    );
  }
}

/// A change over a stretch: an arrow, the amount and the stretch ("7 days").
/// Neutral on purpose: whether down is good depends on your goal, and the
/// status line says that in words.
class ChangeChip extends StatelessWidget {
  const ChangeChip({super.key, required this.change, required this.label});

  final double change;
  final String label;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final text = fmtKgChange(change);
    final flat = !text.startsWith('−') && !text.startsWith('+');
    return Semantics(
      label: flat ? 'No change in $label' : '${change < 0 ? 'Down' : 'Up'} ${fmtKg(change.abs())} in $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(color: k.track, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              flat ? Icons.trending_flat_rounded : (change < 0 ? Icons.south_east_rounded : Icons.north_east_rounded),
              size: 15,
              color: k.ink,
            ),
            const SizedBox(width: 5),
            Text(flat ? 'No change' : text, style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(width: 6),
            Text(label, style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
          ],
        ),
      ),
    );
  }
}

/// The page transition used across the Body screens: a gentle fade and rise.
Route<void> bodyRoute(WidgetBuilder builder) => PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 450),
      reverseTransitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (context, _, _) => builder(context),
      transitionsBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved),
            child: child,
          ),
        );
      },
    );
