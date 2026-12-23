// Pictures of the opening quote, in the day and night looks, to check by
// eye. Run with OJAS_SHOTS set to the folder for the PNGs, or to 1 for
// ojas_shots/quote in the system's temp folder. They never go into the repo.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/domain/quotes.dart';
import 'package:ojastrack/features/lock/authenticator.dart';
import 'package:ojastrack/features/quotes/quote_card.dart';

import 'revision_screen_test.dart' show settle;
import 'support/capture.dart';
import 'support/lock_rig.dart';

final skip = !Platform.environment.containsKey('OJAS_SHOTS');
final shots = switch (Platform.environment['OJAS_SHOTS']) {
  null || '1' => '${Directory.systemTemp.path}/ojas_shots/quote',
  final folder => folder,
};

String look(bool night) => night ? 'night' : 'day';

Quote first(QuoteKind kind) => openingQuotes.firstWhere((q) => q.kind == kind);

final longest = openingQuotes.reduce((a, b) => b.text.length > a.text.length ? b : a);

/// The card for [quote] at noon or at 10 PM, on a phone with a status bar
/// and a gesture bar, saved as [name].
Future<void> shoot(WidgetTester tester, Quote quote, String name, {required bool night, double textScale = 1}) async {
  usePhoneSize(tester);
  tester.view.padding = const FakeViewPadding(top: 96, bottom: 48);
  // Soft shadows and glows as on the phone (tests draw them flat).
  debugDisableShadows = false;
  if (textScale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  late LockRig r;
  await tester.runAsync(() async {
    r = await LockRig.open(can: AuthAbility.none, at: DateTime(2026, 12, 23, night ? 22 : 12));
  });
  r.clock.previewAt(night ? 22 * 60 : 12 * 60);
  await setLife(AppLifecycleState.resumed);
  await tester.pumpWidget(capturable(r.wrap(QuoteScreen(quote: quote, stay: true), phase: r.clock.phase.value)));
  await settle(tester);
  await savePng(tester, '$shots/$name-${look(night)}.png');
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async => r.close());
  debugDisableShadows = true;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final night in [false, true]) {
    testWidgets('famous, ${look(night)}', skip: skip, (tester) async {
      await shoot(tester, first(QuoteKind.famous), 'famous', night: night);
    });

    testWidgets('Indian, ${look(night)}', skip: skip, (tester) async {
      await shoot(tester, first(QuoteKind.indian), 'indian', night: night);
    });

    testWidgets('original, ${look(night)}', skip: skip, (tester) async {
      await shoot(tester, first(QuoteKind.original), 'original', night: night);
    });

    testWidgets('longest, ${look(night)}', skip: skip, (tester) async {
      await shoot(tester, longest, 'longest', night: night);
    });

    testWidgets('longest at twice the text size, ${look(night)}', skip: skip, (tester) async {
      await shoot(tester, longest, 'longest-text-2x', night: night, textScale: 2);
    });
  }
}
