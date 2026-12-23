import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/features/lock/authenticator.dart';
import 'package:ojastrack/features/lock/lock_service.dart';
import 'package:ojastrack/features/lock/pin_store.dart';
import 'package:ojastrack/features/lock/secure_window.dart';

import 'support/lock_rig.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PinStore', () {
    PinStore fresh([MemorySecretStore? store]) =>
        PinStore(store: store ?? MemorySecretStore(), rounds: 2000, random: Random(7));

    test('PBKDF2 matches the RFC 7914 test vectors', () {
      String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
      expect(
        hex(pbkdf2Sha256(utf8.encode('passwd'), utf8.encode('salt'), 1)),
        '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc',
      );
      expect(
        hex(pbkdf2Sha256(utf8.encode('Password'), utf8.encode('NaCl'), 80000)),
        '4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56',
      );
    });

    test('keeps only a salted hash of 4 to 6 digits', () async {
      final store = MemorySecretStore();
      final pins = fresh(store);
      expect(await pins.pinLength(), isNull);
      for (final bad in ['123', '1234567', '12a4', ' 1234', '']) {
        expect(() => pins.setPin(bad), throwsArgumentError, reason: bad);
      }

      await pins.setPin('2580');
      final saved = store.values[PinStore.keyPin]!;
      expect(saved, startsWith('pbkdf2-sha256\$2000\$4\$'));
      expect(saved, isNot(contains('2580')));
      expect(await pins.pinLength(), 4);
      final now = DateTime(2026, 12, 23, 9);
      expect((await pins.check('2580', now)).ok, isTrue);
      expect((await pins.check('2581', now)).status, PinStatus.wrong);

      // The same PIN again gets a new salt, so a new hash.
      await pins.setPin('2580');
      expect(store.values[PinStore.keyPin], isNot(saved));
      expect((await pins.check('2580', now)).ok, isTrue);

      // A new store on the same storage (the app restarted) knows it.
      expect((await PinStore(store: store, rounds: 50).check('2580', now)).ok, isTrue);

      await pins.clear();
      expect(await pins.pinLength(), isNull);
      expect((await pins.check('2580', now)).status, PinStatus.noPin);
      expect(store.values, isEmpty);
    });

    test('after five wrong tries a wait starts at 30 seconds and grows', () async {
      final store = MemorySecretStore();
      final pins = fresh(store);
      await pins.setPin('135790');
      var now = DateTime(2026, 12, 23, 9);

      for (var left = 4; left >= 1; left--) {
        final r = await pins.check('000000', now);
        expect((r.status, r.triesLeft, r.waitUntil), (PinStatus.wrong, left, null));
      }
      var r = await pins.check('000000', now);
      expect((r.status, r.waitUntil), (PinStatus.wrong, now.add(const Duration(seconds: 30))));

      // Even the right PIN waits, and the wait survives a restart.
      now = now.add(const Duration(seconds: 20));
      r = await PinStore(store: store, rounds: 2000).check('135790', now);
      expect((r.status, r.waitUntil), (PinStatus.waiting, DateTime(2026, 12, 23, 9, 0, 30)));
      expect(await pins.waitUntil(now), DateTime(2026, 12, 23, 9, 0, 30));

      // Each miss after a wait doubles it, up to an hour.
      final waits = <int>[];
      for (var i = 0; i < 9; i++) {
        now = (await pins.waitUntil(now)) ?? now;
        r = await pins.check('000000', now);
        waits.add(r.waitUntil!.difference(now).inSeconds);
      }
      expect(waits, [60, 120, 240, 480, 960, 1920, 3600, 3600, 3600]);
      expect(PinStore.waitAfter(4), isNull);
      expect(PinStore.waitAfter(5), const Duration(seconds: 30));

      // The right PIN after the wait opens and forgets the misses.
      now = (await pins.waitUntil(now))!;
      expect((await pins.check('135790', now)).ok, isTrue);
      expect(store.values.keys, [PinStore.keyPin]);
      expect((await pins.check('000000', now)).triesLeft, 4);
    });

    test('a clock that went back cannot stretch the wait', () async {
      final pins = fresh();
      await pins.setPin('2468');
      final now = DateTime(2026, 12, 23, 9);
      for (var i = 0; i < 5; i++) {
        await pins.check('1111', now);
      }
      expect(await pins.waitUntil(now), now.add(const Duration(seconds: 30)));
      // Set back a day: the wait starts again from then, no longer.
      final earlier = now.subtract(const Duration(days: 1));
      expect(await pins.waitUntil(earlier), earlier.add(const Duration(seconds: 30)));
      expect(await pins.waitUntil(earlier.add(const Duration(seconds: 31))), isNull);
    });

    test('failing storage never checks a try it can’t count, nor keeps the right PIN out', () async {
      final store = FlakySecretStore();
      final pins = fresh(store);
      await pins.setPin('2580');
      final now = DateTime(2026, 12, 23, 9);
      expect((await pins.check('1111', now)).triesLeft, 4);

      // A try that can’t be counted isn’t checked either.
      store.failWrites = true;
      await expectLater(pins.check('2580', now), throwsA(isA<PlatformException>()));
      store.failWrites = false;
      expect(store.values[PinStore.keyFails], '1');

      // The right PIN opens even when the misses can’t be forgotten.
      store.failDeletes = true;
      expect((await pins.check('2580', now)).ok, isTrue);
      expect(store.values[PinStore.keyFails], '2');
      store.failDeletes = false;
      await pins.forgetMisses();
      expect(store.values.keys, [PinStore.keyPin]);
    });

    test('the full-strength hash runs in the background and still checks', () async {
      final pins = PinStore(store: MemorySecretStore());
      expect(pins.rounds, PinStore.defaultRounds);
      await pins.setPin('9876');
      final now = DateTime(2026, 12, 23, 9);
      expect((await pins.check('9876', now)).ok, isTrue);
      expect((await pins.check('9875', now)).ok, isFalse);
    });

    test('a record that is not a PIN reads as none', () {
      expect(PinRecord.decode(null), isNull);
      expect(PinRecord.decode('1234'), isNull);
      expect(PinRecord.decode(r'pbkdf2-sha256$x$4$AA==$AA=='), isNull);
      expect(PinRecord.decode(r'pbkdf2-sha256$10$4$not base64$AA=='), isNull);
      final r = PinRecord.decode(r'pbkdf2-sha256$10$4$AAE=$AgM=')!;
      expect((r.rounds, r.length), (10, 4));
      expect(r.salt, [0, 1]);
      expect(r.hash, [2, 3]);
    });
  });

  group('Authenticator', () {
    test('local_auth errors read as the lock screen needs them', () {
      expect(LocalAuthenticator.outcomeOf(LocalAuthExceptionCode.temporaryLockout), AuthOutcome.lockedOut);
      expect(LocalAuthenticator.outcomeOf(LocalAuthExceptionCode.biometricLockout), AuthOutcome.lockedOut);
      expect(LocalAuthenticator.outcomeOf(LocalAuthExceptionCode.noBiometricsEnrolled), AuthOutcome.unavailable);
      expect(LocalAuthenticator.outcomeOf(LocalAuthExceptionCode.noCredentialsSet), AuthOutcome.unavailable);
      expect(LocalAuthenticator.outcomeOf(LocalAuthExceptionCode.userCanceled), AuthOutcome.cancelled);
      expect(LocalAuthenticator.outcomeOf(LocalAuthExceptionCode.systemCanceled), AuthOutcome.cancelled);
      expect(LocalAuthenticator.outcomeOf(LocalAuthExceptionCode.userRequestedFallback), AuthOutcome.cancelled);
    });

    test('without the plugin it offers only the PIN, without errors', () async {
      final auth = LocalAuthenticator();
      expect(await auth.ability(), AuthAbility.none);
      expect(await auth.authenticate('Unlock OjasTrack'), AuthOutcome.unavailable);
      expect(await const NoAuthenticator().ability(), AuthAbility.none);
    });
  });

  group('SecureWindow', () {
    test('sets the window flag through com.ojastrack.app/secure', () async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(SecureWindow.channel, (call) async {
        calls.add(call);
        return null;
      });
      await const SecureWindow().setSecure(true);
      await const SecureWindow().setSecure(false);
      expect(calls.map((c) => c.method), ['setSecure', 'setSecure']);
      expect(calls.map((c) => c.arguments), [
        {'on': true},
        {'on': false},
      ]);
      // Without the Android side nothing happens, quietly.
      messenger.setMockMethodCallHandler(SecureWindow.channel, null);
      await const SecureWindow().setSecure(true);
    });
  });

  group('LockService', () {
    test('locks at a cold start when on, and opens with the PIN or the phone', () async {
      final r = await LockRig.open(pin: '2580');
      addTearDown(r.close);
      expect((r.lock.enabled, r.lock.locked, r.lock.pinLength), (true, true, 4));

      final wrong = await r.lock.unlockWithPin('1111');
      expect((wrong.status, wrong.triesLeft, r.lock.locked), (PinStatus.wrong, 4, true));
      expect((await r.lock.unlockWithPin('2580')).ok, isTrue);
      expect(r.lock.locked, isFalse);

      r.lock.lockNow();
      expect(r.lock.locked, isTrue);
      r.auth.next = AuthOutcome.cancelled;
      expect(await r.lock.unlockWithBiometrics(), AuthOutcome.cancelled);
      expect(r.lock.locked, isTrue);
      r.auth.next = AuthOutcome.success;
      expect(await r.lock.unlockWithBiometrics(), AuthOutcome.success);
      expect(r.lock.locked, isFalse);
      expect(r.auth.reasons, [LockService.unlockReason, LockService.unlockReason]);
    });

    test('stays open when off, and in the browser', () async {
      final off = await LockRig.open();
      addTearDown(off.close);
      off.away(const Duration(hours: 2));
      expect((off.lock.enabled, off.lock.locked), (false, false));

      final web = await LockRig.open(pin: '2580', supported: false);
      addTearDown(web.close);
      expect((web.lock.enabled, web.lock.locked), (false, false));
      web.lock.lockNow();
      expect(web.lock.locked, isFalse);
    });

    test('locks again only once the chosen time away has passed', () async {
      final r = await LockRig.open(pin: '2580', afterMin: 5);
      addTearDown(r.close);
      await r.lock.unlockWithPin('2580');

      r.away(const Duration(minutes: 4, seconds: 59));
      expect(r.lock.locked, isFalse);
      r.away(const Duration(minutes: 5));
      expect(r.lock.locked, isTrue);

      await r.lock.unlockWithPin('2580');
      await r.lock.setLockAfter(15);
      await r.settled(() => r.lock.lockAfterMin == 15);
      r.away(const Duration(minutes: 14));
      expect(r.lock.locked, isFalse);
      r.away(const Duration(minutes: 15));
      expect(r.lock.locked, isTrue);

      // Coming back to the front (inactive) is when it locks, before the
      // first frame is drawn.
      await r.lock.unlockWithPin('2580');
      r.leave();
      r.clock.advance(const Duration(minutes: 20));
      r.lock.didChangeAppLifecycleState(AppLifecycleState.hidden);
      expect(r.lock.locked, isFalse);
      r.lock.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(r.lock.locked, isTrue);
    });

    test('immediately means any trip away, but not the notification shade', () async {
      final r = await LockRig.open(pin: '2580');
      addTearDown(r.close);
      await r.lock.unlockWithPin('2580');
      expect(r.lock.lockAfterMin, 0);

      // The shade or a system dialog only makes the app inactive.
      r.lock.didChangeAppLifecycleState(AppLifecycleState.inactive);
      r.clock.advance(const Duration(minutes: 3));
      r.lock.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(r.lock.locked, isFalse);

      r.away(Duration.zero);
      expect(r.lock.locked, isTrue);
    });

    test('a clock that went back while away locks', () async {
      final r = await LockRig.open(pin: '2580', afterMin: 15);
      addTearDown(r.close);
      await r.lock.unlockWithPin('2580');
      r.away(const Duration(hours: -3));
      expect(r.lock.locked, isTrue);
    });

    test('screens the app opens itself do not lock it', () async {
      final r = await LockRig.open(pin: '2580');
      addTearDown(r.close);
      await r.lock.unlockWithPin('2580');

      // The camera: away and back while the picker runs.
      final picker = Completer<String>();
      final picked = r.lock.suspendWhile(picker.future);
      r.away(const Duration(minutes: 3));
      picker.complete('photo.jpg');
      expect(await picked, 'photo.jpg');
      expect(r.lock.locked, isFalse);

      // The picker’s answer may come before Android says the app is back.
      final share = Completer<void>();
      final shared = r.lock.suspendWhile(share.future);
      r.leave();
      r.clock.advance(const Duration(minutes: 2));
      share.complete();
      await shared;
      r.comeBack();
      expect(r.lock.locked, isFalse);

      // Once it’s done, a trip away counts again.
      r.away(const Duration(seconds: 5));
      expect(r.lock.locked, isTrue);
      await r.lock.unlockWithPin('2580');

      // A flow that never reports back excuses one trip, not every later one.
      r.lock.suspendWhile(Completer<void>().future);
      r.away(const Duration(minutes: 1));
      expect(r.lock.locked, isFalse);
      r.away(const Duration(minutes: 1));
      expect(r.lock.locked, isTrue);
      await r.lock.unlockWithPin('2580');

      // Staying away for long still locks, even from the app’s own screen.
      final camera = Completer<void>();
      r.lock.suspendWhile(camera.future);
      r.away(LockService.flowGrace);
      expect(r.lock.locked, isTrue);
      camera.complete();
    });

    test('a screen that opens and returns at once excuses the trip right after it', () async {
      final r = await LockRig.open(pin: '2580');
      addTearDown(r.close);
      await r.lock.unlockWithPin('2580');

      // The phone’s settings: the call is done before Android takes the app away.
      expect(await r.lock.suspendForLaunch(Future.value(true)), isTrue);
      r.clock.advance(const Duration(seconds: 1));
      r.away(const Duration(minutes: 3));
      expect(r.lock.locked, isFalse);

      // Only that trip: the next one counts again.
      r.away(const Duration(seconds: 5));
      expect(r.lock.locked, isTrue);
      await r.lock.unlockWithPin('2580');

      // A launch that opened nothing excuses nothing a while later.
      await r.lock.suspendForLaunch(Future.value(false));
      r.clock.advance(LockService.launchWindow + const Duration(seconds: 1));
      r.away(const Duration(seconds: 5));
      expect(r.lock.locked, isTrue);
    });

    test('the phone’s own prompt does not lock the app behind it', () async {
      final r = await LockRig.open(pin: '2580');
      addTearDown(r.close);
      r.auth.hold = true;
      final outcome = r.lock.unlockWithBiometrics();
      expect(r.lock.authenticating, isTrue);
      // A second prompt while one shows is not started.
      expect(await r.lock.confirmWithBiometrics('Again'), AuthOutcome.cancelled);
      // Choosing the phone’s screen lock in the prompt may leave the app.
      r.away(const Duration(seconds: 20));
      r.auth.respond(AuthOutcome.success);
      expect(await outcome, AuthOutcome.success);
      expect((r.lock.locked, r.lock.authenticating, r.auth.prompts), (false, false, 1));

      // With the app open (confirming a change in the lock settings), a trip
      // away while the prompt shows doesn’t lock it either.
      final confirm = r.lock.confirmWithBiometrics('Confirm it’s you');
      r.away(const Duration(seconds: 20));
      expect(r.lock.locked, isFalse);
      r.auth.respond(AuthOutcome.success);
      expect(await confirm, AuthOutcome.success);

      r.auth.hold = false;
      r.auth.next = AuthOutcome.success;
      expect(await r.lock.confirmWithBiometrics('Confirm it’s you'), AuthOutcome.success);
      expect(r.lock.locked, isFalse);
      r.away(const Duration(seconds: 1));
      expect(r.lock.locked, isTrue);
    });

    test('the phone’s unlock forgets earlier wrong PIN tries', () async {
      final r = await LockRig.open(pin: '2580');
      addTearDown(r.close);
      for (var i = 0; i < PinStore.freeTries; i++) {
        await r.lock.unlockWithPin('0000');
      }
      expect(await r.lock.pinWait(), isNotNull);

      // A closed prompt proves nothing: the wait stays.
      expect(await r.lock.unlockWithBiometrics(), AuthOutcome.cancelled);
      await pumpEventQueue();
      expect(await r.lock.pinWait(), isNotNull);

      r.auth.next = AuthOutcome.success;
      expect(await r.lock.unlockWithBiometrics(), AuthOutcome.success);
      await pumpEventQueue();
      expect(await r.lock.pinWait(), isNull);
      // One slip of the PIN later is one wrong try, not a wait at once.
      r.lock.lockNow();
      final slip = await r.lock.unlockWithPin('2581');
      expect((slip.status, slip.triesLeft, slip.waitUntil), (PinStatus.wrong, 4, null));
    });

    test('a lost PIN turns the lock off instead of shutting you out', () async {
      final r = await LockRig.open(start: false);
      addTearDown(r.close);
      await r.app.setSetting(LockService.keyOn, true);
      await r.settled(() => r.app.settings.flag(LockService.keyOn));

      r.lock.start();
      expect(r.lock.locked, isTrue);
      await r.settled(() => !r.app.settings.flag(LockService.keyOn));
      expect((r.lock.locked, r.lock.lostPin, r.lock.enabled), (false, true, false));

      await r.lock.turnOn('4321');
      await r.settled(() => r.lock.enabled);
      expect((r.lock.lostPin, r.lock.pinLength), (false, 4));
    });

    test('turning on, changing the PIN and turning off', () async {
      final r = await LockRig.open();
      addTearDown(r.close);
      await r.lock.turnOn('1357');
      await r.settled(() => r.lock.enabled);
      expect((r.lock.locked, r.lock.pinLength), (false, 4));

      await r.lock.changePin('246802');
      expect(r.lock.pinLength, 6);
      expect((await r.lock.checkPin('1357')).ok, isFalse);
      expect((await r.lock.checkPin('246802')).ok, isTrue);
      expect(r.lock.locked, isFalse);

      r.lock.lockNow();
      await r.lock.turnOff();
      await r.settled(() => !r.lock.enabled);
      expect((r.lock.locked, r.lock.pinLength), (false, null));
      expect(r.store.values, isEmpty);
    });

    test('turning off still works when the PIN can’t be forgotten', () async {
      final secrets = FlakySecretStore();
      final r = await LockRig.open(pin: '2580', secrets: secrets);
      addTearDown(r.close);
      await r.lock.unlockWithPin('2580');
      secrets.failDeletes = true;
      await r.lock.turnOff();
      await r.settled(() => !r.lock.enabled);
      expect((r.lock.locked, r.lock.pinLength), (false, null));

      // Turning it on again replaces the PIN that stayed behind.
      secrets.failDeletes = false;
      await r.lock.turnOn('9753');
      await r.settled(() => r.lock.enabled);
      expect((await r.lock.checkPin('2580')).ok, isFalse);
      expect((await r.lock.checkPin('9753')).ok, isTrue);
    });

    test('Recent apps hides the app while the setting is on', () async {
      final r = await LockRig.open(hide: true);
      addTearDown(r.close);
      expect(r.window.calls, [true]);
      await r.lock.setHideInRecents(false);
      await r.settled(() => !r.lock.hideInRecents);
      expect(r.window.calls, [true, false]);

      // Back from the background, the flag is set again for a new window.
      await r.lock.setHideInRecents(true);
      await r.settled(() => r.lock.hideInRecents);
      r.away(const Duration(minutes: 1));
      expect(r.window.calls, [true, false, true, true]);
    });

    test('back on the lock screen leaves the app instead of going back in it', () async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final platform = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platform.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final r = await LockRig.open(pin: '2580');
      addTearDown(r.close);
      expect(await r.lock.didPopRoute(), isTrue);
      expect(platform, ['SystemNavigator.pop']);
      await r.lock.unlockWithPin('2580');
      expect(await r.lock.didPopRoute(), isFalse);
    });
  });
}
