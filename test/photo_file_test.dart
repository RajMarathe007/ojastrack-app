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
import 'package:sqlite3/sqlite3.dart' show sqlite3;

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
    expect(await PhotoStore(db).list(), hasLength(1), reason: 'the photo stays with its picture');
    await db.close();
    expect(file('ojastrack.sqlite').lengthSync(), greaterThan(full - 250000), reason: 'opening only moves them');

    final again = open();
    expect(await count(again, 'SELECT count(*) FROM photos.photo_blobs'), 1);
    // What the app does at start, at the next start too.
    await again.giveSpaceBack();
    await again.close();
    expect(file('ojastrack.sqlite').lengthSync(), lessThan(full - 250000), reason: 'the database gives the space back');
  });

  test('if moving the photos fails, they stay in the database and the app still opens', () async {
    final before = open(apart: false);
    final id = await PhotoStore(before).add(picture(100000, 8), kind: PhotoKind.meal, at: DateTime(2026, 12, 22, 13));
    await before.close();
    // A photo file the move can't write into, as when the phone is full.
    sqlite3.open(file(photoFileName).path)
      ..execute('CREATE TABLE photo_blobs (photo_id TEXT PRIMARY KEY, other BLOB)')
      ..close();

    final db = open();
    PhotoStore.clearCache();
    expect(await PhotoStore(db).list(), hasLength(1));
    expect(await PhotoStore(db).image(id), hasLength(100000), reason: 'read from where it is');
    expect(await count(db, 'SELECT count(*) FROM main.photo_blobs'), 1);
    await db.close();

    sqlite3.open(file(photoFileName).path)
      ..execute('DROP TABLE photo_blobs')
      ..close();
    final again = open();
    expect(await count(again, 'SELECT count(*) FROM photos.photo_blobs'), 1, reason: 'moved at the next open');
    expect(await count(again, "SELECT count(*) FROM main.sqlite_master WHERE name = 'photo_blobs'"), 0);
    PhotoStore.clearCache();
    expect(await PhotoStore(again).image(id), hasLength(100000));
  });

  test('a connection that opens while another one is saving waits for it instead of failing', () async {
    final first = open();
    await PhotoStore(first).list();
    await first.close();
    // Another connection in the middle of saving, as a widget button might be.
    final busy = sqlite3.open(file('ojastrack.sqlite').path)..execute('BEGIN EXCLUSIVE');
    addTearDown(busy.close);
    final later = OjasDatabase(NativeDatabase.createInBackground(file('ojastrack.sqlite'), setup: attachPhotoFile));
    addTearDown(later.close);
    final opened = PhotoStore(later).list();
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    busy.execute('COMMIT');
    expect(await opened, isEmpty);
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

  test('when the photo file is lost, as in a restore from Android\'s cloud backup, its photos go too', () async {
    final db = open();
    await fillEverything(db);
    await PhotoStore(db).add(picture(50000, 3), kind: PhotoKind.profile, at: DateTime(2026, 12, 23, 9));
    final kept = await snapshot(db, withDeviceSettings: false);
    expect(kept['photos'], hasLength(greaterThan(1)));
    await db.close();
    for (final end in ['', '-journal', '-wal', '-shm']) {
      final f = file('$photoFileName$end');
      if (f.existsSync()) f.deleteSync();
    }

    final again = open();
    PhotoStore.clearCache();
    expect(await count(again, 'SELECT count(*) FROM main.photos'), 0, reason: 'no blank tiles or avatar');
    final now = await snapshot(again, withDeviceSettings: false);
    for (final t in ['photos', 'photo_blobs']) {
      kept.remove(t);
      now.remove(t);
    }
    expect(now, kept, reason: 'everything else is as it was');
    final id = await PhotoStore(again).add(picture(60000, 5), kind: PhotoKind.progress, at: DateTime(2026, 12, 23, 10));
    expect(await PhotoStore(again).image(id), hasLength(60000));
  });

  test('a picture whose photo is gone is dropped the next time the app opens', () async {
    final db = open();
    final store = PhotoStore(db);
    final keep = await store.add(picture(50000, 6), kind: PhotoKind.meal, refId: 'm1', at: DateTime(2026, 12, 23, 13));
    final lost = await store.add(picture(50000, 7), kind: PhotoKind.meal, refId: 'm2', at: DateTime(2026, 12, 23, 14));
    // As if only the database had been saved when a removal stopped halfway.
    await db.customStatement('DELETE FROM main.photos WHERE id = ?', [lost]);
    await db.close();

    final again = open();
    expect(await count(again, 'SELECT count(*) FROM photos.photo_blobs'), 1);
    PhotoStore.clearCache();
    expect(await PhotoStore(again).image(keep), hasLength(50000));
    expect(await PhotoStore(again).image(lost), isNull);
  });
}
