import 'package:flutter/foundation.dart';

import '../../domain/alerts.dart';
import 'local_alert_engine.dart';
import 'tone_preview.dart';

/// A tap on an alert, or on one of its buttons.
class AlertTap {
  const AlertTap(this.alert, {this.button});

  final PlannedAlert alert;
  final AlertButton? button;
}

/// Whether the phone lets OjasTrack alert you.
class AlertAccess {
  const AlertAccess({required this.notifications, required this.exact});

  static const unknown = AlertAccess(notifications: true, exact: true);

  final bool notifications;

  /// Alerts ring on the minute; without this Android may delay them a bit.
  final bool exact;
}

/// The phone's sound mode.
enum Ringer { normal, vibrate, silent, unknown }

/// What could keep an alert from making a sound right now.
class SoundCheck {
  const SoundCheck({this.ringer = Ringer.unknown, this.doNotDisturb = false, this.muted = const []});

  static const unknown = SoundCheck();

  final Ringer ringer;

  /// Do not disturb (or a mode that turns it on, such as Samsung's sleep mode).
  final bool doNotDisturb;

  /// Kinds of alert turned down in the phone's settings (no sound or no pop-up).
  final List<AlertChannel> muted;

  bool get allClear => ringer != Ringer.silent && ringer != Ringer.vibrate && !doNotDisturb && muted.isEmpty;
}

/// How playing a sound to try it went.
enum TonePlay {
  playing,

  /// Played, but the phone's volume for it is off (or it is on silent or
  /// vibrate), so nothing may be heard.
  muted,

  /// It couldn't play: Vibrate only in the browser preview, for example.
  unavailable,
}

/// An alert waiting on the phone.
class PendingAlert {
  const PendingAlert(this.id, this.payload);

  final int id;
  final String? payload;
}

/// Shows and schedules alerts on the phone.
abstract class AlertEngine {
  /// Whether alerts really reach the phone (false in the browser preview).
  bool get supported;

  Future<void> init(void Function(AlertTap tap) onTap);

  /// The alert that opened the app, if one did.
  Future<AlertTap?> launchTap();

  Future<AlertAccess> access();

  /// Asks to notify (and, with [exact], to ring on the minute).
  Future<AlertAccess> requestAccess({bool exact = false});

  /// Silent mode, Do not disturb and muted alert kinds, as the phone reports them.
  Future<SoundCheck> soundCheck();

  /// Opens the phone's settings: for one kind of alert, all of OjasTrack's
  /// notifications, or (with [doNotDisturb]) Do not disturb.
  Future<void> openSettings({AlertChannel? channel, bool doNotDisturb = false});

  /// Makes each kind of alert ring with its sound in [tones] from now on,
  /// and takes away the phone's channels for sounds no longer used. A
  /// channel with an alert still showing stays (taking it away would take
  /// the alert too): the answer is false while one does, so call again later.
  Future<bool> useTones(Map<AlertChannel, AlertTone> tones);

  /// Plays [tone] once, as an alert of [channel] would ring (timers ring as
  /// alarms), to try it. Playing another stops it.
  Future<TonePlay> playTone(AlertTone tone, {AlertChannel channel = AlertChannel.activities});

  Future<void> stopTone();

  Future<List<PendingAlert>> pending();

  Future<void> schedule(PlannedAlert alert, {required bool exact});

  Future<void> show(PlannedAlert alert);

  Future<void> cancel(int id);

  /// Takes away every alert: the planned ones and those already showing.
  Future<void> cancelAll();

  static AlertEngine forPlatform() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? LocalAlertEngine() : const NoAlertEngine();
}

/// For the browser preview: plans are shown in the app, nothing rings, but
/// the OjasTrack tones play so you can pick one.
class NoAlertEngine implements AlertEngine {
  const NoAlertEngine();

  @override
  bool get supported => false;

  @override
  Future<void> init(void Function(AlertTap tap) onTap) async {}

  @override
  Future<AlertTap?> launchTap() async => null;

  @override
  Future<AlertAccess> access() async => const AlertAccess(notifications: false, exact: false);

  @override
  Future<AlertAccess> requestAccess({bool exact = false}) => access();

  @override
  Future<SoundCheck> soundCheck() async => SoundCheck.unknown;

  @override
  Future<void> openSettings({AlertChannel? channel, bool doNotDisturb = false}) async {}

  @override
  Future<bool> useTones(Map<AlertChannel, AlertTone> tones) async => true;

  @override
  Future<TonePlay> playTone(AlertTone tone, {AlertChannel channel = AlertChannel.activities}) async {
    final file = tone.file;
    if (file == null) {
      stopToneFile();
      return TonePlay.unavailable;
    }
    return await playToneFile(file) ? TonePlay.playing : TonePlay.unavailable;
  }

  @override
  Future<void> stopTone() async => stopToneFile();

  @override
  Future<List<PendingAlert>> pending() async => const [];

  @override
  Future<void> schedule(PlannedAlert alert, {required bool exact}) async {}

  @override
  Future<void> show(PlannedAlert alert) async {}

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> cancelAll() async {}
}
