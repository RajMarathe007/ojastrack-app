import 'dart:math' as math;

import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/widgets/bits.dart' show PillButton;
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/data/photo_store.dart';
import 'package:ojastrack/domain/profile_crop.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/photos/crop_screen.dart';

/// A [width] × [height] PNG in bands of [colours] from left to right.
Uint8List bands(int width, int height, List<img.Color> colours) {
  final image = img.Image(width: width, height: height);
  final band = width ~/ colours.length;
  for (final (i, c) in colours.indexed) {
    img.fillRect(image, x1: i * band, y1: 0, x2: i == colours.length - 1 ? width - 1 : (i + 1) * band - 1, y2: height - 1, color: c);
  }
  return img.encodePng(image);
}

final red = img.ColorRgb8(220, 20, 20), green = img.ColorRgb8(20, 200, 20), blue = img.ColorRgb8(20, 20, 220);

/// The colour in the middle of a JPEG, as the strongest of red, green and blue.
String middle(Uint8List jpg) {
  final image = img.decodeJpg(jpg)!;
  final p = image.getPixel(image.width ~/ 2, image.height ~/ 2);
  if (p.r > p.g && p.r > p.b) return 'red';
  return p.g > p.b ? 'green' : 'blue';
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('the framing', () {
    test('is kept in the note and read back; anything else is no framing', () {
      const crop = ProfileCrop(turns: 1, x: 0.4, y: 0.62, side: 0.5);
      expect(crop.encode(), 'crop:1,0.4000,0.6200,0.5000');
      expect(ProfileCrop.decode(crop.encode()), crop);
      for (final note in [null, '', 'Morning, before the gym', 'crop:', 'crop:1,0.5,0.5', 'crop:4,0.5,0.5,0.5', 'crop:1,a,0.5,0.5', 'crop:0,0.5,0.5,0']) {
        expect(ProfileCrop.decode(note), isNull, reason: note);
      }
    });

    test('stays on the photo, no larger than its shorter side and no smaller than 160 px', () {
      // 300 × 200: the square is at most 200 px, so its middle stays between
      // a third and two thirds across.
      expect(const ProfileCrop(x: 0, y: 0.9, side: 3).fitted(300, 200), const ProfileCrop(x: 1 / 3, y: 0.5, side: 1));
      expect(const ProfileCrop(side: 0.01).fitted(1600, 1200).side, closeTo(160 / 1200, 1e-9));
      expect(ProfileCrop.smallest(100, 80), 1, reason: 'a small photo cannot be zoomed into');
      expect(const ProfileCrop(x: double.nan, y: double.infinity, side: double.nan).fitted(300, 200), ProfileCrop.whole);
    });

    test('turned, the width and height swap, and the left edge comes to the top', () {
      expect(ProfileCrop.turnedSize(300, 200, 1), (200, 300));
      expect(ProfileCrop.turnedSize(300, 200, 2), (300, 200));
      const left = ProfileCrop(x: 0.2, y: 0.5, side: 0.5);
      expect(left.turnedRight(), const ProfileCrop(turns: 1, x: 0.5, y: 0.2, side: 0.5));
      expect(left.turnedRight().turnedRight().turnedRight().turnedRight().turns, 0);
    });

    test('in pixels, is the square it shows', () {
      expect(ProfileCrop.whole.pixels(400, 200), (left: 100, top: 0, side: 200));
      expect(const ProfileCrop(turns: 1, x: 0.5, y: 0.25, side: 1).pixels(400, 200), (left: 0, top: 0, side: 200));
      // Half the shorter side, as far right and down as it goes.
      expect(const ProfileCrop(x: 0.9, y: 0.9, side: 0.5).pixels(1600, 800), (left: 1200, top: 400, side: 400));
      // No smaller than 160 px: on a 400 × 200 photo, 0.8 of the shorter side.
      expect(const ProfileCrop(side: 0.5).pixels(400, 200).side, 160);
    });
  });

  group('the cropped picture', () {
    test('is the square of the photo that showed in the circle', () async {
      final photo = bands(300, 100, [red, green, blue]);
      expect(middle(await cropPhoto(photo, const ProfileCrop(x: 1 / 6, side: 1))), 'red');
      expect(middle(await cropPhoto(photo, ProfileCrop.whole)), 'green');
      final right = await cropPhoto(photo, const ProfileCrop(x: 5 / 6, side: 1));
      expect(middle(right), 'blue');
      expect(img.decodeJpg(right)!.width, 100);
    });

    test('turns clockwise, as the crop screen shows it', () async {
      // Red on the left of a wide photo is at the top once it is turned.
      final photo = bands(200, 100, [red, blue]);
      expect(middle(await cropPhoto(photo, const ProfileCrop(turns: 1, x: 0.5, y: 0.25, side: 1))), 'red');
      expect(middle(await cropPhoto(photo, const ProfileCrop(turns: 3, x: 0.5, y: 0.25, side: 1))), 'blue');
      expect(middle(await cropPhoto(photo, const ProfileCrop(turns: 2, x: 0.25, y: 0.5, side: 1))), 'blue');
    });

    test('is at most 512 px and never blown up', () async {
      final big = await cropPhoto(bands(1600, 1200, [red, green]), ProfileCrop.whole);
      expect(img.decodeJpg(big)!.width, 512);
      final small = await cropPhoto(bands(240, 200, [green]), ProfileCrop.whole);
      expect(img.decodeJpg(small)!.width, 200);
      expect(() => cropPhoto(Uint8List.fromList([1, 2, 3]), ProfileCrop.whole), throwsFormatException);
    });
  });

  group('the crop screen', () {
    Future<Future<ProfileCrop?> Function()> open(
      WidgetTester tester, {
      Size size = const Size(412, 915),
      double text = 1,
      ProfileCrop? initial,
      int width = 300,
      int height = 200,
    }) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      ProfileCrop? result;
      var done = false;
      final photo = bands(width, height, [red, green, blue]);
      await tester.pumpWidget(MaterialApp(
        theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await cropProfilePicture(context, image: photo, width: width, height: height, initial: initial);
                  done = true;
                },
                child: const Text('Crop'),
              ),
            ),
          ),
        ),
      ));
      // The theme's fonts load from the app's assets: let them finish first.
      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pumpAndSettle();
      return () async {
        expect(done, isTrue, reason: 'the crop screen closed');
        return result;
      };
    }

    Future<void> show(WidgetTester tester) async {
      await tester.pump();
      await tester.tap(find.text('Crop'));
      await tester.pumpAndSettle();
      expect(find.text('Crop picture'), findsOneWidget);
    }

    final area = find.byWidgetPredicate((w) => w is GestureDetector && w.onScaleStart != null);

    testWidgets('saved untouched, it is the middle of the photo as large as it goes', (tester) async {
      final result = await open(tester);
      await show(tester);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await result(), const ProfileCrop(x: 0.5, y: 0.5, side: 1));
    });

    testWidgets('dragging moves the photo, but never off the circle', (tester) async {
      final result = await open(tester);
      await show(tester);
      // Moving the photo right brings its left side into the circle.
      await tester.drag(area, const Offset(600, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final crop = (await result())!;
      expect(crop.x, closeTo(1 / 3, 1e-9));
      expect(crop.y, 0.5);
    });

    testWidgets('the slider zooms in; Rotate turns the photo; Reset puts it back', (tester) async {
      final result = await open(tester);
      await show(tester);
      await tester.drag(find.byType(Slider), const Offset(120, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rotate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final crop = (await result())!;
      expect(crop.turns, 1);
      expect(crop.side, lessThan(1));
      expect(crop.side, greaterThanOrEqualTo(ProfileCrop.smallest(200, 300)));
    });

    testWidgets('Reset undoes the zoom, the move and the turn', (tester) async {
      final result = await open(tester, initial: const ProfileCrop(turns: 3, x: 0.5, y: 0.5, side: 1));
      await show(tester);
      await tester.drag(find.byType(Slider), const Offset(120, 0));
      await tester.drag(area, const Offset(-80, 60));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await result(), ProfileCrop.whole);
    });

    testWidgets('Cancel saves nothing', (tester) async {
      final result = await open(tester);
      await show(tester);
      await tester.drag(find.byType(Slider), const Offset(120, 0));
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(await result(), isNull);
    });

    testWidgets('a double tap zooms in as far as the photo allows, and the next one back out', (tester) async {
      // A 200 px tall photo zooms in only to a 160 px square.
      final result = await open(tester);
      await show(tester);
      double zoom() => tester.widget<Slider>(find.byType(Slider)).value;
      Future<void> doubleTap() async {
        await tester.tap(area);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(area);
        await tester.pumpAndSettle();
      }

      expect(zoom(), 0);
      await doubleTap();
      expect(zoom(), closeTo(1, 1e-9));
      await doubleTap();
      expect(zoom(), 0);
      await doubleTap();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await result())!.side, closeTo(0.8, 1e-9));
    });

    testWidgets('a pinch zooms as the fingers spread, around the point between them', (tester) async {
      final result = await open(tester, width: 1600, height: 1200);
      await show(tester);
      // The slider shows the zoom: side = smallest ^ value.
      final smallest = ProfileCrop.smallest(1600, 1200);
      double side() => math.pow(smallest, tester.widget<Slider>(find.byType(Slider)).value).toDouble();
      final centre = tester.getCenter(area);
      final size = tester.getSize(area);
      final window = (math.min(size.width, size.height) - 40).clamp(120.0, 420.0);

      // Below and to the right of the circle's centre.
      const off = Offset(60, 40);
      final a = await tester.startGesture(centre + off - const Offset(50, 0), pointer: 7);
      final b = await tester.startGesture(centre + off + const Offset(50, 0), pointer: 8);
      Future<void> spread(int steps) async {
        for (var i = 0; i < steps; i++) {
          await a.moveBy(const Offset(-5, 0));
          await b.moveBy(const Offset(5, 0));
        }
        await tester.pump();
      }

      // The first few pixels only tell a pinch from a tap; after them, the
      // photo grows as the fingers spread.
      await spread(6);
      final first = side();
      expect(first, lessThan(1));
      await spread(8);
      final second = side();
      expect(second / first, closeTo(160 / 240, 1e-9));

      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final crop = (await result())!;
      expect(crop.side, closeTo(second, 1e-9));
      // The point of the photo between the fingers stayed between them. (A
      // finger moves first, so the pinch may start 2.5 px to the left.)
      final moved = 1200 / window * (1 - crop.side);
      expect(crop.x, closeTo(0.5 + off.dx * moved / 1600, 0.008));
      expect(crop.y, closeTo(0.5 + off.dy * moved / 1200, 1e-9));
    });

    // Two taps in the same moment both reach the button: the second must not
    // close the screen underneath.
    testWidgets('Save twice at once closes the crop screen only', (tester) async {
      final result = await open(tester);
      await show(tester);
      final save = tester.widget<PillButton>(find.widgetWithText(PillButton, 'Save')).onTap;
      save();
      save();
      await tester.pumpAndSettle();
      expect(find.text('Crop'), findsOneWidget);
      expect(await result(), isNotNull);
    });

    testWidgets('Cancel twice at once closes the crop screen only', (tester) async {
      final result = await open(tester);
      await show(tester);
      final cancel = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close_rounded)).onPressed!;
      cancel();
      cancel();
      await tester.pumpAndSettle();
      expect(find.text('Crop'), findsOneWidget);
      expect(await result(), isNull);
    });

    testWidgets('a framing to start from is where it opens', (tester) async {
      final result = await open(tester, initial: const ProfileCrop(turns: 2, x: 0.2, y: 0.5, side: 1));
      await show(tester);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      // Kept on the photo: no further left than a third.
      expect(await result(), const ProfileCrop(turns: 2, x: 1 / 3, y: 0.5, side: 1));
    });

    testWidgets('fits a small phone with the largest text', (tester) async {
      final result = await open(tester, size: const Size(320, 568), text: 2);
      await show(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await result(), isNotNull);
    });
  });
}
