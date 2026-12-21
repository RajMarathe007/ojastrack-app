import 'package:drift/drift.dart';

import '../domain/schedule_types.dart';
import '../domain/settings.dart';
import 'db/database.dart';

class ProfileRepository {
  ProfileRepository(this._db);

  final OjasDatabase _db;

  /// The single local profile, or null before onboarding.
  Stream<ProfileRow?> watch() => (_db.select(_db.profiles)
        ..where((p) => p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.createdAt)])
        ..limit(1))
      .watchSingleOrNull();

  Future<void> create(ProfilesCompanion profile) => _db.into(_db.profiles).insert(profile);

  Future<void> update(String id, ProfilesCompanion changes) =>
      (_db.update(_db.profiles)..where((p) => p.id.equals(id)))
          .write(changes.copyWith(updatedAt: Value(DateTime.now())));
}

class SettingsRepository {
  SettingsRepository(this._db);

  final OjasDatabase _db;

  Stream<KSettings> watch() => _db.select(_db.appSettings).watch().map(
        (rows) => KSettings.fromMap({for (final r in rows) r.key: r.value}),
      );

  Future<void> set(String key, String value) => _db.into(_db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value, updatedAt: Value(DateTime.now())),
      );
}

class ScheduleRepository {
  ScheduleRepository(this._db);

  final OjasDatabase _db;

  /// Every saved activity that is not deleted, active or paused.
  Stream<List<ActivityRow>> watchActivities() => (_db.select(_db.activities)
        ..where((a) => a.deletedAt.isNull())
        ..orderBy([(a) => OrderingTerm.asc(a.startMin), (a) => OrderingTerm.asc(a.title)]))
      .watch();

  /// Outcomes on days from [fromDay] ("yyyy-mm-dd") onwards.
  Stream<List<OccurrenceRow>> watchOccurrences(String fromDay) => (_db.select(_db.occurrences)
        ..where((o) => o.deletedAt.isNull() & o.day.isBiggerOrEqualValue(fromDay)))
      .watch();

  Future<String> add(ActivitiesCompanion activity) async {
    final row = await _db.into(_db.activities).insertReturning(activity);
    return row.id;
  }

  Future<void> addAll(List<ActivitiesCompanion> activities) =>
      _db.batch((b) => b.insertAll(_db.activities, activities));

  Future<void> update(String id, ActivitiesCompanion changes) =>
      (_db.update(_db.activities)..where((a) => a.id.equals(id)))
          .write(changes.copyWith(updatedAt: Value(DateTime.now())));

  /// Soft delete, so a future sync can tell other devices.
  Future<void> delete(String id) => update(id, ActivitiesCompanion(deletedAt: Value(DateTime.now())));

  /// Records what happened to [activityId] on [day], replacing any earlier outcome.
  Future<void> setOutcome(
    String activityId,
    String day, {
    required OccurrenceStatus status,
    int? startMin,
    String? movedToDay,
  }) async {
    final now = DateTime.now();
    final existing = await (_db.select(_db.occurrences)
          ..where((o) => o.activityId.equals(activityId) & o.day.equals(day)))
        .getSingleOrNull();
    final values = OccurrencesCompanion(
      status: Value(status),
      startMin: Value(startMin),
      movedToDay: Value(movedToDay),
      completedAt: Value(status == OccurrenceStatus.done ? now : null),
      deletedAt: const Value(null),
      updatedAt: Value(now),
    );
    if (existing == null) {
      await _db.into(_db.occurrences).insert(values.copyWith(
            activityId: Value(activityId),
            day: Value(day),
          ));
    } else {
      await (_db.update(_db.occurrences)..where((o) => o.id.equals(existing.id))).write(values);
    }
  }

  /// Back to "as planned" for that day.
  Future<void> clearOutcome(String activityId, String day) =>
      (_db.update(_db.occurrences)..where((o) => o.activityId.equals(activityId) & o.day.equals(day)))
          .write(OccurrencesCompanion(deletedAt: Value(DateTime.now()), updatedAt: Value(DateTime.now())));

  /// Moves one day's [activity] to [toDay] at [startMin]: that day shows it as
  /// moved, and a one-time copy appears on the new day.
  Future<void> moveToDay(ActivityRow activity, String fromDay, String toDay, int startMin) =>
      _db.transaction(() async {
        await setOutcome(activity.id, fromDay, status: OccurrenceStatus.moved, movedToDay: toDay);
        await add(ActivitiesCompanion.insert(
          title: activity.title,
          category: activity.category,
          iconKey: Value(activity.iconKey),
          note: Value(activity.note),
          startMin: startMin,
          durationMin: activity.durationMin,
          repeat: RepeatKind.once,
          onceDay: Value(toDay),
        ));
      });
}

class WaterRepository {
  WaterRepository(this._db);

  final OjasDatabase _db;

  /// Logs on days from [fromDay] ("yyyy-mm-dd") onwards, oldest first.
  Stream<List<WaterLogRow>> watchSince(String fromDay) => (_db.select(_db.waterLogs)
        ..where((w) => w.deletedAt.isNull() & w.day.isBiggerOrEqualValue(fromDay))
        ..orderBy([(w) => OrderingTerm.asc(w.loggedAt)]))
      .watch();

  Future<String> add(String day, int ml, DateTime at) async {
    final row = await _db.into(_db.waterLogs).insertReturning(
          WaterLogsCompanion.insert(day: day, loggedAt: at, ml: ml),
        );
    return row.id;
  }

  Future<void> update(String id, {required int ml, required DateTime at}) =>
      (_db.update(_db.waterLogs)..where((w) => w.id.equals(id))).write(WaterLogsCompanion(
        ml: Value(ml),
        loggedAt: Value(at),
        updatedAt: Value(DateTime.now()),
      ));

  Future<void> remove(String id) => (_db.update(_db.waterLogs)..where((w) => w.id.equals(id)))
      .write(WaterLogsCompanion(deletedAt: Value(DateTime.now()), updatedAt: Value(DateTime.now())));

  Future<void> restore(String id) => (_db.update(_db.waterLogs)..where((w) => w.id.equals(id)))
      .write(WaterLogsCompanion(deletedAt: const Value(null), updatedAt: Value(DateTime.now())));
}

/// Deletes everything on this device.
Future<void> eraseAllData(OjasDatabase db) => db.transaction(() async {
      for (final table in db.allTables.toList().reversed) {
        await db.delete(table).go();
      }
    });
