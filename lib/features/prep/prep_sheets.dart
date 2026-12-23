import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/import/import_file.dart';
import '../../domain/prep.dart';
import '../../domain/prep_import.dart';
import '../../domain/prep_library.dart';
import '../../domain/prep_types.dart';
import '../../domain/schedule_types.dart';
import '../lock/lock_service.dart';
import '../train/train_widgets.dart' show InfoChip;
import 'focus_screen.dart';
import 'notes_reader.dart';
import 'prep_controller.dart';
import 'prep_widgets.dart';
import 'revision_screen.dart';
import 'track_screen.dart';

/// Opens a document (a roadmap or notes) and returns its text as Markdown:
/// Markdown and text files as they are, Word documents and PDFs converted
/// (off the main thread, so a long PDF doesn't freeze the screen). Files it
/// can't read get a note saying why and what to do instead.
Future<String?> pickTextFile(BuildContext context) async {
  try {
    final f = await LockScope.suspendWhile(context, FilePicker.pickFile(dialogTitle: 'Pick a document'));
    if (f == null) return null;
    final bytes = await f.readAsBytes();
    final r = await compute(_readFile, (f.name, bytes));
    if (r.markdown.trim().isEmpty) {
      if (context.mounted) showKSnack(context, 'No text found in that file', icon: Icons.description_outlined);
      return null;
    }
    if (r.source != ImportSource.text && context.mounted) {
      showKSnack(context, 'Read from ${r.source.label}. Check it below before importing.', icon: Icons.check_rounded);
    }
    return r.markdown;
  } on ImportProblem catch (e) {
    if (context.mounted) showKSnack(context, e.message, icon: Icons.description_outlined);
    return null;
  } catch (_) {
    if (context.mounted) showKSnack(context, "Couldn't open that file", icon: Icons.error_outline_rounded);
    return null;
  }
}

ImportedText _readFile((String, Uint8List) f) => readImportFile(f.$1, f.$2);

// ---- Add a track ----

/// Ready-made tracks, your own roadmap, or a blank track.
Future<void> showTrackLibrary(BuildContext context) => showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.study,
      builder: (_) => const _TrackLibrary(),
    );

class _TrackLibrary extends StatelessWidget {
  const _TrackLibrary();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final have = {for (final t in prep.tracks) t.templateKey};
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Text('Add a track', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          'A track is a roadmap of modules and lessons. Tracks after your current one wait in line '
          'and start on their own when it is finished.',
          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
        ),
        const SizedBox(height: 14),
        _LibraryRow(
          icon: Icons.upload_file_rounded,
          title: 'Import your roadmap',
          subtitle: 'Open a Word, PDF, Markdown or text file, or paste it: headings become modules, items become lessons',
          onTap: () {
            final nav = Navigator.of(context)..pop();
            showRoadmapImport(nav.context);
          },
        ),
        _LibraryRow(
          icon: Icons.add_rounded,
          title: 'Blank track',
          subtitle: 'Name it, then add modules and lessons yourself',
          onTap: () async {
            final name = await askText(context, title: 'New track', hint: 'e.g. Rust basics', action: 'Create', maxLength: 60);
            if (name == null || !context.mounted) return;
            final nav = Navigator.of(context);
            final id = await prep.addRoadmap(name, const []);
            nav.pop();
            nav.push(TrackScreen.route(id));
          },
        ),
        const SizedBox(height: 10),
        sectionLabel(context, 'READY-MADE'),
        const SizedBox(height: 8),
        for (final t in trackTemplates)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GlassCard(
              radius: 20,
              tint: t == goBackendTrack ? KColors.study : null,
              padding: const EdgeInsets.all(14),
              onTap: () {
                final nav = Navigator.of(context)..pop();
                if (have.contains(t.key)) {
                  nav.push(TrackScreen.route(prep.tracks.firstWhere((x) => x.templateKey == t.key).id));
                } else {
                  showTrackSetup(nav.context, t);
                }
              },
              child: Row(
                children: [
                  EmojiArt(trackPicture(t.name, iconKey: t.iconKey), size: 42, backdrop: KColors.study, fallback: trackIcon(t.iconKey)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.name, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                        Text(t.description, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          InfoChip('${t.modules.length} modules'),
                          InfoChip('${t.itemCount} items'),
                          if (have.contains(t.key)) const InfoChip('Added', icon: Icons.check_rounded, color: KColors.study),
                        ]),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _LibraryRow extends StatelessWidget {
  const _LibraryRow({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: Row(
            children: [
              IconBubble(icon: icon, color: KColors.study, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: context.k.inkMuted),
            ],
          ),
        ),
      );
}

// ---- Where are you? ----

/// Sets up a ready-made track from the lesson you are on: everything before
/// it is ticked off and comes back for revision a couple a day.
Future<void> showTrackSetup(BuildContext context, TrackTemplate t) => showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.study,
      builder: (_) => _LessonPicker(
        title: 'Where are you in ${t.name}?',
        modules: [
          for (final m in t.modules) (m.title, [for (final i in m.items) templateItem(i)]),
        ],
        current: null,
        onPick: (context, index) async {
          final prep = PrepScope.of(context);
          final nav = Navigator.of(context);
          HapticFeedback.mediumImpact();
          final id = await prep.addTemplate(t, startAt: index);
          nav.pop();
          nav.push(TrackScreen.route(id));
        },
      ),
    );

/// Moves where you are on an existing track.
Future<void> showSetCurrent(BuildContext context, String trackId) {
  final prep = PrepScope.of(context);
  final modules = prep.modulesOf(trackId);
  final items = prep.itemsOf(trackId);
  final current = prep.currentLesson(trackId);
  return showGlassSheet<void>(
    context,
    tall: true,
    tint: KColors.study,
    builder: (_) => _LessonPicker(
      title: 'Where are you?',
      modules: [
        for (final m in modules) (m.title, [for (final l in prep.lessonsOf(m.id)) (l.title, l.kind)]),
      ],
      current: current == null ? null : items.indexOf(current),
      onPick: (context, index) async {
        final nav = Navigator.of(context);
        HapticFeedback.mediumImpact();
        if (index < items.length) {
          await prep.setCurrent(trackId, items[index]);
        } else {
          // Past the end: everything is done.
          for (final l in items.where((l) => l.doneAt == null)) {
            await prep.setDone(l, true);
          }
        }
        nav.pop();
      },
    ),
  );
}

class _LessonPicker extends StatelessWidget {
  const _LessonPicker({required this.title, required this.modules, required this.current, required this.onPick});

  final String title;
  final List<(String, List<(String, LessonKind)>)> modules;
  final int? current;

  /// Called with the index of the picked item across the whole track (0 is
  /// "from the beginning").
  final void Function(BuildContext context, int index) onPick;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    var i = 0;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          'Tap the lesson you are on now. Everything before it is ticked off, and comes back for '
          'revision a couple a day from tomorrow.',
          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: PillButton(
            label: 'From the beginning',
            icon: Icons.play_arrow_rounded,
            color: KColors.study,
            filled: current == null,
            onTap: () => onPick(context, 0),
          ),
        ),
        for (final (mi, (mTitle, items)) in modules.indexed) ...[
          const SizedBox(height: 16),
          Text('MODULE ${mi + 1}', style: context.text.labelSmall?.copyWith(color: KColors.study, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
          Text(mTitle, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          for (final (title, kind) in items)
            Builder(builder: (context) {
              final index = i++;
              final here = index == current;
              final before = current != null && index < current!;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onPick(context, index),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
                  decoration: here
                      ? BoxDecoration(color: KColors.study.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12))
                      : null,
                  child: Row(
                    children: [
                      Icon(before ? Icons.check_circle_rounded : lessonKindIcon(kind),
                          size: 18, color: before || here ? KColors.study : k.inkMuted),
                      const SizedBox(width: 10),
                      Expanded(child: Text(title, style: context.text.bodyMedium)),
                      if (here) const InfoChip('You are here', color: KColors.study),
                    ],
                  ),
                ),
              );
            }),
        ],
        if (current != null) ...[
          const SizedBox(height: 14),
          Center(
            child: TextButton(
              onPressed: () => onPick(context, i),
              child: const Text('I have finished all of it'),
            ),
          ),
        ],
      ],
    );
  }
}

// ---- Import a roadmap ----

/// Paste or open a Markdown roadmap, check what was read, and add it as a
/// track (or into [trackId], keeping its progress).
Future<void> showRoadmapImport(BuildContext context, {String? trackId}) => showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.study,
      builder: (_) => _RoadmapImport(trackId: trackId),
    );

class _RoadmapImport extends StatefulWidget {
  const _RoadmapImport({this.trackId});

  final String? trackId;

  @override
  State<_RoadmapImport> createState() => _RoadmapImportState();
}

class _RoadmapImportState extends State<_RoadmapImport> {
  final _text = TextEditingController();
  final _name = TextEditingController();
  ParsedRoadmap? _parsed;

  /// Module title → whether it is imported. Sections that don't look like
  /// part of the roadmap ("Resources") start unticked.
  final _include = <String, bool>{};
  bool _named = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(_parse);
  }

  @override
  void dispose() {
    _text.dispose();
    _name.dispose();
    super.dispose();
  }

  void _parse() {
    final md = _text.text;
    final p = md.trim().isEmpty ? null : parseRoadmap(md);
    if (p != null) {
      final anyLikely = p.modules.any((m) => m.likely);
      for (final m in p.modules) {
        _include.putIfAbsent(m.title, () => !anyLikely || m.likely);
      }
    }
    setState(() => _parsed = p);
    if (!_named && p?.title != null) _name.text = p!.title!;
  }

  Future<void> _open() async {
    final md = await pickTextFile(context);
    if (md != null) _text.text = md;
  }

  List<ParsedModule> get _chosen => [for (final m in _parsed?.modules ?? const <ParsedModule>[]) if (_include[m.title] ?? true) m];

  Future<void> _save() async {
    final p = _parsed;
    final modules = _chosen;
    if (p == null || modules.isEmpty || _busy) return;
    setState(() => _busy = true);
    final prep = PrepScope.of(context);
    final nav = Navigator.of(context);
    final messenger = context;
    if (widget.trackId case final id?) {
      final added = await prep.mergeRoadmap(id, modules);
      if (messenger.mounted) {
        showKSnack(messenger, added == 0 ? 'Track updated' : 'Track updated · $added new items', icon: Icons.check_rounded);
      }
      nav.pop();
    } else {
      final id = await prep.addRoadmap(_name.text, modules);
      nav.pop();
      nav.push(TrackScreen.route(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final p = _parsed;
    final chosen = _chosen;
    final items = chosen.fold(0, (n, m) => n + m.items.length);
    final ticked = chosen.fold(0, (n, m) => n + m.items.where((i) => i.done).length);
    final merging = widget.trackId != null;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Text(merging ? 'Update from a roadmap' : 'Import a roadmap',
            style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          merging
              ? 'Matching modules and lessons keep their progress; new ones are added.'
              : 'Open a Word document, PDF, Markdown or text file, or paste. '
                  'Headings become modules and list items become lessons; ticked boxes count as done.',
          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
        ),
        const SizedBox(height: 12),
        if (!merging) ...[
          TextField(
            controller: _name,
            maxLength: 60,
            onChanged: (_) => _named = true,
            decoration: const InputDecoration(labelText: 'Track name', counterText: ''),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _text,
          minLines: 5,
          maxLines: 10,
          style: context.text.bodySmall?.copyWith(fontFamily: 'monospace'),
          decoration: const InputDecoration(
            hintText: '## Module 1 — Basics\n- [x] Variables\n- [ ] Functions\n\n## Module 2 — …',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            PillButton(label: 'Open a file', icon: Icons.folder_open_rounded, color: KColors.study, onTap: _open),
            const SizedBox(width: 8),
            PillButton(
              label: 'Paste',
              icon: Icons.content_paste_rounded,
              color: KColors.study,
              onTap: () async {
                final d = await Clipboard.getData(Clipboard.kTextPlain);
                if (d?.text != null) _text.text = d!.text!;
              },
            ),
          ],
        ),
        if (p != null) ...[
          const SizedBox(height: 16),
          if (p.modules.isEmpty)
            Text('No modules found. Use headings (## Module name) with list items under them.',
                style: context.text.bodySmall?.copyWith(color: KColors.danger))
          else ...[
            Wrap(spacing: 6, runSpacing: 6, children: [
              InfoChip('${chosen.length} modules', color: KColors.study),
              InfoChip('$items items'),
              if (ticked > 0) InfoChip('$ticked done', icon: Icons.check_rounded),
            ]),
            const SizedBox(height: 10),
            for (final m in p.modules.take(30))
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _include[m.title] = !(_include[m.title] ?? true)),
                child: Row(
                  children: [
                    Checkbox(
                      value: _include[m.title] ?? true,
                      activeColor: KColors.study,
                      visualDensity: VisualDensity.compact,
                      onChanged: (v) => setState(() => _include[m.title] = v ?? false),
                    ),
                    Expanded(
                      child: Text.rich(TextSpan(children: [
                        TextSpan(text: m.title, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                        TextSpan(
                          text: '  ${m.items.length} items${m.items.any((x) => x.done) ? ' · ${m.items.where((x) => x.done).length} done' : ''}',
                          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                        ),
                      ])),
                    ),
                  ],
                ),
              ),
            if (p.modules.length > 30)
              Text('+${p.modules.length - 30} more modules', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ],
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: PillButton(
            label: _busy ? 'Saving…' : (merging ? 'Update track' : 'Add track'),
            icon: Icons.check_rounded,
            color: KColors.study,
            filled: true,
            onTap: _save,
          ),
        ),
      ],
    );
  }
}

// ---- A lesson ----

/// A lesson's ticks, revision, link and actions.
Future<void> showLessonSheet(BuildContext context, String lessonId) => showGlassSheet<void>(
      context,
      tint: KColors.study,
      builder: (_) => _LessonSheet(lessonId: lessonId),
    );

class _LessonSheet extends StatelessWidget {
  const _LessonSheet({required this.lessonId});

  final String lessonId;

  @override
  Widget build(BuildContext context) {
    final prep = PrepScope.of(context);
    return ListenableBuilder(
      listenable: prep,
      builder: (context, _) {
        final l = prep.lessonById(lessonId);
        if (l == null) return const SizedBox(height: 120);
        return _LessonBody(lesson: l);
      },
    );
  }
}

class _LessonBody extends StatelessWidget {
  const _LessonBody({required this.lesson});

  final PrepLessonRow lesson;

  Future<void> _menu(BuildContext context, String v) async {
    final prep = PrepScope.of(context);
    final l = lesson;
    switch (v) {
      case 'rename':
        final t = await askText(context, title: 'Rename', initial: l.title, maxLength: 160);
        if (t != null) await prep.editLesson(l, title: t);
      case 'up':
        await prep.moveLesson(l, -1);
      case 'down':
        await prep.moveLesson(l, 1);
      case 'here':
        await prep.setCurrent(l.trackId, l);
        if (context.mounted) showKSnack(context, 'Everything before it is ticked off', icon: Icons.check_rounded);
      case 'delete':
        final nav = Navigator.of(context);
        await prep.deleteLesson(l);
        if (context.mounted) {
          showKSnack(context, '"${l.title}" deleted',
              icon: Icons.delete_outline_rounded, onAction: () => prep.restoreLesson(l.id));
        }
        nav.pop();
      default:
        final kind = LessonKind.values.where((k) => k.name == v).firstOrNull;
        if (kind != null) await prep.editLesson(l, kind: kind);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final l = lesson;
    final cards = prep.cardsOf(l.id).length;
    final pending = pendingLabel(l.kind, l.ticks);
    final review = l.nextReview == null ? null : parseDateKey(l.nextReview!);
    final today = prep.today;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: IconBubble(icon: lessonKindIcon(l.kind), color: KColors.study, size: 42),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    Text(prep.placeOf(l).toUpperCase(),
                        style: context.text.labelSmall?.copyWith(color: KColors.study, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                    Text(l.title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    Text(prep.moduleById(l.moduleId)?.title ?? '', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded, color: k.ink),
                onSelected: (v) => _menu(context, v),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'rename', child: Text('Rename')),
                  if (l.doneAt == null) const PopupMenuItem(value: 'here', child: Text('I am on this one')),
                  const PopupMenuItem(value: 'up', child: Text('Move up')),
                  const PopupMenuItem(value: 'down', child: Text('Move down')),
                  for (final kind in LessonKind.values)
                    if (kind != l.kind) PopupMenuItem(value: kind.name, child: Text('Make it a ${kind.label.toLowerCase()}')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (l.kind == LessonKind.lesson) ...[
            TickChips(ticks: l.ticks, onToggle: (t) => prep.toggleTick(l, t)),
            const SizedBox(height: 8),
            Text(
              l.doneAt != null
                  ? 'Done ${agoText(today, l.doneAt!)}.'
                  : pending != null
                      ? 'Started: ${pending[0].toUpperCase()}${pending.substring(1)}. Learned and practised finish it.'
                      : 'Learned and practised finish it; notes and Q&A are for revision.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
            ),
          ] else
            Row(
              children: [
                PillButton(
                  label: l.doneAt == null ? 'Mark done' : 'Done',
                  icon: l.doneAt == null ? Icons.check_rounded : Icons.check_circle_rounded,
                  color: KColors.study,
                  filled: l.doneAt != null,
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    prep.setDone(l, l.doneAt == null);
                  },
                ),
                const SizedBox(width: 10),
                if (l.doneAt != null)
                  Text('Tap to open it again', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
              ],
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (review != null)
                InfoChip(
                  review.isAfter(today) ? 'Revise ${fmtShortDate(review)}' : 'Revision due',
                  icon: Icons.replay_rounded,
                  color: review.isAfter(today) ? null : KColors.study,
                ),
              if (l.doneAt != null && l.kind == LessonKind.lesson)
                InfoChip('Round ${l.revStep + 1} of ${revisionDays.length + 1}'),
              if (cards > 0) InfoChip('$cards cards', icon: Icons.style_rounded),
              if (prep.minutesFor(l.id) > 0) InfoChip(fmtMins(prep.minutesFor(l.id)), icon: Icons.timer_rounded),
            ],
          ),
          if (l.kind == LessonKind.project) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.link_rounded, size: 18, color: k.inkMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(l.link ?? 'No link yet (GitHub repo or demo)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: l.link == null ? k.inkMuted : k.ink)),
                ),
                TextButton(
                  onPressed: () async {
                    final t = await askText(context, title: 'Project link', initial: l.link ?? '', hint: 'https://github.com/…', maxLength: 300);
                    if (t != null) await prep.editLesson(l, link: t);
                  },
                  child: Text(l.link == null ? 'Add' : 'Edit'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (prep.live == null)
                PillButton(
                  label: 'Start focus',
                  icon: Icons.timer_rounded,
                  color: KColors.study,
                  filled: true,
                  onTap: () {
                    final nav = Navigator.of(context)..pop();
                    openFocus(nav.context, lesson: l);
                  },
                ),
              if (l.doneAt != null && l.kind == LessonKind.lesson)
                PillButton(
                  label: 'Revise now',
                  icon: Icons.replay_rounded,
                  color: KColors.study,
                  onTap: () {
                    final nav = Navigator.of(context)..pop();
                    openRevision(nav.context, lessons: [l]);
                  },
                ),
              if (l.notes != null || cards > 0)
                PillButton(
                  label: cards > 0 ? 'Notes & Q&A' : 'Notes',
                  icon: Icons.sticky_note_2_rounded,
                  color: KColors.study,
                  onTap: () {
                    final nav = Navigator.of(context)..pop();
                    openNotes(nav.context, l.trackId, lessonId: l.id);
                  },
                ),
              PillButton(
                label: 'Copy lesson prompt',
                icon: Icons.auto_awesome_rounded,
                color: KColors.study,
                onTap: () => copyText(context, prep.promptFor(l), 'Copied · paste it to your AI tutor'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "today", "yesterday", "3 days ago", "on Tue 22 Dec".
String agoText(DateTime today, DateTime when) {
  final days = dayOf(today).difference(dayOf(when)).inDays;
  return switch (days) {
    <= 0 => 'today',
    1 => 'yesterday',
    < 7 => '$days days ago',
    _ => 'on ${fmtShortDate(when)}',
  };
}
