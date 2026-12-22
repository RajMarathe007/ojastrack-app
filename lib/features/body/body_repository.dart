import 'package:drift/drift.dart';

import '../../data/db/database.dart';
import '../../domain/body_types.dart';
import '../../domain/schedule_types.dart';

/// Weigh-ins in the database: typed ones and readings from Samsung Health.
/// Deleting only marks a row, so undo works and a future sync can tell other
/// devices.
class BodyRepository {
  BodyRepository(this._db);

  final OjasDatabase _db;

  DateTime get _now => DateTime.now();

  /// Every weigh-in that is not deleted, oldest first.
  Stream<List<BodyLogRow>> watchAll() => (_db.select(_db.bodyLogs)
        ..where((b) => b.deletedAt.isNull())
        ..orderBy([(b) => OrderingTerm.asc(b.loggedAt), (b) => OrderingTerm.asc(b.createdAt)]))
      .watch();

  /// Like [watchAll], once.
  Future<List<BodyLogRow>> all() => watchAll().first;

  /// The Samsung Health records already read, deleted ones included, so an
  /// import can skip them and a reading you deleted does not come back.
  Future<Set<String>> knownExternalIds() async {
    final column = _db.bodyLogs.externalId;
    final q = _db.selectOnly(_db.bodyLogs)
      ..addColumns([column])
      ..where(column.isNotNull());
    return {for (final r in await q.get()) r.read(column)!};
  }

  /// Keeps a weigh-in taken at [at] and returns its id.
  Future<String> add({
    required DateTime at,
    required double weightKg,
    double? waistCm,
    double? bodyFatPct,
    String? note,
    String source = BodySource.manual,
    String? externalId,
  }) async {
    final row = await _db.into(_db.bodyLogs).insertReturning(BodyLogsCompanion.insert(
          day: dateKey(at),
          loggedAt: at,
          weightKg: weightKg,
          waistCm: Value(waistCm),
          bodyFatPct: Value(bodyFatPct),
          note: Value(note),
          source: Value(source),
          externalId: Value(externalId),
        ));
    return row.id;
  }

  /// Changes a weigh-in; its day follows [at].
  Future<void> update(
    String id, {
    required DateTime at,
    required double weightKg,
    double? waistCm,
    double? bodyFatPct,
    String? note,
  }) =>
      _write(
        id,
        BodyLogsCompanion(
          day: Value(dateKey(at)),
          loggedAt: Value(at),
          weightKg: Value(weightKg),
          waistCm: Value(waistCm),
          bodyFatPct: Value(bodyFatPct),
          note: Value(note),
        ),
      );

  /// Hides a weigh-in; [restore] brings it back.
  Future<void> remove(String id) => _write(id, BodyLogsCompanion(deletedAt: Value(_now)));

  Future<void> restore(String id) => _write(id, const BodyLogsCompanion(deletedAt: Value(null)));

  Future<void> _write(String id, BodyLogsCompanion changes) =>
      (_db.update(_db.bodyLogs)..where((b) => b.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now)));
}
