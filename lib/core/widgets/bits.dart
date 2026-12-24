import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// Rounded icon tile tinted with an accent color.
class IconBubble extends StatelessWidget {
  const IconBubble({super.key, required this.icon, required this.color, this.size = 44});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(size * 0.34),
        ),
        child: Icon(icon, color: color, size: size * 0.52),
      );
}

/// Rounded progress bar that animates to its new value.
class KProgressBar extends StatelessWidget {
  const KProgressBar({super.key, required this.value, required this.color, this.height = 8});

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
          color: context.k.track,
          borderRadius: BorderRadius.circular(height),
        ),
        alignment: Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          widthFactor: value.clamp(0.0, 1.0),
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height),
              gradient: LinearGradient(colors: [color.withValues(alpha: 0.65), color]),
            ),
          ),
        ),
      );
}

/// Small pill-shaped button with an accent background.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
    this.icon,
    this.filled = false,
    this.fit = false,
    this.wrap = false,
    this.semanticLabel,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;
  final IconData? icon;

  /// Read out by screen readers instead of [label], when the label alone
  /// doesn't say what the button does ("+ 30 g").
  final String? semanticLabel;

  /// Solid accent background with white text instead of a light tint.
  final bool filled;

  /// Shrinks the label to fit when the button is given less room than it
  /// asks for (in an Expanded, at large text sizes). Only for a button whose
  /// width is bounded.
  final bool fit;

  /// Lets a long label wrap onto up to three centred lines, then end in "…",
  /// instead of running past the edge. Only for a button whose width is
  /// bounded.
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.white : context.k.ink;
    // A label on two or three lines needs squarer corners than a stadium, or
    // its first and last words run past the curved ends. One line at the
    // usual text size looks the same as before.
    final ShapeBorder shape =
        wrap ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)) : const StadiumBorder();
    return Material(
      color: filled ? color : color.withValues(alpha: 0.18),
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
              ],
              if (fit)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      semanticsLabel: semanticLabel,
                      maxLines: 1,
                      style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w700),
                    ),
                  ),
                )
              else if (wrap)
                Flexible(
                  child: Text(
                    label,
                    semanticsLabel: semanticLabel,
                    maxLines: 3,
                    softWrap: true,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w700),
                  ),
                )
              else
                Text(
                  label,
                  semanticsLabel: semanticLabel,
                  style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w700),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Drag handle at the top of bottom sheets.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: context.k.inkMuted.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      );
}

void showKSnack(
  BuildContext context,
  String message, {
  IconData? icon,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final color = Theme.of(context).snackBarTheme.contentTextStyle?.color;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        // Long messages stay up long enough to read.
        duration: Duration(milliseconds: onAction != null || message.length > 60 ? 6000 : 2200),
        persist: false,
        action: onAction == null
            ? null
            : SnackBarAction(label: actionLabel ?? 'Undo', onPressed: onAction),
        content: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
            ],
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}
