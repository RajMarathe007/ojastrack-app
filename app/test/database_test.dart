import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kadence/data/db/database.dart';
import 'package:kadence/data/repositories.dart';
import 'package:kadence/domain/profile_enums.dart';
import 'package:kadence/domain/settings.dart';

void main() {
  late KadenceDatabase db;

  setUp(() => db = KadenceDatabase(NativeDatabase.memory()));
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
}
