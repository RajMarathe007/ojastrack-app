import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// In a wide browser window, shows the app inside a Galaxy S24 Ultra–sized
/// frame (412 × 892 dp) so the Chrome preview matches the real phone.
/// On the phone itself this does nothing.
class PhonePreviewFrame extends StatelessWidget {
  const PhonePreviewFrame({super.key, required this.child});

  final Widget child;

  static const _width = 412.0;
  static const _height = 892.0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (!kIsWeb || mq.size.width < 760) return child;

    final height = math.min(_height, mq.size.height - 48);
    const inset = EdgeInsets.only(top: 34, bottom: 16);
    return Material(
      color: const Color(0xFF0B0C12),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(54),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF7C5CFF).withValues(alpha: 0.25),
                    blurRadius: 80,
                    spreadRadius: 4,
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(44),
                child: SizedBox(
                  width: _width,
                  height: height,
                  child: Stack(
                    children: [
                      MediaQuery(
                        data: mq.copyWith(
                          size: Size(_width, height),
                          padding: inset,
                          viewPadding: inset,
                        ),
                        child: child,
                      ),
                      // Camera hole.
                      Positioned(
                        top: 12,
                        left: _width / 2 - 6,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: const BoxDecoration(
                            color: Colors.black,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 40),
            SizedBox(
              width: 240,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'OjasTrack',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Chrome preview at Galaxy S24 Ultra size.\n\n'
                    'Tap the clock button at the top of the Today screen '
                    'to preview other times of day.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
