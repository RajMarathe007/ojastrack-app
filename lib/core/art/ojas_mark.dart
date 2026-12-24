import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// OjasTrack's own mark, the picture on its launcher icon: a golden lotus
/// holding a drop of light, inside a gold ring that grows towards a star,
/// on the night blue of the app's sky. The lotus and its light are ojas,
/// the glow of a body that is looked after; the ring is the days you keep
/// track of, thickening as they add up, and the star is where they lead.
///
/// [size] is the width and height in logical pixels. With [tile], the mark
/// sits on its night-blue tile with rounded corners, as on the home screen;
/// without it, the mark alone fills the square. With [monochrome], it is
/// drawn in the one [color], the lotus in lines, like the themed icon.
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

  /// The colour of a [monochrome] mark. Null takes the star's cream on the
  /// tile, and the surrounding icon colour without it. A mark in its own
  /// colours ignores it.
  final Color? color;

  /// What a screen reader says. Leave it null when the text beside the mark
  /// already says it.
  final String? semanticLabel;

  /// The size of the bare mark on Android's start-up screen: the front layer
  /// of the icon drawn 288 dp wide (values-v31/styles.xml and
  /// launch_background.xml), of which the mark takes the middle 66 of 108
  /// units. The app's own start-up screen draws it this size so it takes
  /// over without a jump.
  static const splashSize = 288 * 66 / 108;

  @override
  Widget build(BuildContext context) {
    final one = !monochrome
        ? null
        : color ?? (tile ? OjasMarkPainter.starCream : IconTheme.of(context).color ?? OjasMarkPainter.starCream);
    final mark = CustomPaint(
      size: Size.square(size),
      painter: OjasMarkPainter(frame: tile ? OjasMarkFrame.tile : OjasMarkFrame.bare, color: one),
    );
    final label = semanticLabel;
    return label == null ? mark : Semantics(image: true, label: label, child: mark);
  }
}

/// [OjasMark] coming to life, for the screens that greet you (the lock
/// screen and the welcome page): as the mark first shows, the ring comes
/// round to its star, the lotus opens and its light grows; then the glow
/// breathes slowly. With animations turned off on the phone it is the still
/// mark.
class LivingOjasMark extends StatefulWidget {
  const LivingOjasMark({super.key, this.size = 120, this.tile = true, this.semanticLabel});

  /// Width and height in logical pixels.
  final double size;

  /// Whether the night-blue tile is drawn behind the mark.
  final bool tile;

  /// What a screen reader says. Leave it null when the text beside the mark
  /// already says it.
  final String? semanticLabel;

  /// How long the mark takes to come together.
  static const riseFor = Duration(milliseconds: 1300);

  /// One breath of the glow, out and back in.
  static const breathFor = Duration(milliseconds: 4500);

  /// How far the glow dims at the bottom of a breath.
  static const breathDepth = 0.3;

  @override
  State<LivingOjasMark> createState() => _LivingOjasMarkState();
}

class _LivingOjasMarkState extends State<LivingOjasMark> with TickerProviderStateMixin {
  late final _rise = AnimationController(vsync: this, duration: LivingOjasMark.riseFor)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _still == false) _breathe();
    });
  // Half a breath each way: repeat(reverse: true) runs it out, then back.
  late final _breath = AnimationController(vsync: this, duration: LivingOjasMark.breathFor ~/ 2);
  late final _motion = Listenable.merge([_rise, _breath]);

  /// Whether animations are off on the phone; null until first looked at.
  bool? _still;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still == _still) return;
    _still = still;
    if (still) {
      _rise.value = 1;
      _breath
        ..stop()
        ..value = 0;
    } else if (_rise.isCompleted) {
      _breathe();
    } else {
      _rise.forward();
    }
  }

  void _breathe() => _breath.repeat(reverse: true);

  @override
  void dispose() {
    _rise.dispose();
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mark = RepaintBoundary(
      child: AnimatedBuilder(
        animation: _motion,
        builder: (context, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: OjasMarkPainter(
            frame: widget.tile ? OjasMarkFrame.tile : OjasMarkFrame.bare,
            rise: Curves.easeOutCubic.transform(_rise.value),
            glow: 1 - LivingOjasMark.breathDepth * Curves.easeInOut.transform(_breath.value),
          ),
        ),
      ),
    );
    final label = widget.semanticLabel;
    return label == null ? mark : Semantics(image: true, label: label, child: mark);
  }
}

/// What [OjasMarkPainter] draws behind the mark, and how big the mark is.
enum OjasMarkFrame {
  /// Nothing: the mark fills the box.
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
/// ic_launcher_foreground and ic_launcher_monochrome) draw the same shapes
/// with the same numbers, in the 108 by 108 grid of an Android adaptive
/// icon, so a change here belongs there too. The PNG icons are drawn from
/// this painter by test/app_icon_capture_test.dart.
class OjasMarkPainter extends CustomPainter {
  const OjasMarkPainter({this.frame = OjasMarkFrame.tile, this.color, this.rise = 1, this.glow = 1});

  /// What is drawn behind the mark.
  final OjasMarkFrame frame;

  /// The one colour every shape is drawn in, or null for the mark's own.
  final Color? color;

  /// How far the mark has come together, from 0 to 1: the ring comes round
  /// to its star, the lotus opens and its light grows. [LivingOjasMark]
  /// animates it.
  final double rise;

  /// How bright the glow is, from 0 to 1 (full); [LivingOjasMark] lets it
  /// breathe.
  final double glow;

  /// The night blue of Android's start-up screen (ojas_night in
  /// res/values/colors.xml), about the middle of the tile's gradient.
  static const splashNight = Color(0xFF161843);

  /// The tile's night blue, from the top (the night sky of the Living Sky
  /// theme) to the bottom, a little warmer.
  static const nightTop = Color(0xFF0C1131);
  static const nightBottom = Color(0xFF211F55);

  /// The ring's gold, from its deep end to its light end.
  static const goldDeep = Color(0xFFB57A26);
  static const gold = Color(0xFFF2C15E);
  static const goldLight = Color(0xFFFFF0C8);

  /// The star, and a one-colour mark on the tile.
  static const starCream = Color(0xFFFFF6DE);

  /// The drop of light: near white at its heart, amber towards its tip.
  static const lightHeart = Color(0xFFFFFFF4);
  static const lightTip = Color(0xFFF08A2E);

  // The grid is 108 units square. The middle 72 show on a home screen, and
  // launchers never cut into the middle circle of 66.
  static const _centre = Offset(54, 54);
  static const _tile = Rect.fromLTRB(18, 18, 90, 90);
  static const _tileRadius = 16.0;
  static const _safe = 33.0;

  // The ring: thin where it starts, just after the star, and thick where it
  // comes round to it. The gap runs from -70° to -22° (0° points right,
  // 90° down), and the star sits in its middle.
  static const _ringRadius = 28.4;
  static const _gapFrom = -70.0;
  static const _gapTo = -22.0;
  static const _thin = 0.7;
  static const _thick = 3.4;
  static const _hairRadius = 25.0;
  static const _starRadius = 5.0;
  static const _starGlow = 8.5;

  // The lotus: three pairs of petals and the drop of light, all from one
  // point. Each petal is (length, width, lean in degrees).
  static const _base = Offset(54, 67.6);
  static const _far = (20.14, 10.07, 68.0);
  static const _mid = (24.38, 11.13, 44.0);
  static const _front = (28.09, 11.448, 20.0);
  static const _lightLength = 30.74;
  static const _lightRadius = 6.572;

  /// The part of the grid the box shows.
  Rect get _view => switch (frame) {
        OjasMarkFrame.bare => Rect.fromCircle(center: _centre, radius: _safe),
        OjasMarkFrame.tile || OjasMarkFrame.square => _tile,
        // The launcher's safe circle of 66 fills the middle 80 %.
        OjasMarkFrame.maskable => Rect.fromCircle(center: _centre, radius: 66 / 0.8 / 2),
      };

  static Offset _turn(Offset p, double degrees, Offset around) {
    final a = degrees * math.pi / 180;
    final x = p.dx - around.dx, y = p.dy - around.dy;
    return Offset(around.dx + x * math.cos(a) - y * math.sin(a), around.dy + x * math.sin(a) + y * math.cos(a));
  }

  static Offset _onRing(double radius, double degrees) {
    final a = degrees * math.pi / 180;
    return Offset(_centre.dx + radius * math.cos(a), _centre.dy + radius * math.sin(a));
  }

  /// Where the star sits: in the middle of the ring's gap.
  static Offset get starCentre => _onRing(_ringRadius, (_gapFrom + _gapTo) / 2);

  /// A petal of [length] and [width] from the lotus's base, leaning
  /// [degrees] clockwise from upright.
  static Path _petal(double length, double width, double degrees) {
    const b = _base;
    final w = width / 2;
    final p = [
      b,
      Offset(b.dx + w * 1.15, b.dy - length * 0.105),
      Offset(b.dx + w * 1.05, b.dy - length * 0.576),
      Offset(b.dx, b.dy - length),
      Offset(b.dx - w * 1.05, b.dy - length * 0.576),
      Offset(b.dx - w * 1.15, b.dy - length * 0.105),
    ].map((o) => _turn(o, degrees, b)).toList();
    return Path()
      ..moveTo(p[0].dx, p[0].dy)
      ..cubicTo(p[1].dx, p[1].dy, p[2].dx, p[2].dy, p[3].dx, p[3].dy)
      ..cubicTo(p[4].dx, p[4].dy, p[5].dx, p[5].dy, p[0].dx, p[0].dy)
      ..close();
  }

  /// The fine line down the middle of a petal, from [from] to [to] of its length.
  static (Offset, Offset) _vein(double length, double degrees, double from, double to) => (
        _turn(Offset(_base.dx, _base.dy - length * from), degrees, _base),
        _turn(Offset(_base.dx, _base.dy - length * to), degrees, _base),
      );

  /// The drop of light: a round foot on the lotus's base and a pointed tip,
  /// [scale] times its full size.
  static Path _light(double scale) {
    final length = _lightLength * scale, r = _lightRadius * scale;
    final bx = _base.dx, by = _base.dy;
    final cy = by - r, ty = by - length;
    return Path()
      ..moveTo(bx, ty)
      ..cubicTo(bx + r * 0.35, ty + length * 0.28, bx + r * 1.02, cy - r * 1.05, bx + r, cy)
      ..arcToPoint(Offset(bx - r, cy), radius: Radius.circular(r))
      ..cubicTo(bx - r * 1.02, cy - r * 1.05, bx - r * 0.35, ty + length * 0.28, bx, ty)
      ..close();
  }

  /// The ring, as far round as [reach] (0 to 1) of the way to the star.
  static Path _ring(double reach) {
    const from = _gapTo, to = _gapFrom + 360;
    final steps = math.max(2, (96 * reach).ceil());
    final outer = <Offset>[], inner = <Offset>[];
    var width = _thin;
    for (var i = 0; i <= steps; i++) {
      final t = reach * i / steps;
      final a = from + (to - from) * t;
      width = _thin + (_thick - _thin) * math.pow(t, 1.6).toDouble();
      outer.add(_onRing(_ringRadius + width / 2, a));
      inner.add(_onRing(_ringRadius - width / 2, a));
    }
    final path = Path()..moveTo(outer.first.dx, outer.first.dy);
    for (final o in outer.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    path.arcToPoint(inner.last, radius: Radius.circular(width / 2));
    for (final o in inner.reversed.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    return path..close();
  }

  /// A four-pointed star with curved sides around [c].
  static Path _star(Offset c, double radius) {
    const k = 0.16;
    final p = [
      Offset(c.dx, c.dy - radius),
      Offset(c.dx + radius, c.dy),
      Offset(c.dx, c.dy + radius),
      Offset(c.dx - radius, c.dy),
    ];
    final path = Path()..moveTo(p[0].dx, p[0].dy);
    for (var i = 0; i < 4; i++) {
      final a = p[i], b = p[(i + 1) % 4];
      path.quadraticBezierTo(c.dx + (a.dx + b.dx - 2 * c.dx) * k, c.dy + (a.dy + b.dy - 2 * c.dy) * k, b.dx, b.dy);
    }
    return path..close();
  }

  static ui.Gradient _upwards(double bottom, double top, List<Color> colors, [List<double>? stops]) =>
      ui.Gradient.linear(Offset(0, bottom), Offset(0, top), colors, stops);

  static Color _alpha(Color c, double a) => c.withValues(alpha: a.clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final view = _view;
    final side = math.min(size.width, size.height);
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2)
      ..scale(side / view.width)
      ..translate(-view.left, -view.top);

    if (frame != OjasMarkFrame.bare) _paintNight(canvas, view);

    final up = rise.clamp(0.0, 1.0);
    // The lotus opens from nearly closed, and its light grows from small.
    final open = 0.35 + 0.65 * up;
    final light = 0.55 + 0.45 * up;
    // The star comes out as the ring reaches it.
    final star = ((up - 0.78) / 0.22).clamp(0.0, 1.0);
    final one = color;
    if (one != null) {
      _paintOneColour(canvas, one, up, open, light, star);
    } else {
      _paintColour(canvas, up, open, light, star, glow.clamp(0.0, 1.0));
    }
    canvas.restore();
  }

  void _paintNight(Canvas canvas, Rect view) {
    final shape = frame == OjasMarkFrame.tile
        ? (Path()..addRRect(RRect.fromRectAndRadius(_tile, const Radius.circular(_tileRadius))))
        : (Path()..addRect(view));
    canvas
      ..drawPath(shape, Paint()..shader = _upwards(_tile.bottom, _tile.top, const [nightBottom, nightTop]))
      // A warm light where the lotus sits, and a faint sheen from the top left.
      ..drawPath(
        shape,
        Paint()
          ..shader = ui.Gradient.radial(
            const Offset(54, 60),
            30,
            [const Color(0xFFFFB547).withValues(alpha: 0.30), const Color(0x00FFB547)],
          ),
      )
      ..drawPath(
        shape,
        Paint()
          ..shader = ui.Gradient.radial(
            const Offset(30, 22),
            58,
            [const Color(0xFFFFFFFF).withValues(alpha: 0.09), const Color(0x00FFFFFF)],
          ),
      );
  }

  void _paintColour(Canvas canvas, double up, double open, double light, double star, double bright) {
    // A fine inner ring.
    canvas.drawCircle(
      _centre,
      _hairRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.42
        ..color = _alpha(const Color(0xFFF5C25B), 0.16 * up),
    );
    if (up > 0) {
      canvas.drawPath(
        _ring(up),
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(28, 80),
            const Offset(62, 24),
            const [goldDeep, gold, goldLight],
            const [0, 0.55, 1],
          ),
      );
    }
    if (star > 0) {
      final c = starCentre;
      canvas
        ..drawCircle(
          c,
          _starGlow,
          Paint()
            ..shader = ui.Gradient.radial(
              c,
              _starGlow,
              [
                _alpha(const Color(0xFFFFE7A6), 0.55 * star * bright),
                _alpha(const Color(0xFFFFD27A), 0.18 * star * bright),
                const Color(0x00FFD27A),
              ],
              const [0, 0.45, 1],
            ),
        )
        ..drawPath(_star(c, _starRadius * (0.6 + 0.4 * star)), Paint()..color = _alpha(starCream, star));
    }

    // The glow of the light, behind the lotus.
    const glowAt = Offset(54, 57.5);
    canvas.drawCircle(
      glowAt,
      17,
      Paint()
        ..shader = ui.Gradient.radial(
          glowAt,
          17,
          [_alpha(const Color(0xFFFFC15A), 0.55 * bright * up), const Color(0x00FFC15A)],
        ),
    );

    for (final side in const [-1.0, 1.0]) {
      final (l, w, lean) = _far;
      canvas.drawPath(
        _petal(l, w, side * lean * open),
        Paint()..shader = _upwards(70, 48, const [Color(0xFF7A4A17), Color(0xFFD59A3E)]),
      );
    }
    for (final side in const [-1.0, 1.0]) {
      final (l, w, lean) = _mid;
      canvas.drawPath(
        _petal(l, w, side * lean * open),
        Paint()..shader = _upwards(70, 42, const [Color(0xFF9E6119), Color(0xFFEDB451)]),
      );
    }
    for (final side in const [-1.0, 1.0]) {
      final (l, w, lean) = _front;
      canvas.drawPath(
        _petal(l, w, side * lean * open),
        Paint()
          ..shader = _upwards(70, 37, const [Color(0xFFC98526), Color(0xFFF6C964), Color(0xFFFFF0C4)], const [0, 0.6, 1]),
      );
    }
    final vein = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final side in const [-1.0, 1.0]) {
      final (fl, _, flean) = _front;
      final (a, b) = _vein(fl, side * flean * open, 0.2, 0.78);
      canvas.drawLine(a, b, vein
        ..strokeWidth = 0.5
        ..color = _alpha(const Color(0xFFFFF6DA), 0.6));
      final (ml, _, mlean) = _mid;
      final (c, d) = _vein(ml, side * mlean * open, 0.22, 0.75);
      canvas.drawLine(c, d, vein
        ..strokeWidth = 0.45
        ..color = _alpha(const Color(0xFFFFE4A8), 0.45));
    }

    // The drop of light, and a soft gleam high on its left, as on a jewel.
    canvas.drawPath(
      _light(light),
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(54, 62.6),
          19.5,
          const [lightHeart, Color(0xFFFFE9A6), Color(0xFFFFB547), lightTip],
          const [0, 0.3, 0.7, 1],
        ),
    );
    if (up > 0) {
      final gleam = Offset(_base.dx - 2.1 * light, _base.dy - (_lightRadius + 3.0) * light);
      canvas
        ..save()
        ..translate(gleam.dx, gleam.dy)
        ..rotate(20 * math.pi / 180)
        ..drawOval(
          Rect.fromCenter(center: Offset.zero, width: 3.4 * light, height: 8.0 * light),
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              4.2 * light,
              [_alpha(const Color(0xFFFFFFFF), 0.7 * up), const Color(0x00FFFFFF)],
            ),
        )
        ..restore();
    }
  }

  void _paintOneColour(Canvas canvas, Color one, double up, double open, double light, double star) {
    final fill = Paint()..color = one;
    if (up > 0) canvas.drawPath(_ring(up), fill);
    if (star > 0) canvas.drawPath(_star(starCentre, _starRadius * (0.6 + 0.4 * star)), Paint()..color = _alpha(one, one.a * star));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeJoin = StrokeJoin.round
      ..color = one;
    for (final (l, w, lean) in const [_far, _mid, _front]) {
      for (final side in const [-1.0, 1.0]) {
        canvas.drawPath(_petal(l, w, side * lean * open), line);
      }
    }
    canvas.drawPath(_light(light), fill);
  }

  @override
  bool shouldRepaint(OjasMarkPainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.color != color ||
      oldDelegate.rise != rise ||
      oldDelegate.glow != glow;
}

/// The alert's status-bar icon (ic_stat_ojas.xml): the mark's lotus filled
/// in and its star, without the ring, so it reads at 24 dp. Drawn in the one
/// [color] across the box.
class OjasGlyphPainter extends CustomPainter {
  const OjasGlyphPainter(this.color);

  final Color color;

  // In the 72-unit square of ic_stat_ojas.xml (the icon grid from 18 to 90).
  static const _base = Offset(54, 73);
  static const _petals = [(20.5, 10.5, 68.0), (25.0, 11.5, 44.0), (29.0, 12.0, 20.0)];

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2)
      ..scale(side / 72)
      ..translate(-18, -18);
    final fill = Paint()..color = color;
    for (final (l, w, lean) in _petals) {
      for (final s in const [-1.0, 1.0]) {
        canvas.drawPath(_petalAt(_base, l, w, s * lean), fill);
      }
    }
    canvas
      ..drawPath(_lightAt(_base, 37, 8), fill)
      ..drawPath(OjasMarkPainter._star(const Offset(77, 33.5), 7), fill)
      ..restore();
  }

  static Path _petalAt(Offset b, double length, double width, double degrees) {
    final w = width / 2;
    final p = [
      b,
      Offset(b.dx + w * 1.15, b.dy - length * 0.105),
      Offset(b.dx + w * 1.05, b.dy - length * 0.576),
      Offset(b.dx, b.dy - length),
      Offset(b.dx - w * 1.05, b.dy - length * 0.576),
      Offset(b.dx - w * 1.15, b.dy - length * 0.105),
    ].map((o) => OjasMarkPainter._turn(o, degrees, b)).toList();
    return Path()
      ..moveTo(p[0].dx, p[0].dy)
      ..cubicTo(p[1].dx, p[1].dy, p[2].dx, p[2].dy, p[3].dx, p[3].dy)
      ..cubicTo(p[4].dx, p[4].dy, p[5].dx, p[5].dy, p[0].dx, p[0].dy)
      ..close();
  }

  static Path _lightAt(Offset b, double length, double r) {
    final cy = b.dy - r, ty = b.dy - length;
    return Path()
      ..moveTo(b.dx, ty)
      ..cubicTo(b.dx + r * 0.35, ty + length * 0.28, b.dx + r * 1.02, cy - r * 1.05, b.dx + r, cy)
      ..arcToPoint(Offset(b.dx - r, cy), radius: Radius.circular(r))
      ..cubicTo(b.dx - r * 1.02, cy - r * 1.05, b.dx - r * 0.35, ty + length * 0.28, b.dx, ty)
      ..close();
  }

  @override
  bool shouldRepaint(OjasGlyphPainter oldDelegate) => oldDelegate.color != color;
}
