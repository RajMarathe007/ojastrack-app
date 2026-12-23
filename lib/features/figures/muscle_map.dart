import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../domain/exercise_muscles.dart';

/// Front and back views of the body side by side, with the muscles an
/// exercise works: the main ones strong, the helpers light.
class MuscleMap extends StatelessWidget {
  const MuscleMap({super.key, required this.work, this.height = 200, this.highlight, this.captions = true});

  final MuscleWork work;

  /// Height of the two figures, not counting their captions. Given less
  /// width than that needs (a narrow phone, large text in the captions), the
  /// whole map shrinks to fit rather than running over.
  final double height;

  /// The colour of worked muscles; the workout colour unless given.
  final Color? highlight;

  /// Shows "Front" and "Back" under the figures.
  final bool captions;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final colors = MuscleColors.of(context, highlight: highlight);
    final figureWidth = height * _figureW / _figureH;
    final label = context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w600);
    Widget view(BodySide side) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: figureWidth,
              height: height,
              child: CustomPaint(painter: MuscleMapPainter(work: work, side: side, colors: colors)),
            ),
            if (captions) ...[
              const SizedBox(height: 6),
              Text(side == BodySide.front ? 'Front' : 'Back', style: label),
            ],
          ],
        );
    return Semantics(
      container: true,
      label: describeMuscles(work),
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [view(BodySide.front), SizedBox(width: height * 0.1), view(BodySide.back)],
            ),
          ),
        ),
      ),
    );
  }
}

/// A key to the muscle map: the main muscles, then the ones that help.
class MuscleLegend extends StatelessWidget {
  const MuscleLegend({super.key, required this.work, this.highlight});

  final MuscleWork work;
  final Color? highlight;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final colors = MuscleColors.of(context, highlight: highlight);
    final secondary = [for (final r in work.secondary) if (!work.primary.contains(r)) r];
    Widget row(Color swatch, String title, List<MuscleRegion> regions) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 12,
                height: 12,
                margin: const EdgeInsets.only(top: 3, right: 10),
                decoration: BoxDecoration(color: swatch, borderRadius: BorderRadius.circular(4)),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '$title  ', style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: regions.map((r) => r.label).join(', '), style: TextStyle(color: k.inkMuted)),
                  ]),
                  style: context.text.bodyMedium,
                ),
              ),
            ],
          ),
        );
    if (work.isEmpty) {
      return Text('No muscle map for this one yet.', style: context.text.bodyMedium?.copyWith(color: k.inkMuted));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (work.primary.isNotEmpty) row(colors.primary, 'Main', work.primary.toList()),
        if (secondary.isNotEmpty) row(colors.secondary, 'Helping', secondary),
      ],
    );
  }
}

/// A sentence for screen readers saying which muscles [work] marks.
String describeMuscles(MuscleWork work) {
  String names(Iterable<MuscleRegion> rs) {
    final list = [for (final r in rs) r.label.toLowerCase()];
    if (list.length < 2) return list.join();
    return '${list.sublist(0, list.length - 1).join(', ')} and ${list.last}';
  }

  if (work.isEmpty) return 'Muscle map';
  final secondary = work.secondary.where((r) => !work.primary.contains(r));
  final main = 'Muscle map: works ${names(work.primary)}';
  return secondary.isEmpty ? main : '$main, with help from ${names(secondary)}';
}

/// The colours a muscle map is drawn in.
@immutable
class MuscleColors {
  const MuscleColors({required this.body, required this.muscle, required this.primary, required this.secondary});

  /// The app's look, with worked muscles in [highlight] (the workout colour
  /// unless given).
  factory MuscleColors.of(BuildContext context, {Color? highlight}) {
    final k = context.k;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hi = highlight ?? KColors.workout;
    return MuscleColors(
      body: k.ink.withValues(alpha: dark ? 0.11 : 0.08),
      muscle: k.ink.withValues(alpha: dark ? 0.17 : 0.14),
      primary: hi,
      secondary: Color.lerp(k.ink.withValues(alpha: dark ? 0.17 : 0.14), hi.withValues(alpha: 0.5), 0.8)!,
    );
  }

  /// The silhouette, the muscles not in use, and the main and helping ones.
  final Color body, muscle, primary, secondary;

  @override
  bool operator ==(Object other) =>
      other is MuscleColors &&
      other.body == body &&
      other.muscle == muscle &&
      other.primary == primary &&
      other.secondary == secondary;

  @override
  int get hashCode => Object.hash(body, muscle, primary, secondary);
}

// The figures are drawn on a grid 100 wide and 200 tall, the body's middle
// at x = 0. Shapes are given for the right half and mirrored.
const _figureW = 84.0;
const _figureH = 202.0;
const _area = Rect.fromLTRB(-50, -5, 50, 207);

/// Paints one view of the muscle map.
class MuscleMapPainter extends CustomPainter {
  MuscleMapPainter({required this.work, required this.side, required this.colors});

  final MuscleWork work;
  final BodySide side;
  final MuscleColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / _figureW, size.height / _figureH);
    canvas.save();
    canvas.translate(size.width / 2, (size.height - _figureH * s) / 2);
    canvas.scale(s);
    _drawBody(canvas);
    final regions = side == BodySide.front ? _frontRegions : _backRegions;
    // Thin gaps between muscles, cut into a layer so the body shows through.
    canvas.saveLayer(_area, Paint());
    for (final (region, shapes) in regions) {
      final main = work.primary.contains(region);
      final fill = main
          ? colors.primary
          : work.secondary.contains(region)
              ? colors.secondary
              : colors.muscle;
      for (final shape in shapes) {
        // Shapes on the middle line (the traps) are already whole.
        final whole = shape.getBounds().left < 0;
        for (final path in [shape, if (!whole) _mirror(shape)]) {
          canvas.drawPath(path, Paint()..color = fill);
          if (main) {
            final box = path.getBounds();
            canvas.drawPath(
              path,
              Paint()
                ..shader = ui.Gradient.radial(
                  Offset(box.left + box.width * 0.35, box.top + box.height * 0.3),
                  math.max(box.width, box.height) * 0.9,
                  [Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0)],
                ),
            );
          }
          canvas.drawPath(
            path,
            Paint()
              ..blendMode = BlendMode.clear
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.9,
          );
        }
      }
    }
    canvas.restore();
    canvas.restore();
  }

  void _drawBody(Canvas canvas) {
    final pieces = <Path>[
      Path()..addOval(Rect.fromCenter(center: const Offset(0, 13), width: 20, height: 24)),
      Path()..addRRect(RRect.fromLTRBR(-5.5, 20, 5.5, 34, const Radius.circular(3))),
      _smooth(_mirrorAround(_torso)),
      for (final (a, ra, b, rb) in _limbs) ...[_capsule(a, ra, b, rb), _capsule(_flip(a), ra, _flip(b), rb)],
      for (final (c, w, h) in [
        (const Offset(36.5, 119), 8.0, 13.0),
        (const Offset(12.5, 163), 13.5, 24.0),
        (const Offset(11.5, 194), 9.0, side == BodySide.front ? 8.0 : 9.0),
      ]) ...[
        Path()..addOval(Rect.fromCenter(center: c, width: w, height: h)),
        Path()..addOval(Rect.fromCenter(center: _flip(c), width: w, height: h)),
      ],
    ];
    // Drawn solid in a layer that is then faded as one, so overlapping
    // pieces don't darken where they meet.
    canvas.saveLayer(_area, Paint()..color = Colors.black.withValues(alpha: colors.body.a));
    final solid = Paint()..color = colors.body.withValues(alpha: 1);
    for (final piece in pieces) {
      canvas.drawPath(piece, solid);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(MuscleMapPainter old) => old.work != work || old.side != side || old.colors != colors;
}

// ---- Shapes ----

/// The torso's right half, from the top of the chest round to the crotch.
const _torso = <Offset>[
  Offset(0, 28),
  Offset(7, 28.5),
  Offset(16, 31.2),
  Offset(25, 33.8),
  Offset(29.4, 38.4),
  Offset(26, 47),
  Offset(22, 58),
  Offset(18.5, 74),
  Offset(18.2, 86),
  Offset(21, 98),
  Offset(21.5, 108),
  Offset(14, 113),
  Offset(0, 115),
];

/// Upper arm, forearm, thigh and shin: (start, radius, end, radius).
const _limbs = <(Offset, double, Offset, double)>[
  (Offset(27, 41), 6.6, Offset(30.6, 76), 5.0),
  (Offset(30.5, 77), 5.0, Offset(35, 110), 3.6),
  (Offset(11.5, 108), 10.5, Offset(11.2, 149), 6.2),
  (Offset(11.2, 150), 6.0, Offset(11.2, 188), 3.4),
];

List<(MuscleRegion, List<Path>)> get _frontRegions => [
      (
        MuscleRegion.chest,
        [
          _smooth(const [
            Offset(1.6, 37.4), Offset(8, 35.8), Offset(16, 36.4), Offset(21.4, 38.8), Offset(25, 43.4), //
            Offset(21.6, 47.4), Offset(16.4, 53.6), Offset(9, 56.4), Offset(2.2, 54.8),
          ]),
        ],
      ),
      (
        MuscleRegion.frontDelts,
        [
          _smooth(const [
            Offset(21.4, 35.4), Offset(26, 34.6), Offset(28.8, 39), Offset(29, 46.2), //
            Offset(26.8, 52.4), Offset(23.8, 48), Offset(21.8, 41.8),
          ]),
        ],
      ),
      (
        MuscleRegion.sideDelts,
        [
          _smooth(const [
            Offset(27.6, 35.2), Offset(30.8, 38.2), Offset(32.8, 44.2), Offset(31.4, 50.8), //
            Offset(29.4, 50.6), Offset(29.8, 43.6), Offset(29, 39.2),
          ]),
        ],
      ),
      (
        MuscleRegion.biceps,
        [
          _smooth(const [
            Offset(25.4, 52.6), Offset(28.8, 51.4), Offset(31.6, 57.6), Offset(31.8, 67.6), //
            Offset(29.8, 74), Offset(27.2, 72.2), Offset(25.4, 63),
          ]),
        ],
      ),
      (
        MuscleRegion.forearms,
        [
          _smooth(const [
            Offset(29.2, 80.4), Offset(33, 79.6), Offset(35.4, 87.6), Offset(35.6, 99.4), //
            Offset(34.4, 106.4), Offset(32.4, 104.6), Offset(30, 92.4),
          ]),
        ],
      ),
      (
        MuscleRegion.abs,
        [
          for (final (top, bottom) in const [(59.0, 68.2), (69.6, 78.6), (80.0, 89.0)])
            Path()..addRRect(RRect.fromLTRBR(1.2, top, 8.4, bottom, const Radius.circular(2.6))),
          _smooth(const [Offset(1.2, 90.6), Offset(8.2, 90.6), Offset(7.6, 101), Offset(3.6, 108), Offset(1.2, 106.6)]),
        ],
      ),
      (
        MuscleRegion.obliques,
        [
          _smooth(const [
            Offset(10.6, 60.4), Offset(17.6, 61.6), Offset(19.4, 72), Offset(18.4, 85.4), //
            Offset(14.6, 96.4), Offset(10.4, 93), Offset(10.4, 76),
          ]),
        ],
      ),
      (
        MuscleRegion.quads,
        [
          _smooth(const [
            Offset(6.4, 112.4), Offset(12.6, 108.8), Offset(19.4, 111.8), Offset(20.8, 122.6), //
            Offset(18.6, 134.6), Offset(14.8, 144.6), Offset(11.2, 147.8), Offset(8, 145), //
            Offset(6.2, 137), Offset(6.4, 124),
          ]),
        ],
      ),
      (
        MuscleRegion.adductors,
        [
          _smooth(const [
            Offset(1.6, 115.4), Offset(5.4, 113), Offset(6.2, 122.6), Offset(5.4, 134.4), //
            Offset(3.4, 132.4), Offset(1.8, 123),
          ]),
        ],
      ),
      (
        MuscleRegion.calves,
        [
          _smooth(const [
            Offset(6.8, 156), Offset(11.8, 152.4), Offset(17.4, 158), Offset(17.8, 169.6), //
            Offset(14.6, 180.4), Offset(10.4, 178.4), Offset(7, 168.4),
          ]),
        ],
      ),
    ];

List<(MuscleRegion, List<Path>)> get _backRegions => [
      (
        MuscleRegion.traps,
        [
          _smooth(_mirrorAround(const [
            Offset(0, 25.6), Offset(5.4, 28.4), Offset(13.6, 31.6), Offset(21, 35.4), //
            Offset(14.6, 41.6), Offset(8, 53.6), Offset(0, 63.4),
          ])),
        ],
      ),
      (
        MuscleRegion.rearDelts,
        [
          _smooth(const [
            Offset(21.2, 36.2), Offset(26.2, 34.8), Offset(29, 39.4), Offset(29.2, 46.4), //
            Offset(26.8, 52.4), Offset(23.6, 48.6), Offset(21.4, 42.4),
          ]),
        ],
      ),
      (
        MuscleRegion.sideDelts,
        [
          _smooth(const [
            Offset(27.6, 35.2), Offset(30.8, 38.2), Offset(32.8, 44.2), Offset(31.4, 50.8), //
            Offset(29.4, 50.6), Offset(29.8, 43.6), Offset(29, 39.2),
          ]),
        ],
      ),
      (
        MuscleRegion.triceps,
        [
          _smooth(const [
            Offset(25.2, 51.6), Offset(29, 50.6), Offset(31.8, 57.4), Offset(31.6, 69), //
            Offset(29.6, 75), Offset(27, 73.2), Offset(25.2, 62.6),
          ]),
        ],
      ),
      (
        MuscleRegion.forearms,
        [
          _smooth(const [
            Offset(29.2, 80.4), Offset(33, 79.6), Offset(35.4, 87.6), Offset(35.6, 99.4), //
            Offset(34.4, 106.4), Offset(32.4, 104.6), Offset(30, 92.4),
          ]),
        ],
      ),
      (
        MuscleRegion.lats,
        [
          _smooth(const [
            Offset(10, 46.8), Offset(21.4, 45.6), Offset(22.4, 55.4), Offset(20, 69.6), //
            Offset(15.6, 83.4), Offset(9.6, 89.6), Offset(6, 80), Offset(7.8, 62),
          ]),
        ],
      ),
      (
        MuscleRegion.lowerBack,
        [
          _smooth(const [
            Offset(1.2, 75.4), Offset(6.4, 72.6), Offset(8.6, 85.6), Offset(8, 97.6), //
            Offset(3.4, 100.6), Offset(1.2, 92),
          ]),
        ],
      ),
      (
        MuscleRegion.glutes,
        [
          _smooth(const [
            Offset(1.6, 102), Offset(8, 98.6), Offset(16, 99.6), Offset(20.8, 105), Offset(21, 113), //
            Offset(17.4, 120.4), Offset(10, 122.6), Offset(3.4, 120), Offset(1.6, 112),
          ]),
        ],
      ),
      (
        MuscleRegion.hamstrings,
        [
          _smooth(const [
            Offset(4.4, 125), Offset(11.4, 123.6), Offset(18.6, 126.6), Offset(18.6, 135.6), //
            Offset(15.2, 144.6), Offset(11.4, 148.4), Offset(7.6, 145.4), Offset(5, 139), Offset(3.8, 131.6),
          ]),
        ],
      ),
      (
        MuscleRegion.calves,
        [
          _smooth(const [
            Offset(5.8, 154.4), Offset(11.6, 150.6), Offset(17.6, 155.8), Offset(18.4, 166.2), //
            Offset(15.4, 177), Offset(11.2, 181), Offset(7.4, 177.4), Offset(5.4, 165),
          ]),
        ],
      ),
    ];

Offset _flip(Offset p) => Offset(-p.dx, p.dy);

Path _mirror(Path p) => p.transform(Matrix4.diagonal3Values(-1, 1, 1).storage);

/// A right-half outline (top to bottom on the middle line) joined to its
/// mirror image, so it goes all the way round.
List<Offset> _mirrorAround(List<Offset> half) => [
      ...half,
      for (final p in half.reversed.skip(1).take(half.length - 2)) _flip(p),
    ];

/// A smooth closed curve through [pts] (Catmull-Rom, drawn as cubics).
Path _smooth(List<Offset> pts) {
  final n = pts.length;
  final path = Path()..moveTo(pts[0].dx, pts[0].dy);
  for (var i = 0; i < n; i++) {
    final p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n];
    final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  return path..close();
}

/// A tapered capsule round two circles.
Path _capsule(Offset a, double ra, Offset b, double rb) {
  final v = b - a;
  final dist = v.distance;
  final theta = math.atan2(v.dy, v.dx);
  final alpha = math.acos(((ra - rb) / dist).clamp(-1.0, 1.0));
  Offset at(Offset c, double r, double ang) => c + Offset(math.cos(ang), math.sin(ang)) * r;
  final start = at(a, ra, theta + alpha);
  final p2 = at(b, rb, theta + alpha);
  final p4 = at(a, ra, theta - alpha);
  return Path()
    ..moveTo(start.dx, start.dy)
    ..lineTo(p2.dx, p2.dy)
    ..arcTo(Rect.fromCircle(center: b, radius: rb), theta + alpha, -2 * alpha, false)
    ..lineTo(p4.dx, p4.dy)
    ..arcTo(Rect.fromCircle(center: a, radius: ra), theta - alpha, -(2 * math.pi - 2 * alpha), false)
    ..close();
}
