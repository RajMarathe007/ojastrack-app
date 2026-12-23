import 'dart:async';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../data/db/database.dart';
import '../../domain/body_types.dart';
import '../../domain/health_stats.dart';
import '../../domain/schedule_types.dart';
import 'health_source.dart';

/// One day as just read from Health Connect: its steps and the night that
/// ended that morning. Either may be missing.
class HealthRead {
  const HealthRead(this.day, {this.steps, this.night});

  /// "yyyy-mm-dd"
  final String day;
  final int? steps;
  final SleepSession? night;

  bool get hasData => (steps ?? 0) > 0 || night != null;
}

/// What a day holds once a new read is merged into the old one.
typedef _DayValues = ({int? steps, int? sleepMin, DateTime? sleepStart, DateTime? sleepEnd});

/// Samsung Health days and weigh-ins in the database.
class HealthRepository {
  /// Keeps what is read in [db], where backups and sync find it with the
  /// rest of your data.
  HealthRepository(OjasDatabase db) : _db = db;

  /// Keeps what is read in memory only, for sample data: the browser
  /// preview's sample days never reach the database, so no backup or sync
  /// can carry them to your phone, and its sample weigh-ins are left out of
  /// your weight log.
  HealthRepository.memory() : _db = null;

  final OjasDatabase? _db;

  /// The days kept in memory, by day key (see [HealthRepository.memory]).
  final _memory = <String, HealthDayRow>{};
  final _memoryChanges = StreamController<List<HealthDayRow>>.broadcast();

  /// Whether this keeps sample data in memory rather than in the database.
  bool get inMemory => _db == null;

  List<HealthDayRow> get _memoryDays => [..._memory.values]..sort((a, b) => a.day.compareTo(b.day));

  /// Every day read, oldest first.
  Stream<List<HealthDayRow>> watchDays() {
    final db = _db;
    if (db == null) {
      return Stream.multi((out) {
        out.add(_memoryDays);
        final sub = _memoryChanges.stream.listen(out.add);
        out.onCancel = sub.cancel;
      });
    }
    return (db.select(db.healthDays)
          ..where((h) => h.deletedAt.isNull())
          ..orderBy([(h) => OrderingTerm.asc(h.day)]))
        .watch();
  }

  /// Saves what was read, one row per day. Something missing from this read
  /// never erases what an earlier read found, and days that didn't change
  /// aren't written again, so sync has nothing new to send for them.
  /// Returns how many days were written.
  Future<int> saveDays(Iterable<HealthRead> reads, DateTime readAt) async {
    final list = [for (final r in reads) if (r.hasData) r];
    if (list.isEmpty) return 0;
    final db = _db;
    if (db == null) return _saveInMemory(list, readAt);
    return db.transaction(() async {
      final keys = [for (final r in list) r.day];
      final existing = {
        for (final row in await (db.select(db.healthDays)..where((h) => h.day.isIn(keys))).get()) row.day: row,
      };
      final now = DateTime.now();
      var written = 0;
      for (final r in list) {
        final old = existing[r.day];
        final v = _merge(r, old);
        if (old == null) {
          await db.into(db.healthDays).insert(HealthDaysCompanion.insert(
                day: r.day,
                readAt: readAt,
                steps: Value(v.steps),
                sleepMin: Value(v.sleepMin),
                sleepStart: Value(v.sleepStart),
                sleepEnd: Value(v.sleepEnd),
              ));
          written++;
          continue;
        }
        if (old.deletedAt == null && _same(old, v)) continue;
        await (db.update(db.healthDays)..where((h) => h.id.equals(old.id))).write(HealthDaysCompanion(
          steps: Value(v.steps),
          sleepMin: Value(v.sleepMin),
          sleepStart: Value(v.sleepStart),
          sleepEnd: Value(v.sleepEnd),
          readAt: Value(readAt),
          updatedAt: Value(now),
          deletedAt: const Value(null),
        ));
        written++;
      }
      return written;
    });
  }

  int _saveInMemory(List<HealthRead> list, DateTime readAt) {
    final now = DateTime.now();
    var written = 0;
    for (final r in list) {
      final old = _memory[r.day];
      final v = _merge(r, old);
      if (old != null && _same(old, v)) continue;
      _memory[r.day] = HealthDayRow(
        id: old?.id ?? 'sample-${r.day}',
        createdAt: old?.createdAt ?? now,
        updatedAt: now,
        day: r.day,
        steps: v.steps,
        sleepMin: v.sleepMin,
        sleepStart: v.sleepStart,
        sleepEnd: v.sleepEnd,
        readAt: readAt,
      );
      written++;
    }
    if (written > 0) _memoryChanges.add(_memoryDays);
    return written;
  }

  /// [r] on top of what [old] held: a missing reading keeps the old one.
  static _DayValues _merge(HealthRead r, HealthDayRow? old) {
    final night = r.night;
    return (
      steps: (r.steps ?? 0) > 0 ? r.steps : old?.steps,
      sleepMin: night?.asleepMin ?? old?.sleepMin,
      sleepStart: night?.start ?? old?.sleepStart,
      sleepEnd: night?.end ?? old?.sleepEnd,
    );
  }

  static bool _same(HealthDayRow old, _DayValues v) =>
      old.steps == v.steps &&
      old.sleepMin == v.sleepMin &&
      _sameSecond(old.sleepStart, v.sleepStart) &&
      _sameSecond(old.sleepEnd, v.sleepEnd);

  /// Times are stored to the second.
  static bool _sameSecond(DateTime? a, DateTime? b) =>
      a == null || b == null ? a == b : a.millisecondsSinceEpoch ~/ 1000 == b.millisecondsSinceEpoch ~/ 1000;

  /// The latest day with something read, or null.
  Future<String?> newestDay() async {
    final db = _db;
    if (db == null) return null;
    final row = await (db.select(db.healthDays)
          ..where((h) => h.deletedAt.isNull())
          ..orderBy([(h) => OrderingTerm.desc(h.day)])
          ..limit(1))
        .getSingleOrNull();
    return row?.day;
  }

  /// Adds new weigh-ins from Health Connect, rounded to 0.1 kg like typed
  /// ones. A reading brought in before is skipped, even when you deleted it
  /// since, and so is any reading on a day with a weigh-in you typed: yours
  /// always wins and is never changed. Each one's row id comes from the
  /// reading itself ([healthWeighInId]), so the same reading read on two
  /// phones, or again after a restore, is one weigh-in once they sync.
  /// Returns how many were added; always none in memory (see
  /// [HealthRepository.memory]).
  Future<int> importWeights(Iterable<WeightReading> readings) async {
    final db = _db;
    if (db == null) return 0;
    return db.transaction(() async {
      final list = [for (final r in readings) if (r.id.isNotEmpty && r.kg > 0) r]..sort((a, b) => a.at.compareTo(b.at));
      if (list.isEmpty) return 0;
      // What is here already, deleted or not: by Health Connect's id on
      // this phone, by the reading's own row id, or by time and weight.
      final found = await (db.select(db.bodyLogs)
            ..where((b) =>
                b.externalId.isIn([for (final r in list) r.id]) |
                b.id.isIn([for (final r in list) healthWeighInId(r.at, r.kg)]) |
                (b.source.equals(BodySource.health) &
                    b.loggedAt.isBetweenValues(
                      list.first.at.subtract(const Duration(seconds: 1)),
                      list.last.at.add(const Duration(seconds: 1)),
                    ))))
          .get();
      final known = {for (final row in found) ?row.externalId};
      final ids = {for (final row in found) row.id};
      final seen = {
        for (final row in found)
          if (row.source == BodySource.health) _readingKey(row.loggedAt, row.weightKg),
      };
      final days = {for (final r in list) dateKey(r.at)};
      final typed = {
        for (final row in await (db.select(db.bodyLogs)
              ..where((b) => b.day.isIn(days) & b.deletedAt.isNull() & b.source.equals(BodySource.health).not()))
            .get())
          row.day,
      };
      var added = 0;
      for (final r in list) {
        final day = dateKey(r.at);
        final id = healthWeighInId(r.at, r.kg);
        final reading = _readingKey(r.at, r.kg);
        if (known.contains(r.id) || ids.contains(id) || seen.contains(reading) || typed.contains(day)) continue;
        await db.into(db.bodyLogs).insert(BodyLogsCompanion.insert(
              id: Value(id),
              day: day,
              loggedAt: r.at,
              weightKg: (r.kg * 10).round() / 10,
              source: const Value(BodySource.health),
              externalId: Value(r.id),
            ));
        known.add(r.id);
        ids.add(id);
        seen.add(reading);
        added++;
      }
      return added;
    });
  }

  /// Stops telling listeners about days kept in memory.
  void dispose() => _memoryChanges.close();
}

/// The row id of a weigh-in read from Health Connect: the same on every
/// phone for the same reading (its second, and its weight to 0.1 kg).
String healthWeighInId(DateTime at, double kg) => const Uuid().v5(_weighInSpace, _readingKey(at, kg));

/// Where [healthWeighInId] ids come from; any fixed id would do.
const _weighInSpace = '5d0f6c2a-8a41-4b7e-9c35-1e2f7a6b3d90';

String _readingKey(DateTime at, double kg) => '${at.millisecondsSinceEpoch ~/ 1000}/${(kg * 10).round()}';
