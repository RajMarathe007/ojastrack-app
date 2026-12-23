import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/theme/colors.dart';
import '../../data/db/database.dart';
import '../../domain/alerts.dart';
import '../widget/home_widget_service.dart' show refreshWidgetFrom;
import 'alert_actions.dart';
import 'alert_bridge.dart';
import 'alert_engine.dart';

/// White silhouette in android/app/src/main/res/drawable.
const _icon = 'ic_stat_ojas';

/// Sound mode and settings screens (MainActivity.kt).
const _system = MethodChannel('com.ojastrack.app/system');

/// Buzz patterns in milliseconds (pause, buzz, pause, buzz…): short for
/// reminders, longer for timers so you notice them mid-set.
final _buzzReminder = Int64List.fromList([0, 280, 160, 280]);
final _buzzTimer = Int64List.fromList([0, 450, 220, 450, 220, 450]);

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
    final android = _android;
    if (android == null) return;
    // Version 1 channels could stay silent and Android never changes a
    // channel once made: replace them.
    for (final old in AlertChannel.oldIds) {
      try {
        await android.deleteNotificationChannel(channelId: old);
      } on Object {
        // Already gone.
      }
    }
    for (final c in AlertChannel.values) {
      final loud = c != AlertChannel.quiet;
      await android.createNotificationChannel(AndroidNotificationChannel(
        c.id,
        c.label,
        description: c.description,
        importance: _importance(c),
        playSound: loud,
        enableVibration: loud,
        vibrationPattern: loud ? _buzz(c) : null,
        // Timers use the alarm sound, which rings even with the phone on vibrate.
        audioAttributesUsage: c == AlertChannel.timers ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification,
      ));
    }
  }

  @override
  Future<SoundCheck> soundCheck() async {
    final android = _android;
    if (android == null) return SoundCheck.unknown;
    final muted = <AlertChannel>[];
    try {
      final channels = {for (final c in await android.getNotificationChannels() ?? const <AndroidNotificationChannel>[]) c.id: c};
      for (final c in AlertChannel.values) {
        if (c == AlertChannel.quiet) continue;
        final found = channels[c.id];
        if (found == null) continue;
        if (found.importance.value < Importance.defaultImportance.value || !found.playSound) muted.add(c);
      }
    } on Object catch (e) {
      debugPrint('Could not read alert channels: $e');
    }
    var ringer = Ringer.unknown;
    var dnd = false;
    try {
      final state = await _system.invokeMapMethod<String, Object?>('soundState');
      ringer = Ringer.values.where((r) => r.name == state?['ringer']).firstOrNull ?? Ringer.unknown;
      dnd = state?['dnd'] == true;
    } on Object catch (e) {
      debugPrint('Could not read the sound mode: $e');
    }
    return SoundCheck(ringer: ringer, doNotDisturb: dnd, muted: muted);
  }

  @override
  Future<void> openSettings({AlertChannel? channel, bool doNotDisturb = false}) async {
    try {
      await (doNotDisturb
          ? _system.invokeMethod<void>('openDndSettings')
          : _system.invokeMethod<void>('openNotificationSettings', {'channel': channel?.id}));
    } on Object catch (e) {
      debugPrint('Could not open settings: $e');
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

  @override
  Future<void> cancelAll() => _plugin.cancelAll();
}

/// Activities and timers pop up over what you're doing; check-ins ring and
/// buzz; quiet-hours alerts only appear in the list.
Importance _importance(AlertChannel c) => switch (c) {
      AlertChannel.timers || AlertChannel.activities => Importance.max,
      AlertChannel.nudges => Importance.high,
      AlertChannel.quiet => Importance.low,
    };

Int64List _buzz(AlertChannel c) => c == AlertChannel.timers ? _buzzTimer : _buzzReminder;

Color _accent(AlertKind k) => switch (k) {
      AlertKind.review => KColors.progress,
      AlertKind.activity || AlertKind.test => KColors.routine,
      AlertKind.water => KColors.water,
      AlertKind.protein => KColors.protein,
      AlertKind.revision || AlertKind.focusEnd || AlertKind.breakEnd => KColors.study,
      AlertKind.restEnd => KColors.workout,
      AlertKind.interview => KColors.focus,
    };

NotificationDetails _details(PlannedAlert a) {
  final c = a.channel;
  return NotificationDetails(
    android: AndroidNotificationDetails(
      c.id,
      c.label,
      channelDescription: c.description,
      icon: _icon,
      color: _accent(a.kind),
      importance: _importance(c),
      priority: switch (c) {
        AlertChannel.timers || AlertChannel.activities => Priority.max,
        AlertChannel.nudges => Priority.high,
        AlertChannel.quiet => Priority.low,
      },
      playSound: c != AlertChannel.quiet,
      enableVibration: c != AlertChannel.quiet,
      vibrationPattern: c == AlertChannel.quiet ? null : _buzz(c),
      audioAttributesUsage: c == AlertChannel.timers ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification,
      ticker: a.title,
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
  var redraw = false;
  try {
    final again = await runAlertButton(db, tap, DateTime.now());
    if (again != null) {
      final engine = LocalAlertEngine();
      await engine.schedule(again, exact: (await engine.access()).exact);
    }
    // Water and Done change what the home-screen widget shows.
    redraw = tap.button != AlertButton.snooze;
  } on Object catch (e, st) {
    debugPrint('Alert button failed: $e\n$st');
  }
  tellAppAlertsChanged();
  if (redraw) {
    try {
      // Plans the alerts again too, in case the app is closed. Closes the
      // database when done.
      await refreshWidgetFrom(db, DateTime.now(), alerts: LocalAlertEngine());
      return;
    } on Object catch (e) {
      debugPrint('Widget not redrawn: $e');
    }
  }
  try {
    await db.close();
  } on Object {
    // Already closed.
  }
}
