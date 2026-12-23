import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/connection.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/photo_store.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/features/backup/backup_service.dart';

import 'support/backup_fixtures.dart';

PreparedPhoto picture(int size, int seed) => PreparedPhoto(
      image: Uint8List.fromList(List.generate(size, (i) => (i * 31 + seed) % 251)),
      thumb: Uint8List.fromList(List.generate(2000, (i) => (i + seed) % 251)),
      width: 1600,
      height: 1200,
    );

Future<int> count(OjasDatabase db, String sql) async => (await db.customSelect(sql).getSingle()).data.values.first as int;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('ojas_photos'));
  tearDown(() => dir.deleteSync(recursive: true));

  File file(String name) => File('${dir.path}/$name');
  OjasDatabase open({bool apart = true}) {
    final db = OjasDatabase(NativeDatabase(file('ojastrack.sqlite'), setup: apart ? attachPhotoFile : null));
    addTearDown(db.close);
    return db;
  }

  test('photo bytes live in their own file beside the database, which shrinks when they go', () async {
    final db = open();
    final store = PhotoStore(db);
    await store.list();
    final empty = file('ojastrack.sqlite').lengthSync();
    final id = await store.add(picture(400000, 1), kind: PhotoKind.progress, at: DateTime(2026, 12, 23, 8));
    expect(await count(db, 'SELECT count(*) FROM photos.photo_blobs'), 1);
    expect(await count(db, "SELECT count(*) FROM main.sqlite_master WHERE name = 'photo_blobs'"), 0);
    PhotoStore.clearCache();
    expect(await store.thumb(id), hasLength(2000));
    expect(await store.image(id), hasLength(400000));
    expect(file(photoFileName).lengthSync(), greaterThan(400000));
    expect(file('ojastrack.sqlite').lengthSync() - empty, lessThan(20000), reason: 'what cloud backup takes stays small');

    await eraseAllData(db);
    expect(file(photoFileName).lengthSync(), lessThan(100000), reason: 'the space goes back at once');
  });

  test('photos kept in the database itself move to the photo file, once', () async {
    final before = open(apart: false);
    final id = await PhotoStore(before).add(picture(300000, 2), kind: PhotoKind.meal, at: DateTime(2026, 12, 22, 13));
    expect(await count(before, 'SELECT count(*) FROM main.photo_blobs'), 1);
    await before.close();
    final full = file('ojastrack.sqlite').lengthSync();

    final db = open();
    expect(await count(db, 'SELECT count(*) FROM photos.photo_blobs'), 1);
    expect(await count(db, "SELECT count(*) FROM main.sqlite_master WHERE name = 'photo_blobs'"), 0);
    PhotoStore.clearCache();
    expect(await PhotoStore(db).image(id), hasLength(300000));
    await db.close();
    expect(file('ojastrack.sqlite').lengthSync(), lessThan(full - 250000), reason: 'the database gives the space back');

    final again = open();
    expect(await count(again, 'SELECT count(*) FROM photos.photo_blobs'), 1);
  });

  test('a backup carries the photo file, and a restore brings it back', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(backupChannel, (call) async => null);
    final db = open();
    final service = BackupService(db, TestClock(DateTime(2026, 12, 23, 2, 15)), folder: Directory('${dir.path}/backups'));
    final photo = await fillEverything(db);
    final kept = await snapshot(db, withDeviceSettings: false);
    final backup = await service.backUpNow();

    await eraseAllData(db);
    expect(await count(db, 'SELECT count(*) FROM photos.photo_blobs'), 0);
    await service.restore(file: backup.file);
    expect(await snapshot(db, withDeviceSettings: false), kept);
    expect(await count(db, 'SELECT count(*) FROM photos.photo_blobs'), 1);
    PhotoStore.clearCache();
    expect(await PhotoStore(db).thumb(photo), isNotNull);
    service.dispose();
  });
}
