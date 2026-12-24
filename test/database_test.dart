import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/data/rows.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/settings.dart';

import 'support/backup_fixtures.dart';

void main() {
  late OjasDatabase db;

  setUp(() => db = OjasDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('profile is created, watched and updated', () async {
    final repo = ProfileRepository(db);
    expect(await repo.watch().first, isNull);

    await repo.create(ProfilesCompanion.insert(
      name: 'Asha',
      weightKg: 62,
      goal: Goal.buildMuscle,
      activityLevel: ActivityLevel.active,
    ));
    final created = (await repo.watch().first)!;
    expect(created.name, 'Asha');
    expect(created.id, hasLength(36)); // UUID for future sync
    expect(created.wakeMin, 390);

    await repo.update(created.id, const ProfilesCompanion(weightKg: Value(63.5), proteinOverrideG: Value(130)));
    final updated = (await repo.watch().first)!;
    expect(updated.weightKg, 63.5);
    expect(updated.proteinOverrideG, 130);
    expect(updated.updatedAt.isBefore(created.updatedAt), isFalse);
  });

  test('settings round-trip and erase clears everything', () async {
    final settings = SettingsRepository(db);
    await settings.set(KSettings.keyPack, ThemePack.paper.name);
    await settings.set(KSettings.keyPlace, 'Delhi');
    final s = await settings.watch().first;
    expect(s.pack, ThemePack.paper);
    expect(s.place.name, 'Delhi');

    await ProfileRepository(db).create(ProfilesCompanion.insert(
      name: 'Asha',
      weightKg: 62,
      goal: Goal.maintain,
      activityLevel: ActivityLevel.light,
    ));
    await eraseAllData(db);
    expect(await ProfileRepository(db).watch().first, isNull);
    expect((await settings.watch().first).pack, ThemePack.livingSky);
  });

  test('erase clears every table, Masters included', () async {
    await fillEverything(db);
    final rows = RowCodec(db);
    const masters = ['foods', 'saved_meal_parts', 'custom_exercises', 'activity_types', 'routines', 'routine_items', 'water_presets'];
    for (final t in masters) {
      expect(await rows.count(rows.tableNamed(t)!), greaterThan(0), reason: t);
    }
    await eraseAllData(db);
    for (final t in rows.allTables) {
      expect(await rows.count(t), 0, reason: t.actualTableName);
    }
  });
}
