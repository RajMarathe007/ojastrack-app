import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// SQLite on the phone; in Chrome, SQLite compiled to WebAssembly
/// (web/sqlite3.wasm + web/drift_worker.js) stored in the browser.
QueryExecutor openKadenceConnection() => driftDatabase(
      name: 'kadence',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );
