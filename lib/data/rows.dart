import 'dart:convert';

import 'package:drift/drift.dart';

import 'db/database.dart';

/// Reads and writes table rows as plain JSON maps, exactly as SQLite stores
/// them: snake_case column names, times as Unix seconds, flags as 0 or 1 and
/// pictures as base64 text. Backups and sync both use it, so neither has to
/// know each table, and a new table is covered as soon as it is in the
/// database.
class RowCodec {
  RowCodec(this.db);

  final OjasDatabase db;

  /// Every table, in the order the database declares them (parents first).
  List<TableInfo<Table, dynamic>> get allTables => db.allTables.toList();

  /// What a backup file holds: everything, photos included.
  List<TableInfo<Table, dynamic>> get backupTables => allTables;

  /// What is sent to your server: everything except photos, which stay on
  /// the phone (and in backups).
  List<TableInfo<Table, dynamic>> get syncTables => [
        for (final t in allTables)
          if (t.actualTableName != db.photos.actualTableName && t.actualTableName != db.photoBlobs.actualTableName) t,
      ];

  /// The table called [name] ("water_logs"), or null if there is none.
  TableInfo<Table, dynamic>? tableNamed(String name) =>
      allTables.where((t) => t.actualTableName == name).firstOrNull;

  /// The column that identifies a row: "id" for most tables, "key" for
  /// settings, "photo_id" for photo pictures.
  String keyColumn(TableInfo<Table, dynamic> table) => table.$primaryKey.first.name;

  /// Whether [table] has an updated_at column (sync compares by it).
  bool hasUpdatedAt(TableInfo<Table, dynamic> table) => table.$columns.any((c) => c.name == 'updated_at');

  /// The rows of [table] as JSON-safe maps. With [changedSince] (Unix
  /// seconds) only rows whose updated_at is at or after it.
  Future<List<Map<String, Object?>>> read(
    TableInfo<Table, dynamic> table, {
    int? changedSince,
    int? limit,
    int offset = 0,
  }) async {
    final filter = changedSince != null && hasUpdatedAt(table) ? ' WHERE updated_at >= ?' : '';
    final page = limit == null ? '' : ' LIMIT $limit OFFSET $offset';
    final rows = await db.customSelect(
      'SELECT * FROM "${table.actualTableName}"$filter ORDER BY rowid$page',
      variables: [if (filter.isNotEmpty) Variable.withInt(changedSince!)],
      readsFrom: {table},
    ).get();
    return [for (final r in rows) toJson(table, r.data)];
  }

  /// One row by its key, or null.
  Future<Map<String, Object?>?> readOne(TableInfo<Table, dynamic> table, String key) async {
    final row = await db.customSelect(
      'SELECT * FROM "${table.actualTableName}" WHERE "${keyColumn(table)}" = ?',
      variables: [Variable.withString(key)],
      readsFrom: {table},
    ).getSingleOrNull();
    return row == null ? null : toJson(table, row.data);
  }

  /// Rows in [table].
  Future<int> count(TableInfo<Table, dynamic> table) async {
    final row = await db.customSelect('SELECT COUNT(*) AS n FROM "${table.actualTableName}"', readsFrom: {table})
        .getSingle();
    return row.read<int>('n');
  }

  /// A row as SQLite gave it → JSON-safe (pictures become base64 text).
  Map<String, Object?> toJson(TableInfo<Table, dynamic> table, Map<String, Object?> raw) {
    final blobs = {for (final c in table.$columns) if (c.type == DriftSqlType.blob) c.name};
    return {
      for (final e in raw.entries)
        e.key: blobs.contains(e.key) && e.value is Uint8List ? base64Encode(e.value as Uint8List) : e.value,
    };
  }

  /// Inserts or replaces [rows] in [table], all or nothing. Columns the
  /// table does not have are skipped and missing ones get their defaults, so
  /// rows from an older version of the app fit a newer one. Throws
  /// [FormatException] when a value has the wrong type.
  Future<int> write(TableInfo<Table, dynamic> table, Iterable<Map<String, Object?>> rows) async {
    final columns = {for (final c in table.$columns) c.name: c};
    var written = 0;
    await db.batch((b) {
      for (final row in rows) {
        final names = <String>[];
        final values = <Object?>[];
        for (final e in row.entries) {
          final column = columns[e.key];
          if (column == null) continue;
          names.add('"${e.key}"');
          values.add(_fromJson(column, e.value));
        }
        if (names.isEmpty) continue;
        b.customStatement(
          'INSERT OR REPLACE INTO "${table.actualTableName}" (${names.join(', ')}) '
          'VALUES (${List.filled(names.length, '?').join(', ')})',
          values,
        );
        written++;
      }
    });
    if (written > 0) db.markTablesUpdated({table});
    return written;
  }

  /// Deletes every row of [tables] (for a restore, inside its transaction).
  Future<void> wipe(Iterable<TableInfo<Table, dynamic>> tables) async {
    for (final t in tables) {
      await db.customStatement('DELETE FROM "${t.actualTableName}"');
    }
    db.markTablesUpdated(tables.toSet());
  }

  Object? _fromJson(GeneratedColumn<Object> column, Object? value) {
    if (value == null) return null;
    Never bad() => throw FormatException('Unexpected value for ${column.name}: $value');
    final type = column.type;
    if (type is! DriftSqlType) return value;
    switch (type) {
      case DriftSqlType.bool:
        if (value is bool) return value ? 1 : 0;
        if (value is num) return value == 0 ? 0 : 1;
        bad();
      case DriftSqlType.int:
      case DriftSqlType.bigInt:
      case DriftSqlType.dateTime:
        if (value is int) return value;
        if (value is double && value == value.truncateToDouble()) return value.toInt();
        if (value is String && column.type == DriftSqlType.dateTime) return value; // stored as text elsewhere
        bad();
      case DriftSqlType.double:
        if (value is num) return value.toDouble();
        bad();
      case DriftSqlType.string:
        if (value is String) return value;
        bad();
      case DriftSqlType.blob:
        if (value is String) return base64Decode(value);
        if (value is List<int>) return Uint8List.fromList(value);
        bad();
      case DriftSqlType.any:
        return value;
    }
  }
}
