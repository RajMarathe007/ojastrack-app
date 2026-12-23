import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/colors.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/lock/authenticator.dart';
import 'package:ojastrack/features/lock/lock_service.dart';
import 'package:ojastrack/features/lock/pin_pad.dart';
import 'package:ojastrack/features/lock/pin_store.dart';

import 'revision_screen_test.dart' show settle;
import 'support/capture.dart';
import 'support/lock_rig.dart';

/// Stands in for the app behind the lock: one button that counts its taps.
class SecretApp extends StatefulWidget {
  const SecretApp({super.key});

  @override
  State<SecretApp> createState() => SecretAppState();
}

class SecretAppState extends State<SecretApp> {
  int taps = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(onPressed: () => setState(() => taps++), child: Text('Secret plans $taps')),
        ),
      );
}

/// Pumps the app with the lock around it, as at a cold start.
Future<LockRig> openApp(WidgetTester tester, Future<LockRig> Function() open) async {
  usePhoneSize(tester);
  late LockRig r;
  await tester.runAsync(() async => r = await open());
  await setLife(AppLifecycleState.resumed);
  await tester.pumpWidget(r.wrap(const SecretApp()));
  await settle(tester);
  return r;
}

Future<void> closeApp(WidgetTester tester, LockRig r) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async => r.close());
  await setLife(AppLifecycleState.resumed);
}

final locked = find.text('OjasTrack is locked');
final secret = find.textContaining('Secret plans');

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the lock screen asks the phone at once, and the PIN opens it', (tester) async {
    final s = await openApp(tester, () async {
      final rig = await LockRig.open(pin: '2580');
      rig.auth.hold = true;
      return rig;
    });
    // The phone’s prompt is up as soon as the lock screen shows.
    expect(locked, findsOneWidget);
    expect((s.auth.prompts, s.auth.showing, s.auth.reasons.single), (1, true, LockService.unlockReason));

    // The app is there, blurred and out of reach.
    expect(secret, findsOneWidget);
    expect(secret.hitTestable(), findsNothing);

    // Closing the prompt leaves the lock screen as it was.
    s.auth.respond(AuthOutcome.cancelled);
    await settle(tester);
    expect(s.lock.locked, isTrue);
    expect(find.text('Unlock'), findsOneWidget);
    expect(find.text('Use your fingerprint or face, or your PIN.'), findsOneWidget);
    expect(s.auth.prompts, 1);

    await tester.tap(find.text('Use PIN'));
    await settle(tester);
    expect(find.text('Enter your PIN'), findsOneWidget);
    expect(find.byType(PinDots), findsOneWidget);

    // A wrong PIN shakes the pad and says how many tries are left.
    final rest = tester.getCenter(find.byType(PinDots));
    await typePin(tester, '1111');
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getCenter(find.byType(PinDots)).dx, isNot(closeTo(rest.dx, 1)));
    await settle(tester);
    expect(tester.getCenter(find.byType(PinDots)).dx, closeTo(rest.dx, 0.5));
    expect(find.text('Wrong PIN. 4 more tries before a short wait.'), findsOneWidget);
    expect(s.lock.locked, isTrue);

    await typePin(tester, '2580');
    expect(s.lock.locked, isFalse);
    await settle(tester);
    expect(locked, findsNothing);
    await tester.tap(secret);
    await tester.pump();
    expect(find.text('Secret plans 1'), findsOneWidget);
    await closeApp(tester, s);
  });

  testWidgets('the dots empty cleanly after a wrong PIN', (tester) async {
    // A filled dot pops past its size; its glow must never shrink below none.
    Widget dots(int filled) => MaterialApp(
          theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
          home: Center(child: PinDots(slots: 4, filled: filled, color: KColors.routine)),
        );
    await tester.pumpWidget(dots(3));
    await tester.pumpWidget(dots(0));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('it locks again after the chosen time away, and asks on the way back', (tester) async {
    final r = await openApp(tester, () => LockRig.open(pin: '2580', afterMin: 1, next: AuthOutcome.success));
    // Opened by the prompt that started by itself.
    expect((r.auth.prompts, r.lock.locked), (1, false));
    await settle(tester);
    expect(locked, findsNothing);

    // Half a minute away is not enough.
    await setLife(AppLifecycleState.paused);
    r.clock.advance(const Duration(seconds: 30));
    await setLife(AppLifecycleState.resumed);
    await settle(tester);
    expect(r.lock.locked, isFalse);

    // Neither is the photo picker, however long it takes.
    final picker = Completer<String>();
    final picked = r.lock.suspendWhile(picker.future);
    await setLife(AppLifecycleState.paused);
    r.clock.advance(const Duration(minutes: 4));
    await setLife(AppLifecycleState.resumed);
    picker.complete('photo.jpg');
    expect(await picked, 'photo.jpg');
    await settle(tester);
    expect(r.lock.locked, isFalse);

    // Two minutes in another app: covered from the first frame back.
    r.auth.hold = true;
    await setLife(AppLifecycleState.paused);
    r.clock.advance(const Duration(minutes: 2));
    await setLife(AppLifecycleState.resumed);
    expect(r.lock.locked, isTrue);
    await tester.pump();
    expect(locked, findsOneWidget);
    expect(secret.hitTestable(), findsNothing);
    await settle(tester);
    expect((r.auth.prompts, r.auth.showing), (2, true));

    // Closed, then away and back again: the prompt comes back by itself.
    r.auth.respond(AuthOutcome.cancelled);
    await settle(tester);
    expect(r.auth.prompts, 2);
    await setLife(AppLifecycleState.paused);
    r.clock.advance(const Duration(seconds: 10));
    await setLife(AppLifecycleState.resumed);
    await settle(tester);
    expect((r.auth.prompts, r.auth.showing), (3, true));
    r.auth.respond(AuthOutcome.success);
    // The lock fades away from the next frame.
    await tester.pump();
    await settle(tester);
    expect(r.lock.locked, isFalse);
    expect(locked, findsNothing);
    await closeApp(tester, r);
  });

  testWidgets('after Lock now the prompt waits for a tap, and starts again on the way back', (tester) async {
    final r = await openApp(tester, () => LockRig.open(pin: '2580', next: AuthOutcome.success));
    // Opened by the prompt that started by itself at the cold start.
    expect((r.auth.prompts, r.lock.locked), (1, false));
    await settle(tester);

    // Face unlock would open it again at once, so nothing starts by itself.
    r.lock.lockNow();
    await settle(tester);
    expect(locked, findsOneWidget);
    expect((r.auth.prompts, r.lock.locked, r.lock.lockedByHand), (1, true, true));
    await tester.tap(find.text('Unlock'));
    await tester.pump();
    await settle(tester);
    expect((r.auth.prompts, r.lock.locked), (2, false));
    expect(locked, findsNothing);

    // Locked by hand, then away and back: the prompt starts by itself again.
    r.lock.lockNow();
    await settle(tester);
    expect(r.auth.prompts, 2);
    await setLife(AppLifecycleState.paused);
    r.clock.advance(const Duration(seconds: 10));
    await setLife(AppLifecycleState.resumed);
    await tester.pump();
    await settle(tester);
    expect((r.auth.prompts, r.lock.locked), (3, false));
    expect(locked, findsNothing);

    // Locked by time away, it asks by itself as before.
    r.auth.hold = true;
    await setLife(AppLifecycleState.paused);
    r.clock.advance(const Duration(seconds: 10));
    await setLife(AppLifecycleState.resumed);
    expect((r.lock.locked, r.lock.lockedByHand), (true, false));
    await settle(tester);
    expect((r.auth.prompts, r.auth.showing), (4, true));
    r.auth.respond(AuthOutcome.success);
    await tester.pump();
    await settle(tester);
    expect(r.lock.locked, isFalse);
    await closeApp(tester, r);
  });

  testWidgets('a prompt the phone shows again after a trip away is not doubled', (tester) async {
    final r = await openApp(tester, () async {
      final rig = await LockRig.open(pin: '2580');
      rig.auth.hold = true;
      return rig;
    });
    expect((r.auth.prompts, r.auth.showing), (1, true));
    // Home while the prompt is up: the phone brings the same one back.
    await setLife(AppLifecycleState.paused);
    r.clock.advance(const Duration(seconds: 20));
    await setLife(AppLifecycleState.resumed);
    await settle(tester);
    expect(r.auth.prompts, 1);
    // Closing it leaves the lock screen to you.
    r.auth.respond(AuthOutcome.cancelled);
    await settle(tester);
    expect((r.auth.prompts, r.lock.locked), (1, true));
    expect(find.text('Unlock'), findsOneWidget);
    await closeApp(tester, r);
  });

  testWidgets('when the phone has paused fingerprints, the pad opens and waits after five misses', (tester) async {
    final r = await openApp(tester, () => LockRig.open(pin: '135790', next: AuthOutcome.lockedOut));
    expect(r.auth.prompts, 1);
    expect(find.text('Fingerprint and face are paused for now.\nUse your PIN.'), findsOneWidget);
    expect(find.byType(PinDots), findsOneWidget);
    expect(find.bySemanticsLabel('Use fingerprint or face'), findsOneWidget);

    for (var i = 0; i < PinStore.freeTries; i++) {
      await typePin(tester, '000000');
      await settle(tester);
    }
    expect(find.text('Too many tries. Try again in 30 s.'), findsOneWidget);
    // The keys rest until the wait is over.
    await typePin(tester, '135790');
    await tester.pump();
    expect(r.lock.locked, isTrue);

    r.clock.advance(const Duration(seconds: 12));
    await tester.pump();
    expect(find.text('Too many tries. Try again in 18 s.'), findsOneWidget);
    r.clock.advance(const Duration(seconds: 18));
    await settle(tester);
    expect(find.textContaining('Too many tries'), findsNothing);
    await typePin(tester, '135790');
    expect(r.lock.locked, isFalse);
    await closeApp(tester, r);
  });

  testWidgets('when the PIN can’t be checked the pad says so and keeps working', (tester) async {
    final secrets = FlakySecretStore();
    final r = await openApp(tester, () => LockRig.open(pin: '2580', secrets: secrets));
    await tester.tap(find.text('Use PIN'));
    await settle(tester);

    // The phone’s secure storage fails for a moment.
    secrets.failWrites = true;
    await typePin(tester, '2580');
    await settle(tester);
    expect(find.text('Couldn’t check the PIN. Try again.'), findsOneWidget);
    expect(r.lock.locked, isTrue);

    // The pad isn’t stuck: once storage answers, the PIN opens the app.
    secrets.failWrites = false;
    await typePin(tester, '2580');
    expect(r.lock.locked, isFalse);
    await settle(tester);
    expect(locked, findsNothing);
    await closeApp(tester, r);
  });

  testWidgets('without fingerprint or screen lock, the PIN is the way in', (tester) async {
    final r = await openApp(tester, () => LockRig.open(pin: '2580', can: AuthAbility.none));
    expect(r.auth.prompts, 0);
    expect(find.text('Enter your PIN to open it.'), findsOneWidget);
    expect(find.text('Use PIN'), findsNothing);
    await tester.tap(find.text('Enter PIN'));
    await settle(tester);
    await typePin(tester, '2580');
    expect(r.lock.locked, isFalse);
    await closeApp(tester, r);
  });

  testWidgets('the phone’s screen lock is offered when there is no fingerprint', (tester) async {
    final r = await openApp(
      tester,
      () => LockRig.open(pin: '2580', can: AuthAbility.deviceLock, next: AuthOutcome.unavailable),
    );
    expect(r.auth.prompts, 1);
    expect(find.text('Your phone’s screen lock can’t be used now.\nUse your PIN.'), findsOneWidget);
    // Its key on the pad tries again.
    r.auth.next = AuthOutcome.success;
    await tester.tap(find.bySemanticsLabel('Use your phone’s screen lock'));
    await settle(tester);
    expect((r.auth.prompts, r.lock.locked), (2, false));
    await closeApp(tester, r);
  });

  testWidgets('with the lock off, or in the browser, the app shows as it is', (tester) async {
    for (final open in [() => LockRig.open(), () => LockRig.open(pin: '2580', supported: false)]) {
      final r = await openApp(tester, open);
      expect(locked, findsNothing);
      await tester.tap(secret);
      await tester.pump();
      expect(find.text('Secret plans 1'), findsOneWidget);
      expect(r.auth.prompts, 0);
      await closeApp(tester, r);
    }
  });
}
