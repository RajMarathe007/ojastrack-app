/// How each exercise moves, for the animated figures in the Train tab: the
/// poses, the equipment and the timing for every exercise in the library.
///
/// This file is plain data. The rig in lib/features/figures turns a moment of
/// a [Motion] into a body (forward kinematics, with two-bone IK where a hand
/// or foot must stay on something) and a painter draws it.
library;

import 'dart:math' as math;

import 'exercise_library.dart';

/// A point or direction in the figure's space, in body units: a standing
/// figure is about 97 tall. x points where the figure faces, y up, and z to
/// its right (toward you in the side view).
class V3 {
  const V3(this.x, this.y, [this.z = 0]);

  static const zero = V3(0, 0);

  final double x, y, z;

  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double k) => V3(x * k, y * k, z * k);
  V3 operator -() => V3(-x, -y, -z);

  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get length => math.sqrt(dot(this));

  /// This direction with length 1 (zero stays zero).
  V3 get unit {
    final l = length;
    return l < 1e-9 ? zero : this * (1 / l);
  }

  /// The same point on the figure's other side.
  V3 get mirrored => V3(x, y, -z);

  bool get isFinite => x.isFinite && y.isFinite && z.isFinite;

  static V3 lerp(V3 a, V3 b, double t) => a + (b - a) * t;

  @override
  String toString() => 'V3(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)}, ${z.toStringAsFixed(1)})';
}

/// The figure's proportions, in body units. Motions are written against
/// these, so a pose and its props line up.
abstract final class Bones {
  /// Hip joints: half the width between them, and how far below the pelvis centre.
  static const hipHalf = 5.0;
  static const hipDrop = 1.5;

  /// Lower and upper back, pelvis centre to waist and waist to the base of the neck.
  static const lumbar = 10.0;
  static const thorax = 19.0;

  /// Shoulder joints: half the width between them, and how far below the neck.
  static const shoulderHalf = 8.5;
  static const shoulderDrop = 3.0;

  /// Neck length, and the head's radius.
  static const neck = 3.6;
  static const head = 6.5;

  static const upperArm = 16.5;
  static const forearm = 14.5;

  /// From the wrist to the middle of a closed hand.
  static const fist = 2.8;

  static const thigh = 24.0;
  static const shin = 23.0;

  /// Ankle height above the sole.
  static const ankle = 3.5;

  /// How thick the foot is at the heel and at the toes (half its depth).
  static const heel = 2.0;
  static const toe = 1.85;

  /// Pelvis height when standing straight with flat feet.
  static const standY = ankle + shin + thigh + hipDrop;

  /// From the shoulder to the middle of the fist, arm straight.
  static const reach = upperArm + forearm + fist;

  /// From the shoulder to the wrist, arm straight (a flat hand's reach).
  static const flatReach = upperArm + forearm;
}

/// What a target position is measured from.
enum Anchor {
  /// The room: a planted foot or a bar on a rack.
  world,

  /// The base of the neck, turning with the chest: a bar on the back or in
  /// the front rack.
  chest,

  /// The pelvis centre, turning with the hips: a bar across the hips.
  hips,

  /// The middle of the hands (held equipment) or the feet (a sled).
  hands,
  feet,

  /// One hand or ankle, for equipment that follows it (cross-trainer
  /// handles and pedal arms).
  leftHand,
  rightHand,
  leftFoot,
  rightFoot,
}

/// How one arm or leg is held: by angles (forward kinematics), or by where
/// its hand or ankle must be (two-bone IK). Angles are in degrees.
class Limb {
  const Limb({
    this.raise = 0,
    this.out = 0,
    this.turn = 0,
    this.bend = 0,
    this.end = 0,
    this.at,
    this.on = Anchor.world,
    this.pole,
    this.tilt = 0,
    this.flat = false,
    this.lift = 0,
  });

  /// The upper bone from hanging along the body (0) through straight ahead
  /// (90) to overhead (180); negative swings it behind.
  final double raise;

  /// Swing to the side: 0 keeps it in front, 90 takes it straight out.
  final double out;

  /// Twist of the upper bone (positive turns it outward), which sets the
  /// plane the elbow or knee bends in.
  final double turn;

  /// Elbow or knee bend; 0 is straight.
  final double bend;

  /// Wrist bend toward the palm, or ankle pointing the toes (positive) or
  /// pulling them up (negative).
  final double end;

  /// Where the middle of the hand (or a flat hand's wrist) or the ankle must
  /// be. Given for the right side; the left side mirrors it.
  final V3? at;

  /// What [at] is measured from.
  final Anchor on;

  /// The way the elbow or knee points when reaching [at], in the body's own
  /// directions (x forward, y up, z out to the side).
  final V3? pole;

  /// With [at]: the foot's (or flat hand's) angle above the floor in
  /// degrees; negative points the toes down.
  final double tilt;

  /// A hand pressed flat on the floor or a bench rather than gripping.
  final bool flat;

  /// With [at]: how high the foot lifts on its way here, for a step.
  final double lift;

  /// Planted on [at] rather than posed by angles.
  bool get reaches => at != null;

  /// The same limb on the figure's other side.
  Limb get mirrored => Limb(
        raise: raise,
        out: out,
        turn: turn,
        bend: bend,
        end: end,
        at: at?.mirrored,
        on: on,
        pole: pole,
        tilt: tilt,
        flat: flat,
        lift: lift,
      );

  Limb copyWith({
    double? raise,
    double? out,
    double? turn,
    double? bend,
    double? end,
    V3? at,
    Anchor? on,
    V3? pole,
    double? tilt,
    bool? flat,
    double? lift,
    bool clearAt = false,
  }) =>
      Limb(
        raise: raise ?? this.raise,
        out: out ?? this.out,
        turn: turn ?? this.turn,
        bend: bend ?? this.bend,
        end: end ?? this.end,
        at: clearAt ? null : at ?? this.at,
        on: on ?? this.on,
        pole: pole ?? this.pole,
        tilt: tilt ?? this.tilt,
        flat: flat ?? this.flat,
        lift: lift ?? this.lift,
      );
}

/// One key position of a motion: the whole body and how long it is held.
class Pose {
  const Pose({
    this.at = const V3(0, Bones.standY),
    this.lean = 0,
    this.yaw = 0,
    this.roll = 0,
    this.spine = 0,
    this.side = 0,
    this.twist = 0,
    this.nod = 0,
    this.shrug = 0,
    this.arms,
    this.legs,
    this.armL,
    this.armR,
    this.legL,
    this.legR,
    this.hold = 0,
    this.move = 1,
    this.back,
    this.spin = 0,
  });

  /// The pelvis centre.
  final V3 at;

  /// The whole body tipped forward (90 lies face down, -90 face up).
  final double lean;

  /// The whole body turned to its left (positive) or right.
  final double yaw;

  /// The whole body rolled onto its right side (positive) or left.
  final double roll;

  /// The back curled forward (negative arches it), sideways bend, and the
  /// chest turned to the left against the hips.
  final double spine;
  final double side;
  final double twist;

  /// The head tipped forward.
  final double nod;

  /// Shoulders lifted toward the ears, 0 to 1.
  final double shrug;

  /// Both arms or both legs, written for the right side and mirrored.
  final Limb? arms;
  final Limb? legs;

  /// One side, when the two sides differ.
  final Limb? armL;
  final Limb? armR;
  final Limb? legL;
  final Limb? legR;

  /// Seconds held here, then seconds to move on to the next pose.
  final double hold;
  final double move;

  /// Seconds to come back here from the next pose in a back-and-forth motion
  /// (lowering is often slower than lifting); [move] when not given.
  final double? back;

  /// Turn of a spinning part (a rope, pedals, arms swimming), in whole turns;
  /// it only counts up.
  final double spin;

  Limb get leftArm => armL ?? arms?.mirrored ?? const Limb();
  Limb get rightArm => armR ?? arms ?? const Limb();
  Limb get leftLeg => legL ?? legs?.mirrored ?? _stance.mirrored;
  Limb get rightLeg => legR ?? legs ?? _stance;

  static const _stance = Limb(out: 3);

  Pose copyWith({
    V3? at,
    double? lean,
    double? yaw,
    double? roll,
    double? spine,
    double? side,
    double? twist,
    double? nod,
    double? shrug,
    Limb? armL,
    Limb? armR,
    Limb? legL,
    Limb? legR,
    double? hold,
    double? move,
    double? spin,
  }) =>
      Pose(
        at: at ?? this.at,
        lean: lean ?? this.lean,
        yaw: yaw ?? this.yaw,
        roll: roll ?? this.roll,
        spine: spine ?? this.spine,
        side: side ?? this.side,
        twist: twist ?? this.twist,
        nod: nod ?? this.nod,
        shrug: shrug ?? this.shrug,
        armL: armL ?? leftArm,
        armR: armR ?? rightArm,
        legL: legL ?? leftLeg,
        legR: legR ?? rightLeg,
        hold: hold ?? this.hold,
        move: move ?? this.move,
        back: back,
        spin: spin ?? this.spin,
      );
}

// ---- Equipment ----

/// What a piece of equipment is made of, which sets its colour.
enum Tone {
  /// Bars, handles and frames.
  metal,

  /// Weight plates, dumbbell and kettlebell bells.
  iron,

  /// Bench pads and seats.
  pad,

  /// Machine frames, boxes and steps.
  frame,

  /// An exercise mat.
  mat,
}

/// Something drawn with the figure: a bench, a bar, a machine part.
sealed class Prop {
  const Prop();
}

/// A rounded block whose length runs from [a] to [b] (in the side view's
/// plane), [wide] across the figure (z) and [thick] through.
class Block extends Prop {
  const Block(this.a, this.b, {this.wide = 24, this.thick = 4, this.tone = Tone.pad, this.on = Anchor.world, this.z = 0});

  final V3 a, b;
  final double wide, thick;
  final Tone tone;

  /// What [a] and [b] are measured from (the room, or the feet for a sled).
  final Anchor on;

  /// Sideways offset of the block's middle.
  final double z;
}

/// A rod or tube from [a] to [b].
class Rod extends Prop {
  const Rod(this.a, this.b, {this.r = 1.1, this.tone = Tone.metal, this.on = Anchor.world, this.onB});

  final V3 a, b;
  final double r;
  final Tone tone;

  /// What [a] is measured from, and [b] when [onB] is not given (a machine
  /// arm runs from a fixed pivot to the feet).
  final Anchor on;
  final Anchor? onB;
}

/// A disc (a wheel, flywheel or pulley) at [at] with its face toward [axis].
class Wheel extends Prop {
  const Wheel(this.at,
      {this.r = 10, this.axis = const V3(0, 0, 1), this.thick = 2, this.tone = Tone.iron, this.on = Anchor.world, this.ring = false});

  final V3 at;
  final double r;
  final V3 axis;
  final double thick;
  final Tone tone;
  final Anchor on;

  /// Drawn as a rim and hub (a bike wheel) rather than a solid disc.
  final bool ring;
}

/// A barbell held in both hands (or racked on the back, with the hands on it).
class Barbell extends Prop {
  const Barbell({this.plate = 12.5, this.half = 46});

  /// Radius of the plates (0 for none).
  final double plate;

  /// Half the bar's length.
  final double half;
}

/// A dumbbell in each hand, its handle running left to right across the
/// body, or pointing forward with the palms facing each other ([neutral]).
class Dumbbells extends Prop {
  const Dumbbells({this.neutral = false, this.left = true, this.right = true});

  final bool neutral;

  /// Which hands hold one (a one-arm row keeps the other hand free).
  final bool left, right;
}

/// One dumbbell held in both hands, its handle along the forearms (overhead
/// extension) or [upright] (goblet squat).
class HeldDumbbell extends Prop {
  const HeldDumbbell({this.upright = false});

  final bool upright;
}

/// A kettlebell hanging from both hands.
class Kettlebell extends Prop {
  const Kettlebell();
}

/// The handle a cable ends in.
enum Handle { bar, rope, single }

/// A cable from the hands to a pulley at [anchor]; with [split], one from
/// each hand, the left one to the mirrored pulley (a crossover).
class Cable extends Prop {
  const Cable(this.anchor, {this.handle = Handle.bar, this.split = false});

  final V3 anchor;
  final Handle handle;
  final bool split;
}

/// A skipping rope whose loop turns once a cycle.
class JumpRope extends Prop {
  const JumpRope();
}

/// A medicine ball held in both hands.
class Ball extends Prop {
  const Ball({this.r = 5.5});

  final double r;
}

/// A machine's padded roller against the lower shins, behind them (a leg
/// curl) or in [front] (a leg extension), on a lever from [pivot].
class ShinRoller extends Prop {
  const ShinRoller({this.front = false, this.pivot, this.r = 3.2});

  final bool front;
  final V3? pivot;
  final double r;
}

/// An elastic band from the hands to [anchor], or under the right foot.
class Band extends Prop {
  const Band({this.anchor, this.underFoot = false});

  final V3? anchor;
  final bool underFoot;
}

/// Pedal cranks around [at] that the feet turn (a bike or a cross trainer).
class Crank extends Prop {
  const Crank(this.at, {this.r = 8});

  final V3 at;
  final double r;
}

/// A climber's steps, which move down one step per half turn of the spin.
class Steps extends Prop {
  const Steps(this.at, {this.rise = 9, this.run = 13, this.count = 5});

  /// The front edge of the lowest step.
  final V3 at;
  final double rise, run;
  final int count;
}

/// Water up to [level], from [from] to [to] along the figure.
class Water extends Prop {
  const Water({this.level = 30, this.from = -70, this.to = 70});

  final double level, from, to;
}

/// Parts of the figure that light up as the working muscles.
enum Work { chest, back, lowerBack, traps, core, hips, upperArms, forearms, thighs, calves, shoulders }

/// How a motion moves between its keys.
enum Flow {
  /// Eases out of each key and into the next, like most lifts.
  ease,

  /// One smooth curve through all the keys (running, walking).
  smooth,

  /// Steady speed, for parts that keep moving (a climber's steps).
  steady,
}

/// The angle the figure is seen from.
enum FigureView {
  /// From its right side.
  side(0),

  /// Face on.
  front(-90),

  /// From in front and to its right.
  threeQuarter(-38),

  /// Mostly face on, a little to its right.
  frontQuarter(-64),

  /// From behind and to its right.
  backQuarter(150),

  /// From straight behind.
  back(90);

  const FigureView(this.yaw);

  /// Turn of the whole scene about the vertical before it is drawn.
  final double yaw;
}

/// A moment of a motion: between keys [from] and [to], [t] of the way
/// (already eased), with the keys either side for smooth curves.
class MotionMoment {
  const MotionMoment(this.from, this.to, this.t, this.before, this.after, this.phase);

  final int from, to;
  final double t;
  final int before, after;

  /// How far through the whole cycle, 0 to 1.
  final double phase;
}

/// How an exercise moves: two to four key poses, the equipment and timing.
class Motion {
  const Motion({
    required this.keys,
    this.view = FigureView.side,
    this.props = const [],
    this.loop = false,
    this.flow = Flow.ease,
    this.work = const {},
    this.still = 1,
    this.pivot,
    this.drive,
  });

  final List<Pose> keys;
  final FigureView view;
  final List<Prop> props;

  /// Runs through the keys and starts again; otherwise goes back and forth.
  final bool loop;

  /// How it moves between keys.
  final Flow flow;

  /// The parts drawn in the highlight colour.
  final Set<Work> work;

  /// The key (it may be between two) that best shows the exercise in a still.
  final double still;

  /// The pelvis swings around this point between keys (push-ups pivot on the
  /// toes) instead of sliding in a straight line.
  final V3? pivot;

  /// Changes a moment's pose by rule, for parts that turn in circles (pedals,
  /// swimming arms). Given the eased pose and how far through the cycle.
  final Pose Function(Pose pose, double phase)? drive;

  /// The order the keys are visited in, one cycle.
  List<int> get stops => [
        for (var i = 0; i < keys.length; i++) i,
        if (!loop)
          for (var i = keys.length - 2; i > 0; i--) i,
      ];

  /// Seconds to go from stop [s] to the next one.
  double _moveAfter(List<int> stops, int s) {
    final i = stops[s];
    final next = stops[(s + 1) % stops.length];
    if (loop || next > i) return keys[i].move;
    return keys[next].back ?? keys[next].move;
  }

  /// One full cycle, in seconds.
  double get duration {
    final s = stops;
    var total = 0.0;
    for (var i = 0; i < s.length; i++) {
      total += keys[s[i]].hold + _moveAfter(s, i);
    }
    return total;
  }

  /// Where [seconds] falls in the cycle (it repeats).
  MotionMoment momentAt(double seconds) {
    final s = stops;
    final total = duration;
    var t = total <= 0 ? 0.0 : seconds % total;
    if (t < 0) t += total;
    final phase = total <= 0 ? 0.0 : t / total;
    for (var i = 0; i < s.length; i++) {
      final key = keys[s[i]];
      final move = _moveAfter(s, i);
      final n = s.length;
      final before = s[(i - 1 + n) % n], next = s[(i + 1) % n], after = s[(i + 2) % n];
      if (t < key.hold) return MotionMoment(s[i], next, 0, before, after, phase);
      t -= key.hold;
      if (t < move || i == s.length - 1) {
        final raw = move <= 0 ? 1.0 : (t / move).clamp(0.0, 1.0);
        final eased = flow == Flow.ease ? 0.5 - 0.5 * math.cos(math.pi * raw) : raw;
        return MotionMoment(s[i], next, eased, before, after, phase);
      }
      t -= move;
    }
    return MotionMoment(0, 0, 0, 0, 0, 0);
  }

  /// The time (seconds) of the [still] key, for a still picture.
  double get stillTime => timeOfKey(still);

  /// The first time (seconds) the motion reaches [key]; a fraction lands
  /// that far on toward the next key.
  double timeOfKey(double key) {
    final s = stops;
    final whole = key.floor().clamp(0, keys.length - 1);
    final frac = key - whole;
    var t = 0.0;
    for (var i = 0; i < s.length; i++) {
      final key = keys[s[i]];
      final move = _moveAfter(s, i);
      if (s[i] == whole) {
        if (frac <= 0) return t + key.hold * 0.5;
        // Find the eased time that lands [frac] of the way along the move.
        final raw = flow == Flow.ease ? math.acos(1 - 2 * frac) / math.pi : frac;
        return t + key.hold + move * raw;
      }
      t += key.hold + move;
    }
    return 0;
  }
}

/// The motion for an exercise name: the library's match, or a simple
/// standing figure for names it doesn't know.
Motion motionFor(String exercise) {
  final info = guessExercise(exercise);
  return info == null ? genericMotion : motionLibrary[info.name] ?? genericMotion;
}

/// The motion for a library exercise by its exact name.
Motion? motionNamed(String name) => motionLibrary[name];

// ---- The motions ----
//
// Written for a figure facing right (+x) in the side view. Planted hands and
// feet use targets (`at`), so they stay put while the body moves. Numbers are
// in body units (see [Bones]).

/// A pose lying face down in a straight line from the toes at [toeX], the
/// body [angle] degrees above the floor (push-ups, planks).
Pose _prone(double angle,
    {double toeX = -40, Limb? arms, double spine = 0, double hold = 0, double move = 1, double? back}) {
  final a = angle * math.pi / 180;
  final u = V3(math.cos(a), math.sin(a)), f = V3(math.sin(a), -math.cos(a));
  return Pose(
    at: V3(toeX, 0) + u * 50 - f * 10.45,
    lean: 90 - angle,
    spine: spine,
    arms: arms,
    legs: const Limb(out: 2, end: -4),
    hold: hold,
    move: move,
    back: back,
  );
}

/// A flat bench from [x0] to [x1] with its pad's top at [top].
List<Prop> _bench(double x0, double x1, {double top = 22.5, double z = 0}) => [
      for (final x in [x0 + 7, x1 - 7]) ...[
        Rod(V3(x, top - 3, z), V3(x, 0.8, z), r: 1.4, tone: Tone.frame),
        Rod(V3(x, 0.8, z - 9), V3(x, 0.8, z + 9), r: 0.9, tone: Tone.frame),
      ],
      Block(V3(x0, top - 2.5), V3(x1, top - 2.5), thick: 5, wide: 24, z: z),
    ];

/// An exercise mat on the floor.
Block _mat(double x0, double x1) => Block(V3(x0, 0.6), V3(x1, 0.6), thick: 1.2, wide: 30, tone: Tone.mat);

/// The top of [_mat], where a body lying on it rests.
const _onMat = 1.2;

/// A pull-up frame with its bar at [y], [x] in front of the posts.
List<Prop> _pullUpBar({double x = 3, double y = 122}) => [
      for (final z in [-26.0, 26.0]) ...[
        Rod(V3(-16, 0, z), V3(-16, y + 4, z), r: 1.6, tone: Tone.frame),
        Rod(V3(-16, y, z), V3(x, y, z), r: 1.2, tone: Tone.frame),
        Rod(V3(-24, 0.8, z), V3(-6, 0.8, z), r: 1.0, tone: Tone.frame),
      ],
      Rod(V3(x, y, -27), V3(x, y, 27), r: 1.2),
    ];

/// A cable tower behind the figure, its post at [x] and pulley at [pulley].
List<Prop> _tower(double x, V3 pulley, {double top = 116}) => [
      Rod(V3(x, 0, pulley.z), V3(x, top, pulley.z), r: 1.8, tone: Tone.frame),
      Rod(V3(x, pulley.y, pulley.z), pulley, r: 1.0, tone: Tone.frame),
      Rod(V3(x - 8, 0.8, pulley.z), V3(x + 8, 0.8, pulley.z), r: 1.0, tone: Tone.frame),
    ];

// Chest.

final _benchPress = Motion(
  props: [..._bench(-41, 14), const Barbell()],
  work: const {Work.chest, Work.upperArms},
  keys: const [
    Pose(
      at: V3(6, 30.3),
      lean: -90,
      arms: Limb(at: V3(-19, 61, 18), pole: V3(-1, -0.3, 1)),
      legs: Limb(at: V3(30, Bones.ankle, 12), pole: V3(1, -0.8, 0)),
      hold: 0.3,
      move: 1.2,
      back: 0.9,
    ),
    Pose(
      at: V3(6, 30.3),
      lean: -90,
      arms: Limb(at: V3(-15, 42, 18), pole: V3(-1, -0.3, 1)),
      legs: Limb(at: V3(30, Bones.ankle, 12), pole: V3(1, -0.8, 0)),
      hold: 0.15,
    ),
  ],
);

final _closeGripBench = Motion(
  props: [..._bench(-41, 14), const Barbell()],
  work: const {Work.upperArms, Work.chest},
  keys: const [
    Pose(
      at: V3(6, 30.3),
      lean: -90,
      arms: Limb(at: V3(-19, 61, 9), pole: V3(-1, -0.9, 0.3)),
      legs: Limb(at: V3(30, Bones.ankle, 12), pole: V3(1, -0.8, 0)),
      hold: 0.3,
      move: 1.2,
      back: 0.9,
    ),
    Pose(
      at: V3(6, 30.3),
      lean: -90,
      arms: Limb(at: V3(-12, 41, 9), pole: V3(-1, -0.9, 0.3)),
      legs: Limb(at: V3(30, Bones.ankle, 12), pole: V3(1, -0.8, 0)),
      hold: 0.15,
    ),
  ],
);

final _dumbbellBench = Motion(
  props: [..._bench(-41, 14), const Dumbbells()],
  work: const {Work.chest, Work.upperArms},
  keys: const [
    Pose(
      at: V3(6, 30.3),
      lean: -90,
      arms: Limb(at: V3(-19, 60, 11), pole: V3(-1, -0.3, 1)),
      legs: Limb(at: V3(30, Bones.ankle, 12), pole: V3(1, -0.8, 0)),
      hold: 0.3,
      move: 1.2,
      back: 0.9,
    ),
    Pose(
      at: V3(6, 30.3),
      lean: -90,
      arms: Limb(at: V3(-17, 44, 19), pole: V3(-1, -0.3, 1)),
      legs: Limb(at: V3(30, Bones.ankle, 12), pole: V3(1, -0.8, 0)),
      hold: 0.15,
    ),
  ],
);

/// An incline bench: a seat, and a back pad along a body reclined 52 degrees
/// with its pelvis at (-2, 31.5).
final _inclineBench = <Prop>[
  const Rod(V3(2, 20, 0), V3(2, 0.8, 0), r: 1.4, tone: Tone.frame),
  const Rod(V3(-20, 33, 0), V3(-26, 0.8, 0), r: 1.4, tone: Tone.frame),
  const Rod(V3(-30, 0.8, 0), V3(8, 0.8, 0), r: 1.0, tone: Tone.frame),
  const Block(V3(-9, 20), V3(14, 20), thick: 5, wide: 24),
  const Block(V3(-35, 44.6), V3(-5, 21.2), thick: 4.5, wide: 24),
];

final _inclinePress = Motion(
  props: [..._inclineBench, const Dumbbells()],
  work: const {Work.chest, Work.shoulders, Work.upperArms},
  keys: const [
    Pose(
      at: V3(-2, 31.5),
      lean: -52,
      arms: Limb(at: V3(-21, 77, 9), pole: V3(-1, -0.3, 0.9)),
      legs: Limb(at: V3(22, Bones.ankle, 10), pole: V3(1, -0.3, 0)),
      hold: 0.3,
      move: 1.1,
      back: 0.9,
    ),
    Pose(
      at: V3(-2, 31.5),
      lean: -52,
      arms: Limb(at: V3(-16, 64, 17), pole: V3(-1, -0.3, 0.9)),
      legs: Limb(at: V3(22, Bones.ankle, 10), pole: V3(1, -0.3, 0)),
      hold: 0.15,
    ),
  ],
);

/// A cable crossover: hands sweep from wide to together in front.
final _chestFly = Motion(
  view: FigureView.front,
  props: [
    ..._tower(-4, const V3(-2, 108, 46)),
    ..._tower(-4, const V3(-2, 108, -46)),
    const Cable(V3(-2, 108, 46), handle: Handle.single, split: true),
  ],
  work: const {Work.chest},
  keys: const [
    Pose(
      at: V3(0, 51.2),
      lean: 12,
      arms: Limb(at: V3(5, 82, 41), pole: V3(-0.2, 0.3, 1)),
      legs: Limb(at: V3(2, Bones.ankle, 10)),
      hold: 0.3,
      move: 1.0,
      back: 1.2,
    ),
    Pose(
      at: V3(0, 51.2),
      lean: 12,
      arms: Limb(at: V3(27, 57, 2.5), pole: V3(-0.2, 0.3, 1)),
      legs: Limb(at: V3(2, Bones.ankle, 10)),
      hold: 0.3,
    ),
  ],
);

final _pushUp = Motion(
  work: const {Work.chest, Work.upperArms},
  pivot: const V3(-40, 0),
  still: 0,
  keys: [
    _prone(15.8, arms: const Limb(at: V3(31, 2.4, 11), flat: true, pole: V3(-0.8, -0.6, 0.5)), hold: 0.25, move: 1.1, back: 0.8),
    _prone(0.8, arms: const Limb(at: V3(31, 2.4, 11), flat: true, pole: V3(-0.8, -0.6, 0.5)), hold: 0.1),
  ],
);

final _dips = Motion(
  props: [
    for (final z in [-13.0, 13.0]) ...[
      Rod(V3(-20, 73, z), V3(24, 73, z), r: 1.3),
      Rod(V3(-16, 0, z), V3(-16, 73, z), r: 1.5, tone: Tone.frame),
      Rod(V3(20, 0, z), V3(20, 73, z), r: 1.5, tone: Tone.frame),
    ],
  ],
  work: const {Work.chest, Work.upperArms},
  keys: const [
    Pose(
      at: V3(-3, 80.6),
      lean: 12,
      arms: Limb(at: V3(2.5, 73, 13), pole: V3(-1, -0.3, 0.2)),
      legs: Limb(raise: 10, bend: 80, end: 30),
      hold: 0.3,
      move: 1.0,
      back: 1.1,
    ),
    Pose(
      at: V3(-5.5, 69.2),
      lean: 25,
      arms: Limb(at: V3(2.5, 73, 13), pole: V3(-1, -0.3, 0.2)),
      legs: Limb(raise: 14, bend: 84, end: 30),
      hold: 0.15,
    ),
  ],
);

// Back.

/// Seen from behind, so the wide grip and the back doing the work show.
final _pullUp = Motion(
  view: FigureView.back,
  props: const [
    Rod(V3(3, 0, -36), V3(3, 126, -36), r: 1.8, tone: Tone.frame),
    Rod(V3(3, 0, 36), V3(3, 126, 36), r: 1.8, tone: Tone.frame),
    Rod(V3(3, 122, -36), V3(3, 122, 36), r: 1.2),
  ],
  work: const {Work.back, Work.upperArms},
  keys: const [
    Pose(
      at: V3(3.5, 64.8),
      arms: Limb(at: V3(3, 122, 21), pole: V3(0.2, -1, 1)),
      legs: Limb(raise: 8, out: 2, bend: 24, end: 30),
      hold: 0.3,
      move: 1.1,
      back: 1.3,
    ),
    Pose(
      at: V3(5, 88.5),
      lean: -10,
      arms: Limb(at: V3(3, 122, 21), pole: V3(0.2, -1, 1)),
      legs: Limb(raise: 14, out: 2, bend: 34, end: 30),
      hold: 0.25,
    ),
  ],
);

final _latPulldown = Motion(
  props: [
    const Rod(V3(-26, 0, 0), V3(-26, 116, 0), r: 2.0, tone: Tone.frame),
    const Rod(V3(-26, 112, 0), V3(4, 112, 0), r: 1.6, tone: Tone.frame),
    const Rod(V3(-26, 17, 0), V3(-4, 17, 0), r: 1.4, tone: Tone.frame),
    const Rod(V3(-34, 0.8, 0), V3(-12, 0.8, 0), r: 1.0, tone: Tone.frame),
    const Rod(V3(14, 36, 0), V3(-26, 36, 0), r: 1.2, tone: Tone.frame),
    const Wheel(V3(16, 37.5), r: 3.4, thick: 22, tone: Tone.pad),
    const Block(V3(-15, 18.5), V3(6, 18.5), thick: 5, wide: 24),
    const Cable(V3(4, 112), handle: Handle.bar),
  ],
  work: const {Work.back, Work.upperArms},
  keys: const [
    Pose(
      at: V3(-2, 28),
      lean: -12,
      arms: Limb(at: V3(1, 83, 19), pole: V3(-0.6, -1, 0.5)),
      legs: Limb(at: V3(22, Bones.ankle, 9)),
      hold: 0.3,
      move: 1.0,
      back: 1.2,
    ),
    Pose(
      at: V3(-2, 28),
      lean: -18,
      arms: Limb(at: V3(1.5, 56.5, 19), pole: V3(-0.6, -1, 0.5)),
      legs: Limb(at: V3(22, Bones.ankle, 9)),
      hold: 0.25,
    ),
  ],
);

final _seatedRow = Motion(
  props: const [
    Block(V3(-18, 18), V3(16, 18), thick: 5, wide: 22),
    Rod(V3(-10, 15.5, 0), V3(-10, 0.8, 0), r: 1.4, tone: Tone.frame),
    Rod(V3(8, 15.5, 0), V3(8, 0.8, 0), r: 1.4, tone: Tone.frame),
    Rod(V3(-14, 0.8, 0), V3(50, 0.8, 0), r: 1.0, tone: Tone.frame),
    Block(V3(41.5, 3), V3(41.5, 24), thick: 3, wide: 26, tone: Tone.frame),
    Rod(V3(50, 0.8, 0), V3(50, 30, 0), r: 1.8, tone: Tone.frame),
    Cable(V3(48, 14), handle: Handle.single),
  ],
  work: const {Work.back, Work.upperArms},
  keys: const [
    Pose(
      at: V3(-4, 28.5),
      lean: 15,
      arms: Limb(at: V3(31, 38, 3), pole: V3(-1, -0.3, 0.3)),
      legs: Limb(at: V3(36, 12, 7), tilt: 75),
      hold: 0.3,
      move: 1.0,
      back: 1.2,
    ),
    Pose(
      at: V3(-4, 28.5),
      lean: -8,
      arms: Limb(at: V3(6, 38, 4), pole: V3(-1, -0.3, 0.3)),
      legs: Limb(at: V3(36, 12, 7), tilt: 75),
      hold: 0.3,
    ),
  ],
);

final _dumbbellRow = Motion(
  props: [
    const Rod(V3(-36, 18, -7), V3(-36, 0.8, -7), r: 1.4, tone: Tone.frame),
    const Rod(V3(10, 18, -7), V3(10, 0.8, -7), r: 1.4, tone: Tone.frame),
    const Block(V3(-46, 18), V3(19, 18), thick: 5, wide: 22, z: -7),
    const Dumbbells(neutral: true, left: false),
  ],
  work: const {Work.back, Work.upperArms},
  keys: const [
    Pose(
      at: V3(-15, 48.5),
      lean: 82,
      armL: Limb(at: V3(11, 22.2, -10), flat: true),
      armR: Limb(at: V3(10.5, 20.5, 9.5), pole: V3(-0.9, -0.5, 0.1)),
      legL: Limb(at: V3(-39.5, 23.5, -5), tilt: 194),
      legR: Limb(at: V3(-10, Bones.ankle, 12)),
      hold: 0.3,
      move: 0.9,
      back: 1.1,
    ),
    Pose(
      at: V3(-15, 48.5),
      lean: 82,
      armL: Limb(at: V3(11, 22.2, -10), flat: true),
      armR: Limb(at: V3(-3, 40, 10), pole: V3(-0.9, -0.5, 0.1)),
      legL: Limb(at: V3(-39.5, 23.5, -5), tilt: 194),
      legR: Limb(at: V3(-10, Bones.ankle, 12)),
      hold: 0.3,
    ),
  ],
);

final _barbellRow = Motion(
  props: const [Barbell()],
  work: const {Work.back, Work.upperArms},
  keys: const [
    Pose(
      at: V3(-10, 47),
      lean: 65,
      arms: Limb(at: V3(12.5, 25.8, 13), pole: V3(-1, -0.5, 0.3)),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.25,
      move: 0.8,
      back: 1.0,
    ),
    Pose(
      at: V3(-10, 47),
      lean: 65,
      arms: Limb(at: V3(11, 44, 13), pole: V3(-1, -0.5, 0.3)),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.3,
    ),
  ],
);

final _rearDeltFly = Motion(
  view: FigureView.frontQuarter,
  props: const [Dumbbells(neutral: true)],
  work: const {Work.shoulders, Work.back},
  keys: const [
    Pose(
      at: V3(-6, 47),
      lean: 70,
      arms: Limb(raise: 70, out: 10, bend: 14),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.25,
      move: 0.9,
      back: 1.2,
    ),
    Pose(
      at: V3(-6, 47),
      lean: 70,
      arms: Limb(raise: 86, out: 86, bend: 14),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.3,
    ),
  ],
);

final _facePull = Motion(
  view: FigureView.threeQuarter,
  props: [
    ..._tower(46, const V3(42, 86)),
    const Cable(V3(42, 86), handle: Handle.rope),
  ],
  work: const {Work.shoulders, Work.traps},
  keys: const [
    Pose(
      at: V3(-1, 51.5),
      lean: -4,
      arms: Limb(at: V3(29, 83, 5), pole: V3(-0.3, 0.5, 1)),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.25,
      move: 0.9,
      back: 1.1,
    ),
    Pose(
      at: V3(-1.5, 51.5),
      lean: -6,
      arms: Limb(at: V3(8, 88, 12), pole: V3(-0.3, 0.5, 1)),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.3,
    ),
  ],
);

/// A 45 degree back extension bench; the hips hinge over the pad.
final _backExtension = Motion(
  props: const [
    Block(V3(0.5, 30.1), V3(9.7, 39.3), thick: 5, wide: 26),
    Block(V3(-34.1, 10.1), V3(-24.2, 0.2), thick: 3, wide: 22, tone: Tone.frame),
    Wheel(V3(-29.1, 17.7), r: 2.6, thick: 20, tone: Tone.pad),
    Rod(V3(-29, 4), V3(3, 33), r: 1.6, tone: Tone.frame),
    Rod(V3(-36, 0.8, 0), V3(8, 0.8, 0), r: 1.0, tone: Tone.frame),
    Rod(V3(3, 33), V3(5, 0.8), r: 1.4, tone: Tone.frame),
  ],
  work: const {Work.lowerBack, Work.hips},
  pivot: const V3(5.2, 45.2),
  keys: const [
    Pose(
      at: V3(6.26, 46.26),
      lean: 45,
      arms: Limb(raise: 25, out: 12, bend: 125),
      legs: Limb(at: V3(-27.8, 12.2, 5), tilt: -45),
      hold: 0.4,
      move: 1.4,
      back: 1.0,
    ),
    Pose(
      at: V3(6.35, 44.24),
      lean: 125,
      spine: 12,
      arms: Limb(raise: 25, out: 12, bend: 125),
      legs: Limb(at: V3(-27.8, 12.2, 5), tilt: -45),
      hold: 0.25,
    ),
  ],
);

// Shoulders.

final _overheadPress = Motion(
  props: const [Barbell()],
  work: const {Work.shoulders, Work.upperArms},
  still: 2,
  keys: const [
    Pose(
      at: V3(0, 51.5),
      nod: -8,
      arms: Limb(at: V3(9, 81, 12), pole: V3(1, -0.6, 0.4)),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.3,
      move: 0.45,
      back: 0.7,
    ),
    Pose(
      at: V3(0, 51.5),
      nod: -15,
      arms: Limb(at: V3(8.5, 91, 12), pole: V3(1, -0.6, 0.4)),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      move: 0.55,
      back: 0.6,
    ),
    Pose(
      at: V3(0.5, 51.5),
      nod: 4,
      arms: Limb(at: V3(1, 111, 12), pole: V3(1, -0.6, 0.4)),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.35,
    ),
  ],
);

final _arnoldPress = Motion(
  view: FigureView.front,
  props: const [Dumbbells()],
  work: const {Work.shoulders, Work.upperArms},
  keys: const [
    Pose(arms: Limb(raise: 75, out: 10, bend: 140), legs: Limb(out: 5), hold: 0.3, move: 0.6, back: 0.7),
    Pose(arms: Limb(raise: 90, out: 80, bend: 90), legs: Limb(out: 5), move: 0.6, back: 0.7),
    Pose(arms: Limb(raise: 165, out: 40, bend: 15), legs: Limb(out: 5), hold: 0.3),
  ],
);

final _lateralRaise = Motion(
  view: FigureView.front,
  props: const [Dumbbells(neutral: true)],
  work: const {Work.shoulders},
  keys: const [
    Pose(arms: Limb(raise: 12, out: 85, bend: 10, turn: -70), legs: Limb(out: 5), hold: 0.25, move: 1.0, back: 1.3),
    Pose(arms: Limb(raise: 88, out: 80, bend: 12, turn: -70), legs: Limb(out: 5), hold: 0.25),
  ],
);

final _frontRaise = Motion(
  props: const [Dumbbells()],
  work: const {Work.shoulders},
  keys: const [
    Pose(arms: Limb(raise: 8, out: 6, bend: 6), legs: Limb(out: 4), hold: 0.25, move: 1.0, back: 1.3),
    Pose(arms: Limb(raise: 92, out: 6, bend: 6), legs: Limb(out: 4), hold: 0.25),
  ],
);

final _uprightRow = Motion(
  view: FigureView.front,
  props: const [Barbell(plate: 10)],
  work: const {Work.shoulders, Work.traps},
  keys: const [
    Pose(arms: Limb(at: V3(5, 45.5, 7), pole: V3(-0.2, 0.6, 1)), legs: Limb(out: 5), hold: 0.25, move: 0.9, back: 1.2),
    Pose(arms: Limb(at: V3(9, 72, 7), pole: V3(-0.2, 0.6, 1)), legs: Limb(out: 5), hold: 0.3),
  ],
);

final _shrugs = Motion(
  view: FigureView.front,
  props: const [Barbell(plate: 10)],
  work: const {Work.traps},
  keys: const [
    Pose(arms: Limb(raise: 3, out: 9, bend: 4), legs: Limb(out: 5), hold: 0.3, move: 0.7, back: 0.9),
    Pose(shrug: 1, arms: Limb(raise: 3, out: 9, bend: 4), legs: Limb(out: 5), hold: 0.45),
  ],
);

// Arms.

final _bicepCurl = Motion(
  props: const [Dumbbells()],
  work: const {Work.upperArms, Work.forearms},
  keys: const [
    Pose(arms: Limb(raise: 4, out: 7, bend: 6), hold: 0.25, move: 0.9, back: 1.2),
    Pose(arms: Limb(raise: 12, out: 7, bend: 138), hold: 0.2),
  ],
);

final _hammerCurl = Motion(
  props: const [Dumbbells(neutral: true)],
  work: const {Work.upperArms, Work.forearms},
  keys: const [
    Pose(arms: Limb(raise: 4, out: 9, bend: 6), hold: 0.25, move: 0.9, back: 1.2),
    Pose(arms: Limb(raise: 10, out: 9, bend: 132), hold: 0.2),
  ],
);

/// Seated, upper arms down a sloping pad in front.
final _preacherCurl = Motion(
  props: const [
    Block(V3(-20, 19.7), V3(2, 19.7), thick: 5, wide: 22),
    Block(V3(-9.44, 50.04), V3(7.12, 32.73), thick: 9, wide: 26),
    Rod(V3(-3, 35), V3(-6, 17), r: 1.4, tone: Tone.frame),
    Rod(V3(-8, 17.2), V3(-8, 0.8), r: 1.6, tone: Tone.frame),
    Rod(V3(-22, 0.8, 0), V3(6, 0.8, 0), r: 1.0, tone: Tone.frame),
    Barbell(plate: 7, half: 30),
  ],
  work: const {Work.upperArms},
  keys: const [
    Pose(
      at: V3(-8, 30),
      lean: 8,
      arms: Limb(raise: 52, out: 6, bend: 18),
      legs: Limb(at: V3(16, Bones.ankle, 9)),
      hold: 0.25,
      move: 0.9,
      back: 1.3,
    ),
    Pose(
      at: V3(-8, 30),
      lean: 8,
      arms: Limb(raise: 52, out: 6, bend: 132),
      legs: Limb(at: V3(16, Bones.ankle, 9)),
      hold: 0.2,
    ),
  ],
);

final _tricepsPushdown = Motion(
  props: [
    ..._tower(24, const V3(17, 108)),
    const Cable(V3(17, 108), handle: Handle.rope),
  ],
  work: const {Work.upperArms},
  keys: const [
    Pose(
      at: V3(-1, 51.5),
      lean: 10,
      arms: Limb(raise: 12, out: 8, bend: 100),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.25,
      move: 0.8,
      back: 1.1,
    ),
    Pose(
      at: V3(-1, 51.5),
      lean: 10,
      arms: Limb(raise: 6, out: 8, bend: 8, end: 10),
      legs: Limb(at: V3(0, Bones.ankle, 8)),
      hold: 0.3,
    ),
  ],
);

final _skullCrusher = Motion(
  props: [..._bench(-41, 14), const Barbell(plate: 8, half: 30)],
  work: const {Work.upperArms},
  keys: const [
    Pose(
      at: V3(6, 30.3),
      lean: -90,
      arms: Limb(raise: 100, bend: 5),
      legs: Limb(at: V3(30, Bones.ankle, 12), pole: V3(1, -0.8, 0)),
      hold: 0.25,
      move: 0.9,
      back: 1.2,
    ),
    Pose(
      at: V3(6, 30.3),
      lean: -90,
      arms: Limb(raise: 105, bend: 112),
      legs: Limb(at: V3(30, Bones.ankle, 12), pole: V3(1, -0.8, 0)),
      hold: 0.2,
    ),
  ],
);

final _overheadExtension = Motion(
  props: const [HeldDumbbell()],
  work: const {Work.upperArms},
  keys: const [
    Pose(arms: Limb(raise: 172, out: 12, bend: 12), legs: Limb(out: 4), hold: 0.25, move: 1.2, back: 0.9),
    Pose(arms: Limb(raise: 172, out: 12, bend: 140), legs: Limb(out: 4), hold: 0.2),
  ],
);

// Legs and hips.

/// Squat stance: feet a little wider than the hips.
const _squatFeet = Limb(at: V3(1, Bones.ankle, 8));

/// Hands holding a bar across the upper back.
const _backRack = Limb(at: V3(-7, -4, 20), on: Anchor.chest, pole: V3(-0.5, -0.7, 0.8));

/// Hands open under a bar resting on the front of the shoulders.
const _frontRack = Limb(at: V3(9, 1.5, 11.5), on: Anchor.chest, flat: true, tilt: 175, pole: V3(1, -0.6, 0.2));

final _backSquat = Motion(
  props: const [Barbell()],
  work: const {Work.thighs, Work.hips},
  keys: const [
    Pose(at: V3(-1, 51), lean: 6, arms: _backRack, legs: _squatFeet, hold: 0.3, move: 1.3, back: 0.9),
    Pose(at: V3(-10, 28), lean: 44, arms: _backRack, legs: _squatFeet, hold: 0.15),
  ],
);

final _frontSquat = Motion(
  props: const [Barbell()],
  work: const {Work.thighs, Work.hips},
  keys: const [
    Pose(at: V3(-1, 51), lean: 2, arms: _frontRack, legs: _squatFeet, hold: 0.3, move: 1.3, back: 0.9),
    Pose(at: V3(-10, 27), lean: 22, arms: _frontRack, legs: _squatFeet, hold: 0.15),
  ],
);

final _gobletSquat = Motion(
  props: const [HeldDumbbell(upright: true)],
  work: const {Work.thighs, Work.hips},
  keys: const [
    Pose(
      at: V3(-1, 51),
      lean: 3,
      arms: Limb(at: V3(9, -9, 2.2), on: Anchor.chest, pole: V3(0.6, -1, 0.4)),
      legs: _squatFeet,
      hold: 0.3,
      move: 1.3,
      back: 0.9,
    ),
    Pose(
      at: V3(-11, 26.5),
      lean: 28,
      arms: Limb(at: V3(9, -9, 2.2), on: Anchor.chest, pole: V3(0.6, -1, 0.4)),
      legs: _squatFeet,
      hold: 0.15,
    ),
  ],
);

final _bodyweightSquat = Motion(
  work: const {Work.thighs, Work.hips},
  keys: const [
    Pose(at: V3(-1, 51), lean: 3, arms: Limb(raise: 8, out: 6, bend: 12), legs: _squatFeet, hold: 0.2, move: 1.1, back: 0.8),
    Pose(at: V3(-12, 27.5), lean: 38, arms: Limb(raise: 128, out: 6, bend: 4), legs: _squatFeet, hold: 0.15),
  ],
);

final _thrusters = Motion(
  props: const [Barbell()],
  work: const {Work.thighs, Work.shoulders, Work.hips},
  still: 0.5,
  keys: const [
    Pose(at: V3(-10, 27), lean: 22, arms: _frontRack, legs: _squatFeet, hold: 0.1, move: 0.9, back: 0.9),
    Pose(
      at: V3(-0.5, 51),
      nod: 3,
      arms: Limb(at: V3(1, 110.5, 12), pole: V3(1, -0.6, 0.4)),
      legs: _squatFeet,
      hold: 0.25,
    ),
  ],
);

/// Hands resting on the hips, elbows out.
const _handsOnHips = Limb(at: V3(1, 4, 11.5), on: Anchor.hips, pole: V3(-0.4, 0, 1));

final _lunges = Motion(
  work: const {Work.thighs, Work.hips},
  keys: const [
    Pose(
      at: V3(1, 46.5),
      lean: 3,
      arms: _handsOnHips,
      legR: Limb(at: V3(22, Bones.ankle, 6)),
      legL: Limb(at: V3(-20, 10.8, -6), tilt: -75, pole: V3(0.3, -1, 0)),
      hold: 0.25,
      move: 1.1,
      back: 0.9,
    ),
    Pose(
      at: V3(2, 31),
      lean: 4,
      arms: _handsOnHips,
      legR: Limb(at: V3(22, Bones.ankle, 6)),
      legL: Limb(at: V3(-20, 10.8, -6), tilt: -75, pole: V3(0.3, -1, 0)),
      hold: 0.2,
    ),
  ],
);

final _bulgarianSplitSquat = Motion(
  props: [..._bench(-47, -28, top: 24.2, z: -6), const Dumbbells(neutral: true)],
  work: const {Work.thighs, Work.hips},
  keys: const [
    Pose(
      at: V3(-3, 47.5),
      lean: 10,
      arms: Limb(raise: 4, out: 7, bend: 8),
      legR: Limb(at: V3(14, Bones.ankle, 6)),
      legL: Limb(at: V3(-30, 26.5, -6), tilt: 192, pole: V3(0.3, -1, 0)),
      hold: 0.25,
      move: 1.2,
      back: 0.9,
    ),
    Pose(
      at: V3(-4, 29),
      lean: 16,
      arms: Limb(raise: 4, out: 7, bend: 8),
      legR: Limb(at: V3(14, Bones.ankle, 6)),
      legL: Limb(at: V3(-30, 26.5, -6), tilt: 192, pole: V3(0.3, -1, 0)),
      hold: 0.2,
    ),
  ],
);

/// Up onto the box: the back foot pushes off its toes before it leaves the
/// floor, then the knee comes up at the top.
final _stepUps = Motion(
  props: const [Block(V3(14, 10), V3(42, 10), thick: 20, wide: 30, tone: Tone.frame)],
  work: const {Work.thighs, Work.hips},
  still: 2,
  keys: const [
    Pose(
      at: V3(4, 50),
      lean: 12,
      armL: Limb(raise: 28, out: 6, bend: 30),
      armR: Limb(raise: -18, out: 6, bend: 15),
      legR: Limb(at: V3(23, 23.5, 6)),
      legL: Limb(at: V3(0, Bones.ankle, -6)),
      hold: 0.2,
      move: 0.5,
      back: 0.5,
    ),
    Pose(
      at: V3(11, 54),
      lean: 10,
      armL: Limb(raise: 12, out: 6, bend: 25),
      armR: Limb(raise: 4, out: 6, bend: 22),
      legR: Limb(at: V3(23, 23.5, 6)),
      legL: Limb(at: V3(1.9, 7.45, -6), tilt: -30),
      move: 0.55,
      back: 0.5,
    ),
    Pose(
      at: V3(23, 71.6),
      lean: 2,
      armL: Limb(raise: -15, out: 6, bend: 20),
      armR: Limb(raise: 30, out: 6, bend: 35),
      legR: Limb(at: V3(23, 23.5, 6)),
      legL: Limb(raise: 85, bend: 92, end: 10),
      hold: 0.3,
    ),
  ],
);

final _deadlift = Motion(
  props: const [Barbell()],
  work: const {Work.hips, Work.lowerBack, Work.thighs},
  keys: const [
    Pose(
      at: V3(-14.7, 33.1),
      lean: 62,
      arms: Limb(at: V3(6.5, 12.5, 13.5)),
      legs: Limb(at: V3(0, Bones.ankle, 7)),
      hold: 0.35,
      move: 0.7,
      back: 0.8,
    ),
    Pose(
      at: V3(-12.8, 45.8),
      lean: 55,
      arms: Limb(at: V3(6.5, 28, 13.5)),
      legs: Limb(at: V3(0, Bones.ankle, 7)),
      move: 0.6,
      back: 0.7,
    ),
    Pose(
      at: V3(-1, 51),
      lean: -2,
      arms: Limb(at: V3(4, 44.5, 13.5)),
      legs: Limb(at: V3(0, Bones.ankle, 7)),
      hold: 0.4,
    ),
  ],
);

final _romanianDeadlift = Motion(
  props: const [Barbell()],
  work: const {Work.hips, Work.thighs, Work.lowerBack},
  keys: const [
    Pose(
      at: V3(-1, 51),
      arms: Limb(at: V3(4, 44.5, 12)),
      legs: Limb(at: V3(0, Bones.ankle, 7)),
      hold: 0.3,
      move: 1.4,
      back: 1.0,
    ),
    Pose(
      at: V3(-16, 46.7),
      lean: 78,
      arms: Limb(at: V3(3.5, 22.5, 12)),
      legs: Limb(at: V3(0, Bones.ankle, 7)),
      hold: 0.2,
    ),
  ],
);

final _legCurl = Motion(
  props: const [
    Block(V3(-27, 26), V3(36, 26), thick: 5, wide: 24),
    Rod(V3(-20, 23.5), V3(-20, 0.8), r: 1.5, tone: Tone.frame),
    Rod(V3(28, 23.5), V3(28, 0.8), r: 1.5, tone: Tone.frame),
    Rod(V3(-34, 0.8, 0), V3(34, 0.8, 0), r: 1.0, tone: Tone.frame),
    Rod(V3(-30, 23), V3(-20, 12), r: 1.3, tone: Tone.frame),
    ShinRoller(pivot: V3(-30, 23)),
  ],
  work: const {Work.thighs},
  keys: const [
    Pose(
      at: V3(-4, 35),
      lean: 88,
      nod: -20,
      arms: Limb(at: V3(37, 22, 13)),
      legs: Limb(out: 2),
      hold: 0.2,
      move: 0.9,
      back: 1.3,
    ),
    Pose(
      at: V3(-4, 35),
      lean: 88,
      nod: -20,
      arms: Limb(at: V3(37, 22, 13)),
      legs: Limb(out: 2, bend: 118),
      hold: 0.25,
    ),
  ],
);

final _legExtension = Motion(
  props: const [
    Block(V3(-16, 26), V3(14, 26), thick: 5, wide: 26),
    Block(V3(-19.6, 58.8), V3(-15.6, 30.1), thick: 5, wide: 26),
    Rod(V3(-4, 23.5), V3(-4, 0.8), r: 1.8, tone: Tone.frame),
    Rod(V3(-18, 0.8, 0), V3(22, 0.8, 0), r: 1.0, tone: Tone.frame),
    ShinRoller(front: true, pivot: V3(18.2, 34)),
  ],
  work: const {Work.thighs},
  keys: const [
    Pose(
      at: V3(-6, 35.5),
      lean: -8,
      arms: Limb(at: V3(-2, 30, 16), pole: V3(-1, 0, 0.6)),
      legs: Limb(raise: 82, out: 3, bend: 92, end: -5),
      hold: 0.2,
      move: 0.9,
      back: 1.3,
    ),
    Pose(
      at: V3(-6, 35.5),
      lean: -8,
      arms: Limb(at: V3(-2, 30, 16), pole: V3(-1, 0, 0.6)),
      legs: Limb(raise: 82, out: 3, bend: 6, end: -5),
      hold: 0.3,
    ),
  ],
);

/// A 45 degree leg press: the sled rides on the feet.
final _legPress = Motion(
  props: [
    Block(V3(-40.5, 30.8), V3(-12.6, 11.3), thick: 5, wide: 26),
    Block(V3(-18, 10.3), V3(0, 10.3), thick: 5, wide: 26),
    Rod(V3(-9, 7.8), V3(-9, 0.8), r: 1.6, tone: Tone.frame),
    Rod(V3(-30, 22), V3(-30, 0.8), r: 1.6, tone: Tone.frame),
    Rod(V3(-36, 0.8, 0), V3(50, 0.8, 0), r: 1.0, tone: Tone.frame),
    for (final z in [-18.0, 18.0]) ...[
      Rod(V3(10, 33, z), V3(48, 71, z), r: 1.4, tone: Tone.frame),
      Rod(V3(48, 71, z), V3(50, 0.8, z), r: 1.4, tone: Tone.frame),
      Rod(V3(10, 33, z), V3(10, 0.8, z), r: 1.4, tone: Tone.frame),
    ],
    const Block(V3(7.8, -3.3), V3(0.3, 15.2), thick: 5, wide: 30, tone: Tone.frame, on: Anchor.feet),
  ],
  work: const {Work.thighs, Work.hips},
  keys: const [
    Pose(
      at: V3(-10, 22),
      lean: -55,
      arms: Limb(at: V3(-6, 20, 17)),
      legs: Limb(at: V3(13, 43, 9), tilt: 112),
      hold: 0.2,
      move: 1.0,
      back: 1.3,
    ),
    Pose(
      at: V3(-10, 22),
      lean: -55,
      arms: Limb(at: V3(-6, 20, 17)),
      legs: Limb(at: V3(24, 54, 9), tilt: 112),
      hold: 0.3,
    ),
  ],
);

final _gluteBridge = Motion(
  props: [_mat(-50, 36)],
  work: const {Work.hips, Work.thighs},
  pivot: const V3(-29, 10.6),
  keys: const [
    Pose(
      at: V3(0, 10.6),
      lean: -90,
      arms: Limb(at: V3(2, 3.5, 13), flat: true),
      legs: Limb(at: V3(22, 4.7, 7), pole: V3(1, -0.3, 0)),
      hold: 0.25,
      move: 0.9,
      back: 1.1,
    ),
    Pose(
      at: V3(-4.4, 26),
      lean: -122,
      arms: Limb(at: V3(2, 3.5, 13), flat: true),
      legs: Limb(at: V3(22, 4.7, 7), pole: V3(1, -0.3, 0)),
      hold: 0.45,
    ),
  ],
);

final _hipThrust = Motion(
  props: [..._bench(-62, -30, top: 21), const Barbell()],
  work: const {Work.hips, Work.thighs},
  pivot: const V3(-33, 28.5),
  keys: const [
    Pose(
      at: V3(-10.8, 9.9),
      lean: -50,
      arms: Limb(at: V3(7.5, -2, 14), on: Anchor.hips, pole: V3(-0.5, -1, 0.6)),
      legs: Limb(at: V3(18, Bones.ankle, 8), pole: V3(1, -0.3, 0)),
      hold: 0.2,
      move: 0.9,
      back: 1.1,
    ),
    Pose(
      at: V3(-4, 28.5),
      lean: -90,
      arms: Limb(at: V3(7.5, -2, 14), on: Anchor.hips, pole: V3(-0.5, -1, 0.6)),
      legs: Limb(at: V3(18, Bones.ankle, 8), pole: V3(1, -0.3, 0)),
      hold: 0.4,
    ),
  ],
);

/// On the edge of a step with a dumbbell in each hand: the heels drop below
/// the step, then rise as high as they go on the balls of the feet.
final _calfRaise = Motion(
  props: const [
    Block(V3(4, 4.5), V3(24, 4.5), thick: 9, wide: 30, tone: Tone.frame),
    Dumbbells(neutral: true),
  ],
  work: const {Work.calves},
  keys: const [
    Pose(
      at: V3(0, 59.2),
      arms: Limb(raise: 4, out: 9, bend: 8),
      legs: Limb(at: V3(0, 10.84, 7), tilt: 10),
      hold: 0.25,
      move: 0.7,
      back: 1.0,
    ),
    Pose(
      at: V3(2.95, 65.7),
      arms: Limb(raise: 4, out: 9, bend: 8),
      legs: Limb(at: V3(2.87, 17.33, 7), tilt: -38),
      hold: 0.45,
    ),
  ],
);

// Core.

final _plank = Motion(
  props: [_mat(-52, 52)],
  work: const {Work.core},
  pivot: const V3(-42, 0),
  keys: [
    _prone(7, toeX: -42, arms: const Limb(raise: 83, out: 4, bend: 90), hold: 0.8, move: 1.6),
    _prone(7, toeX: -42, arms: const Limb(raise: 83, out: 4, bend: 90), spine: 4, hold: 0.8, move: 1.6),
  ],
);

/// On the left side, propped on a straight left arm, facing the viewer.
final _sidePlank = Motion(
  props: [_mat(-55, 40)],
  work: const {Work.core},
  keys: const [
    Pose(
      at: V3(0, 28.75 + _onMat),
      yaw: -90,
      roll: -64,
      armL: Limb(at: V3(27, 2.2 + _onMat, 3), flat: true),
      armR: Limb(raise: 90, out: 90, bend: 4),
      legs: Limb(),
      hold: 1.2,
      move: 1.3,
    ),
    Pose(
      at: V3(0, 28.75 + _onMat),
      yaw: -90,
      roll: -64,
      armL: Limb(at: V3(27, 2.2 + _onMat, 3), flat: true),
      armR: Limb(raise: 12, out: 30, bend: 30),
      legs: Limb(),
      hold: 0.8,
      move: 1.3,
    ),
  ],
);

final _hangingLegRaise = Motion(
  props: _pullUpBar(),
  work: const {Work.core},
  keys: const [
    Pose(
      at: V3(3.5, 63.2),
      arms: Limb(at: V3(3, 122, 15), pole: V3(0.3, -1, 0.8)),
      legs: Limb(raise: 5, bend: 4, end: 20),
      hold: 0.3,
      move: 1.1,
      back: 1.3,
    ),
    Pose(
      at: V3(1.5, 65),
      lean: -6,
      spine: 14,
      arms: Limb(at: V3(3, 122, 15), pole: V3(0.3, -1, 0.8)),
      legs: Limb(raise: 92, bend: 4, end: 20),
      hold: 0.3,
    ),
  ],
);

final _crunches = Motion(
  props: [_mat(-50, 36)],
  work: const {Work.core},
  keys: const [
    Pose(
      at: V3(0, 9.4 + _onMat),
      lean: -90,
      arms: Limb(at: V3(-3, 10, 6), on: Anchor.chest, pole: V3(0.3, 0.2, 1)),
      legs: Limb(at: V3(22, Bones.ankle + _onMat, 7), pole: V3(1, -0.3, 0)),
      hold: 0.2,
      move: 0.8,
      back: 1.0,
    ),
    Pose(
      at: V3(0, 9.4 + _onMat),
      lean: -90,
      spine: 42,
      nod: 12,
      arms: Limb(at: V3(-3, 10, 6), on: Anchor.chest, pole: V3(0.3, 0.2, 1)),
      legs: Limb(at: V3(22, Bones.ankle + _onMat, 7), pole: V3(1, -0.3, 0)),
      hold: 0.3,
    ),
  ],
);

final _russianTwist = Motion(
  view: FigureView.threeQuarter,
  props: [_mat(-40, 50), const Ball()],
  work: const {Work.core},
  keys: const [
    Pose(
      at: V3(0, 9.6 + _onMat),
      lean: -45,
      spine: 10,
      twist: 35,
      arms: Limb(at: V3(16, -12, 5.5), on: Anchor.chest, pole: V3(0, -1, 0.6)),
      legs: Limb(raise: 75, bend: 70, end: 10),
      hold: 0.15,
      move: 0.8,
    ),
    Pose(
      at: V3(0, 9.6 + _onMat),
      lean: -45,
      spine: 10,
      twist: -35,
      arms: Limb(at: V3(16, -12, 5.5), on: Anchor.chest, pole: V3(0, -1, 0.6)),
      legs: Limb(raise: 75, bend: 70, end: 10),
      hold: 0.15,
    ),
  ],
);

final _abWheel = Motion(
  props: [
    _mat(-52, -6),
    const Wheel(V3.zero, r: 5, thick: 4, on: Anchor.hands),
    const Rod(V3(0, 0, -9), V3(0, 0, 9), r: 0.9, on: Anchor.hands),
  ],
  work: const {Work.core},
  pivot: const V3(-18, 5.9),
  keys: const [
    Pose(
      at: V3(-17.5, 30),
      lean: 74,
      arms: Limb(at: V3(8, 5, 7)),
      legs: Limb(at: V3(-41, 4.3, 6), tilt: 195, pole: V3(1, -0.2, 0)),
      hold: 0.3,
      move: 1.4,
      back: 1.1,
    ),
    Pose(
      at: V3(2.3, 19.3),
      lean: 95,
      arms: Limb(at: V3(58, 5, 7)),
      legs: Limb(at: V3(-41, 4.3, 6), tilt: 195, pole: V3(1, -0.2, 0)),
      hold: 0.2,
    ),
  ],
);

/// Lying on the back, opposite arm and leg reach out in turn.
final _deadBug = Motion(
  props: [_mat(-62, 50)],
  work: const {Work.core},
  loop: true,
  keys: const [
    Pose(
      at: V3(0, 9.4 + _onMat),
      lean: -90,
      arms: Limb(raise: 90, out: 4, bend: 4),
      legs: Limb(raise: 90, bend: 90, end: -10),
      hold: 0.25,
      move: 1.0,
    ),
    Pose(
      at: V3(0, 9.4 + _onMat),
      lean: -90,
      armR: Limb(raise: 168, out: 4, bend: 4),
      armL: Limb(raise: 90, out: 4, bend: 4),
      legL: Limb(raise: 14, bend: 4, end: 10),
      legR: Limb(raise: 90, bend: 90, end: -10),
      hold: 0.3,
      move: 1.0,
    ),
    Pose(
      at: V3(0, 9.4 + _onMat),
      lean: -90,
      arms: Limb(raise: 90, out: 4, bend: 4),
      legs: Limb(raise: 90, bend: 90, end: -10),
      hold: 0.25,
      move: 1.0,
    ),
    Pose(
      at: V3(0, 9.4 + _onMat),
      lean: -90,
      armL: Limb(raise: 168, out: 4, bend: 4),
      armR: Limb(raise: 90, out: 4, bend: 4),
      legR: Limb(raise: 14, bend: 4, end: 10),
      legL: Limb(raise: 90, bend: 90, end: -10),
      hold: 0.3,
      move: 1.0,
    ),
  ],
);

final _mountainClimbers = Motion(
  work: const {Work.core, Work.thighs},
  loop: true,
  keys: [
    _prone(15.8, arms: const Limb(at: V3(31, 2.4, 11), flat: true, pole: V3(-0.8, -0.6, 0.5)), move: 0.32).copyWith(
      legR: const Limb(at: V3(6, 9.6, 5), tilt: -50, lift: 4),
      legL: const Limb(at: V3(-41.4, 10.5, -5), tilt: -70, lift: 4),
    ),
    _prone(15.8, arms: const Limb(at: V3(31, 2.4, 11), flat: true, pole: V3(-0.8, -0.6, 0.5)), move: 0.32).copyWith(
      legL: const Limb(at: V3(6, 9.6, -5), tilt: -50, lift: 4),
      legR: const Limb(at: V3(-41.4, 10.5, 5), tilt: -70, lift: 4),
    ),
  ],
);

// Full body.

final _kettlebellSwing = Motion(
  props: const [Kettlebell()],
  work: const {Work.hips, Work.thighs},
  keys: const [
    Pose(
      at: V3(-12, 44),
      lean: 58,
      arms: Limb(raise: 38, out: 4, bend: 4),
      legs: Limb(at: V3(0, Bones.ankle, 10)),
      hold: 0.05,
      move: 0.55,
      back: 0.6,
    ),
    Pose(
      at: V3(-1, 51.6),
      lean: -4,
      arms: Limb(raise: 88, out: 4, bend: 4),
      legs: Limb(at: V3(0, Bones.ankle, 10)),
      hold: 0.12,
    ),
  ],
);

/// Floor, pull, then catch in the front rack; then the bar goes back down.
final _powerClean = Motion(
  props: const [Barbell()],
  work: const {Work.hips, Work.thighs, Work.traps},
  loop: true,
  still: 2,
  keys: const [
    Pose(
      at: V3(-14.7, 33.1),
      lean: 62,
      arms: Limb(at: V3(6.5, 12.5, 12.5)),
      legs: Limb(at: V3(0, Bones.ankle, 7)),
      hold: 0.35,
      move: 0.55,
    ),
    Pose(
      at: V3(1.5, 55.5),
      lean: -8,
      shrug: 1,
      arms: Limb(at: V3(4, 52.5, 12.5)),
      legs: Limb(at: V3(2, 7.8, 7), tilt: -32),
      move: 0.3,
    ),
    Pose(
      at: V3(-7, 41),
      lean: 12,
      arms: _frontRack,
      legs: Limb(at: V3(0, Bones.ankle, 9)),
      hold: 0.45,
      move: 1.1,
    ),
  ],
);

/// Squat with hands down, jump the feet back to a plank, back in, jump up.
final _burpees = Motion(
  work: const {Work.thighs, Work.chest, Work.core},
  loop: true,
  keys: [
    const Pose(
      at: V3(0, 60),
      arms: Limb(raise: 170, out: 15, bend: 8),
      legs: Limb(at: V3(0, Bones.ankle, 7), tilt: -25),
      hold: 0.05,
      move: 0.4,
    ),
    const Pose(
      at: V3(-8, 26),
      lean: 82,
      arms: Limb(at: V3(22, 2.4, 10), flat: true, pole: V3(-0.8, -0.6, 0.5)),
      legs: Limb(at: V3(0, Bones.ankle, 7)),
      hold: 0.05,
      move: 0.3,
    ),
    _prone(15.8, toeX: -49, arms: const Limb(at: V3(22, 2.4, 10), flat: true, pole: V3(-0.8, -0.6, 0.5)), hold: 0.15, move: 0.3)
        .copyWith(
          legL: const Limb(at: V3(-50.4, 10.5, -5), tilt: -70, lift: 6),
          legR: const Limb(at: V3(-50.4, 10.5, 5), tilt: -70, lift: 6),
        ),
    const Pose(
      at: V3(-8, 26),
      lean: 82,
      arms: Limb(at: V3(22, 2.4, 10), flat: true, pole: V3(-0.8, -0.6, 0.5)),
      legs: Limb(at: V3(0, Bones.ankle, 7), lift: 6),
      hold: 0.05,
      move: 0.45,
    ),
  ],
);

/// A seated forward fold, easing a little deeper on each breath out.
final _stretching = Motion(
  props: [_mat(-24, 62)],
  work: const {Work.thighs, Work.lowerBack},
  keys: const [
    Pose(
      at: V3(0, 9.6 + _onMat),
      lean: 30,
      spine: 12,
      arms: Limb(at: V3(36, 14, 8)),
      legs: Limb(at: V3(45, 4.8, 6), tilt: 90, pole: V3(-0.5, 1, 0)),
      hold: 0.8,
      move: 2.0,
    ),
    Pose(
      at: V3(0, 9.6 + _onMat),
      lean: 56,
      spine: 30,
      nod: 18,
      arms: Limb(at: V3(50, 10, 7)),
      legs: Limb(at: V3(45, 4.8, 6), tilt: 90, pole: V3(-0.5, 1, 0)),
      hold: 1.2,
      move: 2.0,
    ),
  ],
);

// Cardio.

/// A walking stride in place, as on a treadmill: the planted foot slides
/// back while the other swings through. The arms swing with elbows bent by
/// [bend], or hang [still] (carrying something).
List<Pose> _walkCycle({required double step, Limb? still, double bend = 20, double lean = 3, double shrug = 0}) {
  Limb fore() => still ?? Limb(raise: 26, out: 6, bend: bend + 10);
  Limb aft() => still ?? Limb(raise: -22, out: 6, bend: bend);
  Limb mid() => still ?? Limb(raise: 2, out: 6, bend: bend);
  return [
    Pose(
      at: const V3(0, 50),
      lean: lean,
      shrug: shrug,
      legR: const Limb(at: V3(14, 3.8, 6), tilt: 12),
      legL: const Limb(at: V3(-15, 7.4, -6), tilt: -30),
      armR: aft(),
      armL: fore(),
      move: step,
    ),
    Pose(
      at: const V3(0, 51.6),
      lean: lean,
      shrug: shrug,
      legR: const Limb(at: V3(0, Bones.ankle, 6)),
      legL: const Limb(raise: 30, bend: 70, end: -12),
      armR: mid(),
      armL: mid(),
      move: step,
    ),
    Pose(
      at: const V3(0, 50),
      lean: lean,
      shrug: shrug,
      legL: const Limb(at: V3(14, 3.8, -6), tilt: 12),
      legR: const Limb(at: V3(-15, 7.4, 6), tilt: -30),
      armL: aft(),
      armR: fore(),
      move: step,
    ),
    Pose(
      at: const V3(0, 51.6),
      lean: lean,
      shrug: shrug,
      legL: const Limb(at: V3(0, Bones.ankle, -6)),
      legR: const Limb(raise: 30, bend: 70, end: -12),
      armR: mid(),
      armL: mid(),
      move: step,
    ),
  ];
}

final _briskWalk = Motion(
  loop: true,
  flow: Flow.smooth,
  work: const {Work.thighs, Work.calves},
  keys: _walkCycle(step: 0.28, bend: 55),
);

final _farmersWalk = Motion(
  loop: true,
  flow: Flow.smooth,
  props: const [Dumbbells(neutral: true)],
  work: const {Work.forearms, Work.traps, Work.core},
  keys: _walkCycle(step: 0.36, still: const Limb(raise: 2, out: 12, bend: 4), lean: 0, shrug: 0.2),
);

final _running = Motion(
  loop: true,
  flow: Flow.smooth,
  work: const {Work.thighs, Work.calves},
  keys: const [
    Pose(
      at: V3(0, 49),
      lean: 9,
      legR: Limb(at: V3(9, 4.2, 5), tilt: 8),
      legL: Limb(raise: -12, bend: 105, end: 25),
      armL: Limb(raise: 48, out: 8, bend: 95),
      armR: Limb(raise: -38, out: 8, bend: 80),
      move: 0.2,
    ),
    Pose(
      at: V3(0, 50.5),
      lean: 9,
      legR: Limb(at: V3(-14, 8.2, 5), tilt: -35),
      legL: Limb(raise: 55, bend: 100, end: 15),
      armL: Limb(raise: 10, out: 8, bend: 90),
      armR: Limb(raise: 0, out: 8, bend: 88),
      move: 0.2,
    ),
    Pose(
      at: V3(0, 49),
      lean: 9,
      legL: Limb(at: V3(9, 4.2, -5), tilt: 8),
      legR: Limb(raise: -12, bend: 105, end: 25),
      armR: Limb(raise: 48, out: 8, bend: 95),
      armL: Limb(raise: -38, out: 8, bend: 80),
      move: 0.2,
    ),
    Pose(
      at: V3(0, 50.5),
      lean: 9,
      legL: Limb(at: V3(-14, 8.2, -5), tilt: -35),
      legR: Limb(raise: 55, bend: 100, end: 15),
      armR: Limb(raise: 10, out: 8, bend: 90),
      armL: Limb(raise: 0, out: 8, bend: 88),
      move: 0.2,
    ),
  ],
);

/// Arms turning the rope at the hips, elbows in.
const _ropeArms = Limb(raise: 12, out: 22, bend: 65, turn: 55);

final _jumpRope = Motion(
  view: FigureView.front,
  loop: true,
  props: const [JumpRope()],
  work: const {Work.calves, Work.shoulders},
  keys: const [
    Pose(at: V3(0, 55.5), arms: _ropeArms, legs: Limb(out: 3, raise: 4, bend: 8, end: 30), move: 0.24),
    Pose(at: V3(0, 51.68), arms: _ropeArms, legs: Limb(out: 3, raise: 6, bend: 12, end: -4), move: 0.24),
  ],
);

/// Jumping jacks, the usual picture of an interval workout.
final _jumpingJacks = Motion(
  view: FigureView.front,
  loop: true,
  work: const {Work.thighs, Work.shoulders},
  keys: const [
    Pose(at: V3(0, 51.9), arms: Limb(raise: 6, out: 85, bend: 6), legs: Limb(raise: 1, out: 90, turn: -90), hold: 0.05, move: 0.2),
    Pose(at: V3(0, 55.5), arms: Limb(raise: 90, out: 85, bend: 6), legs: Limb(raise: 10, out: 90, turn: -90, end: 25), move: 0.2),
    Pose(at: V3(0, 49.6), arms: Limb(raise: 168, out: 85, bend: 8), legs: Limb(raise: 18, out: 90, turn: -90), hold: 0.05, move: 0.2),
    Pose(at: V3(0, 55.5), arms: Limb(raise: 90, out: 85, bend: 6), legs: Limb(raise: 10, out: 90, turn: -90, end: 25), move: 0.2),
  ],
);

/// Bottom bracket and crank length of the bike.
const _crankAt = V3(2, 15);
const _crankR = 8.5;

/// Feet on the pedals as the crank turns once a cycle.
Pose _pedalling(Pose p, double phase) {
  final a = -2 * math.pi * phase;
  Limb foot(double ang, double z) => Limb(
        at: V3(_crankAt.x + _crankR * math.cos(ang) - 5, _crankAt.y + _crankR * math.sin(ang) + 3.5, z),
        tilt: -10 + 12 * math.sin(ang),
      );
  return p.copyWith(legR: foot(a, 6), legL: foot(a + math.pi, -6));
}

final _cycling = Motion(
  loop: true,
  flow: Flow.steady,
  drive: _pedalling,
  props: const [
    Wheel(V3(-30, 17), r: 17, ring: true, tone: Tone.metal),
    Wheel(V3(38, 17), r: 17, ring: true, tone: Tone.metal),
    Rod(V3(2, 15), V3(-13, 44), r: 1.2, tone: Tone.frame),
    Rod(V3(-13, 42), V3(28, 46), r: 1.2, tone: Tone.frame),
    Rod(V3(2, 15), V3(28, 44), r: 1.4, tone: Tone.frame),
    Rod(V3(28, 47), V3(38, 17), r: 1.1, tone: Tone.frame),
    Rod(V3(2, 15), V3(-30, 17), r: 1.0, tone: Tone.frame),
    Rod(V3(-12, 41), V3(-30, 17), r: 1.0, tone: Tone.frame),
    Rod(V3(28, 46), V3(31, 54), r: 1.1, tone: Tone.frame),
    Rod(V3(31, 54, -10), V3(31, 54, 10), r: 1.0, tone: Tone.frame),
    Block(V3(-24, 44.6), V3(-12, 44.6), thick: 3, wide: 8),
    Crank(_crankAt, r: _crankR),
  ],
  work: const {Work.thighs, Work.calves},
  keys: const [
    Pose(at: V3(-14, 52), lean: 40, arms: Limb(at: V3(31, 55.5, 9)), move: 0.45),
    Pose(at: V3(-14, 52), lean: 40, arms: Limb(at: V3(31, 55.5, 9)), move: 0.45),
  ],
);

/// Feet ride the pedals round an oval; the hands push and pull the handles.
Pose _striding(Pose p, double phase) {
  final a = -2 * math.pi * phase;
  Limb foot(double ang, double z) => Limb(at: V3(2 + 13 * math.cos(ang), 16 + 4 * math.sin(ang), z), tilt: 6 * math.sin(ang));
  Limb hand(double ang, double z) => Limb(at: V3(21 - 7 * math.cos(ang), 63, z), pole: const V3(-0.8, -0.8, 0.4));
  return p.copyWith(legR: foot(a, 6), legL: foot(a + math.pi, -6), armR: hand(a, 13), armL: hand(a + math.pi, -13));
}

final _elliptical = Motion(
  loop: true,
  flow: Flow.steady,
  drive: _striding,
  props: const [
    Rod(V3(-44, 0.8, 0), V3(30, 0.8, 0), r: 1.2, tone: Tone.frame),
    Wheel(V3(-38, 16), r: 9, thick: 6, tone: Tone.frame),
    Rod(V3(26, 0.8, 0), V3(26, 40, 0), r: 1.8, tone: Tone.frame),
    Block(V3(-5, -4.6), V3(11, -4.6), thick: 2, wide: 8, tone: Tone.frame, on: Anchor.rightFoot),
    Rod(V3(-4, -5), V3(-38, 16, 7), r: 1.1, tone: Tone.frame, on: Anchor.rightFoot, onB: Anchor.world),
    Block(V3(-5, -4.6), V3(11, -4.6), thick: 2, wide: 8, tone: Tone.frame, on: Anchor.leftFoot),
    Rod(V3(-4, -5), V3(-38, 16, -7), r: 1.1, tone: Tone.frame, on: Anchor.leftFoot, onB: Anchor.world),
    Rod(V3(26, 36, 13), V3.zero, r: 1.2, tone: Tone.frame, onB: Anchor.rightHand),
    Rod(V3(26, 36, -13), V3.zero, r: 1.2, tone: Tone.frame, onB: Anchor.leftHand),
  ],
  work: const {Work.thighs, Work.hips},
  keys: const [
    Pose(at: V3(-3, 60), lean: 4, move: 0.6),
    Pose(at: V3(-3, 60), lean: 4, move: 0.6),
  ],
);

final _stairClimber = Motion(
  loop: true,
  flow: Flow.steady,
  props: const [
    Steps(V3(-7, 0), rise: 9, run: 14, count: 2),
    Rod(V3(-16, 0, -17), V3(-4, 66, -17), r: 1.4, tone: Tone.frame),
    Rod(V3(-4, 66, -17), V3(18, 66, -17), r: 1.3, tone: Tone.frame),
    Rod(V3(-16, 0, 17), V3(-4, 66, 17), r: 1.4, tone: Tone.frame),
    Rod(V3(-4, 66, 17), V3(18, 66, 17), r: 1.3, tone: Tone.frame),
  ],
  work: const {Work.thighs, Work.hips, Work.calves},
  keys: const [
    Pose(
      at: V3(2, 60),
      lean: 6,
      arms: Limb(at: V3(10, 66, 15)),
      legR: Limb(at: V3(14, 21.5, 6)),
      legL: Limb(at: V3(0, 12.5, -6)),
      move: 0.5,
    ),
    Pose(
      at: V3(2, 60),
      lean: 6,
      arms: Limb(at: V3(10, 66, 15)),
      legR: Limb(at: V3(0, 12.5, 6)),
      legL: Limb(at: V3(14, 21.5, -6), lift: 6),
      move: 0.5,
    ),
  ],
);

final _rowing = Motion(
  loop: true,
  props: const [
    Rod(V3(-40, 11), V3(44, 11), r: 1.4, tone: Tone.frame),
    Rod(V3(-38, 11), V3(-38, 0.8), r: 1.4, tone: Tone.frame),
    Rod(V3(44, 11), V3(46, 0.8), r: 1.6, tone: Tone.frame),
    Block(V3(34.4, 8.6), V3(42.4, 20.1), thick: 3, wide: 24, tone: Tone.frame),
    Wheel(V3(50, 22), r: 9, thick: 10),
    Block(V3(-7, -9), V3(7, -9), thick: 5, wide: 16, on: Anchor.hips),
    Cable(V3(47, 25)),
  ],
  work: const {Work.back, Work.thighs, Work.upperArms},
  keys: const [
    Pose(
      at: V3(6, 21.5),
      lean: 16,
      arms: Limb(at: V3(41, 29, 4)),
      legs: Limb(at: V3(32, 14, 6), tilt: 55),
      hold: 0.1,
      move: 0.7,
    ),
    Pose(
      at: V3(-13.5, 21.5),
      lean: -22,
      arms: Limb(at: V3(-4, 36, 6), pole: V3(-1, -0.3, 0.3)),
      legs: Limb(at: V3(32, 14, 6), tilt: 55),
      hold: 0.15,
      move: 0.5,
    ),
    Pose(
      at: V3(-13, 21.5),
      lean: 20,
      arms: Limb(at: V3(22, 29, 4)),
      legs: Limb(at: V3(32, 14, 6), tilt: 55),
      move: 0.9,
    ),
  ],
);

/// Front crawl: arms turn over in opposition, small fast kicks, the body rolls.
Pose _crawl(Pose p, double phase) {
  // The pull sweeps under the body from reaching ahead to the hip; the
  // recovery lifts the elbow high over the back (an out of more than 90
  // points the arm up, away from the water) while the forearm leads on.
  Limb arm(double ph) {
    final w = ph % 1;
    if (w < 0.5) return Limb(raise: 180 - 360 * w, out: 8, bend: 30 * math.sin(2 * math.pi * w));
    final v = math.sin(math.pi * (w - 0.5) * 2);
    return Limb(raise: 360 * (w - 0.5), out: 8 + 136 * v, bend: 90 * v);
  }

  Limb leg(double ph) => Limb(raise: 7 * math.sin(2 * math.pi * 3 * ph), out: 3, bend: 10 + 8 * math.cos(2 * math.pi * 3 * ph), end: 55);
  return p.copyWith(
    armR: arm(phase),
    armL: arm(phase + 0.5),
    legR: leg(phase),
    legL: leg(phase + 1 / 6),
    roll: 24 * math.sin(2 * math.pi * phase),
  );
}

final _swimming = Motion(
  loop: true,
  flow: Flow.steady,
  drive: _crawl,
  still: 1.5,
  props: const [Water(level: 34, from: -66, to: 64)],
  work: const {Work.back, Work.shoulders, Work.thighs},
  keys: const [
    Pose(at: V3(-12, 30), lean: 90, nod: -10, move: 0.8),
    Pose(at: V3(-12, 30), lean: 90, nod: -10, move: 0.8),
  ],
);

/// A figure standing tall and breathing, for names the library doesn't know.
final genericMotion = Motion(
  view: FigureView.threeQuarter,
  keys: const [
    Pose(arms: Limb(raise: 6, out: 14, bend: 12), legs: Limb(out: 5), hold: 0.4, move: 1.6),
    Pose(arms: Limb(raise: 8, out: 16, bend: 16), legs: Limb(out: 5), shrug: 0.25, hold: 0.3, move: 1.6),
  ],
);

/// Every library exercise's motion, by its name in the library.
final motionLibrary = <String, Motion>{
  'Rear delt fly': _rearDeltFly,
  'Dips': _dips,
  'Incline dumbbell press': _inclinePress,
  'Close-grip bench press': _closeGripBench,
  'Dumbbell bench press': _dumbbellBench,
  'Bench press': _benchPress,
  'Chest fly': _chestFly,
  'Push-ups': _pushUp,
  'Romanian deadlift': _romanianDeadlift,
  'Deadlift': _deadlift,
  'Pull-ups': _pullUp,
  'Lat pulldown': _latPulldown,
  'Seated cable row': _seatedRow,
  'Dumbbell row': _dumbbellRow,
  'Upright row': _uprightRow,
  'Barbell row': _barbellRow,
  'Face pull': _facePull,
  'Back extension': _backExtension,
  'Arnold press': _arnoldPress,
  'Overhead press': _overheadPress,
  'Lateral raise': _lateralRaise,
  'Front raise': _frontRaise,
  'Shrugs': _shrugs,
  'Leg curl': _legCurl,
  'Leg extension': _legExtension,
  'Leg press': _legPress,
  'Bulgarian split squat': _bulgarianSplitSquat,
  'Goblet squat': _gobletSquat,
  'Front squat': _frontSquat,
  'Bodyweight squats': _bodyweightSquat,
  'Back squat': _backSquat,
  'Lunges': _lunges,
  'Step-ups': _stepUps,
  'Glute bridge': _gluteBridge,
  'Hip thrust': _hipThrust,
  'Calf raise': _calfRaise,
  'Hammer curl': _hammerCurl,
  'Preacher curl': _preacherCurl,
  'Bicep curl': _bicepCurl,
  'Triceps pushdown': _tricepsPushdown,
  'Skull crusher': _skullCrusher,
  'Overhead triceps extension': _overheadExtension,
  'Side plank': _sidePlank,
  'Plank': _plank,
  'Hanging leg raise': _hangingLegRaise,
  'Crunches': _crunches,
  'Russian twist': _russianTwist,
  'Ab wheel': _abWheel,
  'Dead bug': _deadBug,
  'Mountain climbers': _mountainClimbers,
  'Kettlebell swing': _kettlebellSwing,
  'Power clean': _powerClean,
  'Thrusters': _thrusters,
  'Burpees': _burpees,
  "Farmer's walk": _farmersWalk,
  'Stretching': _stretching,
  'Jump rope': _jumpRope,
  'Rowing machine': _rowing,
  'Cycling': _cycling,
  'Stair climber': _stairClimber,
  'Elliptical': _elliptical,
  'Swimming': _swimming,
  'HIIT intervals': _jumpingJacks,
  'Running': _running,
  'Brisk walk': _briskWalk,
};
