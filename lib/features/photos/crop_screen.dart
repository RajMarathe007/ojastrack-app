import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../domain/profile_crop.dart';

/// Frames a profile picture: [image] is the whole photo, upright, [width] ×
/// [height] px. Returns the framing you save, or null when you go back
/// without saving.
Future<ProfileCrop?> cropProfilePicture(
  BuildContext context, {
  required Uint8List image,
  required int width,
  required int height,
  ProfileCrop? initial,
}) =>
    Navigator.of(context).push(PageRouteBuilder<ProfileCrop>(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, _, _) => ProfileCropScreen(image: image, width: width, height: height, initial: initial),
      transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
    ));

/// The photo behind a round window: drag to move it, pinch, double tap or
/// use the slider to zoom, turn it a quarter at a time, then Save. What
/// shows in the circle is the picture.
class ProfileCropScreen extends StatefulWidget {
  const ProfileCropScreen({super.key, required this.image, required this.width, required this.height, this.initial});

  final Uint8List image;
  final int width;
  final int height;
  final ProfileCrop? initial;

  @override
  State<ProfileCropScreen> createState() => _ProfileCropScreenState();
}

class _ProfileCropScreenState extends State<ProfileCropScreen> {
  late ProfileCrop _crop = (widget.initial ?? ProfileCrop.whole).fitted(widget.width, widget.height);

  /// The framing and the finger position when a drag or pinch began.
  ProfileCrop? _start;
  Offset _startFocal = Offset.zero;

  (int, int) get _turned => ProfileCrop.turnedSize(widget.width, widget.height, _crop.turns);

  double get _smallest {
    final (w, h) = _turned;
    return ProfileCrop.smallest(w, h);
  }

  void _set(ProfileCrop c) => setState(() => _crop = c.fitted(widget.width, widget.height));

  /// The round window's side in an area of [area].
  static double _window(Size area) => (math.min(area.width, area.height) - 40).clamp(120.0, 420.0);

  void _begin(ScaleStartDetails d) {
    _start = _crop;
    _startFocal = d.localFocalPoint;
  }

  /// Moves and zooms from where the gesture began, keeping the point of the
  /// photo under your fingers under them.
  void _update(ScaleUpdateDetails d, Size area) {
    final s = _start;
    if (s == null) return;
    final (w, h) = _turned;
    final short = math.min(w, h).toDouble();
    final window = _window(area);
    final centre = area.center(Offset.zero);
    final k0 = window / (s.side * short);
    final px = s.x * w + (_startFocal.dx - centre.dx) / k0;
    final py = s.y * h + (_startFocal.dy - centre.dy) / k0;
    final side = (s.side / d.scale).clamp(_smallest, 1.0);
    final k = window / (side * short);
    _set(ProfileCrop(
      turns: s.turns,
      x: (px - (d.localFocalPoint.dx - centre.dx) / k) / w,
      y: (py - (d.localFocalPoint.dy - centre.dy) / k) / h,
      side: side,
    ));
  }

  void _end(ScaleEndDetails _) => _start = null;

  /// Zoomed out all the way, a double tap zooms in on the middle of the
  /// circle (as far as the photo allows); zoomed in at all, it shows as much
  /// as fits again.
  void _doubleTap() {
    HapticFeedback.selectionClick();
    _set(_crop.copyWith(side: _crop.side >= 0.999 ? 0.5 : 1));
  }

  /// The slider runs from as much as fits (0) to the closest zoom (1),
  /// evenly by how much it magnifies.
  double get _zoom {
    final low = math.log(_smallest);
    return low == 0 ? 0 : (math.log(_crop.side) / low).clamp(0.0, 1.0);
  }

  void _setZoom(double v) => _set(_crop.copyWith(side: math.exp(math.log(_smallest) * v)));

  void _rotate() {
    HapticFeedback.selectionClick();
    _set(_crop.turnedRight());
  }

  void _reset() {
    HapticFeedback.selectionClick();
    _set(ProfileCrop.whole);
  }

  void _save() {
    // A second tap while the screen closes would close the one below too.
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    HapticFeedback.lightImpact();
    Navigator.pop(context, _crop.fitted(widget.width, widget.height));
  }

  void _cancel() {
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    const white = Colors.white;
    final muted = white.withValues(alpha: 0.7);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(
        children: [
          SizedBox(height: pad.top + 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Cancel',
                  onPressed: _cancel,
                  icon: const Icon(Icons.close_rounded, color: white),
                ),
                Expanded(
                  child: Text(
                    'Crop picture',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium?.copyWith(color: white, fontWeight: FontWeight.w700),
                  ),
                ),
                PillButton(label: 'Save', icon: Icons.check_rounded, color: KColors.routine, filled: true, onTap: _save),
                const SizedBox(width: 8),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final area = box.biggest;
                final (w, h) = _turned;
                final short = math.min(w, h).toDouble();
                final window = _window(area);
                final centre = area.center(Offset.zero);
                final k = window / (_crop.side * short);
                final hole = Rect.fromCenter(center: centre, width: window, height: window);
                return Semantics(
                  image: true,
                  label: 'Your picture, framed by the circle',
                  hint: 'Drag to move it, pinch to zoom',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: _begin,
                    onScaleUpdate: (d) => _update(d, area),
                    onScaleEnd: _end,
                    onDoubleTap: _doubleTap,
                    child: ClipRect(
                      child: Stack(
                        children: [
                          Positioned(
                            left: centre.dx - _crop.x * w * k,
                            top: centre.dy - _crop.y * h * k,
                            width: w * k,
                            height: h * k,
                            child: RotatedBox(
                              quarterTurns: _crop.turns,
                              child: Image.memory(
                                widget.image,
                                fit: BoxFit.fill,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium,
                                excludeFromSemantics: true,
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: IgnorePointer(child: CustomPaint(painter: _CropMask(hole))),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text(
              'Drag to move · pinch or double tap to zoom',
              textAlign: TextAlign.center,
              style: context.text.bodySmall?.copyWith(color: muted),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                ExcludeSemantics(child: Icon(Icons.zoom_out_rounded, color: muted)),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: white,
                      inactiveTrackColor: white.withValues(alpha: 0.24),
                      thumbColor: white,
                      overlayColor: white.withValues(alpha: 0.12),
                    ),
                    child: Slider(
                      value: _zoom,
                      onChanged: _setZoom,
                      semanticFormatterCallback: (v) => '${(v * 100).round()}% zoomed in',
                    ),
                  ),
                ),
                ExcludeSemantics(child: Icon(Icons.zoom_in_rounded, color: muted)),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, pad.bottom + 16),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                PillButton(
                  label: 'Rotate',
                  icon: Icons.rotate_90_degrees_cw_rounded,
                  color: white.withValues(alpha: 0.16),
                  filled: true,
                  onTap: _rotate,
                ),
                PillButton(
                  label: 'Reset',
                  icon: Icons.restart_alt_rounded,
                  color: white.withValues(alpha: 0.16),
                  filled: true,
                  onTap: _reset,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Darkens all but the round window and rings it.
class _CropMask extends CustomPainter {
  _CropMask(this.hole);

  final Rect hole;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(hole);
    canvas.drawPath(shade, Paint()..color = Colors.black.withValues(alpha: 0.62));
    canvas.drawOval(
      hole,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(_CropMask old) => old.hole != hole;
}
