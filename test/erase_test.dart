import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/data/rows.dart';
import 'package:ojastrack/features/profile/profile_settings_screen.dart';

import 'support/backup_rig.dart';
import 'support/capture.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final withBackups in [false, true]) {
    testWidgets('erasing everything ${withBackups ? 'can also delete' : 'keeps'} the backups on the phone',
        (tester) async {
      usePhoneSize(tester);
      final rig = await BackupRig.open(tester);
      await tester.runAsync(() => rig.backup.backUpNow());
      expect(rig.backup.list, hasLength(1));
      await tester.pumpWidget(rig.wrap(home: const ProfileSettingsScreen()));
      await settle(tester);

      // The row shows when the newest backup was made.
      await tester.scrollUntilVisible(find.text('Erase all data'), 300, scrollable: find.byType(Scrollable).first);
      await settle(tester);
      expect(find.text('Backup & export'), findsOneWidget);
      expect(find.text('Wed 23 Dec'), findsOneWidget);

      await tester.tap(find.text('Erase all data'));
      await settle(tester);
      expect(find.textContaining('photos and settings, and what you added or changed in Masters'), findsOneWidget);
      expect(find.text('Also delete the backups on this phone'), findsOneWidget);
      if (withBackups) {
        await tester.tap(find.text('Also delete the backups on this phone'));
        await settle(tester);
      }
      await tester.tap(find.text('Erase'));
      await waitFor(tester, () => rig.app.profile == null);
      await waitFor(tester, () => rig.backup.list.isEmpty == withBackups);
      final files = await tester.runAsync(() => rig.backup.backups());
      expect(files, withBackups ? isEmpty : hasLength(1));
      final rows = RowCodec(rig.db);
      final masters = await tester.runAsync(() async => [
            for (final t in ['foods', 'saved_meal_parts', 'custom_exercises', 'activity_types', 'routines', 'routine_items', 'water_presets'])
              await rows.count(rows.tableNamed(t)!),
          ]);
      expect(masters, everyElement(0), reason: 'what you added or changed in Masters is erased too');

      await rig.close(tester);
    });
  }
}
