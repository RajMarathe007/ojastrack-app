import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/photo_store.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/features/backup/backup_codec.dart';
import 'package:ojastrack/features/backup/backup_service.dart';
import 'package:ojastrack/features/backup/export.dart';

import 'support/backup_fixtures.dart';

const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late OjasDatabase db;
  late TestClock clock;
  late Directory dir;
  late BackupService service;
  late List<MethodCall> saved;
  late List<MethodCall> shared;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = OjasDatabase(NativeDatabase.memory());
    clock = TestClock(DateTime(2026, 12, 23, 2, 15));
    dir = Directory.systemTemp.createTempSync('ojas_backup');
    service = BackupService(db, clock, folder: Directory('${dir.path}/backups'));
    saved = [];
    shared = [];
    messenger.setMockMethodCallHandler(backupChannel, (call) async {
      saved.add(call);
      final args = call.arguments as Map;
      // Read it now, as Android copies it before the call returns.
      expect(File(args['path'] as String).existsSync(), isTrue);
      return 'Downloads/OjasTrack/${args['name']}';
    });
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      shared.add(call);
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(backupChannel, null);
    messenger.setMockMethodCallHandler(shareChannel, null);
    service.dispose();
    clock.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('a backup is named by its minute and listed newest first with what it holds', () async {
    await fillEverything(db);
    final first = await service.backUpNow();
    expect(first.name, 'OjasTrack-backup-2026-12-23-0215.zip');
    expect((first.kind, first.at), (BackupKind.manual, DateTime(2026, 12, 23, 2, 15)));
    expect(first.size, greaterThan(1000));
    expect(first.summary!.photos, 1);
    expect(first.summary!.count('meal_logs'), 1);

    final second = await service.backUpNow();
    expect(second.name, 'OjasTrack-backup-2026-12-23-0215-2.zip');
    clock.at = DateTime(2026, 12, 23, 9, 5);
    final third = await service.backUpNow(kind: BackupKind.beforeRestore);
    expect(third.name, 'OjasTrack-backup-2026-12-23-0905-before-restore.zip');

    final list = await service.backups();
    expect([for (final b in list) b.name], [third.name, second.name, first.name]);
    expect(service.latest!.summary!.entries, first.summary!.entries);
    // A backup cut short (only ever a temporary name) is not listed.
    File('${dir.path}/backups/.tmp-OjasTrack-backup-2026-12-23-1000.zip').writeAsStringSync('half');
    expect(await service.backups(), hasLength(3));

    await service.delete(second);
    expect([for (final b in service.list) b.name], [third.name, first.name]);
    expect(second.file.existsSync(), isFalse);
  });

  test('automatic backups come once a week and only the newest four stay', () async {
    await fillEverything(db);
    await SettingsRepository(db).set(BackupService.keyAuto, 'true');
    final manual = await service.backUpNow();
    final start = DateTime(2026, 11, 1, 9);
    for (var week = 0; week < 6; week++) {
      final now = start.add(Duration(days: 7 * week));
      expect(await service.maybeAutoBackup(now), isNotNull, reason: 'week $week');
      expect(await service.maybeAutoBackup(now.add(const Duration(days: 6, hours: 23))), isNull, reason: 'not due yet');
    }
    final autos = [for (final b in service.list) if (b.kind == BackupKind.auto) b.at];
    expect(autos, [for (final w in [5, 4, 3, 2]) start.add(Duration(days: 7 * w))]);
    expect(service.list.where((b) => b.kind == BackupKind.manual).single.path, manual.path);

    await SettingsRepository(db).set(BackupService.keyAuto, 'false');
    expect(await service.maybeAutoBackup(start.add(const Duration(days: 90))), isNull);
  });

  test('automatic backups dated ahead (the clock was off) never push out a new one', () async {
    await fillEverything(db);
    await SettingsRepository(db).set(BackupService.keyAuto, 'true');
    for (var day = 1; day <= BackupService.keepAuto; day++) {
      final ahead = BackupService.fileName(DateTime(2027, 6, day, 9), BackupKind.auto);
      File('${dir.path}/backups/$ahead').writeAsStringSync('made while the clock was ahead');
    }
    final made = await service.maybeAutoBackup(clock.now);
    expect(made!.file.existsSync(), isTrue);
    expect([for (final b in await service.backups()) if (b.kind == BackupKind.auto) b], hasLength(5));
  });

  test('no automatic backup before there is a profile to keep', () async {
    expect(await service.maybeAutoBackup(clock.now), isNull);
    expect(await service.backups(), isEmpty);
  });

  test('a restore keeps a safety backup first, then brings everything back', () async {
    final photo = await fillEverything(db);
    final backup = await service.backUpNow();
    final kept = await snapshot(db);

    // Life goes on after the backup.
    await WaterRepository(db).add('2026-12-23', 750, DateTime(2026, 12, 23, 10));
    await db.delete(db.mealLogs).go();
    await (db.update(db.photoBlobs)..where((b) => b.photoId.equals(photo)))
        .write(PhotoBlobsCompanion(thumb: Value(Uint8List.fromList([1, 2, 3]))));
    PhotoStore.clearCache();
    expect(await PhotoStore(db).thumb(photo), [1, 2, 3]);

    clock.at = DateTime(2026, 12, 23, 10, 30);
    var reset = 0;
    service.afterRestore = () async => reset++;
    final summary = await service.restore(file: backup.file);
    expect(summary.createdAt, DateTime(2026, 12, 23, 2, 15));
    expect(await snapshot(db), kept);
    expect(await PhotoStore(db).thumb(photo), isNot([1, 2, 3]), reason: 'the old thumbnail is forgotten');
    expect(reset, 1);

    final safety = service.list.firstWhere((b) => b.kind == BackupKind.beforeRestore);
    expect(safety.name, 'OjasTrack-backup-2026-12-23-1030-before-restore.zip');
    final inside = await service.peek(file: safety.file);
    expect((inside.count('water_logs'), inside.count('meal_logs')), (2, 0));
  });

  test('a restore and what follows it run with sync on hold', () async {
    await fillEverything(db);
    final backup = await service.backUpNow();
    var holds = 0;
    var held = false;
    service.holdSync = <T>(Future<T> Function() task) async {
      holds++;
      held = true;
      try {
        return await task();
      } finally {
        held = false;
      }
    };
    bool? heldAfter;
    service.afterRestore = () async => heldAfter = held;
    await service.restore(file: backup.file);
    expect((holds, held, heldAfter), (1, false, true));
  });

  test('deleting every backup waits for one being written, and leaves none', () async {
    await fillEverything(db);
    await service.backUpNow();
    final writing = service.backUpNow();
    final listed = [...service.list];
    await service.deleteAll();
    await writing;
    expect(listed, hasLength(1), reason: 'the one being written wasn’t listed yet');
    expect(await service.backups(), isEmpty);
    expect(Directory('${dir.path}/backups').listSync(), isEmpty);
  });

  test('a backup picked from elsewhere restores from its bytes', () async {
    await fillEverything(db);
    final backup = await service.backUpNow();
    final bytes = backup.file.readAsBytesSync();
    await db.delete(db.waterLogs).go();
    final summary = await service.peek(bytes: bytes);
    expect(summary.count('water_logs'), 1);
    await service.restore(bytes: bytes);
    expect(await db.select(db.waterLogs).get(), hasLength(2));
  });

  test('a file that can’t be restored changes nothing and leaves no safety backup', () async {
    final photo = await fillEverything(db);
    final backup = await service.backUpNow();
    final good = backup.file.readAsBytesSync();
    await service.delete(backup);
    await WaterRepository(db).add('2026-12-23', 400, DateTime(2026, 12, 23, 11));
    final before = await snapshot(db);

    final cut = File('${dir.path}/cut.zip')..writeAsBytesSync(good.sublist(0, good.length ~/ 3));
    await expectLater(service.restore(file: cut), throwsA(same(BackupException.damaged)));

    // Passes the first look, then fails inside the transaction.
    final blob = await (db.select(db.photoBlobs)..where((b) => b.photoId.equals(photo))).getSingle();
    final probe = blob.image.sublist(blob.image.length ~/ 2, blob.image.length ~/ 2 + 24);
    final corrupt = Uint8List.fromList(good);
    final at = _indexOf(corrupt, probe);
    corrupt[at] ^= 0xff;
    await expectLater(service.restore(bytes: corrupt), throwsA(same(BackupException.damaged)));

    final notes = File('${dir.path}/notes.zip')..writeAsStringSync('not a zip at all');
    await expectLater(service.restore(file: notes), throwsA(same(BackupException.notABackup)));

    expect(await snapshot(db), before);
    expect(await service.backups(), isEmpty);
  });

  test('without room for a safety backup nothing is restored, and it says why', () async {
    await fillEverything(db);
    final backup = await service.backUpNow();
    await WaterRepository(db).add('2026-12-23', 400, DateTime(2026, 12, 23, 11));
    final before = await snapshot(db);

    // Something in the way of the safety backup's name makes saving it fail,
    // as a full phone would.
    clock.at = DateTime(2026, 12, 23, 10, 30);
    Directory('${dir.path}/backups/OjasTrack-backup-2026-12-23-1030-before-restore.zip').createSync();
    await expectLater(
      service.restore(file: backup.file),
      throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('nothing was restored'))),
    );
    expect(await snapshot(db), before);
    expect([for (final b in await service.backups()) b.name], [backup.name]);
  });

  test('saving to Downloads goes through the phone, or the share sheet where it can’t', () async {
    await fillEverything(db);
    final backup = await service.backUpNow();
    expect(await service.saveToDownloads(backup), 'Downloads/OjasTrack');
    expect(saved.single.method, 'saveToDownloads');
    expect(saved.single.arguments, {'path': backup.path, 'name': backup.name, 'mime': 'application/zip'});
    expect(shared, isEmpty);

    messenger.setMockMethodCallHandler(backupChannel, (call) async {
      throw PlatformException(code: 'unsupported', message: 'Android 9');
    });
    expect(await service.saveToDownloads(backup), isNull);
    expect((shared.single.arguments as Map)['paths'], [backup.path]);

    await service.share(backup);
    expect(shared, hasLength(2));
  });

  test('exports are written, handed over, then removed from the app’s folder', () async {
    await fillEverything(db);
    Archive? csv;
    messenger.setMockMethodCallHandler(backupChannel, (call) async {
      final path = (call.arguments as Map)['path'] as String;
      csv = ZipDecoder().decodeBytes(File(path).readAsBytesSync(), verify: true);
      return 'Downloads/OjasTrack/${(call.arguments as Map)['name']}';
    });
    expect(await service.exportToDownloads(ExportFormat.csv), 'Downloads/OjasTrack');
    expect(csv!.findFile('Water logs.csv'), isNotNull);
    expect(Directory('${dir.path}/backups/exports').existsSync(), isFalse);

    await service.exportAndShare(ExportFormat.json);
    final paths = (shared.single.arguments as Map)['paths'] as List;
    expect(paths.single as String, endsWith('-json.zip'));
    expect(await service.backups(), isEmpty, reason: 'exports are not backups');
  });

  test('an export cut short is cleared away when the app opens again', () async {
    final exports = Directory('${dir.path}/backups/exports')..createSync(recursive: true);
    File('${exports.path}/OjasTrack-export-2026-12-23-0215-csv.zip').writeAsStringSync('half');
    final again = BackupService(db, clock, folder: Directory('${dir.path}/backups'));
    addTearDown(again.dispose);
    expect(await again.backups(), isEmpty);
    expect(exports.existsSync(), isFalse);
  });

  test('backup dates name the year when it isn’t this one', () {
    final now = DateTime(2026, 12, 23, 9);
    expect(fmtBackupDate(DateTime(2026, 12, 20, 9), now: now), 'Sun 20 Dec, 9:00 AM');
    expect(fmtBackupDate(DateTime(2025, 12, 21, 21, 30), now: now), 'Sun 21 Dec 2025, 9:30 PM');
    expect(fmtBackupDay(DateTime(2025, 12, 21), now: now), 'Sun 21 Dec 2025');
  });

  test('with nothing logged there is nothing to export', () async {
    await expectLater(
      service.exportToDownloads(ExportFormat.csv),
      throwsA(isA<BackupException>().having((e) => e.message, 'message', 'There’s nothing to export yet.')),
    );
  });

  test('without a folder (the browser) backups say where they work', () async {
    final web = BackupService(db, clock, folder: null);
    addTearDown(web.dispose);
    expect(await web.backups(), isEmpty);
    expect(web.supported, isFalse);
    expect(await web.maybeAutoBackup(clock.now), isNull);
    await expectLater(web.backUpNow(), throwsA(isA<BackupException>()));
  });

  test('the manifest of a saved backup is readable as plain JSON', () async {
    await fillEverything(db);
    final backup = await service.backUpNow();
    final zip = ZipDecoder().decodeBytes(backup.file.readAsBytesSync(), verify: true);
    final manifest = jsonDecode(utf8.decode(zip.findFile('manifest.json')!.readBytes()!)) as Map;
    expect(manifest['app'], 'OjasTrack');
    expect(manifest['photos'], 1);
  });
}

int _indexOf(Uint8List haystack, List<int> needle) {
  outer:
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}
