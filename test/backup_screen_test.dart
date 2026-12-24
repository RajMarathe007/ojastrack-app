import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show OutputMemoryStream;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/features/backup/backup_codec.dart';
import 'package:ojastrack/features/backup/backup_service.dart';

import 'support/backup_fixtures.dart';
import 'support/backup_rig.dart';
import 'support/capture.dart';

/// A backup made on another phone, three days ago unless [at] says when.
Future<Uint8List> otherPhonesBackup(WidgetTester tester, {DateTime? at}) async {
  late Uint8List bytes;
  await tester.runAsync(() async {
    final other = OjasDatabase(NativeDatabase.memory());
    await fillEverything(other);
    final out = OutputMemoryStream();
    await BackupCodec(other).write(out, now: at ?? DateTime(2026, 12, 20, 9));
    bytes = out.getBytes();
    await other.close();
  });
  return bytes;
}

/// Scrolls the screen until [finder] shows, then lays it out there.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await tester.pump();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('shows the newest backup, and Back up now makes another', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester);
    await tester.runAsync(() => rig.backup.backUpNow());
    await rig.show(tester);

    expect(find.text('LAST BACKUP'), findsOneWidget);
    expect(find.text('Today, 2:15 AM'), findsNWidgets(2), reason: 'the card and the list');
    expect(find.textContaining(RegExp(r'^\d+ KB · \d+ entries · 1 photo$')), findsOneWidget);
    expect(find.textContaining('· Manual'), findsOneWidget);

    rig.clock.at = DateTime(2026, 12, 23, 9, 40);
    await tester.tap(find.text('Back up now'));
    await waitFor(tester, () => rig.backup.list.length == 2 && rig.backup.work == BackupWork.none);
    await settle(tester);
    expect(find.textContaining('Backed up · '), findsOneWidget);
    expect(find.text('Today, 9:40 AM'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await rig.close(tester);
  });

  testWidgets('the weekly switch is kept on this phone and makes the first automatic backup', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester); // the filled phone has it off
    await rig.show(tester);
    expect(find.text('Off. Back up by hand when you like.'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await waitFor(tester, () => rig.backup.list.any((b) => b.kind == BackupKind.auto));
    await settle(tester);
    expect(rig.app.settings.raw[BackupService.keyAuto], 'true');
    expect(find.text('Keeps the last 4 · next on Wed 30 Dec'), findsOneWidget);
    expect(find.textContaining('· Automatic'), findsOneWidget);

    await tester.tap(find.text('Automatic weekly backup'));
    await waitFor(tester, () => rig.app.settings.raw[BackupService.keyAuto] == 'false');
    await settle(tester);
    expect(find.text('Off. Back up by hand when you like.'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('a backup is deleted only after asking', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester);
    await tester.runAsync(() => rig.backup.backUpNow());
    await rig.show(tester);

    await tester.tap(find.textContaining('· Manual'));
    await settle(tester);
    expect(find.text('Wed 23 Dec, 2:15 AM'), findsOneWidget);
    expect(find.text('1 water log'), findsOneWidget, reason: 'the deleted one isn’t counted');
    expect(find.text('1 photo'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Delete this backup?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(rig.backup.list, hasLength(1));

    await tester.tap(find.text('Delete'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await waitFor(tester, () => rig.backup.list.isEmpty);
    await settle(tester);
    expect(find.text('Backup deleted'), findsOneWidget);
    expect(find.text('No backup yet'), findsOneWidget);
    expect(find.text('No backups on this phone yet.'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('restoring from the list asks first, keeps a safety backup and says so', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester);
    await tester.runAsync(() async {
      await rig.backup.backUpNow();
      await WaterRepository(rig.db).add('2026-12-23', 750, DateTime(2026, 12, 23, 10));
    });
    rig.clock.at = DateTime(2026, 12, 23, 10, 30);
    await rig.show(tester);

    await tester.tap(find.textContaining('· Manual'));
    await settle(tester);
    await tester.tap(find.text('Restore'));
    await waitFor(tester, () => shows(find.text('Restore this backup?')));
    await settle(tester);
    expect(find.text('Made Wed 23 Dec, 2:15 AM'), findsOneWidget);
    expect(find.text('1 water log'), findsOneWidget);
    expect(find.textContaining('A safety backup of what’s here now is made first'), findsOneWidget);

    await tester.tap(find.text('Restore'));
    await waitFor(tester, () => shows(find.textContaining('Restored your data from Wed 23 Dec')));
    await settle(tester);
    final water = await tester.runAsync(() => rig.db.select(rig.db.waterLogs).get());
    expect(water, hasLength(2), reason: 'as in the backup: one kept, one deleted');
    expect(find.textContaining('· Before restore'), findsOneWidget);
    expect(find.text('Restore this backup?'), findsNothing);
    await rig.close(tester);
  });

  testWidgets('a backup picked from the phone’s files shows what it holds, then restores', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester, fill: false);
    rig.picker.file = PickedBytes(await otherPhonesBackup(tester));
    await rig.show(tester);
    expect(find.text('No backup yet'), findsOneWidget);

    await tester.tap(find.text('Restore from a file'));
    await waitFor(tester, () => shows(find.text('Restore this backup?')));
    await settle(tester);
    expect(find.text('Made Sun 20 Dec, 9:00 AM'), findsOneWidget);
    for (final chip in [
      '1 activity',
      '1 water log',
      '1 meal',
      '1 workout',
      '1 lesson',
      '1 weigh-in',
      '1 application',
      '9 items in Masters',
      '1 photo',
    ]) {
      expect(find.text(chip), findsOneWidget, reason: chip);
    }

    await tester.tap(find.text('Restore'));
    await waitFor(tester, () => shows(find.textContaining('Restored your data from Sun 20 Dec')));
    await waitFor(tester, () => rig.app.profile?.name == 'Asha');
    expect(rig.picker.cleared, 1, reason: 'the picker’s copy of the file is let go');
    await rig.close(tester);
  });

  testWidgets('a backup from another year says which year before it replaces anything', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester, fill: false);
    rig.picker.file = PickedBytes(await otherPhonesBackup(tester, at: DateTime(2025, 12, 21, 21, 30)));
    await rig.show(tester);

    await tester.tap(find.text('Restore from a file'));
    await waitFor(tester, () => shows(find.text('Restore this backup?')));
    await settle(tester);
    expect(find.text('Made Sun 21 Dec 2025, 9:30 PM'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.text('Restore this backup?'), findsNothing);
    expect(rig.picker.cleared, 1, reason: 'let go of when the restore is called off too');
    await rig.close(tester);
  });

  testWidgets('a damaged backup on the phone says so when opened', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester);
    await tester.runAsync(() async {
      await rig.backup.backUpNow();
      File('${rig.dir.path}/backups/OjasTrack-backup-2026-12-20-0900.zip').writeAsStringSync('not a zip at all');
      await rig.backup.backups();
    });
    await rig.show(tester);

    // Reading it fails before the sheet is up, which must not count as an
    // uncaught error.
    await tester.tap(find.text('Sun 20 Dec, 9:00 AM'));
    await settle(tester);
    expect(find.text('This backup can’t be read. It may be damaged.'), findsOneWidget);
    expect(find.text('Save to Downloads'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('a file that isn’t a backup is turned away before anything changes', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester);
    rig.picker.file = PickedBytes(Uint8List.fromList(utf8.encode('just some notes')), name: 'notes.zip');
    await rig.show(tester);

    await tester.tap(find.text('Restore from a file'));
    await waitFor(tester, () => shows(find.text('This file isn’t an OjasTrack backup.')));
    expect(find.text('Restore this backup?'), findsNothing);
    expect(rig.backup.list, isEmpty, reason: 'no safety backup either');

    // Backing out of the picker does nothing at all.
    rig.picker.file = null;
    await tester.tap(find.text('Restore from a file'));
    await settle(tester);
    expect(find.text('Restore this backup?'), findsNothing);
    await rig.close(tester);
  });

  testWidgets('exports go to Downloads, or to the share sheet', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester);
    await rig.show(tester);

    await scrollTo(tester, find.text('Downloads').first);
    await tester.tap(find.text('Downloads').first);
    await waitFor(tester, () => rig.saved.isNotEmpty && rig.backup.work == BackupWork.none);
    await settle(tester);
    expect((rig.saved.single.arguments as Map)['name'], 'OjasTrack-export-2026-12-23-0215-csv.zip');
    expect(find.text('Saved to Downloads/OjasTrack'), findsOneWidget);

    await scrollTo(tester, find.text('Share').last);
    await tester.tap(find.text('Share').last);
    await waitFor(tester, () => rig.shared.isNotEmpty && rig.backup.work == BackupWork.none);
    expect(rig.shared.single.arguments.toString(), contains('-json.zip'));
    await rig.close(tester);
  });

  testWidgets('in the browser it says backups work in the phone app', (tester) async {
    usePhoneSize(tester);
    final rig = await BackupRig.open(tester, files: false);
    await rig.show(tester);
    expect(find.text('Backups work in the phone app'), findsOneWidget);
    expect(find.text('Back up now'), findsNothing);
    expect(find.text('Restore from a file'), findsNothing);
    await rig.close(tester);
  });

  testWidgets('everything fits with large text on a small phone', (tester) async {
    usePhoneSize(tester, size: const Size(360, 740));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final rig = await BackupRig.open(tester);
    await tester.runAsync(() async {
      for (final kind in BackupKind.values) {
        await rig.backup.backUpNow(kind: kind);
      }
    });
    rig.clock.at = DateTime(2026, 12, 31, 8);
    await rig.show(tester);
    expect(find.textContaining('It’s been 8 days'), findsOneWidget);

    await scrollTo(tester, find.textContaining('· Before restore'));
    await tester.tap(find.textContaining('· Before restore'));
    await settle(tester);
    expect(find.text('Save to Downloads'), findsOneWidget);
    await tester.tapAt(const Offset(180, 30)); // above the sheet: closes it
    await settle(tester);
    await scrollTo(tester, find.textContaining('the app’s own folder doesn’t'));
    expect(tester.takeException(), isNull);
    await rig.close(tester);
  });
}
