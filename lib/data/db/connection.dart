import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:sqlite3/common.dart';

/// SQLite on the phone; in Chrome, SQLite compiled to WebAssembly
/// (web/sqlite3.wasm + web/drift_worker.js) stored in the browser.
QueryExecutor openOjasConnection() => driftDatabase(
      name: 'ojastrack',
      native: const DriftNativeOptions(setup: attachPhotoFile),
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );

/// The file beside the database that holds the bytes of your photos. It is
/// opened as "photos" on every connection, and the photo table lives there
/// (see OjasDatabase), so Android's cloud backup, which takes the database,
/// can leave your photos out (res/xml/data_extraction_rules.xml).
const photoFileName = 'ojastrack_photos.sqlite';

/// Opens [photoFileName] next to [db]'s own file as "photos"; nothing for a
/// database kept in memory.
void attachPhotoFile(CommonDatabase db) {
  String? main;
  for (final row in db.select('PRAGMA database_list')) {
    if (row['name'] == 'photos') return;
    if (row['name'] == 'main') main = row['file'] as String?;
  }
  if (main == null || main.isEmpty) return;
  final folder = main.substring(0, main.lastIndexOf(RegExp(r'[/\\]')) + 1);
  db.execute('ATTACH DATABASE ? AS photos', ['$folder$photoFileName']);
}
