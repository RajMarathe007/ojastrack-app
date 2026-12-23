// Draws the app icon from OjasMark (lib/core/art/ojas_mark.dart) and writes
// it where Android and the web look for it: the launcher PNGs in
// android/app/src/main/res/mipmap-*, web/favicon.png and web/icons. Also
// writes a contact sheet, build/icon_preview.png, to judge the icon by eye:
// every size, the launcher shapes, light and dark wallpapers, the one-colour
// version and the status-bar icon. Skipped unless OJAS_ICONS is set:
//   OJAS_ICONS=1 flutter test test/app_icon_capture_test.dart
// Run it from the project folder after changing the mark, and look at the
// sheet before keeping the new files.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/art/ojas_mark.dart';

import 'support/capture.dart';

final _skip = !Platform.environment.containsKey('OJAS_ICONS');

const _res = 'android/app/src/main/res';

/// The legacy launcher icon at each density. Android 8 and later show the
/// adaptive icon instead (mipmap-anydpi-v26), so these are the fallback.
const _launcher = {
  'mipmap-mdpi': 48.0,
  'mipmap-hdpi': 72.0,
  'mipmap-xhdpi': 96.0,
  'mipmap-xxhdpi': 144.0,
  'mipmap-xxxhdpi': 192.0,
};

/// Sizes the test window so the biggest icon and the sheet fit, one
/// physical pixel to each logical pixel.
void _useBigWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(2300, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Renders [child] at its own size, one pixel to each logical pixel. The
/// caller disposes the image.
Future<ui.Image> _render(WidgetTester tester, Widget child) async {
  final key = GlobalKey();
  await tester.pumpWidget(Center(child: RepaintBoundary(key: key, child: child)));
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() => boundary.toImage()))!;
}

/// Renders [child] to a PNG at [path], creating its folder.
Future<void> _write(WidgetTester tester, String path, Widget child) async {
  final image = await _render(tester, child);
  final bytes = await tester.runAsync(() async {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  image.dispose();
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes!);
}

/// The rounded tile, as the legacy launcher icon and the web icons show it.
Widget _tile(double size) => OjasMark(size: size);

/// The night blue to the edges and the mark in the middle 80 %, for web
/// icons a launcher may cut to any shape.
Widget _maskable(double size) =>
    CustomPaint(size: Size.square(size), painter: const OjasMarkPainter(frame: OjasMarkFrame.maskable));

/// The adaptive icon as a launcher draws it before cutting it to its shape:
/// the background layer to the edges and the foreground over it.
Widget _adaptive(double size) =>
    CustomPaint(size: Size.square(size), painter: const OjasMarkPainter(frame: OjasMarkFrame.square));

/// The monochrome layer as a themed icon shows it: the mark in [ink] at its
/// size on the home screen (the ring is 52 of the 72 units that show), on
/// the theme's [back].
Widget _themed(double size, Color back, Color ink) => ColoredBox(
      color: back,
      child: Padding(
        padding: EdgeInsets.all(size * 10 / 72),
        child: OjasMark(size: size * 52 / 72, tile: false, monochrome: true, color: ink),
      ),
    );

/// The status-bar icon: the ring 22 units wide in a 24-unit square, as in
/// ic_stat_ojas.xml.
Widget _statusIcon(double size, Color ink) => SizedBox.square(
      dimension: size,
      child: Center(child: OjasMark(size: size * 22 / 24, tile: false, monochrome: true, color: ink)),
    );

/// A superellipse, close to the squircle One UI cuts icons to.
class _Squircle extends CustomClipper<Path> {
  const _Squircle();

  @override
  Path getClip(Size size) {
    const n = 5.0;
    final a = size.width / 2, b = size.height / 2;
    final path = Path();
    for (var i = 0; i <= 360; i++) {
      final t = i * math.pi / 180;
      final c = math.cos(t), s = math.sin(t);
      final x = a + a * c.sign * math.pow(c.abs(), 2 / n);
      final y = b + b * s.sign * math.pow(s.abs(), 2 / n);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_Squircle oldClipper) => false;
}

/// A wallpaper and the colours that go on it.
class _Look {
  const _Look(this.name, this.wallpaper, this.ink, this.themedBack, this.themedInk, this.bar, this.barInk);

  final String name;
  final List<Color> wallpaper;
  final Color ink;
  final Color themedBack;
  final Color themedInk;
  final Color bar;
  final Color barInk;
}

const _light = _Look(
  'Light wallpaper',
  [Color(0xFFF7E8DC), Color(0xFFDCE5F6)],
  Color(0xFF1B1F2A),
  Color(0xFFD9E2FF),
  Color(0xFF283C70),
  Color(0xFFF1F3F8),
  Color(0xFF1F1F1F),
);

const _dark = _Look(
  'Dark wallpaper',
  [Color(0xFF0E1016), Color(0xFF272B36)],
  Color(0xFFECEEF5),
  Color(0xFF2A3148),
  Color(0xFFC9D6FF),
  Color(0xFF000000),
  Color(0xFFFFFFFF),
);

/// Pixels shown big and square, to see what a small icon really looks like.
Widget _zoom(ui.Image image, double scale) => RawImage(
      image: image,
      width: image.width * scale,
      height: image.height * scale,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.none,
    );

/// The small pictures the sheet shows pixel by pixel.
class _Pixels {
  _Pixels(this.tile24, this.favicon, this.status);

  final ui.Image tile24;
  final ui.Image favicon;
  final Map<Color, ui.Image> status;

  void dispose() {
    tile24.dispose();
    favicon.dispose();
    for (final image in status.values) {
      image.dispose();
    }
  }
}

/// One wallpaper's half of the sheet.
class _Panel extends StatelessWidget {
  const _Panel(this.look, this.pixels);

  final _Look look;
  final _Pixels pixels;

  @override
  Widget build(BuildContext context) {
    final label = GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: look.ink);
    final title = GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w800, color: look.ink);
    Widget cell(String name, Widget child) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [child, const SizedBox(height: 6), Text(name, style: label)],
        );
    Widget row(List<Widget> children) => Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, c) in children.indexed) ...[if (i > 0) const SizedBox(width: 22), c],
          ],
        );
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 10),
          child: Text(text, style: title),
        );
    Widget circle(double s, Widget child) => ClipOval(child: SizedBox.square(dimension: s, child: child));
    Widget squircle(double s, Widget child) =>
        ClipPath(clipper: const _Squircle(), child: SizedBox.square(dimension: s, child: child));
    final statusBar = Container(
      width: 300,
      height: 32,
      color: look.bar,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Text('9:41', style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: look.barInk)),
          const SizedBox(width: 8),
          _statusIcon(24, look.barInk),
          const Spacer(),
          Icon(Icons.wifi_rounded, size: 18, color: look.barInk),
          const SizedBox(width: 4),
          Icon(Icons.battery_full_rounded, size: 18, color: look.barInk),
        ],
      ),
    );

    return Container(
      width: 1100,
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: look.wallpaper,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading('${look.name} · the tile (legacy launcher, web)'),
          row([
            cell('512', _tile(512)),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row([cell('192', _tile(192)), cell('96', _tile(96))]),
                const SizedBox(height: 18),
                row([
                  cell('48', _tile(48)),
                  cell('24', _tile(24)),
                  cell('24, pixels x4', _zoom(pixels.tile24, 4)),
                  cell('favicon 16, x6', _zoom(pixels.favicon, 6)),
                ]),
              ],
            ),
          ]),
          heading('Adaptive icon in launcher shapes'),
          row([
            cell('circle 192', circle(192, _adaptive(192))),
            cell('96', circle(96, _adaptive(96))),
            cell('48', circle(48, _adaptive(48))),
            cell('squircle 192', squircle(192, _adaptive(192))),
            cell('96', squircle(96, _adaptive(96))),
            cell('48', squircle(48, _adaptive(48))),
          ]),
          heading('One colour: themed icons, web maskable, status bar'),
          row([
            cell('themed 96', circle(96, _themed(96, look.themedBack, look.themedInk))),
            cell('themed 96', squircle(96, _themed(96, look.themedBack, look.themedInk))),
            cell('48', squircle(48, _themed(48, look.themedBack, look.themedInk))),
            cell('tinted 48', OjasMark(size: 48, tile: false, monochrome: true, color: look.ink)),
            cell('24', OjasMark(size: 24, tile: false, monochrome: true, color: look.ink)),
            cell('maskable', _maskable(96)),
            cell('80 % cut', circle(96, Transform.scale(scale: 1 / 0.8, child: _maskable(96)))),
          ]),
          const SizedBox(height: 18),
          row([
            cell('status bar, 24 px', statusBar),
            cell('24 px, pixels x4', Container(color: look.bar, child: _zoom(pixels.status[look.barInk]!, 4))),
          ]),
        ],
      ),
    );
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('writes the launcher, web and favicon PNGs', skip: _skip, (tester) async {
    _useBigWindow(tester);
    for (final MapEntry(key: folder, value: size) in _launcher.entries) {
      await _write(tester, '$_res/$folder/ic_launcher.png', _tile(size));
    }
    await _write(tester, 'web/favicon.png', _tile(16));
    for (final size in const [192.0, 512.0]) {
      await _write(tester, 'web/icons/Icon-${size.round()}.png', _tile(size));
      await _write(tester, 'web/icons/Icon-maskable-${size.round()}.png', _maskable(size));
    }
  });

  testWidgets('draws the contact sheet', skip: _skip, (tester) async {
    _useBigWindow(tester);
    // Load the labels' fonts first: the stand-in font is much wider and
    // would not fit.
    for (final weight in const [FontWeight.w600, FontWeight.w800]) {
      GoogleFonts.inter(fontWeight: weight);
    }
    await tester.runAsync(() => GoogleFonts.pendingFonts());
    final pixels = _Pixels(
      await _render(tester, _tile(24)),
      await _render(tester, _tile(16)),
      {
        for (final ink in [_light.barInk, _dark.barInk]) ink: await _render(tester, _statusIcon(24, ink)),
      },
    );
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: capturable(Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [_Panel(_light, pixels), _Panel(_dark, pixels)],
        )),
      ),
    ));
    await savePng(tester, 'build/icon_preview.png', pixelRatio: 1);
    await tester.pumpWidget(const SizedBox());
    pixels.dispose();
  });
}
