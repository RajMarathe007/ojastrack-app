import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../data/db/database.dart';
import '../../data/repositories.dart';
import '../../data/rows.dart';
import '../../domain/body_types.dart' show BodySource;
import '../../domain/settings.dart';
import 'sync_api.dart';

/// The settings sync keeps for itself. All of them are device-only.
abstract final class SyncKeys {
  /// This phone's id for the server, made once per sign-in.
  static const deviceId = 'sync_device_id';

  /// The last cursor the server gave: where the next pull starts.
  static const cursor = 'sync_cursor';

  /// Where the next push starts (Unix seconds): every row changed since has
  /// an updated_at at or after it.
  static const pushedAt = 'sync_pushed_at';

  /// When the last complete run ended (Unix seconds).
  static const lastOk = 'sync_last_ok';

  /// The server address typed on the sync screen.
  static const server = 'sync_server';

  /// The email last signed in with, to fill in the form next time.
  static const email = 'sync_email';

  /// Set by a restore (the second it was stamped with) until a run has
  /// finished: the restored data is the copy that should win everywhere.
  static const restore = 'sync_restore';

  /// The database's schema version when the cursor was last started over.
  /// An older version skips what it can't store (a table, or a column, it
  /// doesn't have yet) and still moves the cursor past it, so after an
  /// update the next pull reads everything once more.
  static const schema = 'sync_schema';
}

/// What one run did, for the screen and the tests.
class SyncReport {
  /// Rows sent, and how many of them the server took or already had newer.
  int sent = 0;
  int accepted = 0;
  int ignored = 0;

  /// Changes received, and how many were newer than this phone's copy.
  int pulled = 0;
  int applied = 0;

  /// Rows too big to send, or received in a shape this phone can't store.
  int skipped = 0;

  /// Rows the server had that a restore took away: marked deleted here and
  /// sent back, so they go from every phone instead of coming back.
  int buried = 0;

  /// Pull requests made.
  int pages = 0;

  @override
  String toString() =>
      'sent $sent (accepted $accepted, ignored $ignored), pulled $pulled (applied $applied), skipped $skipped'
      '${buried > 0 ? ', buried $buried' : ''}';
}

/// How far a run has got, so the screen can say "Sending 200 of 1,200".
@immutable
class SyncProgress {
  const SyncProgress.sending(this.done, int this.total) : sending = true;

  const SyncProgress.receiving(this.done)
      : sending = false,
        total = null;

  final bool sending;
  final int done;

  /// Known while sending; pulls don't know how many are coming.
  final int? total;
}

/// One sync run between this phone's database and the server.
///
/// Push: every row changed since the watermark goes up in batches of at most
/// [batchRows] rows or about [batchBytes] bytes (photos and device-only
/// settings stay here). Pull: then pages of other phones' changes come down
/// until the server has no more, and each is written only when it is newer
/// than this phone's copy (last write wins). The cursor is saved with each
/// page and the watermark after each batch, so a run cut short leaves a
/// consistent state and the next one carries on from there.
class SyncEngine {
  SyncEngine(
    this.db,
    this.api, {
    DateTime Function()? now,
    this.batchRows = 200,
    this.batchBytes = 1500000,
    this.pageSize = 500,
    this.margin = const Duration(seconds: 15),
  })  : codec = RowCodec(db),
        _now = now ?? DateTime.now;

  final OjasDatabase db;
  final SyncApi api;
  final RowCodec codec;
  final int batchRows;
  final int batchBytes;

  /// Changes asked for per pull request (the server allows up to 1000).
  final int pageSize;

  /// How far before a push began the next one starts again, to cover a write
  /// that read the time just before the push and was saved just after it.
  final Duration margin;

  /// Real time, like the updated_at the repositories write. Not the app
  /// clock: its time preview would move the watermark.
  final DateTime Function() _now;

  /// The server takes rows up to 1 MB; a bigger one stays on this phone.
  static const maxRowBytes = 1000000;

  late final Map<String, TableInfo<Table, dynamic>> _tables = {
    for (final t in codec.syncTables) t.actualTableName: t,
  };

  /// Rows the last run sent or stored that are stamped from shortly before it
  /// began, by "table/id" with their updated_at: [hasChangesSince] knows they
  /// are not changes made during the run.
  final _seen = <String, int>{};
  int _seenFrom = 0;

  void _saw(String table, String id, int updatedAt) {
    if (updatedAt >= _seenFrom) _seen['$table/$id'] = updatedAt;
  }

  /// Pushes this phone's changes, then pulls everyone else's.
  Future<SyncReport> run({void Function(SyncProgress progress)? onProgress}) async {
    api.startRun();
    _seen.clear();
    _seenFrom = toUnixSeconds(_now()) - margin.inSeconds;
    final report = SyncReport();
    final deviceId = await deviceIdOf(db);
    final restoreAt = await _readInt(db, SyncKeys.restore);
    await _push(deviceId, report, onProgress);
    await _pull(deviceId, report, onProgress, restoreAt: restoreAt);
    if (restoreAt != null) {
      // The rows the restore took away, marked deleted while pulling.
      if (report.buried > 0) await _push(deviceId, report, onProgress);
      await (db.delete(db.appSettings)..where((s) => s.key.equals(SyncKeys.restore))).go();
    }
    await _put(db, SyncKeys.lastOk, toUnixSeconds(_now()));
    return report;
  }

  Future<void> _push(String deviceId, SyncReport report, void Function(SyncProgress)? onProgress) async {
    // Taken before reading anything: a row saved from here on has an
    // updated_at at or after it, so the next push finds it.
    final started = toUnixSeconds(_now());
    var since = await _readInt(db, SyncKeys.pushedAt) ?? 0;
    // A watermark ahead of the clock means the clock was turned back: send
    // everything again and let the server keep the newest of each row.
    if (since > started + margin.inSeconds) since = 0;
    final cursor = await _readInt(db, SyncKeys.cursor) ?? 0;

    final outgoing = <(SyncChange, int)>[];
    for (final table in _tables.values) {
      final key = codec.keyColumn(table);
      final settings = _isSettings(table);
      for (final row in await codec.read(table, changedSince: since)) {
        final id = row[key];
        final updatedAt = row['updated_at'];
        if (id is! String || id.isEmpty || id.length > 128 || updatedAt is! int) {
          report.skipped++;
          continue;
        }
        if (settings && isDeviceOnlySetting(id)) continue;
        _saw(table.actualTableName, id, updatedAt);
        final int size;
        try {
          size = utf8.encode(jsonEncode(row)).length;
        } on JsonUnsupportedObjectError {
          report.skipped++;
          continue;
        }
        if (size > maxRowBytes) {
          debugPrint('Sync: ${table.actualTableName} $id is ${size ~/ 1000} kB, too big to send');
          report.skipped++;
          continue;
        }
        final change = SyncChange(
          table: table.actualTableName,
          id: id,
          updatedAt: updatedAt,
          deleted: row['deleted_at'] != null,
          data: row,
        );
        outgoing.add((change, size + 120));
      }
    }

    // Oldest first, so the watermark can move on after each batch: a push
    // cut short (offline, or the server's limit on requests a minute) goes
    // on from there next time instead of sending everything again, which a
    // large first push might never get past.
    outgoing.sort((a, b) => a.$1.updatedAt.compareTo(b.$1.updatedAt));
    final end = math.max(since, started - margin.inSeconds);
    var saved = since;

    var batch = <SyncChange>[];
    var bytes = 0;
    Future<void> send() async {
      if (batch.isEmpty) return;
      final page = await api.sync(deviceId: deviceId, cursor: cursor, limit: 0, changes: batch);
      report
        ..sent += batch.length
        ..accepted += page.accepted
        ..ignored += page.ignored;
      onProgress?.call(SyncProgress.sending(report.sent, outgoing.length));
      // Every row older than the last one sent has gone up. Rows of that
      // same second may still be waiting, so they are read again (>=).
      final mark = math.min(batch.last.updatedAt, end);
      batch = [];
      bytes = 0;
      if (mark > saved) {
        await _put(db, SyncKeys.pushedAt, mark);
        saved = mark;
      }
    }

    if (outgoing.isNotEmpty) onProgress?.call(SyncProgress.sending(0, outgoing.length));
    for (final (change, size) in outgoing) {
      if (batch.length >= batchRows || (batch.isNotEmpty && bytes + size > batchBytes)) await send();
      batch.add(change);
      bytes += size;
    }
    await send();
    // Rows pulled from other phones keep their own (older) times, so they
    // are not sent back next time.
    await _put(db, SyncKeys.pushedAt, end);
  }

  Future<void> _pull(
    String deviceId,
    SyncReport report,
    void Function(SyncProgress)? onProgress, {
    int? restoreAt,
  }) async {
    final schema = '${db.schemaVersion}';
    if (await _read(db, SyncKeys.schema) != schema) {
      // Read everything again from the start, once: what is the same here
      // is left alone, and the cursor saved with each page carries a read
      // cut short on from there.
      await db.transaction(() async {
        await _put(db, SyncKeys.cursor, 0);
        await _put(db, SyncKeys.schema, schema);
      });
    }
    var cursor = await _readInt(db, SyncKeys.cursor) ?? 0;
    while (true) {
      final page = await api.sync(deviceId: deviceId, cursor: cursor, limit: pageSize);
      report.pages++;
      await db.transaction(() async {
        report.applied += await _apply(page.changes, report, restoreAt: restoreAt);
        // Saved with the rows: a page is either applied and passed, or neither.
        await _put(db, SyncKeys.cursor, page.cursor);
      });
      report.pulled += page.changes.length;
      onProgress?.call(SyncProgress.receiving(report.pulled));
      final moved = page.cursor > cursor;
      cursor = page.cursor;
      // A server whose cursor stops moving would keep this loop going.
      if (!page.more || !moved) break;
    }
  }

  /// Writes the changes that are newer than this phone's copy; returns how
  /// many were written. After a restore stamped at second [restoreAt], a
  /// row this phone doesn't have that is no newer than the restore was
  /// taken away by it: it is stored as deleted, to be sent back, instead of
  /// coming back. One written later, on another phone, is new and is kept,
  /// and so is what was read from Samsung Health ([_readFromHealth]).
  Future<int> _apply(List<SyncChange> changes, SyncReport report, {int? restoreAt}) async {
    final byTable = <String, Map<String, SyncChange>>{};
    for (final c in changes) {
      final table = _tables[c.table];
      if (table == null) {
        // A table this version doesn't have (or photos, which never sync).
        report.skipped++;
        continue;
      }
      if (_isSettings(table) && isDeviceOnlySetting(c.id)) continue;
      final rows = byTable[c.table] ??= {};
      final seen = rows[c.id];
      if (seen == null || c.updatedAt >= seen.updatedAt) rows[c.id] = c;
    }

    var written = 0;
    for (final MapEntry(key: name, value: latest) in byTable.entries) {
      final table = _tables[name]!;
      final key = codec.keyColumn(table);
      final local = await _localRows(table, key, latest.keys.toList());
      final rows = <Map<String, Object?>>[];
      for (final c in latest.values) {
        final mine = local[c.id];
        // A column the sender left out (one its version doesn't have yet)
        // keeps this phone's value instead of being emptied.
        final row = {...?mine, ...c.data, key: c.id, 'updated_at': c.updatedAt};
        if (!_fits(table, row)) {
          report.skipped++;
          continue;
        }
        if (restoreAt != null && mine == null && c.updatedAt <= restoreAt && !_readFromHealth(table, row)) {
          final tomb = c.deleted ? null : _bury(table, key, row, c.updatedAt);
          if (tomb != null && !await _clashes(table, key, tomb) && await _write(table, [tomb], report) > 0) {
            report.buried++;
          }
          continue;
        }
        final stamp = mine?['updated_at'];
        // Newer wins. On a tie (two phones in the same second) the server's
        // copy wins: it kept the first one it got, so every phone agrees.
        final take = mine == null ||
            stamp is! int ||
            stamp < c.updatedAt ||
            (stamp == c.updatedAt && !_same(mine, row));
        if (take) {
          rows.add(row);
          _saw(name, c.id, c.updatedAt);
        }
      }
      if (table.uniqueKeys.isEmpty) {
        written += await _write(table, rows, report);
      } else {
        for (final row in rows) {
          if (!await _givesWay(table, key, row)) written += await _write(table, [row], report);
        }
      }
    }
    return written;
  }

  /// Rows read from Samsung Health: Health Connect, not a backup, is where
  /// they come from, so a restore doesn't take them away.
  bool _readFromHealth(TableInfo<Table, dynamic> table, Map<String, Object?> row) =>
      table.actualTableName == db.healthDays.actualTableName ||
      (table.actualTableName == db.bodyLogs.actualTableName && row['source'] == BodySource.health);

  /// [row] marked deleted, stamped after the server's copy so it wins there
  /// too; null for a table without deletes (settings: the restored ones were
  /// stamped newer, and one the backup didn't have stays away).
  Map<String, Object?>? _bury(TableInfo<Table, dynamic> table, String key, Map<String, Object?> row, int theirs) {
    if (!table.$columns.any((c) => c.name == 'deleted_at')) return null;
    final at = math.max(toUnixSeconds(_now()), theirs + 1);
    _saw(table.actualTableName, row[key] as String, at);
    return {...row, 'deleted_at': at, 'updated_at': at};
  }

  /// Whether a row already here shares a unique value with [row] (one
  /// outcome per activity and day, for example). Writing [row] would replace
  /// that row, which a restore just put back, so it is left out instead: the
  /// restored row is newer and wins on every phone anyway.
  Future<bool> _clashes(TableInfo<Table, dynamic> table, String key, Map<String, Object?> row) async {
    for (final columns in table.uniqueKeys) {
      final names = [for (final c in columns) c.name];
      final values = [for (final n in names) row[n]];
      if (values.any((v) => v == null)) continue;
      final others = await db.customSelect(
        'SELECT 1 FROM "${table.actualTableName}" '
        'WHERE ${[for (final n in names) '"$n" = ?'].join(' AND ')} AND "$key" <> ? LIMIT 1',
        variables: [for (final v in values) Variable<Object>(v!), Variable.withString(row[key] as String)],
      ).get();
      if (others.isNotEmpty) return true;
    }
    return false;
  }

  /// This phone's rows of [table] with the keys [ids], as JSON maps.
  Future<Map<String, Map<String, Object?>>> _localRows(
    TableInfo<Table, dynamic> table,
    String key,
    List<String> ids,
  ) async {
    final found = <String, Map<String, Object?>>{};
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, math.min(i + 500, ids.length));
      final rows = await db.customSelect(
        'SELECT * FROM "${table.actualTableName}" WHERE "$key" IN (${List.filled(chunk.length, '?').join(', ')})',
        variables: [for (final id in chunk) Variable.withString(id)],
      ).get();
      for (final r in rows) {
        found[r.data[key] as String] = codec.toJson(table, r.data);
      }
    }
    return found;
  }

  /// Whether [row] has every value its table can't do without, and only
  /// values this version of the app can read back. A kind added by a newer
  /// version on another phone (such as a new activity category) would make
  /// every list of that table fail to load, so such a row stays on the
  /// server instead.
  bool _fits(TableInfo<Table, dynamic> table, Map<String, Object?> row) {
    for (final c in table.$columns) {
      final value = row[c.name];
      if (value == null) {
        if (!c.$nullable && c.defaultValue == null) return false;
        continue;
      }
      if (c is GeneratedColumnWithTypeConverter) {
        try {
          c.converter.fromSql(value);
        } on Object {
          return false;
        }
      }
    }
    return true;
  }

  /// Whether this phone's copy [mine] already holds the values of [theirs].
  bool _same(Map<String, Object?> mine, Map<String, Object?> theirs) {
    Object? plain(Object? v) => v is bool ? (v ? 1 : 0) : v;
    for (final e in mine.entries) {
      if (plain(e.value) != plain(theirs[e.key])) return false;
    }
    return true;
  }

  /// Tables with a unique key besides the id allow one row per value: one
  /// outcome per activity and day, one review per week, one Samsung Health
  /// reading per day. Two phones can each make their own; every phone keeps
  /// the newer one, or on a tie the one with the larger id, so they all end
  /// up the same. Returns whether [row] loses to a row already here.
  Future<bool> _givesWay(TableInfo<Table, dynamic> table, String key, Map<String, Object?> row) async {
    final id = row[key] as String;
    final stamp = row['updated_at'] as int;
    for (final columns in table.uniqueKeys) {
      final names = [for (final c in columns) c.name];
      final values = [for (final n in names) row[n]];
      if (values.any((v) => v == null)) continue; // empty values never clash
      final others = await db.customSelect(
        'SELECT "$key" AS k, updated_at AS u FROM "${table.actualTableName}" '
        'WHERE ${[for (final n in names) '"$n" = ?'].join(' AND ')} AND "$key" <> ?',
        variables: [for (final v in values) Variable<Object>(v!), Variable.withString(id)],
      ).get();
      for (final o in others) {
        final theirs = o.data['u'] is int ? o.data['u'] as int : 0;
        final otherId = o.data['k'] as String;
        if (theirs > stamp || (theirs == stamp && otherId.compareTo(id) > 0)) return true;
      }
    }
    return false;
  }

  /// Writes [rows]; when one has a value of the wrong type, writes the rest
  /// one by one so it can't hold back the others.
  Future<int> _write(TableInfo<Table, dynamic> table, List<Map<String, Object?>> rows, SyncReport report) async {
    if (rows.isEmpty) return 0;
    try {
      return await codec.write(table, rows);
    } on FormatException {
      var written = 0;
      for (final row in rows) {
        try {
          written += await codec.write(table, [row]);
        } on FormatException catch (e) {
          debugPrint('Sync: skipped ${table.actualTableName} ${row['id'] ?? row['key']}: ${e.message}');
          report.skipped++;
        }
      }
      return written;
    }
  }

  bool _isSettings(TableInfo<Table, dynamic> table) => table.actualTableName == db.appSettings.actualTableName;

  /// Whether anything that syncs changed at or after [seconds] (Unix
  /// seconds), not counting device-only settings or rows the last run sent
  /// or stored as they are now. With [until], rows dated later are left out
  /// (another phone's clock may run ahead).
  Future<bool> hasChangesSince(int seconds, {int? until}) async {
    for (final table in _tables.values) {
      final name = table.actualTableName;
      final key = codec.keyColumn(table);
      final settings = _isSettings(table);
      final rows = await db.customSelect(
        'SELECT "$key" AS k, updated_at AS u FROM "$name" WHERE updated_at >= ?'
        '${until == null ? '' : ' AND updated_at <= ?'}',
        variables: [Variable.withInt(seconds), if (until != null) Variable.withInt(until)],
      ).get();
      for (final r in rows) {
        final id = r.data['k'];
        if (id is! String || (settings && isDeviceOnlySetting(id))) continue;
        if (_seen['$name/$id'] != r.data['u']) return true;
      }
    }
    return false;
  }

  /// The tables that sync: everything but photos.
  static List<TableInfo<Table, dynamic>> tablesOf(OjasDatabase db) => RowCodec(db).syncTables;

  /// This phone's id for the server, made the first time it is needed.
  static Future<String> deviceIdOf(OjasDatabase db) async {
    final saved = await _read(db, SyncKeys.deviceId);
    if (saved != null && saved.isNotEmpty) return saved;
    final id = const Uuid().v4();
    await _put(db, SyncKeys.deviceId, id);
    return id;
  }

  /// When the last complete run ended, or null if none has.
  static Future<DateTime?> lastSyncedAt(OjasDatabase db) async {
    final s = await _readInt(db, SyncKeys.lastOk);
    return s == null ? null : fromUnixSeconds(s);
  }

  /// Starts over with the server: forgets the cursor and the watermark, so
  /// the next run sends everything and reads everything back (last write
  /// wins keeps it right). With [newDevice] also a new device id and no last
  /// sync time, as for a new sign-in.
  static Future<void> forget(OjasDatabase db, {bool newDevice = false}) => (db.delete(db.appSettings)
        ..where((s) => s.key.isIn([
              SyncKeys.cursor,
              SyncKeys.pushedAt,
              SyncKeys.restore,
              if (newDevice) ...[SyncKeys.deviceId, SyncKeys.lastOk],
            ])))
      .go();

  /// After a restore: makes the restored data the copy that wins on the
  /// server and every phone. Every row that syncs is stamped [now], so it is
  /// newer than the server's copy, and until a run has finished, rows the
  /// server has that the restore took away are deleted instead of coming
  /// back (see [run]). Starts over as a new device, like [forget].
  static Future<void> claimRestore(OjasDatabase db, {DateTime? now}) async {
    final at = toUnixSeconds(now ?? DateTime.now());
    final codec = RowCodec(db);
    await db.transaction(() async {
      for (final table in codec.syncTables) {
        final name = table.actualTableName;
        if (name == db.appSettings.actualTableName) {
          final keys = [
            for (final s in await db.select(db.appSettings).get())
              if (!isDeviceOnlySetting(s.key)) s.key,
          ];
          for (var i = 0; i < keys.length; i += 500) {
            final chunk = keys.sublist(i, math.min(i + 500, keys.length));
            await db.customUpdate(
              'UPDATE "$name" SET updated_at = ? WHERE "key" IN (${List.filled(chunk.length, '?').join(', ')})',
              variables: [Variable.withInt(at), for (final k in chunk) Variable.withString(k)],
              updates: {table},
            );
          }
        } else {
          await db.customUpdate('UPDATE "$name" SET updated_at = ?', variables: [Variable.withInt(at)], updates: {table});
        }
      }
      await forget(db, newDevice: true);
      await _put(db, SyncKeys.restore, at);
    });
  }
}

Future<String?> _read(OjasDatabase db, String key) async =>
    (await (db.select(db.appSettings)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

Future<int?> _readInt(OjasDatabase db, String key) async => int.tryParse(await _read(db, key) ?? '');

Future<void> _put(OjasDatabase db, String key, Object value) => SettingsRepository(db).set(key, '$value');
