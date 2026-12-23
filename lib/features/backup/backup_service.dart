import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart' show InputFileStream, InputMemoryStream, InputStream, OutputFileStream;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../data/photo_store.dart';
import '../../domain/schedule_types.dart';
import 'backup_codec.dart';
import 'export.dart';

/// The Android side that copies a file into Downloads/OjasTrack
/// (BackupChannel.kt).
const backupChannel = MethodChannel('com.ojastrack.app/backups');

/// Where saved backups and exports go, as people see it on the phone.
const downloadsFolder = 'Downloads/OjasTrack';

const _zipMime = 'application/zip';

/// Where the phone app keeps its backups: a backups folder in the app's own
/// storage. Null in the browser, which has no files.
Future<Directory?> appBackupFolder() async {
  if (kIsWeb) return null;
  try {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/backups');
  } on Object catch (e) {
    debugPrint('No folder for backups: $e');
    return null;
  }
}

/// How a backup came to be.
enum BackupKind {
  manual('Manual', ''),
  auto('Automatic', '-auto'),
  beforeRestore('Before restore', '-before-restore');

  const BackupKind(this.label, this.suffix);

  final String label;

  /// Ends its file name, before any number and ".zip".
  final String suffix;
}

/// What the service is busy with, so the screen can show it.
enum BackupWork { none, backingUp, restoring, exporting, saving }

/// A backup file on this phone.
class BackupInfo {
  const BackupInfo({required this.file, required this.kind, required this.at, required this.size, this.summary});

  final File file;
  final BackupKind kind;

  /// When it was made, to the minute (from its name).
  final DateTime at;

  /// Its size in bytes.
  final int size;

  /// What it holds, once its manifest has been read.
  final BackupSummary? summary;

  String get path => file.path;

  /// The file name, such as "OjasTrack-backup-2026-12-23-0215.zip".
  String get name => _baseName(file.path);

  BackupInfo withSummary(BackupSummary? s) => BackupInfo(file: file, kind: kind, at: at, size: size, summary: s);
}

String _baseName(String path) => path.split(RegExp(r'[/\\]')).last;

/// Where exports are written for a moment before they are handed over.
Directory _exportsIn(Directory backups) => Directory('${backups.path}/exports');

String _two(int n) => n.toString().padLeft(2, '0');

/// Makes, lists, restores, shares and saves backups, and exports your data.
///
/// Backups are zip files (see [BackupCodec]) in a folder of the app's own,
/// which Android removes with the app: [saveToDownloads] keeps a copy that
/// survives. Once a week, when [keyAuto] is on, [maybeAutoBackup] makes one
/// by itself and keeps the newest [keepAuto] of those. Work runs one piece at
/// a time, so an automatic backup never overlaps a restore.
class BackupService extends ChangeNotifier {
  /// [folder] is where backups live (the app passes [appBackupFolder]; null
  /// means there are no files here, as in the browser).
  BackupService(this.db, this.clock, {required FutureOr<Directory?> folder, this.channel = backupChannel}) {
    _ready = _open(folder);
  }

  final OjasDatabase db;
  final OjasClock clock;
  final MethodChannel channel;

  /// Setting: make a backup by itself every week (on unless turned off).
  /// It starts with backup_, so it stays with this phone.
  static const keyAuto = 'backup_auto';

  /// Automatic backups kept; older ones are deleted. Manual and
  /// before-restore backups stay until you delete them.
  static const keepAuto = 4;

  /// How old the newest automatic backup may get before the next one.
  static const autoEvery = Duration(days: 7);

  static final _names = RegExp(r'^OjasTrack-backup-(\d{4})-(\d{2})-(\d{2})-(\d{2})(\d{2})(-auto|-before-restore)?(-\d+)?\.zip$');

  /// Runs after a successful restore, before the screen hears about it; the
  /// place to reset sync, for one.
  Future<void> Function()? afterRestore;

  /// Runs the restore itself and [afterRestore] with sync on hold, so no
  /// sync run writes into the data while it is replaced. app.dart sets it.
  Future<T> Function<T>(Future<T> Function() task) holdSync = _runNow;

  /// Wraps the share sheet, which takes the app away for a while, so app
  /// lock counts that trip as the app's own screen. app.dart sets it.
  Future<T> Function<T>(Future<T> flow) suspend = _passThrough;

  late final Future<void> _ready;
  Directory? _folder;
  bool _loaded = false;
  bool _disposed = false;
  List<BackupInfo> _list = const [];

  /// What each backup holds, by file name, once read.
  final _summaries = <String, BackupSummary>{};
  BackupWork _work = BackupWork.none;
  ExportFormat? _exporting;
  Future<void> _queue = Future.value();
  Timer? _autoTimer;
  AppLifecycleListener? _lifecycle;

  /// Whether the folder has been looked at.
  bool get loaded => _loaded;

  /// Whether this device keeps backup files (not in the browser).
  bool get supported => _folder != null;

  /// Backups on this phone, newest first.
  List<BackupInfo> get list => _list;

  /// The newest backup, with what it holds when that could be read.
  BackupInfo? get latest => _list.firstOrNull;

  /// What is running now, for the screen to show.
  BackupWork get work => _work;

  /// The export being written, while [work] is [BackupWork.exporting].
  ExportFormat? get exporting => _work == BackupWork.exporting ? _exporting : null;

  /// "OjasTrack-backup-2026-12-23-0215.zip", with "-auto" or
  /// "-before-restore" for those kinds, and "-2" when that minute already has
  /// one of the kind.
  static String fileName(DateTime at, BackupKind kind, [int n = 1]) =>
      'OjasTrack-backup-${dateKey(at)}-${_two(at.hour)}${_two(at.minute)}${kind.suffix}${n > 1 ? '-$n' : ''}.zip';

  Future<void> _open(FutureOr<Directory?> folder) async {
    try {
      final dir = await folder;
      if (dir != null) {
        dir.createSync(recursive: true);
        // Left by a backup that was cut short (the app closed mid-way).
        for (final f in dir.listSync().whereType<File>()) {
          if (_baseName(f.path).startsWith('.tmp-')) f.deleteSync();
        }
        // An export cut short the same way: a full copy of your data.
        final exports = _exportsIn(dir);
        if (exports.existsSync()) exports.deleteSync(recursive: true);
      }
      _folder = dir;
    } on Object catch (e) {
      debugPrint('Backups unavailable: $e');
      _folder = null;
    }
    _loaded = true;
    _refresh();
  }

  /// Makes the weekly automatic backup when one is due: [delay] after the
  /// app opens and after each return to it, so it never slows the first
  /// screen. Call once, from the app.
  void start({Duration delay = const Duration(seconds: 5)}) {
    if (_lifecycle != null || _disposed) return;
    _lifecycle = AppLifecycleListener(onResume: () => _autoSoon(delay));
    _autoSoon(delay);
  }

  void _autoSoon(Duration delay) {
    _autoTimer?.cancel();
    _autoTimer = Timer(delay, () async {
      try {
        await maybeAutoBackup(clock.now);
      } on Object catch (e) {
        debugPrint('Automatic backup failed: $e');
      }
    });
  }

  /// Runs [task] after whatever is running now.
  Future<T> _serial<T>(Future<T> Function() task) {
    final run = _queue.then((_) => task());
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Shows [work] on screen while [task] runs.
  Future<T> _busyWith<T>(BackupWork work, Future<T> Function() task) async {
    _setWork(work);
    try {
      return await task();
    } finally {
      _setWork(BackupWork.none);
    }
  }

  void _setWork(BackupWork w) {
    _work = w;
    if (!_disposed) notifyListeners();
  }

  Directory _needFolder() =>
      _folder ?? (throw const BackupException('Backups work in the phone app, where there’s room for files.'));

  /// Reads the folder again: backups newest first, the newest one's summary
  /// read from its manifest for the screen.
  void _refresh() {
    final folder = _folder;
    if (folder == null) {
      if (!_disposed) notifyListeners();
      return;
    }
    final found = <(BackupInfo, int, DateTime)>[];
    try {
      for (final f in folder.listSync().whereType<File>()) {
        final m = _names.firstMatch(_baseName(f.path));
        if (m == null) continue;
        final stat = f.statSync();
        final kind = switch (m[6]) {
          '-auto' => BackupKind.auto,
          '-before-restore' => BackupKind.beforeRestore,
          _ => BackupKind.manual,
        };
        final at = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!));
        final n = m[7] == null ? 1 : int.parse(m[7]!.substring(1));
        final info = BackupInfo(file: f, kind: kind, at: at, size: stat.size, summary: _summaries[_baseName(f.path)]);
        found.add((info, n, stat.modified));
      }
    } on FileSystemException catch (e) {
      debugPrint('Could not read the backups folder: $e');
    }
    // Newest first; within a minute, the later number, then the one written last.
    found.sort((a, b) {
      final byTime = b.$1.at.compareTo(a.$1.at);
      if (byTime != 0) return byTime;
      final byNumber = b.$2.compareTo(a.$2);
      return byNumber != 0 ? byNumber : b.$3.compareTo(a.$3);
    });
    var list = [for (final (b, _, _) in found) b];
    _summaries.removeWhere((name, _) => !list.any((b) => b.name == name));
    final newest = list.firstOrNull;
    if (newest != null && newest.summary == null) {
      try {
        final s = _peekFile(newest.file);
        _summaries[newest.name] = s;
        list = [newest.withSummary(s), ...list.skip(1)];
      } on Object catch (e) {
        debugPrint('Could not read ${newest.name}: $e');
      }
    }
    _list = List.unmodifiable(list);
    if (!_disposed) notifyListeners();
  }

  BackupSummary _peekFile(File file) {
    final input = InputFileStream(file.path);
    try {
      return BackupCodec(db).peek(input);
    } finally {
      input.closeSync();
    }
  }

  /// The backups on this phone, newest first, read from the folder again.
  Future<List<BackupInfo>> backups() async {
    await _ready;
    _refresh();
    return _list;
  }

  /// Backs up everything now and returns the new backup.
  Future<BackupInfo> backUpNow({BackupKind kind = BackupKind.manual}) async {
    await _ready;
    _needFolder();
    return _serial(() => _busyWith(BackupWork.backingUp, () => _backUp(kind, clock.now)));
  }

  /// Makes the weekly automatic backup when it is due: automatic backups are
  /// on ([keyAuto]), there is a profile to keep, and the newest automatic
  /// backup is [autoEvery] old or there is none. Then only the newest
  /// [keepAuto] automatic backups stay. Returns the new backup, or null.
  Future<BackupInfo?> maybeAutoBackup(DateTime now) async {
    await _ready;
    if (_folder == null || _disposed) return null;
    return _serial(() async {
      if (!await _autoOn() || !await _hasProfile()) return null;
      _refresh();
      // One dated later than now (the clock was off) doesn't hold the next back.
      final newest = _list.where((b) => b.kind == BackupKind.auto && !b.at.isAfter(now)).firstOrNull;
      if (newest != null && now.difference(newest.at) < autoEvery) return null;
      final made = await _busyWith(BackupWork.backingUp, () => _backUp(BackupKind.auto, now));
      // Those dated later stay out of the count too, or they would push out
      // the one just made, every week.
      final autos = [for (final b in _list) if (b.kind == BackupKind.auto && !b.at.isAfter(now)) b];
      for (final old in autos.skip(keepAuto)) {
        _delete(old);
      }
      _refresh();
      return made;
    });
  }

  Future<bool> _autoOn() async {
    final row = await (db.select(db.appSettings)..where((s) => s.key.equals(keyAuto))).getSingleOrNull();
    return row == null || row.value == 'true';
  }

  Future<bool> _hasProfile() async =>
      await (db.select(db.profiles)
            ..where((p) => p.deletedAt.isNull())
            ..limit(1))
          .getSingleOrNull() !=
      null;

  /// Writes a backup to a temporary name first, so a backup cut short never
  /// shows up as one.
  Future<BackupInfo> _backUp(BackupKind kind, DateTime at) async {
    final folder = _needFolder();
    var n = 1;
    var name = fileName(at, kind);
    while (File('${folder.path}/$name').existsSync()) {
      name = fileName(at, kind, ++n);
    }
    final temp = File('${folder.path}/.tmp-$name');
    final out = OutputFileStream(temp.path);
    try {
      final summary = await BackupCodec(db).write(out, now: at);
      await out.close();
      temp.renameSync('${folder.path}/$name');
      _summaries[name] = summary;
      _refresh();
      return _list.firstWhere((b) => b.name == name);
    } on Object catch (e) {
      await out.close();
      if (temp.existsSync()) temp.deleteSync();
      if (e is FileSystemException) {
        throw const BackupException('Couldn’t save the backup. Check that the phone has some free space.');
      }
      rethrow;
    }
  }

  /// Opens a backup from [file] or [bytes] (exactly one) and hands it to [use].
  Future<T> _read<T>(File? file, Uint8List? bytes, Future<T> Function(BackupCodec codec, InputStream input) use) async {
    assert((file == null) != (bytes == null), 'Give a file or bytes');
    final InputStream input;
    try {
      input = file != null ? InputFileStream(file.path) : InputMemoryStream(bytes!);
    } on FileSystemException {
      throw const BackupException('Couldn’t open that file.');
    }
    try {
      return await use(BackupCodec(db), input);
    } on FileSystemException {
      throw const BackupException('Couldn’t open that file.');
    } finally {
      input.closeSync();
    }
  }

  /// Checks the backup in [file] or [bytes] (exactly one) and says what it
  /// holds, for the confirmation sheet. Throws [BackupException] when it
  /// can't be restored.
  Future<BackupSummary> peek({File? file, Uint8List? bytes}) async {
    final known = file == null ? null : _list.where((b) => b.path == file.path).firstOrNull?.summary;
    if (known != null) return known;
    return _read(file, bytes, (codec, input) async => codec.peek(input));
  }

  /// Replaces everything on this phone with the backup in [file] or [bytes]
  /// (exactly one), after a "Before restore" backup of what is here now.
  /// All or nothing: a backup that can't be restored changes nothing (and
  /// its safety backup is removed again). Settings that belong to this phone
  /// stay. The app's screens reload by themselves from the database.
  Future<BackupSummary> restore({File? file, Uint8List? bytes}) async {
    await _ready;
    _needFolder();
    return _serial(() => _busyWith(BackupWork.restoring, () async {
          // Check it first, so a file that isn't a backup costs nothing.
          await _read(file, bytes, (codec, input) async => codec.peek(input));
          final BackupInfo safety;
          try {
            safety = await _backUp(BackupKind.beforeRestore, clock.now);
          } on BackupException {
            throw const BackupException(
              'There’s no room for a safety backup, so nothing was restored. Free up some space and try again.',
            );
          }
          final summary = await holdSync(() async {
            BackupSummary? restored;
            try {
              await _read(file, bytes, (codec, input) async => restored = await codec.restore(input));
            } on Object {
              // Nothing changed, so the safety backup isn't needed. Once the
              // restore went through it stays, even if closing the file failed.
              if (restored == null) {
                _delete(safety);
                _refresh();
                rethrow;
              }
            }
            PhotoStore.clearCache();
            try {
              await afterRestore?.call();
            } on Object catch (e) {
              debugPrint('After restore: $e');
            }
            return restored!;
          });
          _refresh();
          return summary;
        }));
  }

  /// Completes once the backup work started so far is done.
  Future<void> get idle => _queue;

  /// Deletes every backup on this phone, after one being written now is
  /// done, so none is left behind (Erase all data).
  Future<void> deleteAll() async {
    await _ready;
    _autoTimer?.cancel();
    return _serial(() async {
      _refresh();
      for (final b in _list) {
        _delete(b);
      }
      _refresh();
    });
  }

  /// Deletes [backup] from this phone.
  Future<void> delete(BackupInfo backup) async {
    await _ready;
    return _serial(() async {
      _delete(backup);
      _refresh();
    });
  }

  void _delete(BackupInfo backup) {
    try {
      if (backup.file.existsSync()) backup.file.deleteSync();
    } on FileSystemException catch (e) {
      debugPrint('Could not delete ${backup.name}: $e');
    }
    _summaries.remove(backup.name);
  }

  /// Opens the share sheet with [backup], to send it to Drive, email or
  /// another phone.
  Future<void> share(BackupInfo backup) =>
      _share(backup.file, 'OjasTrack backup, ${fmtBackupDate(backup.at, now: clock.now)}');

  /// Copies [backup] into Downloads/OjasTrack, where it stays even if the
  /// app is uninstalled. Returns where it went ([downloadsFolder]); on phones
  /// that can't (Android 9 and older) the share sheet opens instead and this
  /// returns null.
  Future<String?> saveToDownloads(BackupInfo backup) async {
    await _ready;
    return _serial(() => _busyWith(
          BackupWork.saving,
          () => _saveOrShare(backup.file, 'OjasTrack backup, ${fmtBackupDate(backup.at, now: clock.now)}'),
        ));
  }

  Future<String?> _saveOrShare(File file, String title) async {
    try {
      final shown = await channel.invokeMethod<String>(
        'saveToDownloads',
        {'path': file.path, 'name': _baseName(file.path), 'mime': _zipMime},
      );
      return shown == null || !shown.contains('/') ? downloadsFolder : shown.substring(0, shown.lastIndexOf('/'));
    } on PlatformException catch (e) {
      if (e.code != 'unsupported') rethrow;
    } on MissingPluginException {
      // No Downloads channel on this device: the share sheet can save it.
    }
    await _share(file, title);
    return null;
  }

  Future<void> _share(File file, String title) async {
    await suspend(SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: _zipMime)],
      title: title,
      subject: title,
    )));
  }

  /// Writes an export in [format] and saves it to Downloads/OjasTrack (or
  /// shares it, as [saveToDownloads] does). Returns where it went.
  Future<String?> exportToDownloads(ExportFormat format) =>
      _withExport(format, (file) => _saveOrShare(file, 'OjasTrack data, ${format.label}'));

  /// Writes an export in [format] and opens the share sheet with it.
  Future<void> exportAndShare(ExportFormat format) =>
      _withExport(format, (file) => _share(file, 'OjasTrack data, ${format.label}'));

  /// Writes an export to a folder of its own, hands it to [use], then
  /// deletes it (saving and sharing take their own copy), so no stray copy
  /// of your data is left behind.
  Future<T> _withExport<T>(ExportFormat format, Future<T> Function(File file) use) async {
    await _ready;
    final folder = _exportsIn(_needFolder());
    return _serial(() => _busyWith(BackupWork.exporting, () async {
          _exporting = format;
          if (folder.existsSync()) folder.deleteSync(recursive: true);
          folder.createSync(recursive: true);
          final now = clock.now;
          final file = File(
            '${folder.path}/OjasTrack-export-${dateKey(now)}-${_two(now.hour)}${_two(now.minute)}-${format.suffix}.zip',
          );
          final out = OutputFileStream(file.path);
          try {
            final counts = await DataExporter(db).write(format, out, now: now);
            await out.close();
            if (counts.isEmpty) throw const BackupException('There’s nothing to export yet.');
            return await use(file);
          } finally {
            await out.close();
            if (folder.existsSync()) folder.deleteSync(recursive: true);
          }
        }));
  }

  @override
  void dispose() {
    _disposed = true;
    _autoTimer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}

/// "Wed 23 Dec, 2:15 AM", for share subjects and lists; with the year
/// ("Tue 23 Dec 2025, 2:15 AM") when it isn't [now]'s, so an old backup
/// never passes for a recent one.
String fmtBackupDate(DateTime at, {DateTime? now}) =>
    '${fmtBackupDay(at, now: now)}, ${fmtTime(at)}';

/// "Wed 23 Dec", with the year when it isn't [now]'s.
String fmtBackupDay(DateTime at, {DateTime? now}) =>
    now == null || at.year == now.year ? fmtShortDate(at) : '${fmtShortDate(at)} ${at.year}';

/// Gives the screens below it the backup service.
class BackupScope extends InheritedNotifier<BackupService> {
  const BackupScope({super.key, required BackupService service, required super.child}) : super(notifier: service);

  /// Read without rebuilding on changes.
  static BackupService of(BuildContext context) => maybeOf(context)!;

  static BackupService? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BackupScope>()?.notifier;

  /// Read and rebuild whenever the backups or the work in progress change.
  static BackupService watch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BackupScope>()!.notifier!;
}

/// With no app lock to tell, a flow just runs.
Future<T> _passThrough<T>(Future<T> flow) => flow;

Future<T> _runNow<T>(Future<T> Function() task) => task();
