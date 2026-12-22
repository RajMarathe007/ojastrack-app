import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/theme/colors.dart';
import '../../data/db/database.dart';
import '../../domain/alerts.dart';
import 'alert_actions.dart';
import 'alert_bridge.dart';
import 'alert_engine.dart';

/// White silhouette in android/app/src/main/res/drawable.
const _icon = 'ic_stat_ojas';

/// Alerts as Android notifications.
///
/// Times go to Android as moments in UTC, which is all a one-off alarm
/// needs, so no time zone data is bundled.
class LocalAlertEngine implements AlertEngine {
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  bool get supported => true;

  @override
  Future<void> init(void Function(AlertTap tap) onTap) async {
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings(_icon)),
      onDidReceiveNotificationResponse: (r) {
        final tap = _tapOf(r);
        if (tap != null) onTap(tap);
      },
      onDidReceiveBackgroundNotificationResponse: alertButtonInBackground,
    );
    for (final c in AlertChannel.values) {
      await _android?.createNotificationChannel(AndroidNotificationChannel(
        c.name,
        c.label,
        description: c.description,
        importance: _importance(c),
        playSound: c != AlertChannel.quiet,
        enableVibration: c != AlertChannel.quiet,
      ));
    }
  }

  @override
  Future<AlertTap?> launchTap() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    final r = d?.notificationResponse;
    return d?.didNotificationLaunchApp == true && r != null ? _tapOf(r) : null;
  }

  @override
  Future<AlertAccess> access() async {
    final a = _android;
    if (a == null) return AlertAccess.unknown;
    return AlertAccess(
      notifications: await a.areNotificationsEnabled() ?? false,
      exact: await a.canScheduleExactNotifications() ?? false,
    );
  }

  @override
  Future<AlertAccess> requestAccess({bool exact = false}) async {
    await _android?.requestNotificationsPermission();
    if (exact) await _android?.requestExactAlarmsPermission();
    return access();
  }

  @override
  Future<List<PendingAlert>> pending() async => [
        for (final p in await _plugin.pendingNotificationRequests()) PendingAlert(p.id, p.payload),
      ];

  @override
  Future<void> schedule(PlannedAlert alert, {required bool exact}) async {
    Future<void> go(AndroidScheduleMode mode) => _plugin.zonedSchedule(
          id: alert.id,
          scheduledDate: tz.TZDateTime.from(alert.at, tz.UTC),
          notificationDetails: _details(alert),
          androidScheduleMode: mode,
          title: alert.title,
          body: alert.body,
          payload: alert.payload,
        );
    try {
      await go(exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle);
    } on PlatformException {
      // Exact alarms were turned off since we last looked: close enough.
      if (!exact) rethrow;
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  @override
  Future<void> show(PlannedAlert alert) => _plugin.show(
        id: alert.id,
        title: alert.title,
        body: alert.body,
        notificationDetails: _details(alert),
        payload: alert.payload,
      );

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);
}

Importance _importance(AlertChannel c) => switch (c) {
      AlertChannel.timers => Importance.max,
      AlertChannel.activities => Importance.high,
      AlertChannel.nudges => Importance.defaultImportance,
      AlertChannel.quiet => Importance.low,
    };

Color _accent(AlertKind k) => switch (k) {
      AlertKind.activity || AlertKind.test => KColors.routine,
      AlertKind.water => KColors.water,
      AlertKind.protein => KColors.protein,
      AlertKind.revision || AlertKind.focusEnd || AlertKind.breakEnd => KColors.study,
      AlertKind.restEnd => KColors.workout,
    };

NotificationDetails _details(PlannedAlert a) {
  final c = a.channel;
  return NotificationDetails(
    android: AndroidNotificationDetails(
      c.name,
      c.label,
      channelDescription: c.description,
      icon: _icon,
      color: _accent(a.kind),
      importance: _importance(c),
      priority: switch (c) {
        AlertChannel.timers => Priority.max,
        AlertChannel.activities => Priority.high,
        AlertChannel.nudges => Priority.defaultPriority,
        AlertChannel.quiet => Priority.low,
      },
      playSound: c != AlertChannel.quiet,
      enableVibration: c != AlertChannel.quiet,
      category: c == AlertChannel.timers ? AndroidNotificationCategory.alarm : AndroidNotificationCategory.reminder,
      styleInformation: BigTextStyleInformation(a.body),
      when: a.at.millisecondsSinceEpoch,
      actions: [
        for (final b in a.buttons) AndroidNotificationAction(b.name, a.buttonLabel(b)),
      ],
    ),
  );
}

AlertTap? _tapOf(NotificationResponse r) {
  final alert = PlannedAlert.fromPayload(r.id ?? 0, r.payload);
  if (alert == null) return null;
  return AlertTap(alert, button: AlertButton.values.where((b) => b.name == r.actionId).firstOrNull);
}

/// Runs in a background isolate when an alert button is pressed, whether
/// the app is open or not: writes to the database, then tells the app.
@pragma('vm:entry-point')
Future<void> alertButtonInBackground(NotificationResponse response) async {
  DartPluginRegistrant.ensureInitialized();
  final tap = _tapOf(response);
  if (tap == null || tap.button == null) return;
  final db = OjasDatabase();
  try {
    final again = await runAlertButton(db, tap, DateTime.now());
    if (again != null) {
      final engine = LocalAlertEngine();
      await engine.schedule(again, exact: (await engine.access()).exact);
    }
  } on Object catch (e, st) {
    debugPrint('Alert button failed: $e\n$st');
  } finally {
    await db.close();
  }
  tellAppAlertsChanged();
}
