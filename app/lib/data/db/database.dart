import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/profile_enums.dart';
import 'connection.dart';

part 'database.g.dart';

const _uuid = Uuid();

/// Every synced table carries these columns so the Go server can merge
/// changes later: UUID id, timestamps and a soft-delete marker.
mixin SyncColumns on Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@DataClassName('ProfileRow')
class Profiles extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 40)();
  TextColumn get sex => textEnum<Sex>().nullable()();
  IntColumn get birthYear => integer().nullable()();
  RealColumn get heightCm => real().nullable()();
  RealColumn get weightKg => real()();
  TextColumn get goal => textEnum<Goal>()();
  TextColumn get activityLevel => textEnum<ActivityLevel>()();

  /// Minutes since midnight.
  IntColumn get wakeMin => integer().withDefault(const Constant(390))();
  IntColumn get sleepMin => integer().withDefault(const Constant(1350))();

  IntColumn get proteinOverrideG => integer().nullable()();
  IntColumn get waterOverrideMl => integer().nullable()();
  IntColumn get caloriesOverride => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SettingRow')
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [Profiles, AppSettings])
class KadenceDatabase extends _$KadenceDatabase {
  KadenceDatabase([QueryExecutor? executor]) : super(executor ?? openKadenceConnection());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
      );
}
