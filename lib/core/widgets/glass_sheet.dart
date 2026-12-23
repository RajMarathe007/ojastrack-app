import 'package:material_ui/material_ui.dart';

import 'glass_card.dart';

/// A frosted bottom sheet that floats above the navigation bar and moves up
/// with the keyboard. With [tall], it can grow to most of the screen.
/// Without [drag] it can't be dragged away, which closes a sheet even when
/// its PopScope says no; Back and a tap outside still ask it.
Future<T?> showGlassSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool tall = false,
  bool drag = true,
  Color? tint,
}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      enableDrag: drag,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.3),
      builder: (context) {
        final media = MediaQuery.of(context);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            10,
            0,
            10,
            10 + media.padding.bottom + media.viewInsets.bottom,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (media.size.height - media.viewInsets.bottom) * (tall ? 0.9 : 0.8),
            ),
            child: GlassCard(
              radius: 28,
              blur: 30,
              tint: tint,
              padding: EdgeInsets.zero,
              child: Builder(builder: builder),
            ),
          ),
        );
      },
    );
