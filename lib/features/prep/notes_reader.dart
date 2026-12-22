import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/prep_import.dart' show titleSimilarity;
import '../../domain/prep_types.dart';
import '../../state/app_state.dart';
import '../train/train_widgets.dart' show InfoChip;
import 'focus_screen.dart';
import 'markdown_text.dart';
import 'prep_controller.dart';
import 'prep_log_sheets.dart' show showNotesImport;
import 'prep_widgets.dart';
import 'revision_screen.dart' show openRevision;
import 'track_screen.dart' show prepRoute;

/// Opens a track's notes at [lessonId], or where you left off; with
/// [search], straight into searching them.
Future<void> openNotes(BuildContext context, String trackId, {String? lessonId, String? search}) =>
    Navigator.of(context).push(NotesReaderScreen.route(trackId, lessonId: lessonId, search: search));

/// What a lesson's page shows: its notes without the heading that repeats
/// its title, or else its interview cards.
String pageMarkdown(PrepController prep, PrepLessonRow l) {
  final notes = l.notes;
  if (notes == null) {
    return [
      for (final (i, c) in prep.cardsOf(l.id).indexed) '### Q${i + 1}. ${c.question}\n\n${c.answer}',
    ].join('\n\n');
  }
  final lines = notes.split('\n');
  final first = lines.indexWhere((x) => x.trim().isNotEmpty);
  if (first < 0) return notes;
  final h = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(lines[first].trim());
  if (h == null) return notes;
  final title = h.group(1)!.replaceAll('*', '').trim();
  final own = RegExp(r'^lesson\s*\d+\b', caseSensitive: false).hasMatch(title) ||
      titleSimilarity(title, l.title) >= 0.6;
  return own ? lines.skip(first + 1).join('\n') : notes;
}

int _countMatches(String text, String q) {
  var n = 0;
  for (var i = text.indexOf(q); i >= 0; i = text.indexOf(q, i + q.length)) {
    n++;
  }
  return n;
}

/// A track's notes as a book: a page per lesson, swipe between them,
/// search, contents, text size and a quiz mode that hides the answers.
class NotesReaderScreen extends StatefulWidget {
  const NotesReaderScreen({super.key, required this.trackId, this.lessonId, this.search});

  final String trackId;
  final String? lessonId;
  final String? search;

  static Route<void> route(String trackId, {String? lessonId, String? search}) =>
      prepRoute(NotesReaderScreen(trackId: trackId, lessonId: lessonId, search: search));

  @override
  State<NotesReaderScreen> createState() => _NotesReaderScreenState();
}

class _NotesReaderScreenState extends State<NotesReaderScreen> {
  late final PrepController _prep = PrepScope.of(context);
  late final AppState _app = AppScope.read(context);
  late final PageController _pages;
  String? _currentId;

  // Search: what is typed, and the match being shown on the pages.
  late bool _searching = widget.search != null;
  late final _search = TextEditingController(text: widget.search ?? '');
  late String _query = (widget.search ?? '').trim();
  Timer? _debounce;
  String? _highlight;
  String? _hitLesson;
  final _hitKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final pages = _prep.notePagesOf(widget.trackId);
    final i = _startIndex(pages);
    _currentId = pages.isEmpty ? null : pages[i].id;
    _pages = PageController(initialPage: i);
    if (_currentId case final id?) _app.setReadAt(widget.trackId, id);
  }

  /// The asked-for lesson, where you left off, or the lesson you're on:
  /// the first page at or after it.
  int _startIndex(List<PrepLessonRow> pages) {
    if (pages.isEmpty) return 0;
    final items = _prep.itemsOf(widget.trackId);
    for (final want in [widget.lessonId, _app.settings.readAt[widget.trackId], _prep.currentLesson(widget.trackId)?.id]) {
      if (want == null) continue;
      final exact = pages.indexWhere((l) => l.id == want);
      if (exact >= 0) return exact;
      final at = items.indexWhere((l) => l.id == want);
      if (at < 0) continue;
      final after = pages.indexWhere((l) => items.indexOf(l) >= at);
      return after >= 0 ? after : pages.length - 1;
    }
    return 0;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _go(int i, {bool animate = true}) {
    if (!_pages.hasClients) return;
    if (animate) {
      _pages.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    } else {
      _pages.jumpToPage(i);
    }
  }

  void _onPage(List<PrepLessonRow> pages, int i) {
    HapticFeedback.selectionClick();
    setState(() => _currentId = pages[i].id);
    _app.setReadAt(widget.trackId, pages[i].id);
  }

  void _typed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  void _closeSearch() {
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = false;
      _search.clear();
      _query = '';
    });
  }

  /// Jumps to a search result and scrolls to the first match on it.
  void _openHit(List<PrepLessonRow> pages, PrepLessonRow l) {
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = false;
      _highlight = _query;
      _hitLesson = l.id;
    });
    final i = pages.indexOf(l);
    if (i >= 0) _go(i, animate: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _hitKey.currentContext;
        if (c != null && c.mounted) {
          Scrollable.ensureVisible(c, alignment: 0.2, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
        }
      });
    });
  }

  Future<void> _toggleQuiz(bool hide) async {
    HapticFeedback.selectionClick();
    await _app.setReaderHideAnswers(!hide);
    if (mounted) {
      showKSnack(
        context,
        hide ? 'Answers shown' : 'Quiz mode: answer each question, then tap to check',
        icon: Icons.quiz_rounded,
      );
    }
  }

  Future<void> _menu(String v, PrepLessonRow? l) async {
    switch (v) {
      case 'size':
        await showGlassSheet<void>(context, tint: KColors.study, builder: (_) => const _ReaderSettings());
      case 'focus' when l != null:
        await openFocus(context, lesson: l, mode: l.doneAt != null ? FocusMode.revise : FocusMode.learn);
      case 'test' when l != null:
        await openRevision(context, lessons: [l]);
      case 'copy' when l != null:
        await copyText(context, '# ${l.title}\n\n${pageMarkdown(_prep, l)}', 'Notes copied');
    }
  }

  Future<void> _contents(List<PrepLessonRow> pages) async {
    final picked = await showGlassSheet<int>(
      context,
      tall: true,
      tint: KColors.study,
      builder: (_) => _Contents(trackId: widget.trackId, pages: pages, currentId: _currentId),
    );
    if (picked != null) _go(picked, animate: false);
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.watch(context).settings;
    final media = MediaQuery.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: _prep,
          builder: (context, _) {
            final track = _prep.trackById(widget.trackId);
            if (track == null) return const SizedBox.shrink();
            final pages = _prep.notePagesOf(widget.trackId);
            final index = math.max(0, pages.indexWhere((l) => l.id == _currentId));
            final current = pages.isEmpty ? null : pages[index];
            return Column(
              children: [
                SizedBox(height: media.padding.top + 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _searching
                      ? _searchBar(context)
                      : _topBar(context, track, pages, index, current, settings.readerHideAnswers),
                ),
                if (_highlight != null && !_searching) _matchBar(context),
                Expanded(
                  child: pages.isEmpty
                      ? _Empty(track: track)
                      : Stack(
                          children: [
                            MediaQuery(
                              data: media.copyWith(
                                textScaler: TextScaler.linear(media.textScaler.scale(16) / 16 * settings.readerScale),
                              ),
                              child: PageView.builder(
                                controller: _pages,
                                itemCount: pages.length,
                                onPageChanged: (i) => _onPage(pages, i),
                                itemBuilder: (context, i) => _NotePage(
                                  key: ValueKey(pages[i].id),
                                  lesson: pages[i],
                                  next: i + 1 < pages.length ? pages[i + 1] : null,
                                  hideAnswers: settings.readerHideAnswers,
                                  highlight: _highlight,
                                  hitKey: pages[i].id == _hitLesson ? _hitKey : null,
                                  bottom: media.padding.bottom + 84,
                                  onNext: () => _go(i + 1),
                                ),
                              ),
                            ),
                            if (!_searching)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: media.padding.bottom + 14,
                                child: Center(
                                  child: _Pager(
                                    index: index,
                                    count: pages.length,
                                    onPrev: index > 0 ? () => _go(index - 1) : null,
                                    onNext: index + 1 < pages.length ? () => _go(index + 1) : null,
                                  ),
                                ),
                              ),
                            if (_searching)
                              Positioned.fill(
                                child: _Results(
                                  pages: pages,
                                  query: _query.toLowerCase(),
                                  onOpen: (l) => _openHit(pages, l),
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _topBar(
    BuildContext context,
    PrepTrackRow track,
    List<PrepLessonRow> pages,
    int index,
    PrepLessonRow? current,
    bool hide,
  ) {
    final k = context.k;
    return Row(
      children: [
        GlassCard(
          radius: 22,
          padding: const EdgeInsets.all(9),
          onTap: () => Navigator.pop(context),
          child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 24),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(track.name.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelSmall?.copyWith(color: KColors.study, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
              Text(pages.isEmpty ? 'Notes' : 'Notes · ${index + 1} of ${pages.length}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
        ),
        if (pages.isNotEmpty) ...[
          IconButton(
            tooltip: 'Search',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _searching = true),
            icon: Icon(Icons.search_rounded, color: k.ink),
          ),
          IconButton(
            tooltip: hide ? 'Show answers' : 'Quiz mode',
            visualDensity: VisualDensity.compact,
            onPressed: () => _toggleQuiz(hide),
            icon: Icon(hide ? Icons.quiz_rounded : Icons.quiz_outlined, color: hide ? KColors.study : k.ink),
          ),
          IconButton(
            tooltip: 'Contents',
            visualDensity: VisualDensity.compact,
            onPressed: () => _contents(pages),
            icon: Icon(Icons.toc_rounded, color: k.ink),
          ),
        ],
        PopupMenuButton<String>(
          tooltip: 'More',
          icon: Icon(Icons.more_vert_rounded, color: k.ink),
          onSelected: (v) => _menu(v, current),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'size', child: Text('Text size')),
            if (current != null) ...[
              if (_prep.live == null) const PopupMenuItem(value: 'focus', child: Text('Start focus on this lesson')),
              if (_prep.cardsOf(current.id).isNotEmpty) const PopupMenuItem(value: 'test', child: Text('Test yourself')),
              const PopupMenuItem(value: 'copy', child: Text('Copy these notes')),
            ],
          ],
        ),
      ],
    );
  }

  Widget _searchBar(BuildContext context) {
    final k = context.k;
    return Row(
      children: [
        GlassCard(
          radius: 22,
          padding: const EdgeInsets.all(9),
          onTap: _closeSearch,
          child: Icon(Icons.close_rounded, color: k.ink, size: 24),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _search,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: _typed,
            onSubmitted: (v) => setState(() => _query = v.trim()),
            decoration: InputDecoration(
              hintText: 'Search your notes',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              filled: true,
              fillColor: k.glassFill,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
            ),
          ),
        ),
      ],
    );
  }

  Widget _matchBar(BuildContext context) {
    final k = context.k;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, size: 16, color: KColors.study),
          const SizedBox(width: 6),
          Expanded(
            child: Text('Marked: “$_highlight”',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
          ),
          TextButton(
            onPressed: () => setState(() {
              _search.text = _highlight ?? '';
              _query = _highlight ?? '';
              _searching = true;
            }),
            child: const Text('Results'),
          ),
          TextButton(
            onPressed: () => setState(() {
              _highlight = null;
              _hitLesson = null;
            }),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }
}

/// One lesson's page.
class _NotePage extends StatelessWidget {
  const _NotePage({
    super.key,
    required this.lesson,
    required this.next,
    required this.hideAnswers,
    required this.highlight,
    required this.hitKey,
    required this.bottom,
    required this.onNext,
  });

  final PrepLessonRow lesson;
  final PrepLessonRow? next;
  final bool hideAnswers;
  final String? highlight;
  final GlobalKey? hitKey;
  final double bottom;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final l = lesson;
    final cards = prep.cardsOf(l.id);
    final md = pageMarkdown(prep, l);
    final words = plainMarkdown(md).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final due = l.doneAt != null && l.nextReview != null && l.nextReview!.compareTo(prep.todayKey) <= 0;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: EdgeInsets.fromLTRB(20, 14, 20, bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(prep.placeOf(l).toUpperCase(),
              style: context.text.labelSmall?.copyWith(color: KColors.study, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
          const SizedBox(height: 4),
          Text.rich(inlineMarkdown(l.title, context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800), k.ink,
              highlight: highlight?.toLowerCase())),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              InfoChip('${math.max(1, (words / 200).round())} min read', icon: Icons.schedule_rounded),
              if (cards.isNotEmpty) InfoChip('${cards.length} Q&A', icon: Icons.forum_rounded),
              if (due)
                const InfoChip('Revision due', icon: Icons.replay_rounded, color: KColors.study)
              else if (l.doneAt != null)
                const InfoChip('Done', icon: Icons.check_circle_rounded, color: KColors.study),
            ],
          ),
          const SizedBox(height: 18),
          SelectionArea(
            child: MarkdownText(md, hideAnswers: hideAnswers, highlight: highlight, hitKey: hitKey),
          ),
          const SizedBox(height: 12),
          Divider(color: k.glassBorder),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (cards.isNotEmpty)
                PillButton(
                  label: 'Test yourself',
                  icon: Icons.quiz_rounded,
                  color: KColors.study,
                  filled: true,
                  onTap: () => openRevision(context, lessons: [l]),
                ),
              if (prep.live == null)
                PillButton(
                  label: 'Start focus',
                  icon: Icons.timer_rounded,
                  color: KColors.study,
                  onTap: () => openFocus(context, lesson: l, mode: l.doneAt != null ? FocusMode.revise : FocusMode.learn),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (next case final n?)
            GlassCard(
              onTap: onNext,
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('NEXT · ${prep.placeOf(n).toUpperCase()}',
                            style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800)),
                        Text(n.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_rounded, color: KColors.study),
                ],
              ),
            )
          else
            Text('That’s the end of your notes for this track.',
                textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
        ],
      ),
    );
  }
}

/// Page n of m, with previous and next, and the live focus block if any.
class _Pager extends StatelessWidget {
  const _Pager({required this.index, required this.count, required this.onPrev, required this.onNext});

  final int index;
  final int count;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (prep.live != null) ...[
          const _LiveChip(),
          const SizedBox(width: 8),
        ],
        GlassCard(
          radius: 24,
          blur: 24,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Previous',
                onPressed: onPrev,
                icon: Icon(Icons.chevron_left_rounded, color: onPrev == null ? k.inkMuted.withValues(alpha: 0.4) : k.ink),
              ),
              SizedBox(
                width: 64,
                child: Text('${index + 1} / $count',
                    textAlign: TextAlign.center,
                    style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
              ),
              IconButton(
                tooltip: 'Next',
                onPressed: onNext,
                icon: Icon(Icons.chevron_right_rounded, color: onNext == null ? k.inkMuted.withValues(alpha: 0.4) : k.ink),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The running focus block's countdown; tap to open it.
class _LiveChip extends StatefulWidget {
  const _LiveChip();

  @override
  State<_LiveChip> createState() => _LiveChipState();
}

class _LiveChipState extends State<_LiveChip> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prep = PrepScope.of(context);
    final left = prep.secondsLeft(ClockScope.of(context).now);
    final s = left.abs();
    final time = '${left < 0 ? '+' : ''}${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    return GlassCard(
      radius: 24,
      blur: 24,
      tint: KColors.study,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => Navigator.of(context).push(FocusScreen.route()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(prep.paused ? Icons.pause_rounded : Icons.timer_rounded, size: 18, color: KColors.study),
          const SizedBox(width: 6),
          Text(time, style: numberStyle(context, 15)),
        ],
      ),
    );
  }
}

/// Search results across the track's notes, best first by page order.
class _Results extends StatelessWidget {
  const _Results({required this.pages, required this.query, required this.onOpen});

  final List<PrepLessonRow> pages;
  final String query;
  final ValueChanged<PrepLessonRow> onOpen;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final media = MediaQuery.of(context);
    final results = <(PrepLessonRow, int, String)>[];
    if (query.length >= 2) {
      for (final l in pages) {
        final text = plainMarkdown(pageMarkdown(prep, l));
        final n = _countMatches(l.title.toLowerCase(), query) + _countMatches(text.toLowerCase(), query);
        if (n > 0) results.add((l, n, snippetAround(text, query) ?? l.title));
      }
    }
    final total = results.fold(0, (n, r) => n + r.$2);
    return GlassCard(
      radius: 24,
      blur: 30,
      padding: EdgeInsets.zero,
      child: query.length < 2
          ? Padding(
              padding: const EdgeInsets.all(20),
              child: Text('Search every lesson’s notes and interview answers: a word, a function, an error message.',
                  style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(12, 14, 12, media.viewInsets.bottom + media.padding.bottom + 20),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                  child: Text(
                    results.isEmpty
                        ? 'No matches for “$query”'
                        : '$total ${total == 1 ? 'match' : 'matches'} in ${results.length} ${results.length == 1 ? 'lesson' : 'lessons'}',
                    style: context.text.labelLarge?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700),
                  ),
                ),
                for (final (l, n, snippet) in results)
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onOpen(l),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(prep.placeOf(l).toUpperCase(),
                                    style: context.text.labelSmall?.copyWith(color: KColors.study, fontWeight: FontWeight.w800)),
                                Text.rich(TextSpan(
                                  children: markMatches(l.title, context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700), query),
                                )),
                                const SizedBox(height: 2),
                                Text.rich(
                                  TextSpan(children: markMatches(snippet, context.text.bodySmall?.copyWith(color: k.inkMuted), query)),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          InfoChip('$n'),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// The contents: modules and the lessons that have notes.
class _Contents extends StatelessWidget {
  const _Contents({required this.trackId, required this.pages, required this.currentId});

  final String trackId;
  final List<PrepLessonRow> pages;
  final String? currentId;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final index = {for (final (i, l) in pages.indexed) l.id: i};
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      children: [
        Text('Contents', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        Text('${pages.length} lessons with notes · ${pages.fold(0, (n, l) => n + prep.cardsOf(l.id).length)} Q&A',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
        const SizedBox(height: 10),
        for (final (mi, m) in prep.modulesOf(trackId).indexed)
          if (prep.lessonsOf(m.id).where((l) => index.containsKey(l.id)).toList() case final ls when ls.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
              child: sectionLabel(context, 'MODULE ${mi + 1} · ${m.title.toUpperCase()}'),
            ),
            for (final l in ls)
              Material(
                color: l.id == currentId ? KColors.study.withValues(alpha: 0.16) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(context, index[l.id]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    child: Row(
                      children: [
                        Icon(lessonKindIcon(l.kind), size: 18, color: l.id == currentId ? KColors.study : k.inkMuted),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(l.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.bodyMedium?.copyWith(
                                  fontWeight: l.id == currentId ? FontWeight.w800 : FontWeight.w500)),
                        ),
                        if (prep.cardsOf(l.id).isNotEmpty)
                          Text('${prep.cardsOf(l.id).length} Q&A', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
      ],
    );
  }
}

/// Text size and quiz mode.
class _ReaderSettings extends StatefulWidget {
  const _ReaderSettings();

  @override
  State<_ReaderSettings> createState() => _ReaderSettingsState();
}

class _ReaderSettingsState extends State<_ReaderSettings> {
  late final AppState _app = AppScope.read(context);
  late double _scale = _app.settings.readerScale;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final hide = AppScope.watch(context).settings.readerHideAnswers;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Reading', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          sectionLabel(context, 'TEXT SIZE · ${(_scale * 100).round()}%'),
          Row(
            children: [
              Text('A', style: context.text.bodySmall),
              Expanded(
                child: Slider(
                  value: _scale,
                  min: 0.85,
                  max: 1.5,
                  divisions: 13,
                  activeColor: KColors.study,
                  onChanged: (v) => setState(() => _scale = v),
                  onChangeEnd: _app.setReaderScale,
                ),
              ),
              Text('A', style: context.text.titleLarge),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: k.track, borderRadius: BorderRadius.circular(12)),
            child: Text(
              'A slice is a view into an array: a pointer, a length and a capacity.',
              textScaler: TextScaler.linear(_scale),
              style: context.text.bodyMedium?.copyWith(height: 1.45),
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: KColors.study,
            title: const Text('Quiz mode'),
            subtitle: Text('Answers stay covered until you tap them', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            value: hide,
            onChanged: _app.setReaderHideAnswers,
          ),
        ],
      ),
    );
  }
}

/// No notes in this track yet.
class _Empty extends StatelessWidget {
  const _Empty({required this.track});

  final PrepTrackRow track;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const IconBubble(icon: Icons.menu_book_rounded, color: KColors.study, size: 64),
            const SizedBox(height: 14),
            Text('No notes in ${track.name} yet',
                textAlign: TextAlign.center, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('Import your notes file and each lesson’s notes show up here, ready to read, search and quiz yourself on.',
                textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
            const SizedBox(height: 16),
            PillButton(
              label: 'Import notes',
              icon: Icons.file_upload_rounded,
              color: KColors.study,
              filled: true,
              onTap: () => showNotesImport(context, track.id),
            ),
          ],
        ),
      ),
    );
  }
}
