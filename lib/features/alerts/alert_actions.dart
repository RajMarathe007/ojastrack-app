import 'package:drift/drift.dart';

import '../../data/db/database.dart';
import '../../data/repositories.dart';
import '../../domain/alerts.dart';
import '../../domain/schedule.dart';
import '../../domain/schedule_types.dart';
import 'alert_engine.dart';

/// Carries out an alert button against the database, the way the same tap
/// in the app would. Returns the alert to show again when snoozed.
Future<PlannedAlert?> runAlertButton(OjasDatabase db, AlertTap tap, DateTime now) async {
  if (!await hasLiveProfile(db)) return null;
  final a = tap.alert;
  switch (tap.button) {
    case AlertButton.done:
      if (a.activityId != null && a.day != null) await markActivityDone(db, a.activityId!, a.day!);
    case AlertButton.water:
      await logWaterNow(
        db,
        a.ml ?? 250,
        now,
        activityId: a.kind == AlertKind.activity ? a.activityId : null,
        day: a.kind == AlertKind.activity ? a.day : null,
      );
    case AlertButton.snooze:
      // With the sound picked now: the alert may have been showing since
      // before another was picked.
      final settings = await SettingsRepository(db).watch().first;
      return a.snoozed(now).tuned(settings.alerts);
    case null:
      break;
  }
  return null;
}

/// Whether there is a profile. Before onboarding, and after Erase all data,
/// the buttons on alerts and on the widget do nothing.
Future<bool> hasLiveProfile(OjasDatabase db) async =>
    await (db.select(db.profiles)
          ..where((p) => p.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull() !=
    null;

/// Marks the activity done on [day], keeping a time it was moved to. Used by
/// alert buttons and the home-screen widget, which run without the app.
Future<void> markActivityDone(OjasDatabase db, String activityId, String day) async {
  final existing = await (db.select(db.occurrences)
        ..where((o) => o.activityId.equals(activityId) & o.day.equals(day)))
      .getSingleOrNull();
  final live = existing?.deletedAt == null ? existing : null;
  if (live?.status == OccurrenceStatus.moved) return;
  await ScheduleRepository(db).setOutcome(activityId, day, status: OccurrenceStatus.done, startMin: live?.startMin);
}

/// Logs [ml] of water now and ticks off the drink it belongs to: the given
/// activity, or else the water item that is due.
Future<void> logWaterNow(OjasDatabase db, int ml, DateTime now, {String? activityId, String? day}) async {
  final today = dateKey(now);
  await WaterRepository(db).add(today, ml, now);
  if (activityId != null && day != null) {
    await markActivityDone(db, activityId, day);
    return;
  }
  final activities = await (db.select(db.activities)..where((x) => x.deletedAt.isNull())).get();
  final occurrences =
      await (db.select(db.occurrences)..where((o) => o.day.equals(today) & o.deletedAt.isNull())).get();
  final due = dueWaterItem(planFor(dayOf(now), activities, occurrences), now.hour * 60 + now.minute);
  if (due != null) await markActivityDone(db, due.activity.id, today);
}
