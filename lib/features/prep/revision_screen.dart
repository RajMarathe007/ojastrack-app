import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../data/db/database.dart';
import '../../domain/prep_types.dart';
import '../../domain/schedule_types.dart';
import '../today/data/today_controller.dart';
import '../train/train_widgets.dart' show InfoChip;
import 'markdown_text.dart';
import 'prep_controller.dart';
import 'prep_widgets.dart';
import 'track_screen.dart' show prepRoute;

/// Revises [lessons], or the lessons due today.
Future<void> openRevision(BuildContext context, {List<PrepLessonRow>? lessons}) async {
  final prep = PrepScope.of(context);
  final list = lessons ?? prep.dueLessons;
  if (list.isEmpty) {
    final next = prep.nextReviewLesson;
    showKSnack(
      context,
      next == null
          ? 'Nothing to revise yet. Finished lessons come back here.'
          : 'Nothing due today. Next: ${next.title}, ${fmtShortDate(parseDateKey(next.nextReview!))}',
      icon: Icons.replay_rounded,
    );
    return;
  }
  await Navigator.of(context).push(RevisionScreen.route([for (final l in list) l.id]));
}

/// Revision, one lesson at a time: each interview card (question first,
/// then the answer) rated Got it, Shaky or Missed; a lesson without cards
/// is recalled as a whole. The ratings set when each lesson comes back.
class RevisionScreen extends StatefulWidget {
  const RevisionScreen({super.key, required this.lessonIds});

  final List<String> lessonIds;

  static Route<void> route(List<String> lessonIds) => prepRoute(RevisionScreen(lessonIds: lessonIds));

  @override
  State<RevisionScreen> createState() => _RevisionScreenState();
}

class _RevisionScreenState extends State<RevisionScreen> {
  late final PrepController _prep = PrepScope.of(context);
  late final DateTime _startedAt;

  int _lesson = 0;
  int _card = 0;
  bool _revealed = false;
  bool _saving = false;

  /// The cards of the lesson on screen, fixed when it opens.
  List<PrepCardRow> _cards = const [];
  final _results = <String, Recall>{};

  /// Totals for the summary.
  final _counts = {for (final r in Recall.values) r: 0};
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _startedAt = ClockScope.of(context).now;
    _load(0);
  }

  PrepLessonRow? get _current => _lesson < widget.lessonIds.length ? _prep.lessonById(widget.lessonIds[_lesson]) : null;

  /// Moves to lesson [i], skipping any deleted meanwhile.
  void _load(int i) {
    while (i < widget.lessonIds.length && _prep.lessonById(widget.lessonIds[i]) == null) {
      i++;
    }
    _lesson = i;
    _card = 0;
    _revealed = false;
    _results.clear();
    final l = _current;
    _cards = l == null ? const [] : _prep.cardsForReview(l.id);
    if (l == null) _finish();
  }

  void _open(int i) => setState(() => _load(i));

  Future<void> _rate(Recall r) async {
    if (_saving) return;
    HapticFeedback.selectionClick();
    _counts[r] = _counts[r]! + 1;
    final l = _current!;
    if (_cards.isNotEmpty) {
      _results[_cards[_card].id] = r;
      if (_card + 1 < _cards.length) {
        setState(() {
          _card++;
          _revealed = false;
        });
        return;
      }
    }
    _saving = true;
    await _prep.reviewLesson(l, Map.of(_results), overall: _cards.isEmpty ? r : null);
    _saving = false;
    if (mounted) _open(_lesson + 1);
  }

  /// Time spent revising counts as study, unless a focus block is running.
  Future<void> _finish() async {
    if (_finished) return;
    _finished = true;
    final today = TodayScope.of(context);
    final minutes = ClockScope.of(context).now.difference(_startedAt).inMinutes;
    if (minutes >= 2 && _prep.live == null) {
      await today.logStudy(
        day: dayOf(_startedAt),
        minutes: minutes,
        lesson: _prep.lessonById(widget.lessonIds.first),
        mode: FocusMode.revise,
      );
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final k = context.k;
    final total = widget.lessonIds.length;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 20),
          child: ListenableBuilder(
            listenable: _prep,
            builder: (context, _) {
              final l = _current;
              return Column(
                children: [
                  Row(
                    children: [
                      GlassCard(
                        radius: 22,
                        padding: const EdgeInsets.all(9),
                        onTap: () => Navigator.pop(context),
                        child: Icon(Icons.close_rounded, color: k.ink, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text('Revision', style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      if (l != null)
                        Text('${_lesson + 1} of $total',
                            style: context.text.labelLarge?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  KProgressBar(value: total == 0 ? 1 : _lesson / total, color: KColors.study, height: 6),
                  const SizedBox(height: 18),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: l == null
                          ? _Summary(key: const ValueKey('summary'), counts: _counts, lessons: total)
                          : _cards.isEmpty
                              ? _Recall(key: ValueKey('r${l.id}'), lesson: l, revealed: _revealed)
                              : _Card(
                                  key: ValueKey('c${_cards[_card].id}'),
                                  lesson: l,
                                  card: _cards[_card],
                                  index: _card,
                                  count: _cards.length,
                                  revealed: _revealed,
                                ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (l == null)
                    PillButton(
                      label: 'Done',
                      icon: Icons.check_rounded,
                      color: KColors.study,
                      filled: true,
                      onTap: () => Navigator.pop(context),
                    )
                  else if (!_revealed)
                    SizedBox(
                      width: double.infinity,
                      child: PillButton(
                        label: _cards.isEmpty ? 'Check my notes' : 'Show answer',
                        icon: Icons.visibility_rounded,
                        color: KColors.study,
                        filled: true,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          setState(() => _revealed = true);
                        },
                      ),
                    )
                  else
                    Row(
                      children: [
                        for (final (r, color, icon) in const [
                          (Recall.missed, KColors.danger, Icons.close_rounded),
                          (Recall.shaky, KColors.protein, Icons.help_outline_rounded),
                          (Recall.gotIt, KColors.success, Icons.check_rounded),
                        ]) ...[
                          if (r != Recall.missed) const SizedBox(width: 8),
                          Expanded(
                            child: PillButton(
                              label: r.label,
                              icon: icon,
                              color: color,
                              filled: r == Recall.gotIt,
                              onTap: () => _rate(r),
                            ),
                          ),
                        ],
                      ],
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LessonHeader extends StatelessWidget {
  const _LessonHeader({required this.lesson, this.trailing});

  final PrepLessonRow lesson;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final prep = PrepScope.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(prep.placeOf(lesson).toUpperCase(),
                  style: context.text.labelSmall?.copyWith(color: KColors.study, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
              Text(lesson.title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.lesson,
    required this.card,
    required this.index,
    required this.count,
    required this.revealed,
  });

  final PrepLessonRow lesson;
  final PrepCardRow card;
  final int index;
  final int count;
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LessonHeader(lesson: lesson, trailing: InfoChip('Card ${index + 1} of $count')),
        const SizedBox(height: 14),
        Expanded(
          child: GlassCard(
            tint: KColors.study,
            padding: const EdgeInsets.all(18),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    sectionLabel(context, 'QUESTION'),
                    const Spacer(),
                    if (card.lastResult != null)
                      InfoChip('Last: ${card.lastResult!.label}',
                          color: card.lastResult == Recall.gotIt ? null : KColors.protein),
                  ]),
                  const SizedBox(height: 6),
                  Text.rich(inlineMarkdown(card.question, context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700), k.ink)),
                  if (revealed) ...[
                    Divider(color: k.glassBorder, height: 32),
                    sectionLabel(context, 'ANSWER'),
                    const SizedBox(height: 8),
                    MarkdownText(card.answer),
                  ] else ...[
                    const SizedBox(height: 18),
                    Text('Answer out loud first, then check.', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A lesson without cards: recall it, then check its notes.
class _Recall extends StatelessWidget {
  const _Recall({super.key, required this.lesson, required this.revealed});

  final PrepLessonRow lesson;
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final notes = lesson.notes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LessonHeader(lesson: lesson),
        const SizedBox(height: 14),
        Expanded(
          child: GlassCard(
            tint: KColors.study,
            padding: const EdgeInsets.all(18),
            child: !revealed
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const IconBubble(icon: Icons.psychology_alt_rounded, color: KColors.study, size: 56),
                      const SizedBox(height: 14),
                      Text('What do you remember?',
                          textAlign: TextAlign.center, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text(
                        'Explain ${lesson.title} out loud: what it is, how it works inside, a common mistake and an interview question.',
                        textAlign: TextAlign.center,
                        style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                      ),
                    ],
                  )
                : notes == null
                    ? Center(
                        child: Text(
                          'No notes saved for this lesson. Import your notes file from the track menu to check against them.',
                          textAlign: TextAlign.center,
                          style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                        ),
                      )
                    : ListView(children: markdownBlocks(context, notes)),
          ),
        ),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({super.key, required this.counts, required this.lessons});

  final Map<Recall, int> counts;
  final int lessons;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final next = prep.nextReviewLesson;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const IconBubble(icon: Icons.emoji_events_rounded, color: KColors.study, size: 72),
        const SizedBox(height: 14),
        Text('$lessons ${lessons == 1 ? 'lesson' : 'lessons'} revised',
            style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final (r, color) in const [(Recall.gotIt, KColors.success), (Recall.shaky, KColors.protein), (Recall.missed, KColors.danger)])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: [
                    Text('${counts[r]}', style: numberStyle(context, 30, color: color)),
                    Text(r.label, style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          'Missed and shaky ones come back sooner.'
          '${next == null ? '' : ' Next: ${next.title}, ${fmtShortDate(parseDateKey(next.nextReview!))}.'}',
          textAlign: TextAlign.center,
          style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
        ),
      ],
    );
  }
}

// ---- Notes and Q&A of one lesson ----

/// A lesson's saved notes and its interview cards.
class LessonNotesScreen extends StatelessWidget {
  const LessonNotesScreen({super.key, required this.lessonId});

  final String lessonId;

  static Route<void> route(String lessonId) => prepRoute(LessonNotesScreen(lessonId: lessonId));

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: prep,
          builder: (context, _) {
            final l = prep.lessonById(lessonId);
            if (l == null) return const SizedBox.shrink();
            final cards = prep.cardsOf(l.id);
            return ListView(
              padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
              children: [
                Row(
                  children: [
                    GlassCard(
                      radius: 22,
                      padding: const EdgeInsets.all(9),
                      onTap: () => Navigator.pop(context),
                      child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _LessonHeader(lesson: l)),
                  ],
                ),
                const SizedBox(height: 14),
                if (l.doneAt != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: PillButton(
                      label: 'Revise now',
                      icon: Icons.replay_rounded,
                      color: KColors.study,
                      filled: true,
                      onTap: () => openRevision(context, lessons: [l]),
                    ),
                  ),
                if (cards.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  sectionLabel(context, 'INTERVIEW Q&A · ${cards.length}'),
                  const SizedBox(height: 8),
                  GlassCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (final c in cards)
                          Theme(
                            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                            child: ExpansionTile(
                              tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                              iconColor: KColors.study,
                              collapsedIconColor: k.inkMuted,
                              title: Text.rich(
                                  inlineMarkdown(c.question, context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w700), k.ink)),
                              subtitle: c.lastResult == null
                                  ? null
                                  : Text('Last: ${c.lastResult!.label}${c.missedCount > 0 ? ' · missed ${c.missedCount}×' : ''}',
                                      style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                              children: [MarkdownText(c.answer)],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                sectionLabel(context, 'NOTES'),
                const SizedBox(height: 8),
                GlassCard(
                  padding: const EdgeInsets.all(16),
                  child: l.notes == null
                      ? Text('No notes yet. Import your notes file from the track menu.',
                          style: context.text.bodyMedium?.copyWith(color: k.inkMuted))
                      : MarkdownText(l.notes!),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
