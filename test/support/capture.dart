/// Renders what a widget test shows to a PNG with the app's real fonts and
/// icons, to look at a screen or a drawing while building it without a
/// browser. Not a golden test: nothing is compared.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

final _boundary = GlobalKey();
var _iconsLoaded = false;

/// Wrap the widget you pump in this, then call [savePng].
Widget capturable(Widget child) => RepaintBoundary(key: _boundary, child: child);

/// A phone's screen in logical pixels (Galaxy S24 Ultra in the browser preview).
const phoneSize = Size(412, 915);

/// Sizes the test window like a phone; call before pumping.
void usePhoneSize(WidgetTester tester, {Size size = phoneSize, double pixelRatio = 2}) {
  tester.view.physicalSize = size * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
}

/// Loads the Material icon font (tests draw boxes without it).
Future<void> loadIconFont(WidgetTester tester) async {
  if (_iconsLoaded) return;
  final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/dev/flutter';
  final file = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (!file.existsSync()) return;
  await tester.runAsync(() async {
    final bytes = file.readAsBytesSync();
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });
  _iconsLoaded = true;
}

/// Writes what [capturable] wraps to [path] (folders are created). Waits for
/// the app's fonts first, then pumps once more so text uses them.
Future<void> savePng(WidgetTester tester, String path, {double pixelRatio = 2}) async {
  await loadIconFont(tester);
  await tester.runAsync(() => GoogleFonts.pendingFonts());
  await tester.pump(const Duration(milliseconds: 50));
  final boundary = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes!);
}
