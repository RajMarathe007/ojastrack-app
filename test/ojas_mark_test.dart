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

/// The pixels of [mark], one to each logical pixel.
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
    // One colour takes the star's cream on the tile, the icon colour
    // without it, and the colour it is given before either.
    expect(painter('one tile').color, OjasMarkPainter.starCream);
    expect(painter('one bare').color, ink);
    expect(painter('one red').color, const Color(0xFFFF0000));
    semantics.dispose();
  });

  testWidgets('in one colour, only that colour: the ring, the star and the light, with clear space between', (tester) async {
    const ink = Color(0xFF336699);
    // Bare, the mark fills the box: 132 px are 2 px to each unit of the
    // icon's grid, from 21 to 87 (the launcher's safe circle of 66).
    final p = await _Pixels.of(tester, const OjasMark(size: 132, tile: false, monochrome: true, color: ink));
    int px(double unit) => ((unit - 21) * 2).floor();
    expect(p.solid, isNotEmpty);
    expect(p.solid.every((c) => c == ink), isTrue);

    final star = OjasMarkPainter.starCentre;
    expect(p.at(px(54), px(25.6)), ink, reason: 'the ring at the top, nearly at its thickest');
    expect(p.at(px(54), px(82.4)), ink, reason: 'the ring at the bottom');
    expect(p.at(px(star.dx), px(star.dy)), ink, reason: 'the star');
    expect(p.at(px(54), px(60)), ink, reason: 'the drop of light');
    expect(p.at(px(54), px(32)).a, 0, reason: 'between the light and the top of the ring');
    expect(p.at(px(30), px(45)).a, 0, reason: 'between the lotus and the side of the ring');
    expect(p.at(px(78.6), px(39.8)).a, 0, reason: 'the gap where the ring starts again after the star');
    expect(p.at(0, 0).a, 0, reason: 'outside the mark');
  });

  testWidgets('in colour, a golden ring, a cream star and a drop of light on the night-blue tile', (tester) async {
    // On the tile, 144 px are 2 px to each unit, from 18 to 90.
    final p = await _Pixels.of(tester, const OjasMark(size: 144));
    int px(double unit) => ((unit - 18) * 2).floor();
    final star = OjasMarkPainter.starCentre;
    final cream = p.at(px(star.dx), px(star.dy));
    expect(cream.a, 1);
    expect(cream.r, greaterThan(0.95));
    expect(cream.g, greaterThan(0.9));
    expect(cream.b, greaterThan(0.8));

    final gold = p.at(px(54), px(82.4));
    expect(gold.r, greaterThan(0.7), reason: 'deep gold low on the ring');
    expect(gold.g, inInclusiveRange(0.45, 0.7));
    expect(gold.b, lessThan(0.35));

    final heart = p.at(px(54), px(62.6));
    expect(heart.r, greaterThan(0.97), reason: 'the heart of the light is nearly white');
    expect(heart.g, greaterThan(0.93));
    expect(heart.b, greaterThan(0.8));

    final tip = p.at(px(54), px(42));
    expect(tip.r, greaterThan(0.85), reason: 'amber towards its tip');
    expect(tip.g, inInclusiveRange(0.4, 0.75));
    expect(tip.b, lessThan(0.35));

    final night = p.at(px(30), px(84));
    expect(night.a, 1);
    expect(night.b, greaterThan(night.r));
    expect(night.computeLuminance(), lessThan(0.03));

    expect(p.at(0, 0).a, 0, reason: 'the corners are round');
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

    testWidgets('halfway, the ring has not come round to the star yet', (tester) async {
      // On the tile, 144 px are 2 px to each unit, from 18 to 90.
      final p = await _Pixels.of(tester, const CustomPaint(
        size: Size.square(144),
        painter: OjasMarkPainter(rise: 0.5),
      ));
      int px(double unit) => ((unit - 18) * 2).floor();
      expect(p.at(px(54), px(82.4)).r, greaterThan(0.7), reason: 'the first part of the ring is there');
      expect(p.at(px(54), px(25.6)).computeLuminance(), lessThan(0.1), reason: 'the top of the ring is not yet');
      final star = OjasMarkPainter.starCentre;
      expect(p.at(px(star.dx), px(star.dy)).computeLuminance(), lessThan(0.1), reason: 'nor the star');
    });
  });
}
