import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// OjasTrack's own mark, the picture on its launcher icon: a warm sun rising
/// inside a bold O, on the night blue of the app's sky.
///
/// [size] is the width and height in logical pixels. With [tile], the mark
/// sits on its night-blue tile with rounded corners, as on the home screen;
/// without it, the ring alone fills the square. With [monochrome], every
/// shape is drawn in the one [color], like the themed icon and the alert's
/// status-bar icon.
class OjasMark extends StatelessWidget {
  const OjasMark({
    super.key,
    this.size = 48,
    this.tile = true,
    this.monochrome = false,
    this.color,
    this.semanticLabel,
  });

  /// Width and height in logical pixels.
  final double size;

  /// Whether the night-blue tile is drawn behind the mark.
  final bool tile;

  /// Whether the mark is drawn in the one [color] instead of its own.
  final bool monochrome;

  /// The colour of a [monochrome] mark. Null takes the ring's cream on the
  /// tile, and the surrounding icon colour without it. A mark in its own
  /// colours ignores it.
  final Color? color;

  /// What a screen reader says. Leave it null when the text beside the mark
  /// already says it.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final one = !monochrome
        ? null
        : color ?? (tile ? OjasMarkPainter.creamTop : IconTheme.of(context).color ?? OjasMarkPainter.creamTop);
    final mark = CustomPaint(
      size: Size.square(size),
      painter: OjasMarkPainter(frame: tile ? OjasMarkFrame.tile : OjasMarkFrame.bare, color: one),
    );
    final label = semanticLabel;
    return label == null ? mark : Semantics(image: true, label: label, child: mark);
  }
}

/// What [OjasMarkPainter] draws behind the mark, and how big the mark is.
enum OjasMarkFrame {
  /// Nothing: the ring fills the box.
  bare,

  /// The night-blue tile with rounded corners fills the box, as on the home
  /// screen.
  tile,

  /// The night blue reaches the box's edges and the mark is as big as on
  /// the tile, for a launcher to cut to its own shape.
  square,

  /// The night blue reaches the box's edges and the mark stays within the
  /// middle 80 %, which is what a maskable web icon needs.
  maskable,
}

/// Paints [OjasMark]. The launcher icon's layers in
/// android/app/src/main/res/drawable (ic_launcher_background,
/// ic_launcher_foreground, ic_launcher_monochrome and ic_stat_ojas) draw the
/// same shapes with the same numbers, in the 108 by 108 grid of an Android
/// adaptive icon, so a change here belongs there too. The PNG icons are
/// drawn from this painter by test/app_icon_capture_test.dart.
class OjasMarkPainter extends CustomPainter {
  const OjasMarkPainter({this.frame = OjasMarkFrame.tile, this.color});

  /// What is drawn behind the mark.
  final OjasMarkFrame frame;

  /// The one colour every shape is drawn in, or null for the mark's own.
  final Color? color;

  /// The tile's night blue, from the top (the night sky of the Living Sky
  /// theme) to the bottom (its sky at twilight).
  static const nightTop = Color(0xFF0D1230);
  static const nightBottom = Color(0xFF1D1F4F);

  /// The ring and the horizon: pale cream at the top, light amber near the
  /// sun.
  static const creamTop = Color(0xFFFFF1DC);
  static const creamBottom = Color(0xFFFFD9A8);

  /// The sun: amber at the top (the protein colour), orange at the horizon
  /// (the streak colour). Its glow is the amber, fading out.
  static const sunTop = Color(0xFFFF9F1C);
  static const sunBottom = Color(0xFFFF7A45);
  static const glowAlpha = 0.55;

  // The grid is 108 units square. The middle 72 show on a home screen, and
  // launchers never cut into the middle circle of 66.
  static const _centre = Offset(54, 54);
  static const _tile = Rect.fromLTRB(18, 18, 90, 90);
  static const _tileRadius = 16.0;

  // The O: a ring 7.5 units wide.
  static const _ringOuter = 26.0;
  static const _ringInner = 18.5;

  // The horizon: a bar with round ends across the ring's lower half. It
  // stays clear of the ring, or the small icons would look like a circle
  // with a bar through it, the sign for Do not disturb.
  static const _horizon = Rect.fromLTRB(39.25, 58.75, 68.75, 62.25);

  // The sun: the top half of a disc, its flat side just above the horizon.
  static const _sunRadius = 10.75;
  static const _sunBase = 56.75;

  // The glow: centred on the sun, cut off at the horizon's middle.
  static const _glowRadius = 18.0;
  static const _glowReach = 22.0;

  /// The part of the grid the box shows.
  Rect get _view => switch (frame) {
        OjasMarkFrame.bare => Rect.fromCircle(center: _centre, radius: _ringOuter),
        OjasMarkFrame.tile || OjasMarkFrame.square => _tile,
        // The launcher's safe circle of 66 fills the middle 80 %.
        OjasMarkFrame.maskable => Rect.fromCircle(center: _centre, radius: 66 / 0.8 / 2),
      };

  /// The O, as one shape with a hole.
  static Path _ring() => Path()
    ..fillType = PathFillType.evenOdd
    ..addOval(Rect.fromCircle(center: _centre, radius: _ringOuter))
    ..addOval(Rect.fromCircle(center: _centre, radius: _ringInner));

  /// The top half of a disc of [radius] around ([x], [y]).
  static Path _halfDisc(double x, double y, double radius) => Path()
    ..moveTo(x - radius, y)
    ..arcToPoint(Offset(x, y - radius), radius: Radius.circular(radius))
    ..arcToPoint(Offset(x + radius, y), radius: Radius.circular(radius))
    ..close();

  static final _horizonShape = RRect.fromRectAndRadius(_horizon, Radius.circular(_horizon.height / 2));

  @override
  void paint(Canvas canvas, Size size) {
    final view = _view;
    final side = math.min(size.width, size.height);
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2)
      ..scale(side / view.width)
      ..translate(-view.left, -view.top);

    if (frame != OjasMarkFrame.bare) {
      final night = Paint()
        ..shader = ui.Gradient.linear(_tile.topCenter, _tile.bottomCenter, const [nightTop, nightBottom]);
      if (frame == OjasMarkFrame.tile) {
        canvas.drawRRect(RRect.fromRectAndRadius(_tile, const Radius.circular(_tileRadius)), night);
      } else {
        canvas.drawRect(view, night);
      }
    }

    final one = color;
    final sunCentre = Offset(_centre.dx, _sunBase);
    if (one == null) {
      final horizonY = _horizon.center.dy;
      canvas.drawPath(
        _halfDisc(_centre.dx, horizonY, _glowReach),
        Paint()
          ..shader = ui.Gradient.radial(
            sunCentre,
            _glowRadius,
            [sunTop.withValues(alpha: glowAlpha), sunTop.withValues(alpha: 0)],
          ),
      );
    }

    final cream = Paint();
    final sun = Paint();
    if (one != null) {
      cream.color = one;
      sun.color = one;
    } else {
      cream.shader = ui.Gradient.linear(
        Offset(_centre.dx, _centre.dy - _ringOuter),
        Offset(_centre.dx, _centre.dy + _ringOuter),
        const [creamTop, creamBottom],
      );
      sun.shader = ui.Gradient.linear(
        Offset(_centre.dx, _sunBase - _sunRadius),
        sunCentre,
        const [sunTop, sunBottom],
      );
    }
    canvas
      ..drawPath(_ring(), cream)
      ..drawRRect(_horizonShape, cream)
      ..drawPath(_halfDisc(_centre.dx, _sunBase, _sunRadius), sun)
      ..restore();
  }

  @override
  bool shouldRepaint(OjasMarkPainter oldDelegate) => oldDelegate.frame != frame || oldDelegate.color != color;
}
