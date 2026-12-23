import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/features/lock/authenticator.dart';
import 'package:ojastrack/features/lock/lock_service.dart';
import 'package:ojastrack/features/lock/lock_settings_screen.dart';
import 'package:ojastrack/features/lock/pin_store.dart';

import 'revision_screen_test.dart' show settle, waitFor;
import 'support/capture.dart';
import 'support/lock_rig.dart';

/// Opens the lock settings with the lock gate around them.
Future<LockRig> openSettings(WidgetTester tester, Future<LockRig> Function() open) async {
  usePhoneSize(tester);
  late LockRig r;
  await tester.runAsync(() async => r = await open());
  await setLife(AppLifecycleState.resumed);
  await tester.pumpWidget(r.wrap(const LockSettingsScreen()));
  await settle(tester);
  return r;
}

Future<void> closeSettings(WidgetTester tester, LockRig r) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async => r.close());
}

final next = find.byIcon(Icons.arrow_forward_rounded);
final sheet = find.byType(BottomSheet);

Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await settle(tester);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('turning on: choose a PIN, enter it again, then try the fingerprint', (tester) async {
    final r = await openSettings(tester, () => LockRig.open(next: AuthOutcome.success));
    r.auth.hold = true;
    expect(find.text('App lock is off'), findsOneWidget);
    expect(find.text('LOCK AFTER'), findsNothing);
    expect(find.text('Hide in Recent apps'), findsOneWidget);

    await tester.tap(find.text('Turn on'));
    await settle(tester);
    expect(find.text('Choose a PIN'), findsOneWidget);
    expect(find.text('4 to 6 digits. It opens OjasTrack when fingerprint or face can’t.'), findsOneWidget);

    // Next needs four digits at least.
    await typePin(tester, '135');
    await tester.tap(next);
    await settle(tester);
    expect(find.text('Choose a PIN'), findsOneWidget);
    await typePin(tester, '7');
    await tester.tap(next);
    await settle(tester);
    expect(find.text('Enter it again'), findsOneWidget);

    // A different PIN the second time shakes, then starts over.
    await typePin(tester, '1358');
    await settle(tester);
    await settle(tester);
    expect(find.text('Choose a PIN'), findsOneWidget);
    expect(find.text('Those didn’t match. Choose a PIN again.'), findsOneWidget);
    expect(r.lock.enabled, isFalse);

    await typePin(tester, '1357');
    await tester.tap(next);
    await settle(tester);
    await typePin(tester, '1357');
    await waitFor(tester, () => r.lock.enabled);
    await settle(tester);

    // Then a first try of the fingerprint, with the app left open.
    expect(find.text('Now your fingerprint or face'), findsOneWidget);
    expect(r.auth.reasons.single, 'Check that your fingerprint or face opens OjasTrack');
    r.auth.respond(AuthOutcome.success);
    await settle(tester);
    expect(
      find.text('Your fingerprint or face opens OjasTrack. Your PIN works when they can’t.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(sheet, findsNothing);
    expect(find.text('App lock is on'), findsOneWidget);
    expect(find.text('LOCK AFTER'), findsOneWidget);
    expect(find.text('4 digits'), findsOneWidget);
    expect((r.lock.locked, r.lock.pinLength), (false, 4));
    expect((await r.lock.checkPin('1357')).ok, isTrue);
    await closeSettings(tester, r);
  });

  testWidgets('lock after, hiding in Recent apps, a new PIN, lock now and turning off', (tester) async {
    final r = await openSettings(tester, () async {
      final rig = await LockRig.open(pin: '2580');
      await rig.lock.unlockWithPin('2580');
      return rig;
    });
    expect(find.text('App lock is on'), findsOneWidget);
    expect(find.text('Fingerprint or face opens OjasTrack, and your PIN when they can’t.'), findsOneWidget);

    await tester.tap(find.text('5 min'));
    await waitFor(tester, () => r.lock.lockAfterMin == 5);

    await scrollTo(tester, find.text('Hide in Recent apps'));
    await tester.tap(find.byType(Switch));
    await waitFor(tester, () => r.lock.hideInRecents);
    expect(r.window.calls, [true]);

    // A new PIN: the phone’s prompt is closed, so the PIN confirms it’s you.
    await scrollTo(tester, find.text('Change PIN'));
    await tester.tap(find.text('Change PIN'));
    await settle(tester);
    expect(r.auth.reasons.last, 'Confirm it’s you to change your PIN');
    expect(find.text('To confirm it’s you.'), findsOneWidget);
    await typePin(tester, '1111');
    await settle(tester);
    expect(find.text('Wrong PIN. 4 more tries before a short wait.'), findsOneWidget);
    await typePin(tester, '2580');
    await settle(tester);
    expect(find.text('Choose a new PIN'), findsOneWidget);
    await typePin(tester, '112233');
    await settle(tester);
    expect(find.text('Enter it again'), findsOneWidget);
    await typePin(tester, '112233');
    await waitFor(tester, () => r.lock.pinLength == 6);
    await settle(tester);
    expect(sheet, findsNothing);
    expect(find.text('PIN changed'), findsOneWidget);
    expect(find.text('6 digits'), findsOneWidget);
    expect(r.lock.locked, isFalse);

    // Lock now covers the app without asking the phone at once; the new PIN
    // opens it.
    await tester.scrollUntilVisible(find.text('Lock now'), -200, scrollable: find.byType(Scrollable).first);
    final prompts = r.auth.prompts;
    await tester.tap(find.text('Lock now'));
    await settle(tester);
    expect(find.text('OjasTrack is locked'), findsOneWidget);
    expect(r.auth.prompts, prompts);
    await tester.tap(find.text('Use PIN'));
    await settle(tester);
    await typePin(tester, '112233');
    expect(r.lock.locked, isFalse);
    await tester.pump();
    await settle(tester);

    // Turning off needs it to be you: dismissing the PIN leaves it on.
    await scrollTo(tester, find.text('Turn off app lock'));
    await tester.tap(find.text('Turn off app lock'));
    await settle(tester);
    expect(find.text('Enter your PIN'), findsOneWidget);
    await tester.tapAt(const Offset(206, 30));
    await settle(tester);
    expect(sheet, findsNothing);
    expect(r.lock.enabled, isTrue);

    r.auth.next = AuthOutcome.success;
    await tester.tap(find.text('Turn off app lock'));
    await waitFor(tester, () => !r.lock.enabled);
    await settle(tester);
    expect(r.auth.reasons.last, 'Confirm it’s you to turn off app lock');
    expect(find.text('App lock is off'), findsWidgets);
    expect(find.text('Change PIN'), findsNothing);
    expect((r.lock.pinLength, r.store.values.containsKey(PinStore.keyPin)), (null, false));
    // Hiding in Recent apps is its own choice and stays on.
    expect(r.lock.hideInRecents, isTrue);
    await closeSettings(tester, r);
  });

  testWidgets('with no fingerprint or screen lock, the PIN note says to keep it safe', (tester) async {
    final r = await openSettings(tester, () => LockRig.open(pin: '2580', can: AuthAbility.none));
    await tester.runAsync(() => r.lock.unlockWithPin('2580'));
    await settle(tester);
    expect(find.text('Your PIN opens OjasTrack. This phone has no screen lock to use as well.'), findsOneWidget);
    await scrollTo(tester, find.text('Change PIN'));
    expect(find.text('Your PIN is the only way in on this phone, so keep it somewhere safe.'), findsOneWidget);
    await closeSettings(tester, r);
  });

  testWidgets('a PIN that could not be read is explained, and a new one can be chosen', (tester) async {
    final r = await openSettings(tester, () async {
      final rig = await LockRig.open(start: false);
      await rig.app.setSetting(LockService.keyOn, true);
      await rig.settled(() => rig.app.settings.flag(LockService.keyOn));
      rig.lock.start();
      await rig.settled(() => !rig.app.settings.flag(LockService.keyOn));
      return rig;
    });
    expect(find.text('OjasTrack is locked'), findsNothing);
    expect(find.textContaining('Your PIN couldn’t be read on this phone'), findsOneWidget);
    expect(find.text('Turn on'), findsOneWidget);
    await closeSettings(tester, r);
  });

  testWidgets('in the browser it says app lock is for the phone', (tester) async {
    final r = await openSettings(tester, () => LockRig.open(supported: false));
    expect(find.text('App lock works in the phone app'), findsOneWidget);
    expect(find.text('Turn on'), findsNothing);
    expect(find.text('Hide in Recent apps'), findsNothing);
    await closeSettings(tester, r);
  });
}
