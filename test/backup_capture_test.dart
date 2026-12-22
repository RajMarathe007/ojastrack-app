// Pictures of the backup screen, its sheets and dialog, in the day and night
// looks, to check by eye. Run with OJAS_SHOTS set to the folder for the PNGs,
// or to 1 for ojas_shots/backup in the system's temp folder. They never go
// into the repo.
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show OutputMemoryStream;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/backup/backup_codec.dart';
import 'package:ojastrack/features/backup/backup_service.dart';

import 'support/backup_fixtures.dart';
import 'support/backup_rig.dart';
import 'support/capture.dart';

final skip = !Platform.environment.containsKey('OJAS_SHOTS');
final shots = switch (Platform.environment['OJAS_SHOTS']) {
  null || '1' => '${Directory.systemTemp.path}/ojas_shots/backup',
  final folder => folder,
};

/// A month of use: water most days, a few photos, and backups of each kind
/// over the weeks, the newest made by hand this morning.
Future<void> aMonthOfUse(WidgetTester tester, BackupRig rig) async {
  await tester.runAsync(() async {
    final water = WaterRepository(rig.db);
    for (var d = 0; d < 30; d++) {
      final day = DateTime(2026, 11, 24).add(Duration(days: d));
      for (var i = 0; i < 6; i++) {
        await water.add(dateKey(day), 250, day.add(Duration(hours: 8 + i * 2)));
      }
    }
    for (var i = 0; i < 4; i++) {
      await addTestPhoto(rig.db, shade: 40 + i * 50, at: DateTime(2026, 12, 1 + i * 6, 7));
    }
    for (final (at, kind) in [
      (DateTime(2026, 11, 29, 9), BackupKind.auto),
      (DateTime(2026, 12, 6, 9, 2), BackupKind.auto),
      (DateTime(2026, 12, 12, 20, 41), BackupKind.beforeRestore),
      (DateTime(2026, 12, 13, 9, 1), BackupKind.auto),
      (DateTime(2026, 12, 20, 9), BackupKind.auto),
      (DateTime(2026, 12, 23, 7, 42), BackupKind.manual),
    ]) {
      rig.clock.at = at;
      await rig.backup.backUpNow(kind: kind);
    }
    await SettingsRepository(rig.db).set(BackupService.keyAuto, 'true');
    while (!rig.app.settings.flag(BackupService.keyAuto)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });
}

/// Opens the screen at noon or at 10 PM, in that time's look.
Future<BackupRig> scene(
  WidgetTester tester, {
  required bool night,
  bool used = true,
  bool files = true,
  Size size = phoneSize,
  DateTime? at,
}) async {
  usePhoneSize(tester, size: size);
  final rig = await BackupRig.open(tester, files: files);
  if (used) await aMonthOfUse(tester, rig);
  rig.clock.at = at ?? DateTime(2026, 12, 23, night ? 22 : 12);
  rig.clock.previewAt(night ? 22 * 60 : 12 * 60);
  await tester.pumpWidget(capturable(rig.wrap(phase: rig.clock.phase.value)));
  await settle(tester, frames: 14);
  return rig;
}

String look(bool night) => night ? 'night' : 'day';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final night in [false, true]) {
    testWidgets('screen, ${look(night)}', skip: skip, (tester) async {
      final rig = await scene(tester, night: night);
      await savePng(tester, '$shots/screen-${look(night)}.png');
      await rig.close(tester);
    });

    testWidgets('whole screen, ${look(night)}', skip: skip, (tester) async {
      final rig = await scene(tester, night: night, size: const Size(412, 1900));
      await savePng(tester, '$shots/screen-whole-${look(night)}.png');
      await rig.close(tester);
    });

    testWidgets('backup sheet, ${look(night)}', skip: skip, (tester) async {
      final rig = await scene(tester, night: night);
      await tester.tap(find.textContaining('· Before restore'));
      await settle(tester);
      await savePng(tester, '$shots/sheet-backup-${look(night)}.png');
      await rig.close(tester);
    });

    testWidgets('restore sheet, ${look(night)}', skip: skip, (tester) async {
      final rig = await scene(tester, night: night);
      await tester.tap(find.text('Sun 20 Dec, 9:00 AM'));
      await settle(tester);
      await tester.tap(find.text('Restore'));
      await waitFor(tester, () => shows(find.text('Restore this backup?')));
      await settle(tester);
      await savePng(tester, '$shots/sheet-restore-${look(night)}.png');
      await rig.close(tester);
    });

    testWidgets('in the browser, ${look(night)}', skip: skip, (tester) async {
      final rig = await scene(tester, night: night, used: false, files: false);
      await savePng(tester, '$shots/browser-${look(night)}.png');
      await rig.close(tester);
    });
  }

  testWidgets('no backup yet', skip: skip, (tester) async {
    final rig = await scene(tester, night: false, used: false);
    await savePng(tester, '$shots/empty-day.png');
    await rig.close(tester);
  });

  testWidgets('a backup that is getting old', skip: skip, (tester) async {
    final rig = await scene(tester, night: false, at: DateTime(2027, 1, 4, 12));
    await savePng(tester, '$shots/stale-day.png');
    await rig.close(tester);
  });

  testWidgets('backing up', skip: skip, (tester) async {
    final rig = await scene(tester, night: true);
    await tester.tap(find.text('Back up now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await savePng(tester, '$shots/backing-up-night.png');
    await waitFor(tester, () => rig.backup.work == BackupWork.none);
    await settle(tester);
    await savePng(tester, '$shots/backed-up-night.png');
    await rig.close(tester);
  });

  testWidgets('delete dialog', skip: skip, (tester) async {
    final rig = await scene(tester, night: false);
    await tester.tap(find.textContaining('· Manual'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    await savePng(tester, '$shots/dialog-delete-day.png');
    await rig.close(tester);
  });

  testWidgets('restored', skip: skip, (tester) async {
    final rig = await scene(tester, night: false);
    await tester.tap(find.text('Sun 20 Dec, 9:00 AM'));
    await settle(tester);
    await tester.tap(find.text('Restore'));
    await waitFor(tester, () => shows(find.text('Restore this backup?')));
    await settle(tester);
    await tester.tap(find.text('Restore'));
    await waitFor(tester, () => shows(find.textContaining('Restored your data')));
    await settle(tester);
    await savePng(tester, '$shots/restored-day.png');
    await rig.close(tester);
  });

  testWidgets('a damaged backup', skip: skip, (tester) async {
    final rig = await scene(tester, night: true);
    await tester.runAsync(() async {
      File('${rig.dir.path}/backups/OjasTrack-backup-2026-12-22-2105.zip').writeAsStringSync('cut short');
      await rig.backup.backups();
    });
    await settle(tester);
    await tester.tap(find.text('Yesterday, 9:05 PM'));
    await settle(tester);
    await savePng(tester, '$shots/sheet-damaged-night.png');
    await rig.close(tester);
  });

  testWidgets('restoring a backup from last year', skip: skip, (tester) async {
    final rig = await scene(tester, night: false, used: false);
    rig.picker.file = PickedBytes(await tester.runAsync(() async {
      final out = OutputMemoryStream();
      await BackupCodec(rig.db).write(out, now: DateTime(2025, 12, 21, 21, 30));
      return out.getBytes();
    }) as Uint8List);
    await tester.tap(find.text('Restore from a file'));
    await waitFor(tester, () => shows(find.text('Restore this backup?')));
    await settle(tester);
    await savePng(tester, '$shots/sheet-restore-last-year-day.png');
    await rig.close(tester);
  });

  testWidgets('large text on a small phone', skip: skip, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final rig = await scene(tester, night: false, size: const Size(360, 1500));
    await savePng(tester, '$shots/large-text-day.png');
    await rig.close(tester);
  });
}
