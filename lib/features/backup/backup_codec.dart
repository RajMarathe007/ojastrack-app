/// Reads and writes OjasTrack backups: one zip file that holds everything you
/// logged, your settings and your photos, so a new phone (or this one after a
/// mishap) can get it all back.
///
/// Inside a backup:
/// - `manifest.json`: what made it and what it holds (see [BackupSummary]);
/// - `data/<table>.json`: every row of each table, as [RowCodec] writes them;
/// - `photos/<id>.jpg` and `photos/<id>.thumb.jpg`: each photo and its thumbnail.
///
/// Plain Dart without Flutter, so it is easy to test.
library;

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';

import '../../core/app_version.dart';
import '../../data/db/database.dart';
import '../../data/rows.dart';
import '../../domain/settings.dart' show isDeviceOnlySetting;

/// The app version written into each backup.
const ojasAppVersion = kAppVersion;

/// What a backup's manifest says it is.
const backupAppName = 'OjasTrack';

/// The layout of a backup file. A newer layout needs a newer app.
const backupFormat = 1;

/// [t] as ISO 8601 with its offset from UTC, such as
/// "2026-12-23T02:15:00+05:30", so the time reads the same on any phone.
String isoWithOffset(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  final offset = t.timeZoneOffset;
  final minutes = offset.inMinutes.abs();
  return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}'
      'T${two(t.hour)}:${two(t.minute)}:${two(t.second)}'
      '${offset.isNegative ? '-' : '+'}${two(minutes ~/ 60)}:${two(minutes % 60)}';
}

/// A file that can't be read or restored as a backup, with a message to show.
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  /// Not a zip, or a zip without an OjasTrack manifest.
  static const notABackup = BackupException('This file isn’t an OjasTrack backup.');

  /// Made by a newer version of the app, which may hold things this one
  /// doesn't know.
  static const newer = BackupException('This backup comes from a newer version of OjasTrack. Update the app first.');

  /// Cut short or changed since it was made.
  static const damaged = BackupException('This backup is damaged and can’t be restored. Nothing on this phone changed.');

  @override
  String toString() => message;
}

/// What a backup holds, as its manifest says.
class BackupSummary {
  const BackupSummary({
    required this.createdAt,
    required this.schema,
    required this.appVersion,
    required this.tables,
    required this.photos,
    this.live = const {},
  });

  /// Reads a manifest; throws [BackupException.notABackup] when it is not
  /// one this app wrote.
  factory BackupSummary.fromManifest(Map<String, Object?> m) {
    final created = DateTime.tryParse(m['created_at'] is String ? m['created_at'] as String : '');
    final schema = m['schema'];
    final tables = m['tables'];
    final photos = m['photos'];
    final live = m['live_rows'];
    if (created == null || schema is! int || tables is! Map<String, Object?> || photos is! int) {
      throw BackupException.notABackup;
    }
    final counts = <String, int>{};
    for (final e in tables.entries) {
      final n = e.value;
      if (n is! int) throw BackupException.notABackup;
      counts[e.key] = n;
    }
    return BackupSummary(
      createdAt: created.toLocal(),
      schema: schema,
      appVersion: m['app_version'] is String ? m['app_version'] as String : '',
      tables: Map.unmodifiable(counts),
      photos: photos,
      live: Map.unmodifiable({
        if (live is Map<String, Object?>)
          for (final e in live.entries)
            if (e.value case final int n) e.key: n,
      }),
    );
  }

  /// When the backup was made, in this phone's time.
  final DateTime createdAt;

  /// The database version it was made from.
  final int schema;
  final String appVersion;

  /// Rows in each table by its name ("water_logs"), deleted ones included.
  final Map<String, int> tables;

  /// Photos, each with its thumbnail.
  final int photos;

  /// Rows of each table that are not deleted, for the numbers on screen.
  /// A table missing here counts all its rows.
  final Map<String, int> live;

  /// Entries of [table] in use (deleted ones left out), 0 when it has none.
  int count(String table) => live[table] ?? tables[table] ?? 0;

  /// Everything logged or set up, for "1,240 entries": all rows in use
  /// except settings and photo details (photos are counted on their own).
  int get entries => tables.keys.where((t) => !_notEntries.contains(t)).fold(0, (n, t) => n + count(t));

  static const _notEntries = {'app_settings', 'photos'};

  /// The manifest.json of a backup holding this.
  Map<String, Object?> toManifest() => {
        'app': backupAppName,
        'format': backupFormat,
        'schema': schema,
        'created_at': isoWithOffset(createdAt),
        'app_version': appVersion,
        'tables': tables,
        'live_rows': live,
        'photos': photos,
      };
}

/// Writes backups of the database and restores them.
class BackupCodec {
  BackupCodec(this.db, {this.appVersion = ojasAppVersion}) : rows = RowCodec(db);

  final OjasDatabase db;
  final RowCodec rows;
  final String appVersion;

  bool _isSettings(TableInfo<Table, dynamic> t) => t.actualTableName == db.appSettings.actualTableName;

  bool _isBlobs(TableInfo<Table, dynamic> t) => t.actualTableName == db.photoBlobs.actualTableName;

  /// Writes a backup of everything into [output] (a file, or memory in tests)
  /// and returns what it holds. The rows are read in one transaction, so the
  /// backup is one moment's picture even if something is logged meanwhile;
  /// photos are then added one at a time to keep memory low. [output] stays
  /// open for the caller to close.
  Future<BackupSummary> write(OutputStream output, {required DateTime now}) async {
    final data = <String, List<Map<String, Object?>>>{};
    late List<String> photoIds;
    await db.transaction(() async {
      for (final table in rows.backupTables) {
        if (_isBlobs(table)) continue;
        final list = await rows.read(table);
        data[table.actualTableName] = _isSettings(table)
            ? [for (final r in list) if (r['key'] is! String || !isDeviceOnlySetting(r['key'] as String)) r]
            : list;
      }
      final ids = db.selectOnly(db.photoBlobs)..addColumns([db.photoBlobs.photoId]);
      photoIds = [for (final r in await ids.get()) r.read(db.photoBlobs.photoId)!];
    });

    final zip = ZipEncoder()..startEncode(output, level: DeflateLevel.defaultCompression, modified: now);
    for (final e in data.entries) {
      zip.add(ArchiveFile.string('data/${e.key}.json', jsonEncode(e.value)));
    }
    var photos = 0;
    for (final id in photoIds) {
      final blob = await (db.select(db.photoBlobs)..where((b) => b.photoId.equals(id))).getSingleOrNull();
      if (blob == null) continue; // removed for good since the rows were read
      // JPEGs don't shrink further: store them as they are.
      zip
        ..add(ArchiveFile.bytes('photos/$id.jpg', blob.image)..compression = CompressionType.none)
        ..add(ArchiveFile.bytes('photos/$id.thumb.jpg', blob.thumb)..compression = CompressionType.none);
      photos++;
    }
    final summary = BackupSummary(
      createdAt: now,
      schema: db.schemaVersion,
      appVersion: appVersion,
      tables: {for (final e in data.entries) e.key: e.value.length},
      live: {for (final e in data.entries) e.key: e.value.where((r) => r['deleted_at'] == null).length},
      photos: photos,
    );
    zip
      ..add(ArchiveFile.string('manifest.json', const JsonEncoder.withIndent('  ').convert(summary.toManifest())))
      ..endEncode();
    return summary;
  }

  /// Checks that [input] is a backup this app can restore and says what it
  /// holds, without changing anything. Throws [BackupException].
  BackupSummary peek(InputStream input) => _open(input).$2;

  /// Replaces everything on this phone with the backup in [input], except
  /// the settings that belong to this phone. All or nothing: every table is
  /// read and checked first, and the database changes in one transaction, so
  /// a damaged file leaves it exactly as it was. Older backups fit: tables
  /// they don't have end up empty, missing columns get their defaults.
  Future<BackupSummary> restore(InputStream input) async {
    final (archive, summary) = _open(input);
    final data = <String, List<Map<String, Object?>>>{};
    for (final e in summary.tables.entries) {
      final table = rows.tableNamed(e.key);
      if (table == null || _isBlobs(table)) continue; // a table this version doesn't keep
      final list = _rowsOf(archive.findFile('data/${e.key}.json'));
      if (list.length != e.value) throw BackupException.damaged;
      _checkRows(table, list);
      data[e.key] = list;
    }
    final images = <String, ArchiveFile>{};
    final thumbs = <String, ArchiveFile>{};
    for (final f in archive) {
      if (!f.isFile || !f.name.startsWith('photos/')) continue;
      final name = f.name.substring('photos/'.length);
      if (name.endsWith('.thumb.jpg')) {
        thumbs[name.substring(0, name.length - '.thumb.jpg'.length)] = f;
      } else if (name.endsWith('.jpg')) {
        images[name.substring(0, name.length - '.jpg'.length)] = f;
      }
    }
    if (images.length != summary.photos) throw BackupException.damaged;

    try {
      await db.transaction(() async {
        await rows.wipe([for (final t in rows.backupTables.reversed) if (!_isSettings(t)) t]);
        final settings = await db.select(db.appSettings).get();
        final yours = [for (final s in settings) if (!isDeviceOnlySetting(s.key)) s.key];
        if (yours.isNotEmpty) await (db.delete(db.appSettings)..where((s) => s.key.isIn(yours))).go();
        for (final table in rows.backupTables) {
          final list = data[table.actualTableName];
          if (list == null || list.isEmpty) continue;
          await rows.write(
            table,
            _isSettings(table)
                ? list.where((r) => r['key'] is String && !isDeviceOnlySetting(r['key'] as String))
                : list,
          );
        }
        for (final e in images.entries) {
          final image = _bytesOf(e.value);
          final thumb = thumbs[e.key] == null ? image : _bytesOf(thumbs[e.key]!);
          await db.into(db.photoBlobs).insertOnConflictUpdate(
                PhotoBlobsCompanion.insert(photoId: e.key, image: image, thumb: thumb),
              );
        }
      });
    } on BackupException {
      rethrow;
    } on FormatException {
      // A wrong value in a row, or a photo that fails its checksum.
      throw BackupException.damaged;
    }
    // Every screen reads again, settings and profile included.
    db.markTablesUpdated(db.allTables);
    return summary;
  }

  /// Opens [input] as a zip and checks its manifest.
  (Archive, BackupSummary) _open(InputStream input) {
    final zipped = input.length >= 4 && _startsLikeZip(input);
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input, verify: true);
    } on FormatException {
      // A zip cut short loses its directory at the end.
      throw zipped ? BackupException.damaged : BackupException.notABackup;
    }
    final file = archive.findFile('manifest.json');
    if (file == null) throw BackupException.notABackup;
    final Object? manifest;
    try {
      manifest = jsonDecode(utf8.decode(file.readBytes() ?? Uint8List(0)));
    } on FormatException {
      throw zipped ? BackupException.damaged : BackupException.notABackup;
    }
    if (manifest is! Map<String, Object?> || manifest['app'] != backupAppName) throw BackupException.notABackup;
    final format = manifest['format'];
    if (format is! int || format < 1) throw BackupException.notABackup;
    if (format > backupFormat) throw BackupException.newer;
    final schema = manifest['schema'];
    if (schema is int && schema > db.schemaVersion) throw BackupException.newer;
    return (archive, BackupSummary.fromManifest(manifest));
  }

  static bool _startsLikeZip(InputStream input) {
    final head = input.peekBytes(4).toUint8List();
    return head.length == 4 && head[0] == 0x50 && head[1] == 0x4b && head[2] == 3 && head[3] == 4;
  }

  /// Throws [BackupException.damaged] when a row lacks a value its table
  /// can't do without (one with no default), before anything is written.
  static void _checkRows(TableInfo<Table, dynamic> table, List<Map<String, Object?>> list) {
    final needed = [for (final c in table.$columns) if (!c.$nullable && c.defaultValue == null) c.name];
    for (final row in list) {
      for (final name in needed) {
        if (row[name] == null) throw BackupException.damaged;
      }
    }
  }

  /// The rows in a `data/<table>.json` entry.
  static List<Map<String, Object?>> _rowsOf(ArchiveFile? file) {
    if (file == null) throw BackupException.damaged;
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(_bytesOf(file)));
    } on FormatException {
      throw BackupException.damaged;
    }
    if (decoded is! List) throw BackupException.damaged;
    return [
      for (final r in decoded)
        if (r is Map<String, Object?>) r else throw BackupException.damaged,
    ];
  }

  /// An entry's bytes, checked against its checksum, and then let go of so a
  /// restore with many photos doesn't hold them all at once.
  static Uint8List _bytesOf(ArchiveFile file) {
    try {
      final bytes = file.readBytes();
      if (bytes == null) throw BackupException.damaged;
      return bytes;
    } on FormatException {
      throw BackupException.damaged;
    } finally {
      file.clear();
    }
  }
}
