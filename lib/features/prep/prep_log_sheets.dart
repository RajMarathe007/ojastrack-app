import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/prep_import.dart';
import '../../domain/prep_types.dart';
import '../profile/profile_inputs.dart' show PillChoice;
import '../train/train_widgets.dart' show InfoChip;
import 'prep_controller.dart';
import 'prep_sheets.dart' show pickTextFile;

// ---- Import notes ----

/// Paste or open your notes file: each lesson gets its notes and interview
/// cards. Importing again later only adds or updates what changed.
Future<void> showNotesImport(BuildContext context, String trackId) => showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.study,
      builder: (_) => _NotesImport(trackId: trackId),
    );

class _NotesImport extends StatefulWidget {
  const _NotesImport({required this.trackId});

  final String trackId;

  @override
  State<_NotesImport> createState() => _NotesImportState();
}

class _NotesImportState extends State<_NotesImport> {
  late final PrepController _prep = PrepScope.of(context);
  final _text = TextEditingController();
  Timer? _debounce;
  NotesMatch? _match;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), _preview);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _preview() {
    final md = _text.text;
    if (!mounted) return;
    setState(() => _match = md.trim().isEmpty
        ? null
        : matchNotes(parseNotes(md), [
            for (final m in _prep.modulesOf(widget.trackId))
              OutlineModule([for (final l in _prep.lessonsOf(m.id)) (l.id, l.title, l.kind)]),
          ]));
  }

  Future<void> _import() async {
    if (_busy || (_match?.notes.isEmpty ?? true)) return;
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    final r = await _prep.importNotes(widget.trackId, _text.text);
    if (mounted) {
      showKSnack(
        context,
        'Notes for ${r.lessons} lessons · ${r.added} new cards${r.updated > 0 ? ', ${r.updated} updated' : ''}',
        icon: Icons.sticky_note_2_rounded,
      );
    }
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final m = _match;
    final lessons = m == null ? const <PrepLessonRow>[] : [for (final id in m.notes.keys) ?_prep.lessonById(id)];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Text('Import notes', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          'Your master notes as a Word document, PDF, Markdown or text file. "MODULE 2" and "LESSON 1" headings place each part; '
          'questions written as "### Q1. …" or "**Q: …**" become revision cards with their answers.',
          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            PillButton(
              label: 'Open a file',
              icon: Icons.folder_open_rounded,
              color: KColors.study,
              filled: true,
              onTap: () async {
                final md = await pickTextFile(context);
                if (md != null) _text.text = md;
              },
            ),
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
        const SizedBox(height: 10),
        TextField(
          controller: _text,
          minLines: 3,
          maxLines: 6,
          style: context.text.bodySmall?.copyWith(fontFamily: 'monospace'),
          decoration: const InputDecoration(hintText: '# MODULE 2 — …\n# LESSON 1 — Arrays\n…'),
        ),
        if (m != null) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 6, runSpacing: 6, children: [
            InfoChip('${m.notes.length} lessons', icon: Icons.sticky_note_2_rounded, color: KColors.study),
            InfoChip('${m.cardCount} cards', icon: Icons.style_rounded),
            if (m.unmatched.isNotEmpty) InfoChip('${m.unmatched.length} not placed', color: KColors.protein),
          ]),
          const SizedBox(height: 10),
          for (final l in lessons.take(12))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  const Icon(Icons.check_rounded, size: 16, color: KColors.study),
                  const SizedBox(width: 8),
                  Expanded(child: Text(l.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall)),
                  Text('${m.cards[l.id]?.length ?? 0} cards', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
          if (lessons.length > 12)
            Text('+${lessons.length - 12} more lessons', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          if (m.unmatched.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Not placed (no such module in this track): ${m.unmatched.take(4).join(', ')}',
                style: context.text.bodySmall?.copyWith(color: KColors.protein),
              ),
            ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: PillButton(
            label: _busy ? 'Importing…' : 'Import',
            icon: Icons.check_rounded,
            color: KColors.study,
            filled: _match?.notes.isNotEmpty ?? false,
            onTap: _import,
          ),
        ),
      ],
    );
  }
}

// ---- Practice ----

/// Logs a coding problem or exercise.
Future<void> showPracticeSheet(BuildContext context) => showGlassSheet<void>(
      context,
      tint: KColors.study,
      builder: (_) => const _PracticeSheet(),
    );

class _PracticeSheet extends StatefulWidget {
  const _PracticeSheet();

  @override
  State<_PracticeSheet> createState() => _PracticeSheetState();
}

class _PracticeSheetState extends State<_PracticeSheet> {
  late final PrepController _prep = PrepScope.of(context);
  final _title = TextEditingController();
  final _link = TextEditingController();
  Difficulty? _difficulty = Difficulty.medium;
  late PrepLessonRow? _lesson = _prep.nextUp;

  @override
  void dispose() {
    _title.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return;
    final nav = Navigator.of(context);
    HapticFeedback.mediumImpact();
    await _prep.addPractice(title: _title.text, link: _link.text, difficulty: _difficulty, lesson: _lesson);
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final l = _lesson;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('Log practice', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: 160,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Problem or exercise', hintText: 'e.g. Two Sum, slice rotation', counterText: ''),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _link,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Link (optional)', hintText: 'https://…'),
          ),
          const SizedBox(height: 14),
          PillChoice<Difficulty?>(
            options: const [Difficulty.easy, Difficulty.medium, Difficulty.hard],
            selected: _difficulty,
            label: (d) => d!.label,
            color: KColors.study,
            onSelected: (d) => setState(() => _difficulty = d),
          ),
          if (l != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.link_rounded, size: 18, color: k.inkMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('For ${l.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                ),
                TextButton(onPressed: () => setState(() => _lesson = null), child: const Text('No lesson')),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: PillButton(label: 'Save', icon: Icons.check_rounded, color: KColors.study, filled: true, onTap: _save),
          ),
        ],
      ),
    );
  }
}

// ---- Scores ----

/// Records a test or mock interview score, and the lessons it showed are weak.
Future<void> showScoreSheet(BuildContext context) => showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.study,
      builder: (_) => const _ScoreSheet(),
    );

class _ScoreSheet extends StatefulWidget {
  const _ScoreSheet();

  @override
  State<_ScoreSheet> createState() => _ScoreSheetState();
}

class _ScoreSheetState extends State<_ScoreSheet> {
  late final PrepController _prep = PrepScope.of(context);
  late final String? _trackId = _prep.currentTrack?.id;
  late String? _moduleId = _prep.nextUp?.moduleId ?? _prep.modulesOf(_trackId ?? '').firstOrNull?.id;
  ScoreKind _kind = ScoreKind.assessment;
  final _title = TextEditingController();
  final _score = TextEditingController();
  final _max = TextEditingController(text: '100');
  final _notes = TextEditingController();
  final _weak = <String>{};

  @override
  void dispose() {
    for (final c in [_title, _score, _max, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _defaultTitle {
    final m = _prep.moduleById(_moduleId);
    final n = m == null ? 0 : _prep.modulesOf(m.trackId).indexOf(m) + 1;
    return switch (_kind) {
      ScoreKind.assessment => m == null ? 'Assessment' : 'Module $n assessment',
      _ => _kind.label,
    };
  }

  Future<void> _save() async {
    final score = double.tryParse(_score.text.trim());
    final max = double.tryParse(_max.text.trim());
    if (score == null || max == null || max <= 0) {
      showKSnack(context, 'Enter the score and what it was out of', icon: Icons.error_outline_rounded);
      return;
    }
    final nav = Navigator.of(context);
    HapticFeedback.mediumImpact();
    await _prep.addScore(
      kind: _kind,
      title: _title.text.trim().isEmpty ? _defaultTitle : _title.text,
      score: score,
      maxScore: max,
      trackId: _trackId,
      moduleId: _moduleId,
      notes: _notes.text,
      weakLessonIds: _weak.toList(),
    );
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final modules = _trackId == null ? const <PrepModuleRow>[] : _prep.modulesOf(_trackId);
    final lessons = _moduleId == null ? const <PrepLessonRow>[] : [for (final l in _prep.lessonsOf(_moduleId!)) if (l.kind == LessonKind.lesson) l];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Text('Log a score', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in ScoreKind.values)
              ChoiceChip(
                label: Text(s.label),
                selected: _kind == s,
                selectedColor: KColors.study.withValues(alpha: 0.3),
                onSelected: (_) => setState(() => _kind = s),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _title,
          maxLength: 120,
          decoration: InputDecoration(labelText: 'Title', hintText: _defaultTitle, counterText: ''),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _score,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Score'),
              ),
            ),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('out of')),
            Expanded(
              child: TextField(
                controller: _max,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Max'),
              ),
            ),
          ],
        ),
        if (modules.isNotEmpty) ...[
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _moduleId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Module'),
            items: [
              for (final (i, m) in modules.indexed)
                DropdownMenuItem(value: m.id, child: Text('${i + 1}. ${m.title}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() {
              _moduleId = v;
              _weak.clear();
            }),
          ),
        ],
        if (lessons.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Weak spots (they come back for revision tomorrow)',
              style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final l in lessons)
                FilterChip(
                  label: Text(l.title),
                  selected: _weak.contains(l.id),
                  selectedColor: KColors.protein.withValues(alpha: 0.3),
                  onSelected: (v) => setState(() => v ? _weak.add(l.id) : _weak.remove(l.id)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(labelText: 'Notes (optional)', hintText: 'What went wrong, what to fix'),
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: PillButton(label: 'Save', icon: Icons.check_rounded, color: KColors.study, filled: true, onTap: _save),
        ),
      ],
    );
  }
}
