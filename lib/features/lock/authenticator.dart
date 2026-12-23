import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

/// What this phone can use to confirm it’s you, besides the app PIN.
enum AuthAbility {
  /// A fingerprint or face is set up (the phone’s screen lock works too).
  biometrics,

  /// No fingerprint or face, but the phone has a screen lock: its PIN,
  /// pattern or password can open OjasTrack.
  deviceLock,

  /// Nothing to check with: only the app PIN opens OjasTrack.
  none;

  /// Whether the phone can show its own unlock prompt.
  bool get canPrompt => this != none;
}

/// How the phone’s unlock prompt ended.
enum AuthOutcome {
  /// It was you.
  success,

  /// Closed, timed out or not recognised: try again or use the PIN.
  cancelled,

  /// Too many tries: the phone has paused fingerprint and face for now.
  lockedOut,

  /// The phone can’t check right now (nothing set up, or no screen to show
  /// the prompt on).
  unavailable,
}

/// Asks the phone to confirm it’s you with a fingerprint, face or its
/// screen lock. The lock screen and the lock settings talk to this, so
/// tests can stand in for the phone with [FakeAuthenticator].
abstract class Authenticator {
  const Authenticator();

  /// What the phone can check with right now. People add and remove
  /// fingerprints in the phone’s settings, so the app asks again whenever
  /// it comes back to the front.
  Future<AuthAbility> ability();

  /// Shows the phone’s prompt with [reason] under its title.
  Future<AuthOutcome> authenticate(String reason);

  /// The phone’s prompt on Android; nothing in the browser preview.
  static Authenticator forPlatform() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? LocalAuthenticator() : const NoAuthenticator();
}

/// The phone’s own prompt through local_auth: fingerprint or face, with the
/// phone’s PIN, pattern or password offered too. If the app is paused while
/// the prompt shows (a call comes in, or you press Home), the prompt comes
/// back with the app instead of failing.
class LocalAuthenticator extends Authenticator {
  LocalAuthenticator([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<AuthAbility> ability() async {
    try {
      if ((await _auth.getAvailableBiometrics()).isNotEmpty) return AuthAbility.biometrics;
      return await _auth.isDeviceSupported() ? AuthAbility.deviceLock : AuthAbility.none;
    } on Object catch (e) {
      // No plugin (tests, previews), no activity yet, or an odd phone: the
      // app PIN still works.
      debugPrint('Fingerprint unlock unavailable: $e');
      return AuthAbility.none;
    }
  }

  @override
  Future<AuthOutcome> authenticate(String reason) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        // Face unlock goes straight in, without an extra Confirm tap.
        sensitiveTransaction: false,
        persistAcrossBackgrounding: true,
      );
      return ok ? AuthOutcome.success : AuthOutcome.cancelled;
    } on LocalAuthException catch (e) {
      return outcomeOf(e.code);
    } on Object catch (e) {
      debugPrint('Unlock prompt failed: $e');
      return AuthOutcome.unavailable;
    }
  }

  /// What each local_auth error means for the lock screen. New codes may
  /// appear in later versions; they read as a cancelled prompt.
  static AuthOutcome outcomeOf(LocalAuthExceptionCode code) => switch (code) {
        LocalAuthExceptionCode.temporaryLockout || LocalAuthExceptionCode.biometricLockout => AuthOutcome.lockedOut,
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noBiometricHardware ||
        LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable ||
        LocalAuthExceptionCode.uiUnavailable ||
        LocalAuthExceptionCode.deviceError =>
          AuthOutcome.unavailable,
        _ => AuthOutcome.cancelled,
      };
}

/// For the browser preview and other platforms: there is nothing to ask,
/// so only the app PIN works.
class NoAuthenticator extends Authenticator {
  const NoAuthenticator();

  @override
  Future<AuthAbility> ability() async => AuthAbility.none;

  @override
  Future<AuthOutcome> authenticate(String reason) async => AuthOutcome.unavailable;
}

/// Plays the phone’s part in tests: reports [can], answers each prompt with
/// [next] (or, with [hold], waits until [respond] is called) and keeps the
/// reasons it was shown.
class FakeAuthenticator extends Authenticator {
  FakeAuthenticator({this.can = AuthAbility.biometrics, this.next = AuthOutcome.success});

  AuthAbility can;
  AuthOutcome next;

  /// Keeps each prompt open until [respond].
  bool hold = false;

  /// The reason of every prompt shown, oldest first.
  final reasons = <String>[];
  Completer<AuthOutcome>? _open;

  /// How many prompts were shown.
  int get prompts => reasons.length;

  /// Whether a held prompt is waiting for [respond].
  bool get showing => _open != null;

  @override
  Future<AuthAbility> ability() async => can;

  @override
  Future<AuthOutcome> authenticate(String reason) {
    reasons.add(reason);
    if (!hold) return Future.value(next);
    return (_open = Completer<AuthOutcome>()).future;
  }

  /// Ends the held prompt with [outcome].
  void respond(AuthOutcome outcome) {
    final open = _open;
    _open = null;
    open?.complete(outcome);
  }
}
