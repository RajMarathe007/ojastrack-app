import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../state/app_state.dart';
import 'authenticator.dart';
import 'pin_store.dart';
import 'secure_window.dart';

/// Whether the app’s content may show.
enum LockState { unlocked, locked }

/// Keeps OjasTrack private: locked at a cold start when the lock is on, and
/// again when it comes back after being away for longer than the chosen
/// time. Fingerprint, face or the phone’s screen lock opens it, and the app
/// PIN always works.
///
/// The settings stay on this phone (keys start with `lock_`): [keyOn],
/// [keyAfterMin] (0, 1, 5 or 15) and [keyHideRecents].
///
/// Screens the app opens itself never lock it: wrap the call that opens
/// one (camera, photo or file picker, share sheet, Health Connect) in
/// [suspendWhile], or in [suspendForLaunch] when the call returns at once
/// (the phone’s settings). Call [start] before the app is first built, so
/// the lock hears the back button before the app’s navigator does.
class LockService extends ChangeNotifier with WidgetsBindingObserver {
  LockService({
    required this.app,
    required this.clock,
    Authenticator? authenticator,
    PinStore? pins,
    SecureWindow? window,
    bool? supported,
  })  : auth = authenticator ?? Authenticator.forPlatform(),
        pins = pins ?? PinStore(),
        window = window ?? const SecureWindow(),
        supported = supported ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  /// Settings keys. They start with lock_, so they stay on this phone: never
  /// synced, and never brought back from a backup.
  static const keyOn = 'lock_on';
  static const keyAfterMin = 'lock_after_min';
  static const keyHideRecents = 'lock_hide_recents';

  /// Lock after: immediately, or after 1, 5 or 15 minutes away.
  static const afterChoices = [0, 1, 5, 15];

  /// A screen the app opened itself keeps it unlocked unless you stay away
  /// longer than this (or than the chosen time, if that is longer).
  static const flowGrace = Duration(minutes: 10);

  /// How soon after a [suspendForLaunch] call returns the app must leave
  /// for that trip to count as the app’s own screen.
  static const launchWindow = Duration(seconds: 5);

  /// Shown in the phone’s prompt on the lock screen.
  static const unlockReason = 'Unlock OjasTrack';

  final AppState app;
  final OjasClock clock;
  final Authenticator auth;
  final PinStore pins;
  final SecureWindow window;

  /// False in the browser preview: the lock is not offered there.
  final bool supported;

  /// What the phone can check with besides the app PIN; read when the app
  /// starts and whenever it comes back to the front.
  AuthAbility ability = AuthAbility.none;

  /// Digits in the PIN, once read (null when there is none).
  int? pinLength;

  /// The PIN couldn’t be read at start (the phone’s secure storage was
  /// reset), so the lock turned itself off rather than shut you out.
  bool lostPin = false;

  LockState _state = LockState.unlocked;
  bool _byHand = false;
  bool _authenticating = false;
  bool _started = false;
  bool _loaded = false;
  bool _disposed = false;
  bool _secure = false;
  String? _seen;

  /// When the app went to the background, and whether a screen it opened
  /// itself took it there.
  DateTime? _leftAt;
  bool _leftForFlow = false;

  /// Screens the app has open right now (see [suspendWhile]).
  final _flows = <Object>{};

  /// When a [suspendForLaunch] call last returned.
  DateTime? _launchedAt;

  /// Whether the app’s content may show right now.
  LockState get state => _state;

  /// Whether the lock screen covers the app.
  bool get locked => _state == LockState.locked;

  /// Whether it was locked with [lockNow] (Lock now in the settings) rather
  /// than at a start or after time away. The lock screen then waits for a
  /// tap before asking the phone, or face unlock would open it again at once.
  bool get lockedByHand => locked && _byHand;

  /// Whether the phone’s prompt is showing.
  bool get authenticating => _authenticating;

  /// Whether the lock is on.
  bool get enabled => supported && app.settings.flag(keyOn);

  /// Minutes away before the app locks again; 0 means at once.
  int get lockAfterMin {
    final v = app.settings.number(keyAfterMin, 0);
    return afterChoices.contains(v) ? v : 0;
  }

  /// Whether Recent apps shows a blank card for OjasTrack (screenshots are
  /// blocked too).
  bool get hideInRecents => supported && app.settings.flag(keyHideRecents);

  /// Starts following the settings and the app’s comings and goings.
  void start() {
    if (_started || !supported) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    app.addListener(_onApp);
    _onApp();
  }

  void _onApp() {
    if (_disposed || !app.loaded) return;
    if (!_loaded) {
      _loaded = true;
      // A cold start: covered from the first frame that shows anything.
      if (enabled) {
        _state = LockState.locked;
        unawaited(_readPin());
      }
      unawaited(refreshAbility());
    }
    if (!enabled && locked) _state = LockState.unlocked;
    if (hideInRecents != _secure) {
      _secure = hideInRecents;
      unawaited(window.setSecure(_secure));
    }
    final seen = '$enabled $lockAfterMin $hideInRecents $_state';
    if (seen != _seen) {
      _seen = seen;
      notifyListeners();
    }
  }

  Future<void> _readPin() async {
    final length = await pins.pinLength();
    if (_disposed) return;
    pinLength = length;
    if (length == null && enabled) {
      // A lock that can’t be opened would shut you out of your own data.
      lostPin = true;
      _state = LockState.unlocked;
      notifyListeners();
      await app.setSetting(keyOn, false);
      return;
    }
    notifyListeners();
  }

  /// Asks the phone again what it can check with.
  Future<void> refreshAbility() async {
    final now = await auth.ability();
    if (_disposed || now == ability) return;
    ability = now;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _wentAway();
      case AppLifecycleState.inactive:
      case AppLifecycleState.resumed:
        // Inactive is the first state on the way back, before anything is
        // drawn: the lock is in place for the first frame.
        _cameBack();
    }
    if (state == AppLifecycleState.resumed && _loaded) unawaited(refreshAbility());
  }

  void _wentAway() {
    if (_leftAt != null) return;
    final now = clock.now;
    _leftAt = now;
    final launched = _launchedAt;
    _launchedAt = null;
    // Each screen the app opened itself excuses this one trip away, so a
    // flow that never reports back can’t keep the lock off for good.
    _leftForFlow = _flows.isNotEmpty ||
        (launched != null && !now.isBefore(launched) && now.difference(launched) <= launchWindow);
    _flows.clear();
  }

  void _cameBack() {
    final left = _leftAt;
    if (left == null) return;
    _leftAt = null;
    // A new window after a long absence may have lost the privacy flag.
    if (_secure) unawaited(window.setSecure(true));
    if (!_loaded || !enabled || locked) return;
    if (shouldLock(clock.now.difference(left), forFlow: _leftForFlow)) _lock(byHand: false);
  }

  /// Whether being away for [away] locks the app: at once or after the
  /// chosen minutes, and after [flowGrace] at least when a screen the app
  /// opened itself took it away. A clock that went back locks it too.
  bool shouldLock(Duration away, {bool forFlow = false}) {
    if (away.isNegative) return true;
    var limit = Duration(minutes: lockAfterMin);
    if (forFlow && limit < flowGrace) limit = flowGrace;
    return away >= limit;
  }

  /// Runs while a screen the app opens itself is up (the phone’s unlock
  /// prompt, camera, photo or file picker, share sheet, Health Connect), so
  /// going there and back doesn’t lock the app. Wrap the call that opens it:
  /// `await lock.suspendWhile(picker.pickImage(...))`.
  Future<T> suspendWhile<T>(Future<T> flow) async {
    final token = Object();
    _flows.add(token);
    try {
      return await flow;
    } finally {
      _flows.remove(token);
    }
  }

  /// Like [suspendWhile], for a call that opens a system screen and returns
  /// before Android has taken the app away (the phone’s settings, Health
  /// Connect, the Play Store, a web page): if the app leaves within
  /// [launchWindow] after the call returns, that trip counts as the app’s
  /// own screen. `await lock.suspendForLaunch(openAppSettings())`.
  Future<T> suspendForLaunch<T>(Future<T> launch) async {
    try {
      return await suspendWhile(launch);
    } finally {
      _launchedAt = clock.now;
    }
  }

  /// Locks the app now (when the lock is on), as Lock now in the settings
  /// does; see [lockedByHand].
  void lockNow() => _lock(byHand: true);

  void _lock({required bool byHand}) {
    if (!enabled || locked) return;
    _byHand = byHand;
    _state = LockState.locked;
    notifyListeners();
  }

  void _unlock() {
    if (_disposed || !locked) return;
    _state = LockState.unlocked;
    _leftAt = null;
    notifyListeners();
  }

  /// Shows the phone’s prompt and opens the app when it’s you.
  Future<AuthOutcome> unlockWithBiometrics() async {
    final outcome = await confirmWithBiometrics(unlockReason);
    if (outcome == AuthOutcome.success) _unlock();
    return outcome;
  }

  /// Shows the phone’s prompt with [reason] without opening the app, to
  /// confirm it’s you before a change to the lock. A second call while the
  /// prompt shows is answered as cancelled.
  Future<AuthOutcome> confirmWithBiometrics(String reason) async {
    if (_authenticating) return AuthOutcome.cancelled;
    _authenticating = true;
    notifyListeners();
    final AuthOutcome outcome;
    try {
      outcome = await suspendWhile(auth.authenticate(reason));
    } finally {
      _authenticating = false;
      if (!_disposed) notifyListeners();
    }
    // It’s you, so earlier wrong PIN tries (perhaps someone else’s) no longer
    // count: one slip of the PIN later shouldn’t start a wait at once.
    if (outcome == AuthOutcome.success) unawaited(pins.forgetMisses());
    return outcome;
  }

  /// Checks [pin] and opens the app when it’s right.
  Future<PinCheck> unlockWithPin(String pin) async {
    final result = await checkPin(pin);
    if (result.ok) _unlock();
    return result;
  }

  /// Checks [pin] without opening the app; wrong tries count all the same.
  Future<PinCheck> checkPin(String pin) => pins.check(pin, clock.now);

  /// When the PIN can be tried again after too many wrong tries, or null.
  Future<DateTime?> pinWait() => pins.waitUntil(clock.now);

  /// Saves [pin] and turns the lock on; the app stays open for now.
  Future<void> turnOn(String pin) async {
    await pins.setPin(pin);
    pinLength = pin.length;
    lostPin = false;
    await app.setSetting(keyOn, true);
    notifyListeners();
  }

  /// Replaces the PIN.
  Future<void> changePin(String pin) async {
    await pins.setPin(pin);
    pinLength = pin.length;
    notifyListeners();
  }

  /// Turns the lock off and forgets the PIN. Confirm it’s you first.
  Future<void> turnOff() async {
    await app.setSetting(keyOn, false);
    try {
      await pins.clear();
    } on Object catch (e) {
      // The lock is off either way, and turning it on again replaces the PIN.
      debugPrint('Could not forget the PIN: $e');
    }
    pinLength = null;
    _state = LockState.unlocked;
    if (!_disposed) notifyListeners();
  }

  /// Saves how many minutes away (one of [afterChoices]) lock the app again.
  Future<void> setLockAfter(int minutes) => app.setSetting(keyAfterMin, minutes);

  /// Saves whether Recent apps shows a blank card for OjasTrack.
  Future<void> setHideInRecents(bool on) => app.setSetting(keyHideRecents, on);

  /// Back on the lock screen leaves the app, as it does on the first screen,
  /// instead of closing something behind the lock.
  @override
  Future<bool> didPopRoute() async {
    if (!locked) return false;
    unawaited(SystemNavigator.pop().catchError((Object e) => debugPrint('Could not leave the app: $e')));
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      app.removeListener(_onApp);
    }
    super.dispose();
  }
}

/// Puts the [LockService] above the app, for the lock gate and settings.
class LockScope extends InheritedNotifier<LockService> {
  const LockScope({super.key, required LockService service, required super.child}) : super(notifier: service);

  /// Read without rebuilding on changes.
  static LockService of(BuildContext context) => maybeOf(context)!;

  /// Like [of], for widgets that may be shown without the lock around them.
  static LockService? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<LockScope>()?.notifier;

  /// Read and rebuild whenever the lock or its settings change.
  static LockService watch(BuildContext context) => maybeWatch(context)!;

  /// Like [watch], for widgets that may be shown without the lock around them.
  static LockService? maybeWatch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LockScope>()?.notifier;

  /// Runs [flow] (a screen the app opens itself) without it locking the
  /// app; just runs it where there is no lock, as in tests.
  static Future<T> suspendWhile<T>(BuildContext context, Future<T> flow) =>
      maybeOf(context)?.suspendWhile(flow) ?? flow;

  /// Like [suspendWhile], for a call that opens a system screen and returns
  /// at once (see [LockService.suspendForLaunch]).
  static Future<T> suspendForLaunch<T>(BuildContext context, Future<T> launch) =>
      maybeOf(context)?.suspendForLaunch(launch) ?? launch;
}
