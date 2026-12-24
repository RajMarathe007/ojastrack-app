import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

part 'ojas_mark_shapes.dart';

/// OjasTrack's own mark, the picture on its launcher icon: the whole day as
/// a 24-hour dial, noon at the top and midnight at the bottom, in the app's
/// own colours (meals, workout, plan, sleep, water and study, with a sun at
/// midday and a moon at midnight), and an athlete sprinting at its centre,
/// pushing off the night towards the warm part of the day, all on the night
/// blue of the app's sky. The violet glow behind the runner and the warm
/// light on its front edges are ojas, the glow of vigour.
///
/// [size] is the width and height in logical pixels. With [tile], the mark
/// sits on its night-blue tile with rounded corners, as on the home screen;
/// without it, the mark alone fills the square. With [monochrome], it is
/// drawn in the one [color], like the themed icon: the day as one band and
/// the runner as one silhouette.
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

  /// The colour of a [monochrome] mark. Null takes the runner's pearl on the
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
        : color ?? (tile ? OjasMarkPainter.pearl : IconTheme.of(context).color ?? OjasMarkPainter.pearl);
    final mark = CustomPaint(
      size: Size.square(size),
      painter: OjasMarkPainter(frame: tile ? OjasMarkFrame.tile : OjasMarkFrame.bare, color: one),
    );
    final label = semanticLabel;
    return label == null ? mark : Semantics(image: true, label: label, child: mark);
  }
}

/// [OjasMark] coming to life, for the screens that greet you (the lock
/// screen and the welcome page): as the mark first shows, the day lights up
/// round the dial from midnight, the moon and the sun come out, and the
/// runner strides in and catches the light; then its glow breathes slowly.
/// With animations turned off on the phone it is the still mark.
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
            // Steady time: the painter eases each part on its own.
            rise: _rise.value,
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

/// Paints [OjasMark]. Its shapes (ojas_mark_shapes.dart) are the ones the
/// launcher icon's layers in android/app/src/main/res/drawable draw
/// (ic_launcher_background, ic_launcher_foreground, ic_launcher_monochrome
/// and ic_stat_ojas), in the 108 by 108 grid of an Android adaptive icon, so
/// a change to one belongs in the other too. The PNG icons are drawn from
/// this painter by test/app_icon_capture_test.dart.
class OjasMarkPainter extends CustomPainter {
  const OjasMarkPainter({this.frame = OjasMarkFrame.tile, this.color, this.rise = 1, this.glow = 1});

  /// What is drawn behind the mark.
  final OjasMarkFrame frame;

  /// The one colour every shape is drawn in, or null for the mark's own.
  final Color? color;

  /// How far the mark has come together, from 0 to 1 over
  /// [LivingOjasMark.riseFor]: the dial shows, the day lights up clockwise
  /// from midnight with the moon and then the sun, the runner strides in,
  /// and last the runner's warm rim light and glow come on.
  final double rise;

  /// How bright the glow is, from 0 to 1 (full); [LivingOjasMark] lets it
  /// breathe, and the runner's warm rim light and the sun's rays move with it.
  final double glow;

  /// The night blue of Android's start-up screen (ojas_night in
  /// res/values/colors.xml), about the middle of the tile's gradient.
  static const splashNight = Color(0xFF161843);

  /// The runner's pearl, and a one-colour mark on the tile.
  static const pearl = Color(0xFFF1EEFF);

  // The grid is 108 units square. The middle 72 show on a home screen, and
  // launchers never cut into the middle circle of 66.
  static const _centre = Offset(54, 54);
  static const _tile = Rect.fromLTRB(18, 18, 90, 90);
  static const _tileRadius = 16.0;
  static const _safe = 33.0;

  /// The parts of the day, in the order they light up: clockwise from
  /// midnight.
  static const _dayOrder = ['sleep', 'water', 'study', 'meals', 'workout', 'plan'];

  /// The part of the grid the box shows.
  Rect get _view => switch (frame) {
        OjasMarkFrame.bare => Rect.fromCircle(center: _centre, radius: _safe),
        OjasMarkFrame.tile || OjasMarkFrame.square => _tile,
        // The launcher's safe circle of 66 fills the middle 80 %.
        OjasMarkFrame.maskable => Rect.fromCircle(center: _centre, radius: 66 / 0.8 / 2),
      };

  /// How far into the span from [from] to [to] milliseconds of the rise the
  /// mark is: 0 before it, 1 after it.
  double _through(double from, double to) {
    final ms = rise.clamp(0.0, 1.0) * LivingOjasMark.riseFor.inMilliseconds;
    return ((ms - from) / (to - from)).clamp(0.0, 1.0);
  }

  /// Where the breath is: 1 at full glow, 0 at its dimmest.
  double get _breath => ((glow - (1 - LivingOjasMark.breathDepth)) / LivingOjasMark.breathDepth).clamp(0.0, 1.0);

  static final _middles = <String, Offset>{};

  /// The middle of the shapes of the foreground in [part], which it grows
  /// and turns around.
  static Offset _middleOf(String part) => _middles[part] ??= () {
        Rect? box;
        for (final shape in _foreground) {
          if (!shape.groups.contains(part)) continue;
          final b = shape.path.getBounds();
          box = box == null ? b : box.expandToInclude(b);
        }
        return box?.center ?? _centre;
      }();

  @override
  void paint(Canvas canvas, Size size) {
    final view = _view;
    final side = math.min(size.width, size.height);
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2)
      ..scale(side / view.width)
      ..translate(-view.left, -view.top)
      ..clipRect(view);
    if (frame != OjasMarkFrame.bare) _paintNight(canvas, view);
    final one = color;
    if (one != null) {
      _paintOneColour(canvas, one);
    } else {
      _paintColour(canvas);
    }
    canvas.restore();
  }

  void _paintNight(Canvas canvas, Rect view) {
    canvas.save();
    if (frame == OjasMarkFrame.tile) {
      canvas.clipRRect(RRect.fromRectAndRadius(_tile, const Radius.circular(_tileRadius)));
    }
    for (final shape in _background) {
      shape.paint(canvas);
    }
    canvas.restore();
  }

  void _paintColour(Canvas canvas) {
    final breath = _breath;
    final stride = _through(450, 1000);
    final runnerAlpha = Curves.easeOut.transform(stride);
    final runnerShift = -5 * (1 - Curves.easeOutCubic.transform(stride));
    var inRunner = false;
    for (final shape in _foreground) {
      final runner = shape.groups.contains('runner');
      if (inRunner && !runner) {
        canvas.restore();
        inRunner = false;
      }
      if (runner) {
        if (runnerAlpha <= 0) continue;
        if (!inRunner) {
          // The runner fades in as one, so its far limbs and its shadow
          // never show through its body.
          if (runnerAlpha < 1) {
            canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, runnerAlpha));
          } else {
            canvas.save();
          }
          canvas.translate(runnerShift, 0);
          inRunner = true;
        }
      }
      _paintPart(canvas, shape, breath);
    }
    if (inRunner) canvas.restore();
  }

  /// Draws one shape of the foreground as its part stands at this point of
  /// the rise and the breath.
  void _paintPart(Canvas canvas, _Shape shape, double breath) {
    final parts = shape.groups;
    var alpha = 1.0, grow = 1.0, turn = 0.0;
    String? around;
    if (parts.contains('rim')) {
      // The warm light on the runner's front edges comes on after it lands,
      // and brightens and dims with its glow.
      alpha = _through(1000, 1300) * (0.75 + 0.25 * breath);
    } else if (parts.contains('runner')) {
      // Drawn whole; its layer fades and slides it in.
    } else if (parts.contains('glow')) {
      // The ojas glow swells to full as the runner lands, then breathes.
      final swell = _through(1000, 1300);
      alpha = swell * glow.clamp(0.0, 1.0);
      grow = (0.6 + 0.4 * Curves.easeOutCubic.transform(swell)) * (0.94 + 0.06 * breath);
      around = 'glow';
    } else if (parts.contains('day')) {
      final at = math.max(0, _dayOrder.indexWhere(parts.contains));
      final from = 120.0 + 80 * at;
      alpha = Curves.easeOutCubic.transform(_through(from, from + 220));
    } else if (parts.contains('bezel')) {
      // The ring's shading, its rim light and the cuts between the parts
      // come in as the last parts of the day light up.
      alpha = Curves.easeOut.transform(_through(560, 860));
    } else if (parts.contains('moon') || parts.contains('sun')) {
      // Each pops in as its part of the day lights up; the sun's rays turn
      // a little with the breath.
      final sun = parts.contains('sun');
      final from = sun ? 390.0 : 150.0;
      final pop = _through(from, from + 200);
      alpha = Curves.easeOut.transform(pop);
      grow = 0.6 + 0.4 * Curves.easeOutBack.transform(pop);
      if (sun) turn = (1 - breath) * 6 * math.pi / 180;
      around = sun ? 'sun' : 'moon';
    } else {
      // The ring's shadow, the dial face and its hour marks come first.
      alpha = Curves.easeOut.transform(_through(0, 150));
    }
    if (alpha <= 0) return;
    if (around == null || (grow == 1 && turn == 0)) {
      shape.paint(canvas, alpha: alpha);
      return;
    }
    final c = _middleOf(around);
    canvas
      ..save()
      ..translate(c.dx, c.dy)
      ..rotate(turn)
      ..scale(grow)
      ..translate(-c.dx, -c.dy);
    shape.paint(canvas, alpha: alpha);
    canvas.restore();
  }

  void _paintOneColour(Canvas canvas, Color one) {
    final alpha = Curves.easeOut.transform(_through(0, 600));
    if (alpha <= 0) return;
    if (alpha < 1) canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
    for (final shape in _oneColour) {
      shape.paint(canvas, one: one);
    }
    if (alpha < 1) canvas.restore();
  }

  @override
  bool shouldRepaint(OjasMarkPainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.color != color ||
      oldDelegate.rise != rise ||
      oldDelegate.glow != glow;
}

/// The alert's status-bar icon (ic_stat_ojas.xml): the mark's runner in
/// bold limbs, leaving an open dial through its gap, so it reads at 24 dp.
/// Drawn in the one [color] across the box.
class OjasGlyphPainter extends CustomPainter {
  const OjasGlyphPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2)
      // The glyph is drawn in a 24-unit square.
      ..scale(side / 24);
    for (final shape in _glyph) {
      shape.paint(canvas, one: color);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(OjasGlyphPainter oldDelegate) => oldDelegate.color != color;
}

/// One shape of the mark, in the 108-unit grid of an Android adaptive icon
/// (the glyph's in its 24-unit square).
class _Shape {
  const _Shape({this.groups = const [], required this.d, required this.fill});

  /// The named parts it belongs to, which say how it moves.
  final List<String> groups;

  /// Path data: 0 x y moves to a point, 1 x y draws a line, 2 x1 y1 x2 y2 x y
  /// draws a cubic curve, and 3 closes the shape.
  final List<double> d;

  final _Ink fill;

  static final _paths = Expando<Path>('OjasMark paths');

  /// The shape as a path, built once.
  Path get path => _paths[this] ??= _build();

  Path _build() {
    final p = Path();
    for (var i = 0; i < d.length;) {
      switch (d[i].toInt()) {
        case 0:
          p.moveTo(d[i + 1], d[i + 2]);
          i += 3;
        case 1:
          p.lineTo(d[i + 1], d[i + 2]);
          i += 3;
        case 2:
          p.cubicTo(d[i + 1], d[i + 2], d[i + 3], d[i + 4], d[i + 5], d[i + 6]);
          i += 7;
        default:
          p.close();
          i += 1;
      }
    }
    return p;
  }

  /// Draws the shape at [alpha] of its own transparency; with [one], in
  /// that one colour.
  void paint(Canvas canvas, {double alpha = 1, Color? one}) {
    if (alpha > 0) canvas.drawPath(path, fill.paint(alpha, one));
  }
}

/// How a shape is filled: one colour or a gradient, each colour carrying its
/// own transparency.
sealed class _Ink {
  const _Ink();

  /// The paint at [alpha] of its own transparency; with [one], every colour
  /// becomes [one] and keeps only its transparency, like a themed icon.
  Paint paint(double alpha, Color? one);

  static Color _tone(Color c, double alpha, Color? one) =>
      (one ?? c).withValues(alpha: (c.a * alpha * (one?.a ?? 1)).clamp(0.0, 1.0));
}

class _Solid extends _Ink {
  const _Solid(this.color);

  final Color color;

  @override
  Paint paint(double alpha, Color? one) => Paint()..color = _Ink._tone(color, alpha, one);
}

class _Linear extends _Ink {
  const _Linear(this.from, this.to, this.colors, this.stops);

  final Offset from;
  final Offset to;
  final List<Color> colors;
  final List<double> stops;

  @override
  Paint paint(double alpha, Color? one) =>
      Paint()..shader = ui.Gradient.linear(from, to, [for (final c in colors) _Ink._tone(c, alpha, one)], stops);
}

class _Radial extends _Ink {
  const _Radial(this.centre, this.radius, this.colors, this.stops);

  final Offset centre;
  final double radius;
  final List<Color> colors;
  final List<double> stops;

  @override
  Paint paint(double alpha, Color? one) =>
      Paint()..shader = ui.Gradient.radial(centre, radius, [for (final c in colors) _Ink._tone(c, alpha, one)], stops);
}
