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
  final a = tap.alert;
  switch (tap.button) {
    case AlertButton.done:
      if (a.activityId != null && a.day != null) await _markDone(db, a.activityId!, a.day!);
    case AlertButton.water:
      await _logWater(db, a, now);
    case AlertButton.snooze:
      return a.snoozed(now);
    case null:
      break;
  }
  return null;
}

/// Marks the activity done on [day], keeping a time it was moved to.
Future<void> _markDone(OjasDatabase db, String activityId, String day) async {
  final existing = await (db.select(db.occurrences)
        ..where((o) => o.activityId.equals(activityId) & o.day.equals(day)))
      .getSingleOrNull();
  final live = existing?.deletedAt == null ? existing : null;
  if (live?.status == OccurrenceStatus.moved) return;
  await ScheduleRepository(db).setOutcome(activityId, day, status: OccurrenceStatus.done, startMin: live?.startMin);
}

/// Logs the water now and ticks off the drink it belongs to.
Future<void> _logWater(OjasDatabase db, PlannedAlert a, DateTime now) async {
  final today = dateKey(now);
  await WaterRepository(db).add(today, a.ml ?? 250, now);
  if (a.kind == AlertKind.activity && a.activityId != null && a.day != null) {
    await _markDone(db, a.activityId!, a.day!);
    return;
  }
  final activities = await (db.select(db.activities)..where((x) => x.deletedAt.isNull())).get();
  final occurrences =
      await (db.select(db.occurrences)..where((o) => o.day.equals(today) & o.deletedAt.isNull())).get();
  final due = dueWaterItem(planFor(dayOf(now), activities, occurrences), now.hour * 60 + now.minute);
  if (due != null) await _markDone(db, due.activity.id, today);
}
