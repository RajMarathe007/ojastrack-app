// Pictures of the lock screen, the PIN pad, the lock settings and their
// sheets, in the day and night looks, to check by eye. Run with OJAS_SHOTS
// set to the folder for the PNGs, or to 1 for ojas_shots/lock in the
// system's temp folder. They never go into the repo.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/colors.dart';
import 'package:ojastrack/core/theme/tokens.dart';
import 'package:ojastrack/core/widgets/ambient_background.dart';
import 'package:ojastrack/core/widgets/bits.dart';
import 'package:ojastrack/core/widgets/glass_card.dart';
import 'package:ojastrack/features/lock/authenticator.dart';
import 'package:ojastrack/features/lock/lock_settings_screen.dart';

import 'revision_screen_test.dart' show settle;
import 'support/capture.dart';
import 'support/lock_rig.dart';

final skip = !Platform.environment.containsKey('OJAS_SHOTS');
final shots = switch (Platform.environment['OJAS_SHOTS']) {
  null || '1' => '${Directory.systemTemp.path}/ojas_shots/lock',
  final folder => folder,
};

/// Something like the Today screen, to sit blurred behind the lock.
class TodayStandIn extends StatelessWidget {
  const TodayStandIn({super.key});

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    Widget tile(IconData icon, Color color, String title, String value, double done) => GlassCard(
          child: Row(
            children: [
              IconBubble(icon: icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.titleSmall),
                    const SizedBox(height: 8),
                    KProgressBar(value: done, color: color),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(value, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
        );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, pad.top + 16, 20, pad.bottom + 32),
          children: [
            Text('Tuesday, 23 December', style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            Text('Good day', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 18),
            GlassCard(
              tint: KColors.routine,
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Text('82', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(width: 16),
                  Expanded(child: Text('Day Score: a strong day so far', style: context.text.titleMedium)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            tile(Icons.water_drop_rounded, KColors.water, 'Water', '1.8 L', 0.62),
            const SizedBox(height: 14),
            tile(Icons.restaurant_rounded, KColors.protein, 'Protein', '74 g', 0.48),
            const SizedBox(height: 14),
            tile(Icons.fitness_center_rounded, KColors.workout, 'Upper body', '45 min', 1),
            const SizedBox(height: 14),
            tile(Icons.menu_book_rounded, KColors.study, 'Go backend', '3 lessons', 0.3),
          ],
        ),
      ),
    );
  }
}

String look(bool night) => night ? 'night' : 'day';

/// Opens [home] at noon or at 10 PM in that time's look, on a phone with a
/// status bar and a gesture bar.
Future<LockRig> scene(
  WidgetTester tester, {
  required bool night,
  Widget home = const TodayStandIn(),
  String? pin = '2580',
  AuthAbility can = AuthAbility.biometrics,
  AuthOutcome next = AuthOutcome.cancelled,
  bool supported = true,
  bool unlocked = false,
  Size size = phoneSize,
  double textScale = 1,
}) async {
  usePhoneSize(tester, size: size);
  tester.view.padding = const FakeViewPadding(top: 96, bottom: 48);
  // Soft shadows and glows as on the phone (tests draw them flat).
  debugDisableShadows = false;
  if (textScale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  late LockRig r;
  await tester.runAsync(() async {
    r = await LockRig.open(
      pin: pin,
      can: can,
      next: next,
      supported: supported,
      at: DateTime(2026, 12, 23, night ? 22 : 12),
    );
    if (unlocked) await r.lock.unlockWithPin(pin!);
  });
  r.clock.previewAt(night ? 22 * 60 : 12 * 60);
  await setLife(AppLifecycleState.resumed);
  await tester.pumpWidget(capturable(r.wrap(home, phase: r.clock.phase.value)));
  await settle(tester);
  await settle(tester);
  return r;
}

Future<void> done(WidgetTester tester, LockRig r) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async => r.close());
  debugDisableShadows = true;
}

Future<void> shot(WidgetTester tester, String name, bool night) async {
  await settle(tester);
  await savePng(tester, '$shots/$name-${look(night)}.png');
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final night in [false, true]) {
    testWidgets('lock screen, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night);
      await shot(tester, 'lock-screen', night);
      await done(tester, r);
    });

    testWidgets('PIN pad, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night);
      await tester.tap(find.text('Use PIN'));
      await settle(tester);
      await typePin(tester, '25');
      await shot(tester, 'pin-pad', night);
      await done(tester, r);
    });

    testWidgets('wrong PIN, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night);
      await tester.tap(find.text('Use PIN'));
      await settle(tester);
      await typePin(tester, '1111');
      await tester.pump(const Duration(milliseconds: 90));
      await savePng(tester, '$shots/pin-wrong-shaking-${look(night)}.png');
      await shot(tester, 'pin-wrong', night);
      await done(tester, r);
    });

    testWidgets('waiting after misses, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night, next: AuthOutcome.lockedOut);
      for (var i = 0; i < 5; i++) {
        await typePin(tester, '0000');
        await settle(tester);
      }
      r.clock.advance(const Duration(seconds: 6));
      await shot(tester, 'pin-waiting', night);
      await done(tester, r);
    });

    testWidgets('PIN only, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night, can: AuthAbility.none);
      await shot(tester, 'lock-pin-only', night);
      await done(tester, r);
    });

    testWidgets('settings off, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night, pin: null, home: const LockSettingsScreen());
      await shot(tester, 'settings-off', night);
      await done(tester, r);
    });

    testWidgets('settings on, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night, unlocked: true, home: const LockSettingsScreen());
      await shot(tester, 'settings-on', night);
      await done(tester, r);
    });

    testWidgets('settings on, whole, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(
        tester,
        night: night,
        unlocked: true,
        home: const LockSettingsScreen(),
        size: const Size(412, 1250),
      );
      await shot(tester, 'settings-on-whole', night);
      await done(tester, r);
    });

    testWidgets('choose a PIN, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night, pin: null, home: const LockSettingsScreen());
      r.auth.hold = true;
      await tester.tap(find.text('Turn on'));
      await settle(tester);
      await typePin(tester, '135');
      await shot(tester, 'sheet-choose', night);
      await typePin(tester, '7');
      await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
      await settle(tester);
      await typePin(tester, '9');
      await shot(tester, 'sheet-confirm', night);
      await typePin(tester, '999');
      await settle(tester);
      await settle(tester);
      await shot(tester, 'sheet-mismatch', night);
      await done(tester, r);
    });

    testWidgets('trying the fingerprint, then done, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night, pin: null, home: const LockSettingsScreen());
      r.auth.hold = true;
      await tester.tap(find.text('Turn on'));
      await settle(tester);
      await typePin(tester, '1357');
      await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
      await settle(tester);
      await typePin(tester, '1357');
      for (var i = 0; i < 40 && !r.auth.showing; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await shot(tester, 'sheet-trying', night);
      r.auth.respond(AuthOutcome.success);
      await settle(tester);
      await shot(tester, 'sheet-done', night);
      await done(tester, r);
    });

    testWidgets('confirm with the PIN, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night, unlocked: true, home: const LockSettingsScreen());
      await tester.tap(find.text('Change PIN'));
      await settle(tester);
      await typePin(tester, '1');
      await shot(tester, 'sheet-check', night);
      await done(tester, r);
    });

    testWidgets('in the browser, ${look(night)}', skip: skip, (tester) async {
      final r = await scene(tester, night: night, pin: null, supported: false, home: const LockSettingsScreen());
      await shot(tester, 'settings-browser', night);
      await done(tester, r);
    });
  }

  testWidgets('large text on a small phone, lock screen', skip: skip, (tester) async {
    final r = await scene(tester, night: true, size: const Size(360, 720), textScale: 1.6);
    await shot(tester, 'large-lock', true);
    await tester.tap(find.text('Use PIN'));
    await settle(tester);
    await shot(tester, 'large-pad', true);
    await done(tester, r);
  });

  testWidgets('large text on a small phone, settings and sheet', skip: skip, (tester) async {
    final r = await scene(
      tester,
      night: false,
      unlocked: true,
      home: const LockSettingsScreen(),
      size: const Size(360, 720),
      textScale: 1.6,
    );
    await shot(tester, 'large-settings', false);
    await tester.scrollUntilVisible(find.text('Change PIN'), 200, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    await tester.tap(find.text('Change PIN'));
    await settle(tester);
    await shot(tester, 'large-sheet', false);
    await done(tester, r);
  });
}
