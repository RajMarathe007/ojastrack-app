/// The app lock on an in-memory database with stand-ins for the phone: a
/// clock that moves only when a test moves it, a fake fingerprint prompt,
/// PIN storage in memory and a window that only remembers what it was told.
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/lock/authenticator.dart';
import 'package:ojastrack/features/lock/lock_gate.dart';
import 'package:ojastrack/features/lock/lock_service.dart';
import 'package:ojastrack/features/lock/pin_pad.dart';
import 'package:ojastrack/features/lock/pin_store.dart';
import 'package:ojastrack/features/lock/secure_window.dart';
import 'package:ojastrack/state/app_state.dart';

import '../revision_screen_test.dart' show until;

/// The app clock, with time that moves only when a test moves it.
class TestClock extends OjasClock {
  TestClock(DateTime start) : _now = start;

  DateTime _now;

  @override
  DateTime get now => _now;

  /// Moves time by [d] (back, when negative) and tells the clock’s listeners.
  void advance(Duration d) {
    _now = _now.add(d);
    seconds.value = _now;
    minutes.value = _now;
  }
}

/// Secure storage in memory that can be told to fail, the way the phone’s
/// keystore sometimes does: writes, deletes or both throw while set.
class FlakySecretStore extends MemorySecretStore {
  bool failWrites = false;
  bool failDeletes = false;

  static PlatformException get _broken => PlatformException(code: 'Exception encountered', message: 'Keystore');

  @override
  Future<void> write(String key, String value) async {
    if (failWrites) throw _broken;
    await super.write(key, value);
  }

  @override
  Future<void> delete(String key) async {
    if (failDeletes) throw _broken;
    await super.delete(key);
  }
}

/// Remembers what the lock asked of the window instead of calling Android.
class FakeSecureWindow extends SecureWindow {
  final calls = <bool>[];

  @override
  Future<void> setSecure(bool on) async => calls.add(on);
}

/// Tells the app it moved to [state], the way Android does: the states in
/// between are reported too, so every listener sees each step.
Future<void> setLife(AppLifecycleState state) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/lifecycle',
      const StringCodec().encodeMessage(state.toString()),
      (_) {},
    );

/// Types [pin] on the number pad that is showing.
Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.descendant(of: find.byType(PinEntry), matching: find.text(d)));
    await tester.pump();
  }
}

/// The app’s settings on an in-memory database with a lock that has a fake
/// phone prompt, PIN storage in memory (with fewer hash rounds) and a fake
/// window. With [pin] the lock is on with that PIN, as after a cold start.
class LockRig {
  LockRig._(this.app, this.clock, this.auth, this.store, this.window, this.lock);

  final AppState app;
  final TestClock clock;
  final FakeAuthenticator auth;
  final MemorySecretStore store;
  final FakeSecureWindow window;
  final LockService lock;

  PinStore get pins => lock.pins;

  /// Opens the rig. In a widget test, call it inside `tester.runAsync`.
  /// [secrets] stands in for the phone’s secure storage (a fresh one in
  /// memory when not given).
  static Future<LockRig> open({
    String? pin,
    int afterMin = 0,
    bool hide = false,
    AuthAbility can = AuthAbility.biometrics,
    AuthOutcome next = AuthOutcome.cancelled,
    bool supported = true,
    bool start = true,
    DateTime? at,
    MemorySecretStore? secrets,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final app = AppState(OjasDatabase(NativeDatabase.memory()));
    await until(app, () => app.loaded);
    final store = secrets ?? MemorySecretStore();
    final pins = PinStore(store: store, rounds: 2000);
    if (pin != null) {
      await pins.setPin(pin);
      await app.setSetting(LockService.keyOn, true);
    }
    if (afterMin != 0) await app.setSetting(LockService.keyAfterMin, afterMin);
    if (hide) await app.setSetting(LockService.keyHideRecents, true);
    await until(
      app,
      () =>
          app.settings.flag(LockService.keyOn) == (pin != null) &&
          app.settings.number(LockService.keyAfterMin, 0) == afterMin &&
          app.settings.flag(LockService.keyHideRecents) == hide,
    );
    final clock = TestClock(at ?? DateTime(2026, 12, 23, 9));
    final auth = FakeAuthenticator(can: can, next: next);
    final window = FakeSecureWindow();
    final lock = LockService(
      app: app,
      clock: clock,
      authenticator: auth,
      pins: pins,
      window: window,
      supported: supported,
    );
    if (start) lock.start();
    final r = LockRig._(app, clock, auth, store, window, lock);
    if (start && supported) await until(lock, () => lock.ability == can && (pin == null || lock.pinLength != null));
    return r;
  }

  /// Settings saved by the lock reach the app (the database answers later).
  Future<void> settled(bool Function() test) => until(app, test);

  /// Leaves the app as Android reports it: inactive, hidden, paused.
  void leave() {
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      lock.didChangeAppLifecycleState(s);
    }
  }

  /// Comes back to the app: hidden, inactive, resumed.
  void comeBack() {
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      lock.didChangeAppLifecycleState(s);
    }
  }

  /// Away for [d], then back.
  void away(Duration d) {
    leave();
    clock.advance(d);
    comeBack();
  }

  /// [home] in the app’s scopes with the lock gate around it, as app.dart
  /// puts it, in the look of [phase].
  Widget wrap(Widget home, {DayPhase phase = DayPhase.day}) => ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: LockScope(
            service: lock,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ojasTheme(ThemePack.livingSky, phase),
              builder: (context, child) => LockGate(child: child!),
              home: home,
            ),
          ),
        ),
      );

  void close() {
    lock.dispose();
    clock.dispose();
    app.dispose();
  }
}
