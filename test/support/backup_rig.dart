/// Everything the backup screen needs in a widget test: a database, the app
/// state, a clock that stays put, a backups folder in the temp folder, and
/// stand-ins for the phone's Downloads, share sheet and file picker.
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/backup/backup_screen.dart';
import 'package:ojastrack/features/backup/backup_service.dart';
import 'package:ojastrack/state/app_state.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import 'backup_fixtures.dart';

/// The channel share_plus talks to.
const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');

/// The backup screen on a test phone.
class BackupRig {
  BackupRig._(this.app, this.clock, this.dir, this.backup);

  final AppState app;
  final TestClock clock;
  final Directory dir;
  final BackupService backup;

  /// Files handed to "Save to Downloads", and to the share sheet.
  final saved = <MethodCall>[];
  final shared = <MethodCall>[];

  /// What the file picker returns next (null: the person backed out).
  final picker = FakePicker();
  late final FilePickerPlatform _realPicker;

  OjasDatabase get db => app.db;

  /// A phone at 2:15 AM on Wed 23 Dec 2026, everything logged unless
  /// [fill] is false. Without [files] it is the browser, with no folder.
  static Future<BackupRig> open(WidgetTester tester, {bool fill = true, bool files = true}) async {
    late BackupRig rig;
    await tester.runAsync(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = OjasDatabase(NativeDatabase.memory());
      if (fill) await fillEverything(db);
      final app = AppState(db);
      final clock = TestClock(DateTime(2026, 12, 23, 2, 15));
      final dir = Directory.systemTemp.createTempSync('ojas_backup_screen');
      final backup = BackupService(db, clock, folder: files ? Directory('${dir.path}/backups') : null);
      await backup.backups();
      while (!app.loaded) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      rig = BackupRig._(app, clock, dir, backup);
    });
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(backupChannel, (call) async {
      rig.saved.add(call);
      return 'Downloads/OjasTrack/${(call.arguments as Map)['name']}';
    });
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      rig.shared.add(call);
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
    rig._realPicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = rig.picker;
    return rig;
  }

  /// The app around [home] (the backup screen), in the day's look unless
  /// [phase] says otherwise.
  Widget wrap({Widget home = const BackupScreen(), DayPhase? phase}) => ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: BackupScope(
            service: backup,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ojasTheme(ThemePack.livingSky, phase ?? DayPhase.day),
              home: home,
            ),
          ),
        ),
      );

  /// Pumps the screen and lets its sections come in.
  Future<void> show(WidgetTester tester, {DayPhase? phase}) async {
    await tester.pumpWidget(wrap(phase: phase));
    await settle(tester, frames: 12);
  }

  /// Takes the screen down and cleans up after it.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(backupChannel, null);
    messenger.setMockMethodCallHandler(shareChannel, null);
    FilePickerPlatform.instance = _realPicker;
    await tester.runAsync(() async {
      backup.dispose();
      clock.dispose();
      app.dispose(); // closes the database
      await Future<void>.delayed(const Duration(milliseconds: 20));
      dir.deleteSync(recursive: true);
    });
  }
}

/// The background animates for ever, so pump past transitions instead of
/// settling.
Future<void> settle(WidgetTester tester, {int frames = 6}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Waits for work started by a tap: files and the database take real time,
/// so this lets real time pass and pumps, turn about.
Future<void> waitFor(WidgetTester tester, bool Function() test) async {
  for (var i = 0; i < 200 && !test(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(test(), isTrue);
}

/// Whether [finder] finds anything now.
bool shows(Finder finder) => finder.evaluate().isNotEmpty;

/// A file picker that returns [file], and counts how often its copies in
/// the app's cache were cleared.
class FakePicker extends FilePickerPlatform {
  PlatformFile? file;
  int cleared = 0;

  @override
  Future<void> clearTemporaryFiles() async => cleared++;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async =>
      file;
}

/// A picked file that is only bytes, as from a cloud folder.
final class PickedBytes extends PlatformFile {
  PickedBytes(this.bytes, {this.name = 'OjasTrack-backup.zip'});

  final Uint8List bytes;

  @override
  final String name;

  @override
  Uri get uri => Uri.parse('content://com.android.providers.downloads.documents/document/42');

  @override
  XFile get xFile => XFile.fromData(bytes, name: name);

  @override
  int? lengthSync() => bytes.length;

  @override
  Future<int?> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}
