import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/art/ojas_mark.dart';

/// What a mark was drawn with.
OjasMarkPainter _painterOf(WidgetTester tester, Finder mark) => tester
    .widget<CustomPaint>(find.descendant(of: mark, matching: find.byType(CustomPaint)))
    .painter! as OjasMarkPainter;

/// The pixels of a mark.
class _Pixels {
  _Pixels(this.width, this.bytes);

  final int width;
  final ByteData bytes;

  Color at(int x, int y) {
    final i = (y * width + x) * 4;
    return Color.fromARGB(bytes.getUint8(i + 3), bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
  }

  /// Every pixel the mark fully covers.
  Iterable<Color> get solid sync* {
    for (var i = 0; i < bytes.lengthInBytes; i += 4) {
      if (bytes.getUint8(i + 3) == 255) {
        yield Color.fromARGB(255, bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
      }
    }
  }

  static Future<_Pixels> of(WidgetTester tester, Widget mark) async {
    final key = GlobalKey();
    await tester.pumpWidget(Center(child: RepaintBoundary(key: key, child: mark)));
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final pixels = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      final width = image.width;
      image.dispose();
      return _Pixels(width, bytes!);
    });
    return pixels!;
  }
}

/// Points of the icon's 108-unit grid, in the middle of a part of the
/// drawing, each with the colour the design has there.
const _meals = Offset(68.5, 29.5); // amber, #FFA956
const _workout = Offset(79.5, 45.5); // coral red, #FE5763
const _plan = Offset(79.5, 64.5); // magenta, #D4418E
const _sleep = Offset(45.5, 81.5); // violet, #8A6FF4
const _water = Offset(26.5, 46.5); // sky blue, #5CCAFE
const _study = Offset(46.5, 26.5); // teal green, #61D1A3
const _chest = Offset(55.5, 44.5); // the runner's pearl, #F2EFFF
const _farArm = Offset(65.5, 44.5); // the far arm, lavender, #BAB4F4
const _face = Offset(38.5, 54.5); // the dial's face, #1E1E5A

void main() {
  testWidgets('draws in colour and in one colour, with and without its tile', (tester) async {
    final semantics = tester.ensureSemantics();
    const ink = Color(0xFF2B3A67);
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: IconTheme(
        data: IconThemeData(color: ink),
        child: Wrap(
          children: [
            OjasMark(key: Key('colour tile'), semanticLabel: 'OjasTrack'),
            OjasMark(key: Key('colour bare'), size: 24, tile: false),
            OjasMark(key: Key('one tile'), size: 96, monochrome: true),
            OjasMark(key: Key('one bare'), size: 32, tile: false, monochrome: true),
            OjasMark(key: Key('one red'), tile: false, monochrome: true, color: Color(0xFFFF0000)),
          ],
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.byType(OjasMark), findsNWidgets(5));
    expect(find.bySemanticsLabel('OjasTrack'), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('one tile'))), const Size.square(96));

    OjasMarkPainter painter(String key) => _painterOf(tester, find.byKey(Key(key)));
    expect(painter('colour tile').frame, OjasMarkFrame.tile);
    expect(painter('colour tile').color, isNull);
    expect(painter('colour bare').frame, OjasMarkFrame.bare);
    // One colour takes the runner's pearl on the tile, the icon colour
    // without it, and the colour it is given before either.
    expect(painter('one tile').color, OjasMarkPainter.pearl);
    expect(painter('one bare').color, ink);
    expect(painter('one red').color, const Color(0xFFFF0000));
    semantics.dispose();
  });

  testWidgets('in colour: the day in its colours round the dial, and the runner, on the night-blue tile', (tester) async {
    // On the tile, 144 px are 2 px to each unit, from 18 to 90.
    final p = await _Pixels.of(tester, const OjasMark(size: 144));
    Color at(Offset unit) => p.at(((unit.dx - 18) * 2).floor(), ((unit.dy - 18) * 2).floor());

    final meals = at(_meals);
    expect(meals.r, greaterThan(0.9), reason: 'meals are amber');
    expect(meals.g, inInclusiveRange(0.5, 0.8));
    expect(meals.b, lessThan(0.45));

    final workout = at(_workout);
    expect(workout.r, greaterThan(0.9), reason: 'the workout is coral red');
    expect(workout.g, lessThan(0.45));
    expect(workout.b, lessThan(0.5));

    final plan = at(_plan);
    expect(plan.r, greaterThan(0.7), reason: 'the plan is magenta');
    expect(plan.g, lessThan(0.35));
    expect(plan.b, inInclusiveRange(0.45, 0.7));

    final sleep = at(_sleep);
    expect(sleep.b, greaterThan(0.85), reason: 'sleep is violet');
    expect(sleep.r, inInclusiveRange(0.4, 0.65));
    expect(sleep.g, lessThan(0.55));

    final water = at(_water);
    expect(water.b, greaterThan(0.9), reason: 'water is sky blue');
    expect(water.g, greaterThan(0.7));
    expect(water.r, lessThan(0.5));

    final study = at(_study);
    expect(study.g, greaterThan(0.7), reason: 'study is teal green');
    expect(study.r, lessThan(0.5));
    expect(study.b, inInclusiveRange(0.5, 0.75));

    final chest = at(_chest);
    expect(chest.r, greaterThan(0.9), reason: 'the runner is pearl white');
    expect(chest.g, greaterThan(0.9));
    expect(chest.b, greaterThan(0.95));

    final arm = at(_farArm);
    expect(arm.b, greaterThan(0.9), reason: 'the far arm is a deeper lavender');
    expect(arm.r, inInclusiveRange(0.6, 0.85));

    final face = at(_face);
    expect(face.computeLuminance(), lessThan(0.05), reason: 'the dial face is deep night blue');
    expect(face.b, greaterThan(face.r));

    final night = at(const Offset(30.5, 84.5));
    expect(night.a, 1);
    expect(night.b, greaterThan(night.r));
    expect(night.computeLuminance(), lessThan(0.03));

    expect(p.at(0, 0).a, 0, reason: 'the corners are round');
  });

  testWidgets('in one colour, only that colour: the day as one band and the runner, with clear space between', (tester) async {
    const ink = Color(0xFF336699);
    // Bare, the mark fills the box: 132 px are 2 px to each unit of the
    // icon's grid, from 21 to 87 (the launcher's safe circle of 66).
    final p = await _Pixels.of(tester, const OjasMark(size: 132, tile: false, monochrome: true, color: ink));
    Color at(double x, double y) => p.at(((x - 21) * 2).floor(), ((y - 21) * 2).floor());
    expect(p.solid, isNotEmpty);
    expect(p.solid.every((c) => c == ink), isTrue);

    expect(at(54.5, 25.5), ink, reason: 'the band at noon');
    expect(at(54.5, 81.5), ink, reason: 'the band at midnight');
    expect(at(24.5, 54.5), ink, reason: 'the band at six in the morning');
    expect(at(_chest.dx, _chest.dy), ink, reason: 'the runner');
    expect(at(40.5, 40.5).a, 0, reason: 'between the runner and the band');
    expect(at(70.5, 60.5).a, 0, reason: 'between the front foot and the band');
    expect(p.at(0, 0).a, 0, reason: 'outside the mark');
  });

  testWidgets('the status-bar icon: the runner leaving an open dial, in the one colour', (tester) async {
    const ink = Color(0xFFFFFFFF);
    // 48 px are 2 px to each unit of the glyph's 24-unit square.
    final p = await _Pixels.of(tester, const CustomPaint(size: Size.square(48), painter: OjasGlyphPainter(ink)));
    Color at(double x, double y) => p.at((x * 2).floor(), (y * 2).floor());
    expect(p.solid, isNotEmpty);
    expect(p.solid.every((c) => c == ink), isTrue);
    expect(at(12.25, 12.25), ink, reason: 'the runner');
    expect(at(1.75, 12.25), ink, reason: 'the dial on the left');
    expect(at(6.25, 12.25).a, 0, reason: 'between the runner and the dial');
    expect(at(0.25, 0.25).a, 0, reason: 'outside the dial');
  });

  group('the living mark', () {
    final mark = find.byType(LivingOjasMark);

    testWidgets('the mark comes together, then the glow breathes', (tester) async {
      await tester.pumpWidget(const Center(child: LivingOjasMark(size: 100)));
      expect(_painterOf(tester, mark).frame, OjasMarkFrame.tile);
      expect(_painterOf(tester, mark).rise, 0, reason: 'not together yet at first');

      await tester.pump(LivingOjasMark.riseFor ~/ 2);
      expect(_painterOf(tester, mark).rise, inExclusiveRange(0, 1));

      await tester.pump(LivingOjasMark.riseFor ~/ 2);
      expect(_painterOf(tester, mark).rise, 1);
      expect(_painterOf(tester, mark).glow, 1);

      // Then it breathes: over a breath and a bit, the glow dims to its
      // lowest and comes back to full, while the mark stays together.
      const step = Duration(milliseconds: 50);
      final glows = <double>[];
      for (var t = Duration.zero; t < LivingOjasMark.breathFor * 1.25; t += step) {
        await tester.pump(step);
        glows.add(_painterOf(tester, mark).glow);
        expect(_painterOf(tester, mark).rise, 1);
      }
      final low = glows.reduce(math.min);
      expect(low, closeTo(1 - LivingOjasMark.breathDepth, 0.005));
      expect(glows.sublist(glows.indexOf(low)).reduce(math.max), greaterThan(0.995));
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'it goes on breathing');
      expect(tester.takeException(), isNull);
    });

    testWidgets('stands still with animations off', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: LivingOjasMark(size: 100, semanticLabel: 'OjasTrack')),
        ),
      ));
      expect(_painterOf(tester, mark).rise, 1);
      expect(_painterOf(tester, mark).glow, 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.bySemanticsLabel('OjasTrack'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('animations turned off midway put the mark together at once', (tester) async {
      Widget at({required bool still}) => MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: const Center(child: LivingOjasMark(size: 100)),
          );
      await tester.pumpWidget(at(still: false));
      await tester.pump(LivingOjasMark.riseFor ~/ 3);
      expect(_painterOf(tester, mark).rise, inExclusiveRange(0, 1));

      await tester.pumpWidget(at(still: true));
      expect(_painterOf(tester, mark).rise, 1);
      expect(_painterOf(tester, mark).glow, 1);
      await tester.pump(LivingOjasMark.breathFor);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('early on, the day has lit up only from midnight, and the runner is not there yet', (tester) async {
      // A fifth of the way in (260 ms): sleep is lit and water is lighting,
      // the rest of the day is still dark, and the runner comes later.
      final p = await _Pixels.of(tester, const CustomPaint(
        size: Size.square(144),
        painter: OjasMarkPainter(rise: 0.2),
      ));
      Color at(Offset unit) => p.at(((unit.dx - 18) * 2).floor(), ((unit.dy - 18) * 2).floor());
      expect(at(_sleep).b, greaterThan(0.7), reason: 'sleep, at midnight, is lit');
      expect(at(_meals).r, lessThan(0.45), reason: 'meals, at noon, are not yet');
      expect(at(_plan).r, lessThan(0.45), reason: 'nor is the plan, last of the day');
      expect(at(_chest).computeLuminance(), lessThan(0.1), reason: 'the runner is not there yet');
    });

    testWidgets('at the bottom of a breath the glow is dimmer, and the runner and the day hold still', (tester) async {
      Future<_Pixels> at(double glow) =>
          _Pixels.of(tester, CustomPaint(size: const Size.square(144), painter: OjasMarkPainter(glow: glow)));
      final full = await at(1);
      final low = await at(1 - LivingOjasMark.breathDepth);
      Color pick(_Pixels p, Offset unit) => p.at(((unit.dx - 18) * 2).floor(), ((unit.dy - 18) * 2).floor());
      // Behind the runner's chest, to the right, the glow lights the dial's face.
      const glowAt = Offset(66.5, 50.5);
      expect(pick(low, glowAt).computeLuminance(), lessThan(pick(full, glowAt).computeLuminance()));
      expect(pick(low, _chest), pick(full, _chest));
      expect(pick(low, _water), pick(full, _water));
    });
  });
}
