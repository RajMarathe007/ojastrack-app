import 'package:drift/drift.dart';

import '../domain/settings.dart';
import 'db/database.dart';

class ProfileRepository {
  ProfileRepository(this._db);

  final KadenceDatabase _db;

  /// The single local profile, or null before onboarding.
  Stream<ProfileRow?> watch() => (_db.select(_db.profiles)
        ..where((p) => p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.createdAt)])
        ..limit(1))
      .watchSingleOrNull();

  Future<void> create(ProfilesCompanion profile) => _db.into(_db.profiles).insert(profile);

  Future<void> update(String id, ProfilesCompanion changes) =>
      (_db.update(_db.profiles)..where((p) => p.id.equals(id)))
          .write(changes.copyWith(updatedAt: Value(DateTime.now())));
}

class SettingsRepository {
  SettingsRepository(this._db);

  final KadenceDatabase _db;

  Stream<KSettings> watch() => _db.select(_db.appSettings).watch().map(
        (rows) => KSettings.fromMap({for (final r in rows) r.key: r.value}),
      );

  Future<void> set(String key, String value) => _db.into(_db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value, updatedAt: Value(DateTime.now())),
      );
}

/// Deletes everything on this device.
Future<void> eraseAllData(KadenceDatabase db) => db.transaction(() async {
      for (final table in db.allTables) {
        await db.delete(table).go();
      }
    });
