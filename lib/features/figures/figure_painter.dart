import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../domain/exercise_motion.dart';
import 'figure_rig.dart';

/// The colours a figure and its equipment are drawn in.
@immutable
class FigureStyle {
  const FigureStyle({
    required this.body,
    required this.highlight,
    required this.surface,
    required this.shadow,
    required this.metal,
    required this.iron,
    required this.pad,
    required this.frame,
    required this.mat,
    required this.water,
  });

  /// The app's look: the figure in the ink colour, working parts in
  /// [highlight] (the workout colour unless given).
  factory FigureStyle.of(BuildContext context, {Color? color, Color? highlight}) {
    final k = context.k;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = Color.alphaBlend(k.glassFill, k.gradient[1]);
    final body = color ?? (dark ? Color.lerp(k.ink, surface, 0.08)! : Color.lerp(k.ink, surface, 0.12)!);
    return FigureStyle(
      body: body,
      highlight: highlight ?? KColors.workout,
      surface: surface,
      shadow: dark ? Colors.black : k.ink,
      metal: Color.lerp(k.inkMuted, surface, dark ? 0.1 : 0.05)!,
      iron: Color.lerp(k.ink, surface, dark ? 0.55 : 0.38)!,
      pad: Color.lerp(k.ink, surface, dark ? 0.7 : 0.62)!,
      frame: Color.lerp(k.inkMuted, surface, dark ? 0.55 : 0.6)!,
      mat: Color.lerp(KColors.study, surface, dark ? 0.55 : 0.62)!,
      water: KColors.water,
    );
  }

  /// The figure; [highlight] for the working limbs; [surface] for what it is
  /// drawn on (outlines are cut in it); [shadow] for the ground shadow.
  final Color body, highlight, surface, shadow;

  /// Equipment: bars and handles, weights, pads, frames, mats and water.
  final Color metal, iron, pad, frame, mat, water;

  /// The colour equipment of tone [t] is drawn in.
  Color tone(Tone t) => switch (t) {
        Tone.metal => metal,
        Tone.iron => iron,
        Tone.pad => pad,
        Tone.frame => frame,
        Tone.mat => mat,
      };

  @override
  bool operator ==(Object other) =>
      other is FigureStyle &&
      other.body == body &&
      other.highlight == highlight &&
      other.surface == surface &&
      other.shadow == shadow &&
      other.metal == metal &&
      other.iron == iron &&
      other.pad == pad &&
      other.frame == frame &&
      other.mat == mat;

  @override
  int get hashCode => Object.hash(body, highlight, surface, shadow, metal, iron, pad, frame, mat);
}

/// The rig for a motion, made once and kept.
FigureRig rigFor(Motion motion) => _rigs[motion] ??= FigureRig(motion);
final _rigs = Expando<FigureRig>();

/// How a figure is framed.
enum FigureFit {
  /// The whole motion and its equipment fit, so an animated figure never
  /// moves out of frame.
  motion,

  /// Close round the figure at its still moment, for small tiles; large
  /// equipment may run off the edges.
  still,
}

/// Draws a figure at one moment of its motion.
class FigurePainter extends CustomPainter {
  /// Animated by [clock] (0 to 1 over one cycle), or still at [seconds].
  FigurePainter({
    required this.rig,
    required this.style,
    this.clock,
    this.seconds = 0,
    this.padding = 0.08,
    this.fit = FigureFit.motion,
  }) : super(repaint: clock);

  final FigureRig rig;
  final FigureStyle style;
  final Animation<double>? clock;
  final double seconds;

  /// Space kept around the figure, as a share of the smaller side.
  final double padding;
  final FigureFit fit;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock == null ? seconds : clock!.value * rig.motion.duration;
    paintFigure(canvas, Offset.zero & size, rig, t, style, padding: padding, fit: fit);
  }

  @override
  bool shouldRepaint(FigurePainter old) =>
      old.rig != rig ||
      old.style != style ||
      old.clock != clock ||
      old.seconds != seconds ||
      old.padding != padding ||
      old.fit != fit;
}

/// Draws [rig]'s figure at [seconds] into [rect], framed by [fit].
void paintFigure(
  Canvas canvas,
  Rect rect,
  FigureRig rig,
  double seconds,
  FigureStyle style, {
  double padding = 0.08,
  FigureFit fit = FigureFit.motion,
}) {
  final bounds = fit == FigureFit.motion ? motionBounds(rig) : stillBounds(rig);
  final pad = math.min(rect.width, rect.height) * padding;
  final k = math.min((rect.width - 2 * pad) / bounds.width, (rect.height - 2 * pad) / bounds.height);
  if (!(k > 0) || !k.isFinite) return;
  final ox = rect.left + (rect.width - bounds.width * k) / 2 - bounds.left * k;
  final oy = rect.top + (rect.height - bounds.height * k) / 2 + bounds.bottom * k;
  final scene = _Scene(rig.motion, rig.at(seconds), _Camera(rig.motion.view.yaw), k, ox, oy, style);
  scene.paint(canvas, rect);
}

/// The space a motion's figure and equipment take up over a whole cycle,
/// in the camera's units (y up).
Rect motionBounds(FigureRig rig) => _bounds[rig.motion] ??= _measure(rig);
final _bounds = Expando<Rect>();

/// The space the figure and what it holds take up at the still moment.
Rect stillBounds(FigureRig rig) => _stillBounds[rig.motion] ??= _measureStill(rig);
final _stillBounds = Expando<Rect>();

const _plain = FigureStyle(
  body: Colors.black,
  highlight: Colors.black,
  surface: Colors.white,
  shadow: Colors.black,
  metal: Colors.black,
  iron: Colors.black,
  pad: Colors.black,
  frame: Colors.black,
  mat: Colors.black,
  water: Colors.black,
);

Rect _measureStill(FigureRig rig) {
  final scene = _Scene(rig.motion, rig.still(), _Camera(rig.motion.view.yaw), 1, 0, 0, _plain);
  Rect? all;
  for (final part in scene.build()) {
    if (part.figure) all = all == null ? part.path.getBounds() : all.expandToInclude(part.path.getBounds());
  }
  final r = all ?? const Rect.fromLTWH(-50, -100, 100, 100);
  return Rect.fromLTRB(r.left, -r.bottom, r.right, -r.top);
}

Rect _measure(FigureRig rig) {
  const style = _plain;
  Rect? all;
  const n = 24;
  final d = rig.motion.duration;
  for (var i = 0; i < n; i++) {
    final scene = _Scene(rig.motion, rig.at(d * i / n), _Camera(rig.motion.view.yaw), 1, 0, 0, style);
    for (final part in scene.build()) {
      if (part.measure) all = all == null ? part.path.getBounds() : all.expandToInclude(part.path.getBounds());
    }
    final shadow = scene.shadowRect();
    if (shadow != null) all = all?.expandToInclude(shadow) ?? shadow;
  }
  // The scene is built with y down; flip back to y up.
  final r = all ?? const Rect.fromLTWH(-50, -100, 100, 100);
  return Rect.fromLTRB(r.left, -r.bottom, r.right, -r.top);
}

/// Orthographic camera: turns the scene by the view's yaw and looks down a
/// little, so floors and benches show their tops.
class _Camera {
  _Camera(double yawDeg, {double pitchDeg = 9})
      : _cy = math.cos(yawDeg * math.pi / 180),
        _sy = math.sin(yawDeg * math.pi / 180),
        _cp = math.cos(pitchDeg * math.pi / 180),
        _sp = math.sin(pitchDeg * math.pi / 180);

  final double _cy, _sy, _cp, _sp;

  /// Camera x, camera y (up) and depth (toward the viewer).
  (double, double, double) project(V3 p) {
    final x = p.x * _cy + p.z * _sy;
    final z = -p.x * _sy + p.z * _cy;
    return (x, p.y * _cp - z * _sp, p.y * _sp + z * _cp);
  }

  /// How much a direction points at the viewer (1) or away (-1).
  double facing(V3 dir) => project(dir).$3;
}

/// A shape to draw, in back-to-front order by [depth].
class _Part {
  _Part(
    this.path,
    this.depth,
    this.paint, {
    this.gap = true,
    this.extra,
    this.measure = true,
    this.outline = 0,
    this.draw = true,
  });

  final Path path;
  final double depth;
  final Paint paint;
  final bool gap;

  /// Counts toward the space the motion needs (water does not).
  final bool measure;

  /// Drawn at all: false for a shape that only marks space taken up.
  final bool draw;

  /// Part of the figure or something it holds, for framing a still.
  bool figure = false;

  /// Extra width round the outline, for shapes stroked to round their corners.
  final double outline;

  /// Drawn after the fill (a glow on working muscles, a plate's hub).
  final void Function(Canvas canvas)? extra;
}

/// One moment of a figure turned into shapes on the screen.
class _Scene {
  _Scene(this.motion, this.body, this.cam, this.k, this.ox, this.oy, this.style);

  final Motion motion;
  final FigureBody body;
  final _Camera cam;
  final double k, ox, oy;
  final FigureStyle style;

  late final double _bodyDepth = cam.project(body.pelvis).$3;

  /// Screen position and depth of a point.
  (Offset, double) _p(V3 v) {
    final (x, y, d) = cam.project(v);
    return (Offset(ox + x * k, oy - y * k), d);
  }

  Offset _o(V3 v) => _p(v).$1;
  double _d(V3 v) => _p(v).$2;

  bool _works(Work w) => motion.work.contains(w);

  /// The body colour, pushed back toward the surface for far limbs.
  Color _bodyColor(double depth, {bool work = false}) {
    final base = work ? style.highlight : style.body;
    final far = ((_bodyDepth - depth - 3) / 8).clamp(0.0, 1.0);
    return far == 0 ? base : Color.lerp(base, style.surface, 0.3 * far)!;
  }

  // ---- Shapes ----

  /// A tapered capsule round two circles.
  Path _capsule(Offset a, double ra, Offset b, double rb) {
    final v = b - a;
    final dist = v.distance;
    if (dist < (ra - rb).abs() + 0.01) {
      return Path()..addOval(Rect.fromCircle(center: ra >= rb ? a : b, radius: math.max(ra, rb)));
    }
    final theta = math.atan2(v.dy, v.dx);
    final alpha = math.acos(((ra - rb) / dist).clamp(-1.0, 1.0));
    Offset at(Offset c, double r, double ang) => c + Offset(math.cos(ang), math.sin(ang)) * r;
    return Path()
      ..moveTo(at(a, ra, theta + alpha).dx, at(a, ra, theta + alpha).dy)
      ..lineTo(at(b, rb, theta + alpha).dx, at(b, rb, theta + alpha).dy)
      ..arcTo(Rect.fromCircle(center: b, radius: rb), theta + alpha, -2 * alpha, false)
      ..lineTo(at(a, ra, theta - alpha).dx, at(a, ra, theta - alpha).dy)
      ..arcTo(Rect.fromCircle(center: a, radius: ra), theta - alpha, -(2 * math.pi - 2 * alpha), false)
      ..close();
  }

  /// The smooth outline round several circles (a convex hull).
  Path _hull(List<(Offset, double)> circles, {int n = 32}) {
    final pts = <Offset>[
      for (final (c, r) in circles)
        for (var i = 0; i < n; i++) c + Offset(math.cos(2 * math.pi * i / n), math.sin(2 * math.pi * i / n)) * r,
    ];
    return Path()..addPolygon(_convex(pts), true);
  }

  /// A soft light across a capsule, lit from the top left.
  Paint _shadeCapsule(Offset a, Offset b, double r, Color c) {
    final v = b - a;
    var n = v.distance < 1e-6 ? const Offset(0, -1) : Offset(-v.dy, v.dx) / v.distance;
    if (n.dx * -0.55 + n.dy * -0.83 < 0) n = -n;
    final mid = (a + b) / 2;
    return Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        mid + n * r,
        mid - n * r,
        [_lighten(c, 0.16), c, _darken(c, 0.14)],
        const [0, 0.45, 1],
      );
  }

  /// A rounded light for round parts (head, chest, hips).
  Paint _shadeRound(Rect box, Color c) => Paint()
    ..isAntiAlias = true
    ..shader = ui.Gradient.radial(
      Offset(box.left + box.width * 0.36, box.top + box.height * 0.3),
      math.max(box.width, box.height) * 0.85,
      [_lighten(c, 0.15), c, _darken(c, 0.12)],
      const [0, 0.5, 1],
    );

  /// A limb's capsule from [a] to [b]. With [cap], the end at [a] glows in
  /// the highlight colour: the shoulder's cap (the deltoid) on an upper arm,
  /// so a working shoulder shows from every side and moves with the arm.
  _Part _limbPart(V3 a, double ra, V3 b, double rb, {required bool work, double bias = 0, bool cap = false}) {
    final (pa, da) = _p(a);
    final (pb, db) = _p(b);
    final depth = (da + db) / 2 + bias;
    final color = _bodyColor(depth, work: work);
    final path = _capsule(pa, ra * k, pb, rb * k);
    final glow = cap ? _bodyColor(depth, work: true) : null;
    return _Part(
      path,
      depth,
      _shadeCapsule(pa, pb, math.max(ra, rb) * k, color),
      extra: glow == null
          ? null
          : (canvas) {
              final c = Offset.lerp(pa, pb, 0.14)!;
              final r = 8.5 * k;
              canvas.save();
              canvas.clipPath(path);
              canvas.drawCircle(
                c,
                r,
                Paint()
                  ..shader = ui.Gradient.radial(c, r, [glow, glow, glow.withValues(alpha: 0)], const [0, 0.5, 1]),
              );
              canvas.restore();
            },
    );
  }

  List<_Part> build() {
    final parts = <_Part>[];
    final b = body;

    // Torso: chest and hips as two rounded shapes, so the back can curl.
    final chest = b.chest, lumbar = b.lumbar, hips = b.hips;
    V3 inChest(double x, double y, double z) => b.waist + chest.apply(V3(x, y, z));
    final (sl, sr) = b.shoulders;
    final chestCircles = <(V3, double)>[
      (inChest(0.3, 0.6, 0), 6.0),
      (inChest(1.3, 12.0, 0), 7.0),
      (inChest(-1.2, 13.6, 0), 6.6),
      (inChest(0.2, 7.5, 4.4), 5.9),
      (inChest(0.2, 7.5, -4.4), 5.9),
      (sl, 4.4),
      (sr, 4.4),
    ];
    final hipCircles = <(V3, double)>[
      (b.waist + lumbar.apply(const V3(0.3, 0, 0)), 6.0),
      (b.pelvis + lumbar.apply(const V3(0.8, 5, 0)), 6.1),
      (b.pelvis + hips.apply(const V3(-0.3, -0.4, 0)), 6.5),
      (b.pelvis + hips.apply(const V3(-2.6, -2.6, 0)), 5.6),
      (b.pelvis + hips.apply(const V3(0, -Bones.hipDrop, Bones.hipHalf)), 5.3),
      (b.pelvis + hips.apply(const V3(0, -Bones.hipDrop, -Bones.hipHalf)), 5.3),
    ];
    parts.add(_round(hipCircles, bias: -0.2, glows: [
      if (_works(Work.core)) (b.pelvis + lumbar.apply(const V3(5.5, 6, 0)), 7.0),
      if (_works(Work.hips)) (b.pelvis + hips.apply(const V3(-6.5, -3.5, 0)), 7.5),
      if (_works(Work.lowerBack)) (b.pelvis + lumbar.apply(const V3(-6.0, 7.5, 0)), 6.5),
    ]));
    parts.add(_round(chestCircles, glows: [
      if (_works(Work.chest)) (inChest(6.5, 11.5, 0), 7.5),
      if (_works(Work.back)) (inChest(-6.0, 9.5, 0), 9.0),
      // One soft band across the base of the neck, from shoulder to shoulder.
      if (_works(Work.traps)) (inChest(-2.0, 16.5, 0), 8.0),
    ]));

    // Neck and head.
    final headBase = b.head - b.headFrame.u * (Bones.head * 0.75);
    parts.add(_limbPart(b.neck, 2.8, headBase, 2.6, work: false, bias: -0.05));
    parts.add(_headPart());

    // Arms and legs.
    for (final (limb, isArm) in [(b.armL, true), (b.armR, true), (b.legL, false), (b.legR, false)]) {
      if (isArm) {
        final upper = _works(Work.upperArms);
        parts.add(_limbPart(limb.root, 3.15, limb.mid, 2.5,
            work: upper, bias: 0.01, cap: _works(Work.shoulders) && !upper));
        parts.add(_limbPart(limb.mid, 2.4, limb.end, 1.9, work: _works(Work.forearms), bias: 0.02));
        parts.add(limb.flat
            ? _limbPart(limb.end, 1.75, limb.tip, 1.55, work: false, bias: 0.03)
            : _limbPart(limb.end, 1.85, limb.tip, 2.35, work: false, bias: 0.03));
      } else {
        parts.add(_limbPart(limb.root, 4.8, limb.mid, 3.4, work: _works(Work.thighs), bias: 0.01));
        parts.add(_limbPart(limb.mid, 3.3, limb.end, 2.1, work: _works(Work.calves), bias: 0.02));
        parts.add(_limbPart(limb.heel, Bones.heel, limb.tip, Bones.toe, work: false, bias: 0.03));
      }
    }

    for (final part in parts) {
      part.figure = true;
    }
    for (final prop in motion.props) {
      final before = parts.length;
      _prop(prop, parts);
      if (prop is Barbell || prop is Dumbbells || prop is HeldDumbbell || prop is Kettlebell || prop is Ball) {
        for (final part in parts.skip(before)) {
          part.figure = true;
        }
      }
    }
    return parts;
  }

  /// A rounded body part, with soft glows over working muscles.
  _Part _round(List<(V3, double)> circles, {double bias = 0, List<(V3, double)> glows = const []}) {
    final pts = [for (final (c, r) in circles) (_o(c), r * k)];
    final path = _hull(pts);
    var depth = 0.0;
    for (final (c, _) in circles.take(3)) {
      depth += _d(c);
    }
    depth = depth / 3 + bias;
    final color = _bodyColor(depth);
    final box = path.getBounds();
    final glowPts = [for (final (c, r) in glows) (_o(c), r * k)];
    return _Part(
      path,
      depth,
      _shadeRound(box, color),
      extra: glowPts.isEmpty
          ? null
          : (canvas) {
              canvas.save();
              canvas.clipPath(path);
              for (final (c, r) in glowPts) {
                canvas.drawCircle(
                  c,
                  r,
                  Paint()
                    ..shader = ui.Gradient.radial(c, r, [
                      style.highlight,
                      style.highlight,
                      style.highlight.withValues(alpha: 0),
                    ], const [0, 0.55, 1]),
                );
              }
              canvas.restore();
            },
    );
  }

  _Part _headPart() {
    final b = body;
    final (c, depth) = _p(b.head);
    final r = Bones.head * k;
    final path = Path()..addOval(Rect.fromCircle(center: c, radius: r));
    final color = _bodyColor(depth);
    // Hair over the back and top of the head shows which way it faces.
    final hair = _o(b.head - b.headFrame.f * (Bones.head * 0.5) + b.headFrame.u * (Bones.head * 0.42));
    return _Part(path, depth + 0.4, _shadeRound(path.getBounds(), color), extra: (canvas) {
      canvas.save();
      canvas.clipPath(path);
      canvas.drawCircle(hair, r * 0.98, Paint()..color = _darken(color, 0.22));
      canvas.restore();
    });
  }

  // ---- Equipment ----

  V3 _anchor(Anchor on) => switch (on) {
        Anchor.hands => body.hands,
        Anchor.feet => body.feet,
        Anchor.hips => body.pelvis,
        Anchor.chest => body.neck,
        Anchor.leftHand => body.armL.tip,
        Anchor.rightHand => body.armR.tip,
        Anchor.leftFoot => body.legL.end,
        Anchor.rightFoot => body.legR.end,
        Anchor.world => V3.zero,
      };

  void _prop(Prop prop, List<_Part> parts) {
    switch (prop) {
      case Block():
        final o = _anchor(prop.on);
        parts.add(_block(o + prop.a, o + prop.b, prop.wide, prop.thick, prop.z, style.tone(prop.tone)));
      case Rod():
        parts.add(_rod(_anchor(prop.on) + prop.a, _anchor(prop.onB ?? prop.on) + prop.b, prop.r, style.tone(prop.tone)));
      case Wheel():
        final o = _anchor(prop.on);
        parts.add(prop.ring
            ? _ring(o + prop.at, prop.axis, prop.r, style.tone(prop.tone))
            : _disc(o + prop.at, prop.axis, prop.r, prop.thick, style.tone(prop.tone)));
      case Barbell():
        _barbell(prop, parts);
      case Dumbbells():
        final chest = body.chest;
        for (final arm in [if (prop.left) body.armL, if (prop.right) body.armR]) {
          final along = (arm.tip - arm.end).unit;
          final axis = prop.neutral ? _square(along, chest.f, chest.u) : _square(along, chest.r, chest.f);
          _dumbbell(arm.tip, axis, parts);
        }
      case HeldDumbbell():
        final along = ((body.armL.tip - body.armL.end) + (body.armR.tip - body.armR.end)).unit;
        final axis = prop.upright ? const V3(0, 1) : along;
        _dumbbell(body.hands + axis * 3.4, axis, parts, big: true);
      case Kettlebell():
        final along = ((body.armL.tip - body.armL.end) + (body.armR.tip - body.armR.end)).unit;
        final dir = along.length < 0.5 ? const V3(0, -1) : along;
        final bell = body.hands + dir * 7.2;
        final (pb, db) = _p(bell);
        final ring = _p(body.hands + dir * 2.2);
        parts.add(_Part(
          Path()..addOval(Rect.fromCircle(center: ring.$1, radius: 3.1 * k)),
          db + 0.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3 * k
            ..color = style.iron,
          gap: false,
        ));
        final path = Path()..addOval(Rect.fromCircle(center: pb, radius: 5.4 * k));
        parts.add(_Part(path, db + 0.6, _shadeRound(path.getBounds(), style.iron)));
      case Cable():
        _cable(prop, parts);
      case JumpRope():
        _rope(parts);
      case Ball():
        final (c, depth) = _p(body.hands);
        final path = Path()..addOval(Rect.fromCircle(center: c, radius: prop.r * k));
        parts.add(_Part(path, depth + 0.05, _shadeRound(path.getBounds(), style.iron)));
      case ShinRoller():
        _shinRoller(prop, parts);
      case Band():
        final from = body.hands;
        final to = prop.underFoot ? body.legR.tip - const V3(4, 1) : prop.anchor ?? V3.zero;
        final (pa, da) = _p(from);
        final (pt, dt) = _p(to);
        parts.add(_Part(
          Path()
            ..moveTo(pa.dx, pa.dy)
            ..lineTo(pt.dx, pt.dy),
          math.max(da, dt) + 0.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 1.6 * k
            ..color = Color.lerp(style.highlight, style.surface, 0.25)!,
          gap: false,
        ));
      case Crank():
        // The crank turns once a cycle, the right pedal starting forward.
        final a = -2 * math.pi * body.phase;
        parts.add(_disc(V3(prop.at.x, prop.at.y, 3), const V3(0, 0, 1), 5.0, 1.2, style.iron));
        for (final (ang, z) in [(a, 6.0), (a + math.pi, -6.0)]) {
          final pedal = V3(prop.at.x + prop.r * math.cos(ang), prop.at.y + prop.r * math.sin(ang), z);
          parts.add(_rod(V3(prop.at.x, prop.at.y, z * 0.7), pedal, 0.9, style.metal));
          parts.add(_rod(pedal - const V3(0, 0, 2.5), pedal + const V3(0, 0, 2.5), 1.0, style.metal));
        }
      case Steps():
        _steps(prop, parts);
      case Water():
        _water(prop, parts);
    }
  }

  /// A direction square to [along]: [want] unless that runs along it, then
  /// [fallback].
  V3 _square(V3 along, V3 want, V3 fallback) {
    var v = want - along * want.dot(along);
    if (v.length < 0.3) v = fallback - along * fallback.dot(along);
    return v.length < 1e-6 ? const V3(0, 0, 1) : v.unit;
  }

  void _shinRoller(ShinRoller roller, List<_Part> parts) {
    final l = body.legL, r = body.legR;
    final ankle = (l.end + r.end) * 0.5;
    final shin = ((l.end - l.mid) + (r.end - r.mid)).unit;
    final toes = ((l.tip - l.heel) + (r.tip - r.heel)).unit;
    var n = toes - shin * toes.dot(shin);
    n = n.length < 1e-6 ? const V3(0, 1) : n.unit;
    if (!roller.front) n = -n;
    final c = ankle - shin * 4 + n * (roller.r + 2.3);
    final centre = V3(c.x, c.y, 0);
    parts.add(_disc(centre, const V3(0, 0, 1), roller.r, 22, style.pad));
    final pivot = roller.pivot;
    if (pivot != null) {
      parts.add(_rod(V3(pivot.x, pivot.y, 13), V3(c.x, c.y, 13), 1.3, style.frame));
      parts.add(_disc(V3(pivot.x, pivot.y, 13.5), const V3(0, 0, 1), 2.4, 1.2, style.frame));
    }
  }

  _Part _rod(V3 a, V3 b, double r, Color c, {double bias = 0, bool gap = true}) {
    final (pa, da) = _p(a);
    final (pb, db) = _p(b);
    return _Part(_capsule(pa, r * k, pb, r * k), (da + db) / 2 + bias, _shadeCapsule(pa, pb, r * k, c), gap: gap);
  }

  /// A rounded block: its outline, then a lighter top where it faces up.
  _Part _block(V3 a, V3 b, double wide, double thick, double z, Color c) {
    final axis = V3(b.x - a.x, b.y - a.y).unit;
    final n = V3(-axis.y, axis.x);
    const round = 1.2;
    final w = math.max(0.1, wide / 2 - round), t = math.max(0.1, thick / 2 - round);
    final a2 = a + axis * round, b2 = b - axis * round;
    final corners = <V3>[
      for (final e in [a2, b2])
        for (final sn in [-1.0, 1.0])
          for (final sz in [-1.0, 1.0]) e + n * (t * sn) + V3(0, 0, z + w * sz),
    ];
    final pts = [for (final c in corners) _o(c)];
    final outline = Path()..addPolygon(_convex(pts), true);
    final top = <Offset>[
      _o(a2 + n * t + V3(0, 0, z - w)),
      _o(b2 + n * t + V3(0, 0, z - w)),
      _o(b2 + n * t + V3(0, 0, z + w)),
      _o(a2 + n * t + V3(0, 0, z + w)),
    ];
    final facesUp = cam.facing(n) > 0.02;
    final depth = _d((a + b) * 0.5 + V3(0, 0, z)) - 4;
    final stroke = round * 2 * k;
    return _Part(
      outline,
      depth,
      Paint()..color = _darken(c, 0.05),
      extra: (canvas) {
        canvas.drawPath(
          outline,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = stroke
            ..color = _darken(c, 0.05),
        );
        if (facesUp) {
          final face = Path()..addPolygon(top, true);
          canvas.drawPath(face, Paint()..color = _lighten(c, 0.1));
          canvas.drawPath(
            face,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = stroke
              ..color = _lighten(c, 0.1),
          );
        }
      },
      outline: stroke,
    );
  }

  /// A disc with some thickness, its face toward [axis].
  _Part _disc(V3 at, V3 axis, double r, double thick, Color c, {double bias = 0}) {
    final n = axis.unit;
    var e1 = n.cross(const V3(0, 1)).unit;
    if (e1.length < 0.5) e1 = n.cross(const V3(1, 0)).unit;
    final e2 = n.cross(e1).unit;
    final front = cam.facing(n) >= 0 ? at + n * (thick / 2) : at - n * (thick / 2);
    final backFace = cam.facing(n) >= 0 ? at - n * (thick / 2) : at + n * (thick / 2);
    const steps = 36;
    List<Offset> ring(V3 centre, double rr) => [
          for (var i = 0; i < steps; i++)
            _o(centre + (e1 * math.cos(2 * math.pi * i / steps) + e2 * math.sin(2 * math.pi * i / steps)) * rr),
        ];
    final rim = Path()..addPolygon(_convex([...ring(front, r), ...ring(backFace, r)]), true);
    final face = Path()..addPolygon(ring(front, r), true);
    final hub = Path()..addPolygon(ring(front, r * 0.32), true);
    final depth = _d(at) + bias;
    return _Part(rim, depth, Paint()..color = _darken(c, 0.1), extra: (canvas) {
      canvas.drawPath(face, _shadeRound(face.getBounds(), c));
      canvas.drawPath(hub, Paint()..color = _darken(c, 0.18));
    });
  }

  /// A thin wheel rim with a hub and spokes, behind the figure.
  _Part _ring(V3 at, V3 axis, double r, Color c) {
    final n = axis.unit;
    var e1 = n.cross(const V3(0, 1)).unit;
    if (e1.length < 0.5) e1 = n.cross(const V3(1, 0)).unit;
    final e2 = n.cross(e1).unit;
    const steps = 48;
    final rim = Path()
      ..addPolygon([
        for (var i = 0; i < steps; i++)
          _o(at + (e1 * math.cos(2 * math.pi * i / steps) + e2 * math.sin(2 * math.pi * i / steps)) * r),
      ], true);
    final spin = body.phase * 2 * math.pi;
    final spokes = Path();
    final hub = _o(at);
    for (var i = 0; i < 3; i++) {
      final a = spin + i * 2 * math.pi / 3;
      final p = _o(at + (e1 * math.cos(a) + e2 * math.sin(a)) * (r - 1));
      spokes
        ..moveTo(hub.dx, hub.dy)
        ..lineTo(p.dx, p.dy);
    }
    return _Part(
      rim,
      _d(at) - 6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8 * k
        ..color = c,
      gap: false,
      extra: (canvas) {
        canvas.drawPath(
          spokes,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.5 * k
            ..color = c.withValues(alpha: 0.7),
        );
        canvas.drawCircle(hub, 1.6 * k, Paint()..color = c);
      },
    );
  }

  void _barbell(Barbell bar, List<_Part> parts) {
    final l = body.armL.tip, r = body.armR.tip;
    var axis = (r - l).unit;
    if (axis.length < 0.5) axis = body.hips.r;
    final mid = (l + r) * 0.5;
    final endOn = cam.facing(axis).abs() > 0.75;
    final handsDepth = math.min(_d(l), _d(r));
    if (bar.plate > 0) {
      for (final s in [-1.0, 1.0]) {
        final at = mid + axis * (s * (bar.half - 7));
        if (endOn) {
          // Seen end on, a solid near plate would hide the lifter, and the
          // far one peeking out round it only doubles the outline: just the
          // near plate shows, as a ring the lifter shows through.
          if (cam.facing(axis * s) > 0) parts.add(_plateRing(at, axis, bar.plate));
          continue;
        }
        parts.add(_disc(at, axis, bar.plate, 3.6, style.iron));
        parts.add(_disc(mid + axis * (s * (bar.half - 11)), axis, bar.plate * 0.72, 2.4, style.iron));
      }
    }
    if (endOn) {
      final (p, _) = _p(mid);
      final path = Path()..addOval(Rect.fromCircle(center: p, radius: 1.5 * k));
      parts.add(_Part(path, handsDepth + 0.01, Paint()..color = style.metal, gap: true));
    } else {
      parts.add(_rod(mid - axis * bar.half, mid + axis * bar.half, 0.9, style.metal));
      for (final s in [-1.0, 1.0]) {
        parts.add(_rod(mid + axis * (s * (bar.half - 14)), mid + axis * (s * (bar.half - 12.5)), 1.6, style.metal));
      }
    }
  }

  /// The near plate of a bar seen end on: a ring you can see the lifter through.
  _Part _plateRing(V3 at, V3 axis, double r) {
    final n = axis.unit;
    var e1 = n.cross(const V3(0, 1)).unit;
    if (e1.length < 0.5) e1 = n.cross(const V3(1, 0)).unit;
    final e2 = n.cross(e1).unit;
    const steps = 40;
    final ring = Path()
      ..addPolygon([
        for (var i = 0; i < steps; i++)
          _o(at + (e1 * math.cos(2 * math.pi * i / steps) + e2 * math.sin(2 * math.pi * i / steps)) * (r - 1.2)),
      ], true);
    return _Part(
      ring,
      _d(at),
      Paint()..color = style.iron.withValues(alpha: 0.14),
      gap: false,
      extra: (canvas) {
        canvas.drawPath(
          ring,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4 * k
            ..color = style.iron.withValues(alpha: 0.85),
        );
        canvas.drawCircle(_o(at), 1.8 * k, Paint()..color = style.iron.withValues(alpha: 0.85));
      },
    );
  }

  void _dumbbell(V3 at, V3 axis, List<_Part> parts, {bool big = false}) {
    final half = big ? 4.6 : 3.6;
    final r = big ? 3.6 : 3.0;
    parts.add(_rod(at - axis * half, at + axis * half, 0.85, style.metal, bias: 0.2));
    for (final s in [-1.0, 1.0]) {
      parts.add(_disc(at + axis * (s * (half + 0.9)), axis, r, 2.0, style.iron, bias: 0.25));
    }
  }

  void _cable(Cable c, List<_Part> parts) {
    if (c.split) {
      for (final (arm, anchor) in [(body.armL, c.anchor.mirrored), (body.armR, c.anchor)]) {
        final (pa, da) = _p(anchor);
        final (ph, dh) = _p(arm.tip);
        parts.add(_Part(
          Path()
            ..moveTo(pa.dx, pa.dy)
            ..lineTo(ph.dx, ph.dy),
          math.min(da, dh) - 0.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = math.max(0.8, 0.55 * k)
            ..color = style.metal,
          gap: false,
        ));
        parts.add(_disc(anchor, const V3(0, 0, 1), 2.8, 1.4, style.iron));
        final along = (arm.tip - arm.end).unit;
        parts.add(_rod(arm.tip - along.cross(const V3(0, 1)).unit * 2.4, arm.tip + along.cross(const V3(0, 1)).unit * 2.4,
            1.0, style.metal, bias: 0.1));
      }
      return;
    }
    final hands = body.hands;
    final (pa, da) = _p(c.anchor);
    final grip = switch (c.handle) {
      Handle.rope => hands + (c.anchor - hands).unit * 5,
      _ => hands,
    };
    final (ph, dh) = _p(grip);
    parts.add(_Part(
      Path()
        ..moveTo(pa.dx, pa.dy)
        ..lineTo(ph.dx, ph.dy),
      math.min(da, dh) - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(0.8, 0.55 * k)
        ..color = style.metal,
      gap: false,
    ));
    parts.add(_disc(c.anchor, const V3(0, 0, 1), 2.8, 1.4, style.iron));
    switch (c.handle) {
      case Handle.bar:
        final l = body.armL.tip, r = body.armR.tip;
        var axis = (r - l).unit;
        if (axis.length < 0.5) axis = body.hips.r;
        parts.add(_rod(l - axis * 4, r + axis * 4, 0.9, style.metal, bias: 0.1));
      case Handle.rope:
        for (final arm in [body.armL, body.armR]) {
          final (p1, d1) = _p(arm.tip);
          parts.add(_Part(
            Path()
              ..moveTo(ph.dx, ph.dy)
              ..lineTo(p1.dx, p1.dy),
            d1 + 0.1,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 1.2 * k
              ..color = style.iron,
            gap: false,
          ));
        }
      case Handle.single:
        parts.add(_rod(hands - const V3(0, 0, 2.5), hands + const V3(0, 0, 2.5), 1.0, style.metal, bias: 0.1));
    }
  }

  void _rope(List<_Part> parts) {
    final l = body.armL.tip, r = body.armR.tip;
    for (final arm in [body.armL, body.armR]) {
      final along = (arm.tip - arm.end).unit;
      parts.add(_rod(arm.tip - along * 1.5, arm.tip + along * 3.5, 1.0, style.iron, bias: 0.3));
    }
    // The loop passes just over the floor at the start of each cycle, when
    // the jumper is in the air, and over the head half a cycle later.
    final ang = body.phase * 2 * math.pi + math.pi;
    final mid = (l + r) * 0.5;
    final reach = mid.y + 1.5;
    final apex = V3(mid.x + 24 * math.sin(ang), mid.y + 2 + reach * math.cos(ang), 0);
    final ctrl = apex * 2 - mid;
    final (p0, _) = _p(l);
    final (p2, _) = _p(r);
    final (pc, dc) = _p(ctrl);
    final path = Path()
      ..moveTo(p0.dx, p0.dy)
      ..quadraticBezierTo(pc.dx, pc.dy, p2.dx, p2.dy);
    parts.add(_Part(
      path,
      _bodyDepth + (dc - _bodyDepth).sign * 20,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(1.0, 0.8 * k)
        ..color = style.metal,
      gap: false,
      // A curve's bounds take in its control point, far past the loop.
      measure: false,
    ));
    final (pa, da) = _p(apex);
    parts.add(_Part(Path()..addOval(Rect.fromCircle(center: pa, radius: k)), da, Paint(), gap: false, draw: false));
  }

  void _steps(Steps s, List<_Part> parts) {
    // Each half turn the steps sink by one rise and slide back by one run.
    final f = (body.phase * 2) % 1;
    for (var i = 0; i <= s.count; i++) {
      final top = s.at.y + s.rise * (i + 1 - f);
      if (top < s.at.y + 1) continue;
      final x0 = s.at.x + s.run * (i - f), x1 = x0 + s.run;
      parts.add(_block(V3(x0, top - 2.5), V3(x1, top - 2.5), 26, 5, 0, style.frame));
    }
  }

  void _water(Water w, List<_Part> parts) {
    final path = Path();
    const n = 24;
    final shift = body.phase * 2 * math.pi;
    for (var i = 0; i <= n; i++) {
      final x = w.from + (w.to - w.from) * i / n;
      final y = w.level + math.sin(i / n * 6 * math.pi + shift) * 1.2;
      final p = _o(V3(x, y, 30));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    final floor = w.level - 30;
    final b1 = _o(V3(w.to, floor, 30)), b0 = _o(V3(w.from, floor, 30));
    path
      ..lineTo(b1.dx, b1.dy)
      ..lineTo(b0.dx, b0.dy)
      ..close();
    // Over the swimmer, fading out downward and at both ends rather than
    // stopping square.
    final top = _o(V3(0, w.level + 1.2, 30)).dy;
    final box = path.getBounds();
    parts.add(_Part(
      path,
      1e6,
      Paint()..color = const Color(0x00000000),
      gap: false,
      extra: (canvas) {
        canvas.saveLayer(box, Paint());
        canvas.drawPath(
          path,
          Paint()
            ..shader = ui.Gradient.linear(Offset(0, top), Offset(0, box.bottom), [
              style.water.withValues(alpha: 0.55),
              style.water.withValues(alpha: 0.32),
              style.water.withValues(alpha: 0),
            ], const [0, 0.5, 1]),
        );
        canvas.drawRect(
          box,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader = ui.Gradient.linear(
              Offset(box.left, 0),
              Offset(box.right, 0),
              const [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
              const [0, 0.16, 0.84, 1],
            ),
        );
        canvas.restore();
      },
    ));
  }

  /// The ground shadow: under whatever is near the floor. None in water,
  /// where there is no floor to cast it on.
  Rect? shadowRect() {
    if (motion.props.any((p) => p is Water)) return null;
    // Parts on the floor spread it out. Higher parts count for less, drawn in
    // toward the hips, and not at all from 24 up, so the shadow gathers
    // under the hips as the body leaves the floor (a jump, a hang) instead
    // of jumping from one size to another.
    final hips = cam.project(body.pelvis).$1;
    final low = <double>[hips];
    for (final p in body.points) {
      final w = ((24 - p.y) / 14).clamp(0.0, 1.0);
      if (w > 0) low.add(hips + (cam.project(p).$1 - hips) * w);
    }
    for (final prop in motion.props) {
      if (prop is Block && prop.on == Anchor.world && math.min(prop.a.y, prop.b.y) < 30) {
        low
          ..add(cam.project(prop.a).$1)
          ..add(cam.project(prop.b).$1);
      }
    }
    final x0 = low.reduce(math.min) - 7, x1 = low.reduce(math.max) + 7;
    final (_, gy, _) = cam.project(V3.zero);
    final h = math.max(4.0, (x1 - x0) * 0.13);
    final cx = ox + (x0 + x1) / 2 * k, cy = oy - gy * k;
    return Rect.fromCenter(center: Offset(cx, cy), width: (x1 - x0) * k, height: h * k);
  }

  void paint(Canvas canvas, Rect clip) {
    final parts = build()..sort((a, b) => a.depth.compareTo(b.depth));
    final shadow = shadowRect();
    if (shadow != null && shadow.width > 0 && shadow.height > 0) {
      // A round soft shadow squashed flat about its own centre. (A squashing
      // matrix on the gradient itself would squash about the canvas's corner
      // and carry the shadow far above the feet, out of sight.)
      final r = shadow.width / 2;
      canvas
        ..save()
        ..translate(shadow.center.dx, shadow.center.dy)
        ..scale(1, shadow.height / shadow.width)
        ..drawCircle(
          Offset.zero,
          r,
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, r, [
              style.shadow.withValues(alpha: 0.26),
              style.shadow.withValues(alpha: 0.11),
              style.shadow.withValues(alpha: 0),
            ], const [0, 0.6, 1]),
        )
        ..restore();
    }
    final gap = (1.0 * k).clamp(0.7, 2.4);
    canvas.saveLayer(clip.inflate(4), Paint());
    final clear = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    for (final part in parts) {
      if (!part.draw) continue;
      if (part.gap) {
        clear.strokeWidth = gap * 2 + part.outline;
        canvas.drawPath(part.path, clear);
      }
      canvas.drawPath(part.path, part.paint);
      part.extra?.call(canvas);
    }
    canvas.restore();
  }
}

Color _lighten(Color c, double t) => Color.lerp(c, Colors.white, t)!;
Color _darken(Color c, double t) => Color.lerp(c, Colors.black, t)!;

/// Convex hull of points (monotone chain), in order round the outline.
List<Offset> _convex(List<Offset> pts) {
  if (pts.length < 3) return pts;
  final p = [...pts]..sort((a, b) => a.dx != b.dx ? a.dx.compareTo(b.dx) : a.dy.compareTo(b.dy));
  double cross(Offset o, Offset a, Offset b) => (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
  final lower = <Offset>[];
  for (final q in p) {
    while (lower.length >= 2 && cross(lower[lower.length - 2], lower.last, q) <= 0) {
      lower.removeLast();
    }
    lower.add(q);
  }
  final upper = <Offset>[];
  for (final q in p.reversed) {
    while (upper.length >= 2 && cross(upper[upper.length - 2], upper.last, q) <= 0) {
      upper.removeLast();
    }
    upper.add(q);
  }
  return [...lower.sublist(0, lower.length - 1), ...upper.sublist(0, upper.length - 1)];
}
