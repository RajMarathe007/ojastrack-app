import '../lock/lock_service.dart';
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../train/train_widgets.dart' show InfoChip;
import 'backup_codec.dart';
import 'backup_service.dart';
import 'export.dart';

/// "4.2 MB", "820 KB".
String fmtBytes(int bytes) {
  const mb = 1024 * 1024;
  if (bytes < 1024) return '$bytes B';
  if (bytes < mb) return '${(bytes / 1024).round()} KB';
  return '${(bytes / mb).toStringAsFixed(bytes < 10 * mb ? 1 : 0)} MB';
}

/// "Today, 2:15 AM", "Yesterday, 9:30 PM" or "Mon 21 Dec, 9:30 PM".
String _when(DateTime at, DateTime now) {
  final days = (dayOf(now).difference(dayOf(at)).inHours / 24).round();
  final day = switch (days) {
    0 => 'Today',
    1 => 'Yesterday',
    _ => at.year == now.year ? fmtShortDate(at) : '${fmtShortDate(at)} ${at.year}',
  };
  return '$day, ${fmtTime(at)}';
}

/// Icon and color for each kind of backup.
(IconData, Color) _kindLook(BackupKind kind) => switch (kind) {
      BackupKind.manual => (Icons.backup_rounded, KColors.focus),
      BackupKind.auto => (Icons.event_repeat_rounded, KColors.routine),
      BackupKind.beforeRestore => (Icons.history_rounded, KColors.protein),
    };

/// The kinds of entry a backup's contents name, with their look. Masters
/// counts the items in all its lists together.
const _areas = [
  (['activities'], 'activity', 'activities', Icons.event_available_rounded, KColors.routine),
  (['water_logs'], 'water log', 'water logs', Icons.water_drop_rounded, KColors.water),
  (['meal_logs'], 'meal', 'meals', Icons.restaurant_rounded, KColors.protein),
  (['workout_sessions'], 'workout', 'workouts', Icons.fitness_center_rounded, KColors.workout),
  (['prep_lessons'], 'lesson', 'lessons', Icons.school_rounded, KColors.study),
  (['body_logs'], 'weigh-in', 'weigh-ins', Icons.monitor_weight_rounded, KColors.progress),
  (['job_applications'], 'application', 'applications', Icons.work_rounded, KColors.focus),
  (_mastersTables, 'item in Masters', 'items in Masters', Icons.list_alt_rounded, KColors.success),
];

/// The lists in Masters: foods, my meals, exercises, workout plans, activity
/// types, routines and water sizes, with your changes to built-in ones.
const _mastersTables = [
  'foods',
  'saved_meals',
  'custom_exercises',
  'workout_plans',
  'activity_types',
  'routines',
  'water_presets',
];

String _plural(int n, String one, String many) => '${fmtInt(n)} ${n == 1 ? one : many}';

/// "4.2 MB · 1,240 entries · 18 photos".
String _sizeLine(int size, BackupSummary? s) => [
      fmtBytes(size),
      if (s != null) _plural(s.entries, 'entry', 'entries'),
      if (s != null && s.photos > 0) _plural(s.photos, 'photo', 'photos'),
    ].join(' · ');

/// Backups, restore and export, from Settings › Data: everything needed to
/// keep your data safe and take it with you.
class BackupScreen extends StatelessWidget {
  const BackupScreen({super.key});

  static Route<void> route() => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const BackupScreen(),
        transitionsBuilder: (_, anim, _, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved),
              child: child,
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final backup = BackupScope.watch(context);
    final clock = ClockScope.of(context);
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    final header = Row(
      children: [
        Semantics(
          label: 'Back',
          button: true,
          excludeSemantics: true,
          child: GlassCard(
            radius: 22,
            padding: const EdgeInsets.all(11),
            onTap: () => Navigator.pop(context),
            child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 22),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            'Backup & export',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        // "Today" and "next on" move on with the clock.
        child: ValueListenableBuilder(
          valueListenable: clock.minutes,
          builder: (context, _, _) {
            final now = clock.now;
            final sections = <Widget>[
              header,
              if (!backup.loaded)
                const SizedBox(height: 160)
              else if (!backup.supported)
                const _PhoneOnlyCard()
              else ...[
                _LastBackupCard(now: now),
                _AutoCard(now: now),
                _OnThisPhone(now: now),
                const _ExportGroup(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    'Backups stay on this phone unless you share or save them. Downloads/OjasTrack '
                    'survives uninstalling the app; the app’s own folder doesn’t.',
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                  ),
                ),
              ],
            ];
            return ListView(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 32),
              children: [
                for (final (i, w) in sections.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: StaggeredEntrance(index: i, child: w),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The newest backup and the button to make one now.
class _LastBackupCard extends StatelessWidget {
  const _LastBackupCard({required this.now});

  final DateTime now;

  Future<void> _backUp(BuildContext context) async {
    HapticFeedback.mediumImpact();
    final made = await _attempt(context, 'Couldn’t back up. Try again.', BackupScope.of(context).backUpNow);
    if (made != null && context.mounted) {
      showKSnack(context, 'Backed up · ${_sizeLine(made.size, made.summary)}', icon: Icons.verified_user_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final backup = BackupScope.watch(context);
    final k = context.k;
    final last = backup.latest;
    final busy = backup.work == BackupWork.backingUp;
    final age = last == null ? null : now.difference(last.at);
    final fresh = age != null && age < BackupService.autoEvery;
    final color = fresh ? KColors.success : KColors.protein;
    final note = switch (age) {
      null => 'Keep a copy of everything you log, photos included, in one file.',
      final Duration a when !fresh => 'It’s been ${a.inDays} days. Back up to keep your latest entries safe.',
      _ => null,
    };
    return GlassCard(
      tint: color,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  IconBubble(
                    icon: fresh ? Icons.verified_user_rounded : Icons.shield_outlined,
                    color: color,
                    size: 52,
                  ),
                  if (busy) Positioned(right: -3, top: -3, child: PulsingDot(color: color, size: 10)),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'LAST BACKUP',
                      style: context.text.labelMedium?.copyWith(
                        color: k.inkMuted,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      child: Text(
                        last == null ? 'No backup yet' : _when(last.at, now),
                        key: ValueKey(last?.name),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (last != null)
                      Text(
                        _sizeLine(last.size, last.summary),
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 12),
            Text(note, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ],
          const SizedBox(height: 16),
          _WideButton(
            label: busy ? 'Backing up…' : 'Back up now',
            icon: Icons.backup_rounded,
            color: KColors.focus,
            busy: busy,
            onTap: backup.work == BackupWork.none ? () => _backUp(context) : null,
          ),
        ],
      ),
    );
  }
}

/// The weekly automatic backup switch.
class _AutoCard extends StatelessWidget {
  const _AutoCard({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.watch(context);
    final backup = BackupScope.watch(context);
    final on = app.settings.flag(BackupService.keyAuto, fallback: true);
    // As the service counts: one dated later than now (the clock was off)
    // doesn't hold the next back.
    final newest = backup.list.where((b) => b.kind == BackupKind.auto && !b.at.isAfter(now)).firstOrNull;
    final next = newest?.at.add(BackupService.autoEvery);
    const keeps = 'Keeps the last ${BackupService.keepAuto}';
    final subtitle = !on
        ? 'Off. Back up by hand when you like.'
        : next != null && next.isAfter(now)
            ? '$keeps · next on ${fmtShortDate(next)}'
            : keeps;

    Future<void> set(bool v) async {
      HapticFeedback.selectionClick();
      await app.setSetting(BackupService.keyAuto, v);
      // Just turned on: make this week's backup now if there is none.
      if (v && context.mounted) {
        final clock = ClockScope.of(context);
        unawaited(_attempt(context, null, () => backup.maybeAutoBackup(clock.now)));
      }
    }

    return _Group(null, [
      MergeSemantics(
        child: InkWell(
          onTap: () => set(!on),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                const IconBubble(icon: Icons.event_repeat_rounded, color: KColors.routine, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Automatic weekly backup', style: context.text.titleSmall),
                      Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                    ],
                  ),
                ),
                Switch(value: on, activeThumbColor: KColors.routine, onChanged: set),
              ],
            ),
          ),
        ),
      ),
    ]);
  }
}

/// The backups on this phone, and restoring from a file.
class _OnThisPhone extends StatefulWidget {
  const _OnThisPhone({required this.now});

  final DateTime now;

  @override
  State<_OnThisPhone> createState() => _OnThisPhoneState();
}

class _OnThisPhoneState extends State<_OnThisPhone> {
  static const _shown = 5;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final backup = BackupScope.watch(context);
    final list = backup.list;
    final idle = backup.work == BackupWork.none;
    final rows = _all ? list : list.take(_shown);
    // This group stays on screen, so sheets opened from it report back here.
    return _Group('On this phone', [
      if (list.isEmpty) const _Note('No backups on this phone yet.'),
      for (final b in rows)
        _ActionRow(
          icon: _kindLook(b.kind).$1,
          color: _kindLook(b.kind).$2,
          title: _when(b.at, widget.now),
          subtitle: '${fmtBytes(b.size)} · ${b.kind.label}',
          trailing: Icons.more_horiz_rounded,
          onTap: idle ? () => _showBackupSheet(context, b) : null,
        ),
      if (!_all && list.length > _shown)
        _LinkRow(
          label: 'Show all ${list.length}',
          icon: Icons.expand_more_rounded,
          onTap: () => setState(() => _all = true),
        ),
      Divider(height: 1, indent: 14, endIndent: 14, color: context.k.track),
      _ActionRow(
        icon: Icons.drive_folder_upload_rounded,
        color: KColors.study,
        title: 'Restore from a file',
        subtitle: 'A backup you saved or were sent (.zip)',
        onTap: idle ? () => restoreFromFile(context) : null,
      ),
    ]);
  }
}

/// Spreadsheets and JSON, each to Downloads or the share sheet.
class _ExportGroup extends StatelessWidget {
  const _ExportGroup();

  static const _kinds = [
    (ExportFormat.csv, Icons.table_chart_rounded, KColors.success, 'One sheet per kind of entry, for Excel or Google Sheets'),
    (ExportFormat.json, Icons.data_object_rounded, KColors.focus, 'Every entry as data, for your own tools'),
  ];

  @override
  Widget build(BuildContext context) {
    final backup = BackupScope.watch(context);
    final idle = backup.work == BackupWork.none;
    return _Group('Export', [
      for (final (format, icon, color, about) in _kinds)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBubble(icon: icon, color: color, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(format.label, style: context.text.titleSmall),
                    Text(about, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                    const SizedBox(height: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: backup.exporting == format
                          ? _Working(label: 'Preparing…', color: color)
                          : Wrap(
                              key: const ValueKey('actions'),
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _Pill(
                                  label: 'Downloads',
                                  icon: Icons.download_rounded,
                                  color: color,
                                  onTap: idle ? () => _export(context, format, save: true) : null,
                                ),
                                _Pill(
                                  label: 'Share',
                                  icon: Icons.ios_share_rounded,
                                  color: color,
                                  onTap: idle ? () => _export(context, format, save: false) : null,
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      const _Note('Exports leave out photos and settings. To move to a new phone, use a backup.'),
    ]);
  }
}

/// Shown in the browser, which keeps no files.
class _PhoneOnlyCard extends StatelessWidget {
  const _PhoneOnlyCard();

  @override
  Widget build(BuildContext context) => GlassCard(
        tint: KColors.focus,
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const IconBubble(icon: Icons.phone_android_rounded, color: KColors.focus, size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Backups work in the phone app',
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This preview keeps its data in the browser, with no room for files. '
                    'On your phone, this is where you back up, restore and export.',
                    style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// What a backup holds, as chips: the main kinds of entry and its photos.
class _InsideChips extends StatelessWidget {
  const _InsideChips({required this.summary});

  final BackupSummary summary;

  @override
  Widget build(BuildContext context) {
    int count(List<String> tables) => tables.fold(0, (n, t) => n + summary.count(t));
    final chips = [
      for (final (tables, one, many, icon, color) in _areas)
        if (count(tables) > 0) InfoChip(_plural(count(tables), one, many), icon: icon, color: color),
      if (summary.photos > 0)
        InfoChip(_plural(summary.photos, 'photo', 'photos'), icon: Icons.photo_library_rounded, color: KColors.progress),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (chips.isNotEmpty) ...[
          Wrap(spacing: 6, runSpacing: 6, children: chips),
          const SizedBox(height: 8),
        ],
        Text(
          '${_plural(summary.entries, 'entry', 'entries')} in all, with your profile and settings.',
          style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
        ),
      ],
    );
  }
}

// ---- Actions ----

/// Runs [task]; a [BackupException] shows its message as a snack, anything
/// else shows [fallback] (nothing when null). Returns null when it failed.
Future<T?> _attempt<T>(BuildContext context, String? fallback, Future<T> Function() task) async {
  try {
    return await task();
  } on BackupException catch (e) {
    if (context.mounted) showKSnack(context, e.message, icon: Icons.error_outline_rounded);
  } on Object catch (e) {
    debugPrint('Backup: $e');
    if (fallback != null && context.mounted) showKSnack(context, fallback, icon: Icons.error_outline_rounded);
  }
  return null;
}

Future<void> _export(BuildContext context, ExportFormat format, {required bool save}) async {
  HapticFeedback.selectionClick();
  final backup = BackupScope.of(context);
  if (save) {
    final where = await _attempt(context, 'Couldn’t save the export. Try Share instead.', () => backup.exportToDownloads(format));
    if (where != null && context.mounted) showKSnack(context, 'Saved to $where', icon: Icons.download_done_rounded);
  } else {
    await _attempt(context, 'Couldn’t open the share sheet.', () => backup.exportAndShare(format));
  }
}

/// Lets you pick a backup file, then restores it after asking. [context]
/// should stay on screen until it is done, to show how it went.
Future<void> restoreFromFile(BuildContext context) async {
  final File? file;
  final Uint8List? bytes;
  try {
    final picked = await LockScope.suspendWhile(context, FilePicker.pickFile(dialogTitle: 'Pick an OjasTrack backup'));
    if (picked == null) return;
    final path = picked.path;
    file = path == null ? null : File(path);
    bytes = file == null ? await picked.readAsBytes() : null;
  } on Object catch (e) {
    debugPrint('File picker: $e');
    await _forgetPicked();
    if (context.mounted) showKSnack(context, 'Couldn’t open your files', icon: Icons.error_outline_rounded);
    return;
  }
  try {
    if (context.mounted) await showRestoreSheet(context, file: file, bytes: bytes);
  } finally {
    // The sheet can't close while a restore runs, so the file is done with.
    await _forgetPicked();
  }
}

/// Deletes the copy of a picked file that the picker keeps in the app's
/// cache: a whole backup, photos and all, that would otherwise linger.
Future<void> _forgetPicked() async {
  try {
    await FilePicker.clearTemporaryFiles();
  } on Object catch (e) {
    debugPrint('File picker: $e');
  }
}

/// Checks the backup in [file] or [bytes] (exactly one) and, when it can be
/// restored, shows what it holds and asks before it replaces everything on
/// this phone. [context] shows how it went.
Future<void> showRestoreSheet(BuildContext context, {File? file, Uint8List? bytes}) async {
  final backup = BackupScope.of(context);
  final summary = await _attempt(context, 'Couldn’t read that file.', () => backup.peek(file: file, bytes: bytes));
  if (summary == null || !context.mounted) return;
  final restored = await showGlassSheet<bool>(
    context,
    // Not dragged away while a restore runs (its PopScope covers the rest).
    drag: false,
    builder: (_) => _RestoreSheet(summary: summary, file: file, bytes: bytes),
  );
  if (restored == true && context.mounted) {
    final from = fmtBackupDay(summary.createdAt, now: ClockScope.of(context).now);
    showKSnack(
      context,
      'Restored your data from $from. What was here before is in a safety backup.',
      icon: Icons.check_circle_rounded,
    );
  }
}

class _RestoreSheet extends StatefulWidget {
  const _RestoreSheet({required this.summary, this.file, this.bytes});

  final BackupSummary summary;
  final File? file;
  final Uint8List? bytes;

  @override
  State<_RestoreSheet> createState() => _RestoreSheetState();
}

class _RestoreSheetState extends State<_RestoreSheet> {
  bool _busy = false;

  Future<void> _restore() async {
    HapticFeedback.heavyImpact();
    setState(() => _busy = true);
    final backup = BackupScope.of(context);
    final nav = Navigator.of(context);
    final done = await _attempt(
      context,
      'Couldn’t restore this backup. Nothing on this phone changed.',
      () => backup.restore(file: widget.file, bytes: widget.bytes),
    );
    if (mounted) nav.pop(done != null);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final k = context.k;
    return PopScope(
      canPop: !_busy,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 16),
            Row(
              children: [
                const IconBubble(icon: Icons.settings_backup_restore_rounded, color: KColors.focus, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Restore this backup?', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        'Made ${fmtBackupDate(s.createdAt, now: ClockScope.of(context).now)}',
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _InsideChips(summary: s),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: KColors.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline_rounded, color: KColors.danger, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'This replaces everything on this phone with what’s in the backup. '
                      'A safety backup of what’s here now is made first, so you can go back to it.',
                      style: context.text.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: _WideButton(
                    label: 'Cancel',
                    color: k.inkMuted,
                    filled: false,
                    onTap: _busy ? null : () => Navigator.pop(context, false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _WideButton(
                    label: _busy ? 'Restoring…' : 'Restore',
                    icon: Icons.settings_backup_restore_rounded,
                    color: KColors.danger,
                    busy: _busy,
                    onTap: _busy ? null : _restore,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Restore, save, share or delete one backup. [screen] stays on screen
/// afterwards, to show how it went.
Future<void> _showBackupSheet(BuildContext screen, BackupInfo b) {
  HapticFeedback.selectionClick();
  final service = BackupScope.of(screen);
  final now = ClockScope.of(screen).now;
  final (icon, color) = _kindLook(b.kind);
  // A file that can't be read fails before the sheet's FutureBuilder
  // listens; it shows the failure, so it mustn't count as uncaught.
  final inside = service.peek(file: b.file)..ignore();
  return showGlassSheet<void>(
    screen,
    builder: (context) {
      final k = context.k;
      Future<void> then(Future<void> Function() action) async {
        Navigator.pop(context);
        await action();
      }

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 16),
            Row(
              children: [
                IconBubble(icon: icon, color: color, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fmtBackupDate(b.at, now: now),
                        style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${b.kind.label} backup · ${fmtBytes(b.size)}',
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FutureBuilder<BackupSummary>(
              future: inside,
              builder: (context, snap) => AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topLeft,
                child: snap.hasData
                    ? _InsideChips(summary: snap.data!)
                    : snap.hasError
                        ? Text(
                            snap.error == BackupException.newer
                                ? BackupException.newer.message
                                : 'This backup can’t be read. It may be damaged.',
                            style: context.text.bodySmall?.copyWith(color: KColors.danger),
                          )
                        : const SizedBox(height: 28, width: double.infinity),
              ),
            ),
            const SizedBox(height: 8),
            _ActionRow(
              icon: Icons.settings_backup_restore_rounded,
              color: KColors.danger,
              title: 'Restore',
              subtitle: 'Replace what’s on this phone with this backup',
              inset: 0,
              onTap: () => then(() => showRestoreSheet(screen, file: b.file)),
            ),
            _ActionRow(
              icon: Icons.download_rounded,
              color: KColors.water,
              title: 'Save to Downloads',
              subtitle: 'Kept in Downloads/OjasTrack, even if the app is uninstalled',
              inset: 0,
              onTap: () => then(() async {
                final where = await _attempt(
                  screen,
                  'Couldn’t save to Downloads. Try Share instead.',
                  () => service.saveToDownloads(b),
                );
                if (where != null && screen.mounted) {
                  showKSnack(screen, 'Saved to $where', icon: Icons.download_done_rounded);
                }
              }),
            ),
            _ActionRow(
              icon: Icons.ios_share_rounded,
              color: KColors.focus,
              title: 'Share',
              subtitle: 'Send it to Drive, email or another phone',
              inset: 0,
              onTap: () => then(() => _attempt(screen, 'Couldn’t open the share sheet.', () => service.share(b))),
            ),
            _ActionRow(
              icon: Icons.delete_outline_rounded,
              color: KColors.danger,
              title: 'Delete',
              subtitle: 'Remove it from this phone',
              inset: 0,
              onTap: () async {
                if (!await _confirmDelete(context, b, now) || !context.mounted) return;
                await then(() async {
                  final ok = await _attempt(screen, 'Couldn’t delete it. Try again.', () async {
                    await service.delete(b);
                    return true;
                  });
                  if (ok != null && screen.mounted) showKSnack(screen, 'Backup deleted', icon: Icons.delete_outline_rounded);
                });
              },
            ),
          ],
        ),
      );
    },
  );
}

Future<bool> _confirmDelete(BuildContext context, BackupInfo b, DateTime now) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete this backup?'),
      content: Text(
        'The ${b.kind.label.toLowerCase()} backup from ${fmtBackupDate(b.at, now: now)} will be gone from this phone. '
        'Copies you saved or shared stay where they are.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Delete', style: TextStyle(color: KColors.danger)),
        ),
      ],
    ),
  );
  return ok == true;
}

// ---- Pieces ----

class _Group extends StatelessWidget {
  const _Group(this.title, this.children);

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title case final title?)
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 8),
              child: Text(
                title.toUpperCase(),
                style: context.text.labelMedium?.copyWith(
                  color: context.k.inkMuted,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                ),
              ),
            ),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ],
      );
}

/// A row with an icon, a title and a line under it; tapping does [onTap],
/// and it fades while that is null.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing = Icons.chevron_right_rounded,
    this.inset = 14,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final IconData trailing;

  /// Space on the left; 0 in sheets, which have their own.
  final double inset;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          button: true,
          enabled: onTap != null,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(inset == 0 ? 14 : 0),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: onTap == null ? 0.5 : 1,
              child: Padding(
                padding: EdgeInsets.fromLTRB(inset, 10, inset == 0 ? 2 : 10, 10),
                child: Row(
                  children: [
                    IconBubble(icon: icon, color: color, size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                          Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    ExcludeSemantics(child: Icon(trailing, size: 20, color: context.k.inkMuted)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: context.text.labelLarge?.copyWith(color: context.k.inkMuted, fontWeight: FontWeight.w700),
                ),
                ExcludeSemantics(child: Icon(icon, size: 18, color: context.k.inkMuted)),
              ],
            ),
          ),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Text(text, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
      );
}

/// A small spinner with what is happening.
class _Working extends StatelessWidget {
  const _Working({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: color)),
            const SizedBox(width: 10),
            Text(
              label,
              style: context.text.labelLarge?.copyWith(color: context.k.inkMuted, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
}

/// A [PillButton] at least 44 px tall that fades and ignores taps while
/// [onTap] is null.
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.icon, required this.color, required this.onTap});

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: onTap == null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: onTap == null ? 0.5 : 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: PillButton(label: label, icon: icon, color: color, onTap: onTap ?? () {}),
          ),
        ),
      );
}

/// A full-width stadium button, filled with [color] (or lightly tinted when
/// not [filled]), that shows a spinner while [busy].
class _WideButton extends StatelessWidget {
  const _WideButton({
    required this.label,
    required this.color,
    required this.onTap,
    this.icon,
    this.busy = false,
    this.filled = true,
  });

  final String label;
  final Color color;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool busy;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.white : context.k.ink;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: onTap == null && !busy ? 0.5 : 1,
      child: Material(
        color: filled ? color : color.withValues(alpha: 0.16),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy)
                    SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                  else if (icon case final icon?)
                    Icon(icon, size: 18, color: fg),
                  if (busy || icon != null) const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
