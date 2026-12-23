import 'dart:math' as math;

import '../../domain/exercise_motion.dart';

const _rad = math.pi / 180;
const _deg = 180 / math.pi;

/// Which way a body part's front, top and right side point.
class Frame {
  const Frame(this.f, this.u, this.r);

  static const world = Frame(V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1));

  final V3 f, u, r;

  /// A point given in this frame's own directions.
  V3 apply(V3 v) => f * v.x + u * v.y + r * v.z;

  /// A world direction in this frame's own directions.
  V3 local(V3 v) => V3(v.dot(f), v.dot(u), v.dot(r));

  /// Turned about its right-hand axis: positive tips the front up.
  Frame aboutR(double deg) {
    final a = deg * _rad, c = math.cos(a), s = math.sin(a);
    return Frame(f * c + u * s, u * c - f * s, r);
  }

  /// Turned about its front axis: positive rolls the top toward the right.
  Frame aboutF(double deg) {
    final a = deg * _rad, c = math.cos(a), s = math.sin(a);
    return Frame(f, u * c + r * s, r * c - u * s);
  }

  /// Turned about its top axis: positive turns the front toward the left.
  Frame aboutU(double deg) {
    final a = deg * _rad, c = math.cos(a), s = math.sin(a);
    return Frame(f * c - r * s, u, f * s + r * c);
  }

  /// Leaned forward by [deg], bent sideways and twisted (a share of the spine).
  Frame bent(double lean, double side, double twist) => aboutR(-lean).aboutF(side).aboutU(twist);
}

/// One arm or leg, solved: shoulder or hip ([root]), elbow or knee ([mid]),
/// wrist or ankle ([end]) and the hand or foot.
class SolvedLimb {
  const SolvedLimb({
    required this.root,
    required this.mid,
    required this.end,
    required this.tip,
    required this.heel,
    required this.flat,
    required this.angles,
  });

  final V3 root, mid, end;

  /// The middle of the hand, or the front of the foot's sole line.
  final V3 tip;

  /// The back of the foot's sole line (feet only; the wrist for hands).
  final V3 heel;

  /// A hand pressed flat rather than gripping.
  final bool flat;

  /// The joint angles this limb ended up with.
  final Limb angles;
}

/// A moment of a motion, solved: where every part of the figure is.
class FigureBody {
  const FigureBody({
    required this.pelvis,
    required this.waist,
    required this.neck,
    required this.head,
    required this.hips,
    required this.lumbar,
    required this.chest,
    required this.headFrame,
    required this.shoulders,
    required this.armL,
    required this.armR,
    required this.legL,
    required this.legR,
    required this.spin,
    required this.phase,
  });

  final V3 pelvis, waist, neck, head;

  /// Frames of the hips (the whole body's turn), lower back, chest and head.
  final Frame hips, lumbar, chest, headFrame;

  /// Left and right shoulder joints.
  final (V3, V3) shoulders;
  final SolvedLimb armL, armR, legL, legR;

  /// The pose's spin (turns) and how far through the cycle this is.
  final double spin, phase;

  /// Middle of the two hands, where held equipment sits.
  V3 get hands => (armL.tip + armR.tip) * 0.5;

  /// Middle of the two ankles.
  V3 get feet => (legL.end + legR.end) * 0.5;

  Iterable<V3> get points sync* {
    yield pelvis;
    yield waist;
    yield neck;
    yield head;
    for (final l in [armL, armR, legL, legR]) {
      yield l.root;
      yield l.mid;
      yield l.end;
      yield l.tip;
      yield l.heel;
    }
  }

  bool get isFinite => points.every((p) => p.isFinite);
}

/// Turns a [Motion] into a body at any moment. Keys that plant a hand or a
/// foot are solved once into joint angles, so a planted limb blends smoothly
/// with one that is posed by angles; between two planted keys the hand or
/// foot follows its target exactly.
class FigureRig {
  FigureRig(this.motion) {
    for (final key in motion.keys) {
      final body = solve(key, 0);
      _keyAngles.add([body.armL.angles, body.armR.angles, body.legL.angles, body.legR.angles]);
    }
  }

  final Motion motion;
  final _keyAngles = <List<Limb>>[];

  /// Each key's joint angles (left arm, right arm, left leg, right leg).
  List<List<Limb>> get keyAngles => _keyAngles;

  /// The body [seconds] into the motion (it repeats).
  FigureBody at(double seconds) {
    final m = motion.momentAt(seconds);
    var pose = blend(m);
    if (motion.drive != null) pose = motion.drive!(pose, m.phase);
    return solve(pose, m.phase);
  }

  /// The body at the motion's chosen still moment.
  FigureBody still() => at(motion.stillTime);

  /// The pose between two keys.
  Pose blend(MotionMoment m) {
    final keys = motion.keys;
    final a = keys[m.from], b = keys[m.to];
    final t = m.t;
    final smooth = motion.flow == Flow.smooth;
    final p0 = keys[m.before], p3 = keys[m.after];

    double mix(double Function(Pose p) f) => smooth ? _cr(f(p0), f(a), f(b), f(p3), t) : _lerp(f(a), f(b), t);

    V3 at;
    final pivot = motion.pivot;
    if (pivot != null) {
      // Swing around the pivot: angle and distance blend, not position.
      final da = a.at - pivot, db = b.at - pivot;
      final aa = math.atan2(da.y, da.x);
      var ab = math.atan2(db.y, db.x);
      while (ab - aa > math.pi) {
        ab -= 2 * math.pi;
      }
      while (ab - aa < -math.pi) {
        ab += 2 * math.pi;
      }
      final ang = _lerp(aa, ab, t);
      final rad = _lerp(math.sqrt(da.x * da.x + da.y * da.y), math.sqrt(db.x * db.x + db.y * db.y), t);
      at = V3(pivot.x + rad * math.cos(ang), pivot.y + rad * math.sin(ang), _lerp(a.at.z, b.at.z, t));
    } else {
      at = V3(mix((p) => p.at.x), mix((p) => p.at.y), mix((p) => p.at.z));
    }

    Limb limb(int i, Limb Function(Pose p) pick) {
      final la = pick(a), lb = pick(b);
      if (la.reaches && lb.reaches && la.on == lb.on) {
        final l0 = pick(p0), l3 = pick(p3);
        final curve = smooth && l0.reaches && l3.reaches && l0.on == la.on && l3.on == la.on;
        V3 point(V3 Function(Limb l) f) => curve
            ? V3(_cr(f(l0).x, f(la).x, f(lb).x, f(l3).x, t), _cr(f(l0).y, f(la).y, f(lb).y, f(l3).y, t),
                _cr(f(l0).z, f(la).z, f(lb).z, f(l3).z, t))
            : V3.lerp(f(la), f(lb), t);
        var target = point((l) => l.at!);
        if (lb.lift > 0) target = target + V3(0, lb.lift * math.sin(math.pi * t));
        final pole = la.pole == null && lb.pole == null
            ? null
            : V3.lerp(la.pole ?? lb.pole!, lb.pole ?? la.pole!, t);
        return Limb(
          at: target,
          on: la.on,
          pole: pole,
          tilt: _lerp(la.tilt, lb.tilt, t),
          flat: t < 0.5 ? la.flat : lb.flat,
        );
      }
      final ka = _keyAngles[m.from][i], kb = _keyAngles[m.to][i];
      final k0 = _keyAngles[m.before][i], k3 = _keyAngles[m.after][i];
      double ang(double Function(Limb l) f, {bool wrap = false}) {
        var x0 = f(k0), x1 = f(ka), x2 = f(kb), x3 = f(k3);
        if (wrap) {
          x0 = _near(x0, x1);
          x2 = _near(x2, x1);
          x3 = _near(x3, x2);
        }
        return smooth ? _cr(x0, x1, x2, x3, t) : _lerp(x1, x2, t);
      }

      return Limb(
        raise: ang((l) => l.raise),
        out: ang((l) => l.out, wrap: true),
        turn: ang((l) => l.turn, wrap: true),
        bend: ang((l) => l.bend),
        end: ang((l) => l.end),
        flat: t < 0.5 ? la.flat : lb.flat,
      );
    }

    return Pose(
      at: at,
      lean: mix((p) => p.lean),
      yaw: mix((p) => p.yaw),
      roll: mix((p) => p.roll),
      spine: mix((p) => p.spine),
      side: mix((p) => p.side),
      twist: mix((p) => p.twist),
      nod: mix((p) => p.nod),
      shrug: mix((p) => p.shrug),
      armL: limb(0, (p) => p.leftArm),
      armR: limb(1, (p) => p.rightArm),
      legL: limb(2, (p) => p.leftLeg),
      legR: limb(3, (p) => p.rightLeg),
      spin: _spin(a.spin, b.spin, t, m),
    );
  }

  double _spin(double a, double b, double t, MotionMoment m) {
    // Spin only counts up: a loop's last key wraps to the first plus a turn.
    if (motion.loop && m.to == 0 && b <= a) b = (a.floorToDouble()) + 1 + b - b.floorToDouble();
    return _lerp(a, b, t);
  }

  /// Solves [p] into a body.
  FigureBody solve(Pose p, double phase) {
    final hips = Frame.world.aboutU(p.yaw).aboutR(-p.lean).aboutF(p.roll);
    final lumbar = hips.bent(p.spine * 0.4, p.side * 0.4, p.twist * 0.4);
    final chest = lumbar.bent(p.spine * 0.6, p.side * 0.6, p.twist * 0.6);
    final pelvis = p.at;
    final waist = pelvis + lumbar.u * Bones.lumbar;
    final neck = waist + chest.u * Bones.thorax;
    final headFrame = chest.aboutR(-p.nod);
    final head = neck + headFrame.u * (Bones.neck + Bones.head * 0.92) + headFrame.f * 0.9;
    V3 shoulder(double s) =>
        neck + chest.apply(V3(-0.5, -Bones.shoulderDrop + p.shrug * 4, s * Bones.shoulderHalf));
    V3 hip(double s) => pelvis + hips.apply(V3(0, -Bones.hipDrop, s * Bones.hipHalf));

    V3 anchorOf(Limb l) => switch (l.on) {
          Anchor.chest => neck + chest.apply(l.at!),
          Anchor.hips => pelvis + hips.apply(l.at!),
          _ => l.at!,
        };

    // A flat hand's or a foot's direction: [Limb.tilt] in the anchor's own
    // up-and-forward plane (the room's, or the chest's for a front rack).
    V3 tiltOf(Limb l) {
      final v = V3(math.cos(l.tilt * _rad), math.sin(l.tilt * _rad));
      return switch (l.on) {
        Anchor.chest => chest.apply(v),
        Anchor.hips => hips.apply(v),
        _ => v,
      };
    }

    SolvedLimb arm(Limb l, double s) {
      final root = shoulder(s);
      if (!l.reaches) return _fk(root, chest, l, s, arm: true);
      final target = anchorOf(l);
      final pole = chest.apply(_side(l.pole ?? const V3(-0.6, -0.6, 0.5), s));
      final l2 = l.flat ? Bones.forearm : Bones.forearm + Bones.fist;
      final (mid, end) = _ik(root, target, Bones.upperArm, l2, pole, chest.f);
      final d2 = (end - mid).unit;
      final wrist = mid + d2 * Bones.forearm;
      final handDir = l.flat ? tiltOf(l) : d2;
      final tip = l.flat ? wrist + handDir * 4.6 : end;
      final angles = _anglesOf(root, mid, wrist, handDir, chest, s, arm: true);
      return SolvedLimb(root: root, mid: mid, end: wrist, tip: tip, heel: wrist, flat: l.flat, angles: angles);
    }

    SolvedLimb leg(Limb l, double s) {
      final root = hip(s);
      if (!l.reaches) return _fk(root, hips, l, s, arm: false);
      final target = anchorOf(l);
      // Knees point forward and up from the hips by default, which keeps them
      // in front when the body leans far forward or lies down.
      final pole = hips.apply(_side(l.pole ?? const V3(1, 0.8, 0.12), s));
      final (mid, end) = _ik(root, target, Bones.thigh, Bones.shin, pole, hips.f);
      final shin = (end - mid).unit;
      final foot = _grounded(end, shin, _ankleWithin(tiltOf(l), -shin));
      final angles = _anglesOf(root, mid, end, foot, hips, s, arm: false);
      final (heel, toe) = _sole(end, shin, foot);
      return SolvedLimb(root: root, mid: mid, end: end, tip: toe, heel: heel, flat: false, angles: angles);
    }

    return FigureBody(
      pelvis: pelvis,
      waist: waist,
      neck: neck,
      head: head,
      hips: hips,
      lumbar: lumbar,
      chest: chest,
      headFrame: headFrame,
      shoulders: (shoulder(-1), shoulder(1)),
      armL: arm(p.leftArm, -1),
      armR: arm(p.rightArm, 1),
      legL: leg(p.leftLeg, -1),
      legR: leg(p.rightLeg, 1),
      spin: p.spin,
      phase: phase,
    );
  }
}

V3 _side(V3 v, double s) => V3(v.x, v.y, v.z * s);

/// [foot] turned as little as needed to keep the ankle in range, given the
/// direction from the ankle up to the knee. A foot swinging between two
/// planted spots would otherwise fold flat against the shin.
V3 _ankleWithin(V3 foot, V3 up) {
  final c = foot.dot(up);
  final angle = math.acos(c.clamp(-1.0, 1.0)) * _deg;
  final lo = JointLimits.ankle.$1 + 6, hi = JointLimits.ankle.$2 - 2;
  if (angle >= lo && angle <= hi) return foot;
  var across = foot - up * c;
  if (across.length < 1e-6) return foot;
  across = across.unit;
  final a = (angle < lo ? lo : hi) * _rad;
  return up * math.cos(a) + across * math.sin(a);
}

/// The direction an upper bone points for [raise] and [out], and the
/// direction its elbow or knee bends toward before any [Limb.turn].
(V3, V3) _upper(Frame F, double raise, double out, double s) {
  final a = raise * _rad, o = out * _rad;
  final sa = math.sin(a), ca = math.cos(a), so = math.sin(o), co = math.cos(o);
  final d = F.f * (sa * co) + F.u * (-ca) + F.r * (s * sa * so);
  final b0 = F.f * (ca * co) + F.u * sa + F.r * (s * ca * so);
  return (d, b0);
}

/// Forward kinematics: a limb posed by its angles.
SolvedLimb _fk(V3 root, Frame F, Limb l, double s, {required bool arm}) {
  final (d, b0) = _upper(F, l.raise, l.out, s);
  final c = d.cross(b0);
  final psi = s * l.turn * _rad;
  final b = b0 * math.cos(psi) + c * math.sin(psi);
  final e = l.bend * _rad;
  final ce = math.cos(e), se = math.sin(e);
  final V3 d2, b2;
  if (arm) {
    d2 = d * ce + b * se;
    b2 = b * ce - d * se;
  } else {
    d2 = d * ce - b * se;
    b2 = b * ce + d * se;
  }
  final w = l.end * _rad;
  final mid = root + d * (arm ? Bones.upperArm : Bones.thigh);
  final end = mid + d2 * (arm ? Bones.forearm : Bones.shin);
  if (arm) {
    final hand = d2 * math.cos(w) + b2 * math.sin(w);
    final tip = end + hand * (l.flat ? 4.6 : Bones.fist);
    return SolvedLimb(root: root, mid: mid, end: end, tip: tip, heel: end, flat: l.flat, angles: l);
  }
  final foot = _grounded(end, d2, b2 * math.cos(w) + d2 * math.sin(w));
  final (heel, toe) = _sole(end, d2, foot);
  return SolvedLimb(root: root, mid: mid, end: end, tip: toe, heel: heel, flat: false, angles: l);
}

/// [foot] turned about the ankle as little as it takes to keep the toes and
/// heel from sinking through the floor, so a foot lands toes first and then
/// rolls flat. The ankle stays within its range; if no turn is enough the
/// foot is left as it was.
V3 _grounded(V3 ankle, V3 shin, V3 foot) {
  double sink(V3 f) {
    final (heel, toe) = _sole(ankle, shin, f);
    return math.min(heel.y - Bones.heel, toe.y - Bones.toe);
  }

  const touch = -0.06;
  if (sink(foot) >= touch || ankle.y < Bones.heel) return foot;
  var axis = shin.cross(foot);
  if (axis.length < 1e-6) return foot;
  axis = axis.unit;
  final side = axis.cross(foot);
  for (var step = 1; step <= 70; step++) {
    for (final dir in const [1.0, -1.0]) {
      final a = dir * step * _rad;
      final f = foot * math.cos(a) + side * math.sin(a);
      final angle = math.acos(f.dot(-shin).clamp(-1.0, 1.0)) * _deg;
      if (angle < JointLimits.ankle.$1 || angle > JointLimits.ankle.$2) continue;
      if (sink(f) >= touch) return f;
    }
  }
  return foot;
}

/// The foot's sole line (heel and toe centres) under an ankle.
(V3, V3) _sole(V3 ankle, V3 shin, V3 foot) {
  final f = foot.unit;
  // The foot's top: away from the sole, toward the shin, square to the foot.
  var up = -shin - f * (-shin).dot(f);
  if (up.length < 1e-6) up = const V3(0, 1);
  up = up.unit;
  final base = ankle - up * 1.5;
  return (base - f * 1.6, base + f * 8.6);
}

/// Two-bone IK: the middle joint and end for a limb from [root] reaching
/// [target], its bend pointing toward [pole]. Out of reach, it points
/// straight at the target.
(V3, V3) _ik(V3 root, V3 target, double l1, double l2, V3 pole, V3 fallback) {
  final v = target - root;
  var dist = v.length;
  final dir = dist < 1e-6 ? const V3(0, -1) : v * (1 / dist);
  dist = dist.clamp((l1 - l2).abs() + 0.05, l1 + l2 - 0.001);
  final a = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist);
  final h = math.sqrt(math.max(0, l1 * l1 - a * a));
  var pp = pole - dir * pole.dot(dir);
  if (pp.length < 1e-6) pp = fallback - dir * fallback.dot(dir);
  if (pp.length < 1e-6) pp = dir.cross(const V3(0, 0, 1));
  pp = pp.unit;
  final mid = root + dir * a + pp * h;
  return (mid, root + dir * dist);
}

/// The joint angles that put a limb's joints where they are.
Limb _anglesOf(V3 root, V3 mid, V3 end, V3 endDir, Frame F, double s, {required bool arm}) {
  final d = (mid - root).unit;
  final d2 = (end - mid).unit;
  final dl = F.local(d);
  var raise = math.acos((-dl.y).clamp(-1.0, 1.0)) * _deg;
  var out = math.sqrt(dl.x * dl.x + dl.z * dl.z) < 1e-4 ? 0.0 : math.atan2(s * dl.z, dl.x) * _deg;
  // An arm or leg swung behind reads as a negative raise, not a turn round.
  if (out.abs() > 120) {
    raise = -raise;
    out -= 180 * out.sign;
  }
  final (dd, b0) = _upper(F, raise, out, s);
  final c = dd.cross(b0);
  final bend = math.acos(d.dot(d2).clamp(-1.0, 1.0)) * _deg;
  var turn = 0.0;
  V3 b = b0;
  if (bend > 0.5) {
    var front = (d2 - d * d.dot(d2)).unit;
    if (!arm) front = -front;
    final psi = math.atan2(front.dot(c), front.dot(b0));
    turn = s * psi * _deg;
    b = front;
  }
  final e = bend * _rad;
  final b2 = arm ? b * math.cos(e) - d * math.sin(e) : b * math.cos(e) + d * math.sin(e);
  final ef = endDir.unit;
  final endAngle = arm ? math.atan2(ef.dot(b2), ef.dot(d2)) * _deg : math.atan2(ef.dot(d2), ef.dot(b2)) * _deg;
  return Limb(raise: raise, out: out, turn: turn, bend: bend, end: endAngle);
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// Catmull-Rom through four values, at [t] between the middle two.
double _cr(double p0, double p1, double p2, double p3, double t) {
  final t2 = t * t, t3 = t2 * t;
  return 0.5 *
      (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3);
}

/// [x] moved by whole turns to sit nearest [ref].
double _near(double x, double ref) {
  while (x - ref > 180) {
    x -= 360;
  }
  while (x - ref < -180) {
    x += 360;
  }
  return x;
}

/// The furthest each joint may go, in degrees, for checking motions. Each is
/// measured on the solved body, so it means the same whether a pose was
/// written as angles or as a planted hand or foot.
abstract final class JointLimits {
  /// Elbow bend, from straight.
  static const elbow = (0.0, 160.0);

  /// Wrist bend either way from the forearm's line.
  static const wrist = 100.0;

  /// Upper arm turned about its own length, either way from neutral.
  static const shoulderTurn = 150.0;

  /// Upper arm taken back behind the body's side line.
  static const shoulderBack = 65.0;

  /// Knee bend, from straight.
  static const knee = (0.0, 165.0);

  /// Angle between the foot and the shin: 90 when standing, about 165 when
  /// kneeling with the top of the foot flat.
  static const ankle = (48.0, 170.0);

  /// Thigh turned about its own length, either way from neutral.
  static const hipTurn = 65.0;

  /// Thigh raised from hanging straight down.
  static const hipRaise = 165.0;

  /// Thigh taken back behind the body's side line.
  static const hipBack = 55.0;

  /// Thigh moved out to the side (positive) or across the body.
  static const hipSide = (-35.0, 70.0);

  static const spine = (-40.0, 75.0);
  static const side = (-40.0, 40.0);
  static const twist = (-55.0, 55.0);
  static const nod = (-45.0, 60.0);

  /// Problems with a solved body's joints, empty when every joint is in
  /// range. [slack] widens every range by that many degrees.
  static List<String> check(FigureBody body, {double slack = 0}) {
    final out = <String>[];
    void range(String name, double v, double lo, double hi) {
      if (v < lo - slack - 0.5 || v > hi + slack + 0.5) {
        out.add('$name ${v.toStringAsFixed(1)} outside ${lo.toStringAsFixed(0)}..${hi.toStringAsFixed(0)}');
      }
    }

    for (final (name, limb, s) in [('left arm', body.armL, -1.0), ('right arm', body.armR, 1.0)]) {
      final m = _measure(body.chest, limb, s, arm: true);
      range('$name elbow', m.bend, elbow.$1, elbow.$2);
      range('$name wrist', m.end, -wrist, wrist);
      range('$name back', m.back, -90, shoulderBack);
      if (m.turn != null) range('$name turn', m.turn!, -shoulderTurn, shoulderTurn);
    }
    for (final (name, limb, s) in [('left leg', body.legL, -1.0), ('right leg', body.legR, 1.0)]) {
      final m = _measure(body.hips, limb, s, arm: false);
      range('$name knee', m.bend, knee.$1, knee.$2);
      range('$name ankle', m.end, ankle.$1, ankle.$2);
      range('$name raise', m.raise, 0, hipRaise);
      range('$name back', m.back, -90, hipBack);
      range('$name side', m.side, hipSide.$1, hipSide.$2);
      if (m.turn != null) range('$name turn', m.turn!, -hipTurn, hipTurn);
    }
    return out;
  }

  /// Problems with a pose's spine and neck, empty when they are in range.
  static List<String> checkPose(Pose p) {
    final out = <String>[];
    void range(String name, double v, (double, double) r) {
      if (v < r.$1 - 0.5 || v > r.$2 + 0.5) out.add('$name ${v.toStringAsFixed(1)} outside ${r.$1}..${r.$2}');
    }

    range('spine', p.spine, spine);
    range('side', p.side, side);
    range('twist', p.twist, twist);
    range('nod', p.nod, nod);
    return out;
  }
}

/// A solved limb's joints measured in its body frame [F]: how far it is
/// raised, taken back and out to the side, its middle joint's bend, its end
/// joint's angle, and how far it is turned about its own length (null when
/// the limb is too straight to tell).
({double raise, double back, double side, double bend, double end, double? turn}) _measure(
  Frame F,
  SolvedLimb l,
  double s, {
  required bool arm,
}) {
  V3 mirror(V3 v) => V3(v.x, v.y, v.z * s);
  final d = mirror(F.local((l.mid - l.root).unit));
  final d2 = mirror(F.local((l.end - l.mid).unit));
  final bend = math.acos(d.dot(d2).clamp(-1.0, 1.0)) * _deg;
  final raise = math.acos((-d.y).clamp(-1.0, 1.0)) * _deg;
  final back = math.asin((-d.x).clamp(-1.0, 1.0)) * _deg;
  final side = math.asin(d.z.clamp(-1.0, 1.0)) * _deg;
  final double end;
  if (arm) {
    final hand = (l.tip - l.end).unit;
    end = hand.length < 0.5 ? 0 : math.acos(mirror(F.local(hand)).dot(d2).clamp(-1.0, 1.0)) * _deg;
  } else {
    final foot = mirror(F.local((l.tip - l.heel).unit));
    end = math.acos(foot.dot(-d2).clamp(-1.0, 1.0)) * _deg;
  }
  double? turn;
  if (bend > (arm ? 10 : 8) && 1 - d.y > 0.05) {
    // Which way the middle joint bends, against the way it would bend if
    // the limb had swung straight up from hanging without turning: elbows
    // bend to the front of the arm, knees to the back of the leg.
    final x = d.x, y = d.y, z = d.z;
    final front = V3(-y + z * z / (1 - y), x, -x * z / (1 - y)).unit;
    var toward = (d2 - d * d.dot(d2)).unit;
    if (!arm) toward = -toward;
    turn = math.atan2(front.cross(toward).dot(d), front.dot(toward)) * _deg;
  }
  return (raise: raise, back: back, side: side, bend: bend, end: end, turn: turn);
}
