import 'package:flutter/foundation.dart';

import '../../domain/alerts.dart';
import 'local_alert_engine.dart';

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

  Future<List<PendingAlert>> pending();

  Future<void> schedule(PlannedAlert alert, {required bool exact});

  Future<void> show(PlannedAlert alert);

  Future<void> cancel(int id);

  static AlertEngine forPlatform() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? LocalAlertEngine() : const NoAlertEngine();
}

/// For the browser preview: plans are shown in the app, nothing rings.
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
  Future<List<PendingAlert>> pending() async => const [];

  @override
  Future<void> schedule(PlannedAlert alert, {required bool exact}) async {}

  @override
  Future<void> show(PlannedAlert alert) async {}

  @override
  Future<void> cancel(int id) async {}
}
