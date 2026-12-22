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
import '../../domain/interviews.dart';
import '../../domain/prep_types.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../prep/markdown_text.dart';
import '../prep/prep_controller.dart';
import '../prep/prep_log_sheets.dart' show showNotesImport;
import '../prep/prep_widgets.dart' show ProgressRing, sectionLabel, trackIcon;
import '../prep/revision_screen.dart' show RevisionScreen;
import '../prep/track_screen.dart' show prepRoute;
import '../today/data/today_controller.dart';
import '../train/train_widgets.dart' show InfoChip;
import 'interview_widgets.dart';
import 'mock_session.dart';

/// The setting that remembers how many questions you like to be asked.
const mockLengthKey = 'interviews_mock_length';

/// A mock interview: questions from a track's flash cards, one at a time,
/// answered out loud against a timer, then checked and rated. Ratings move
/// the cards along their revision schedule, as in revision, and the score
/// is saved with your other Prep scores.
class MockInterviewScreen extends StatefulWidget {
  const MockInterviewScreen({super.key, this.trackId, this.questions});

  /// The track to ask from; without one, the current track is offered.
  final String? trackId;

  /// How many questions. Given, the interview starts straight away.
  final int? questions;

  static Route<void> route({String? trackId, int? questions}) =>
      prepRoute(MockInterviewScreen(trackId: trackId, questions: questions));

  @override
  State<MockInterviewScreen> createState() => _MockInterviewScreenState();
}

class _MockInterviewScreenState extends State<MockInterviewScreen> {
  late final PrepController _prep = PrepScope.of(context);
  late final OjasClock _clock = ClockScope.of(context);

  String? _trackId;
  late int _length;
  MockSession? _session;
  int _i = 0;
  bool _revealed = false;
  DateTime _shownAt = DateTime(2000);

  /// How long the answer took, fixed when it is revealed.
  Duration? _answerTime;

  /// When the interview ended, for the time it took.
  DateTime? _endedAt;

  /// The score and study time are saved.
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    final saved = AppScope.maybeRead(context)?.settings.number(mockLengthKey, 10) ?? 10;
    _length = widget.questions ?? (mockLengths.contains(saved) ? saved : 10);
    _trackId = _pickTrack(widget.trackId);
    if (widget.questions != null) _begin(remember: false);
  }

  bool _hasCards(String id) => _prep.itemsOf(id).any((l) => _prep.cardsOf(l.id).isNotEmpty);

  /// [preferred] when it has cards, else the current track, else any with cards.
  String? _pickTrack(String? preferred) {
    if (preferred != null && _prep.trackById(preferred) != null && _hasCards(preferred)) return preferred;
    final current = _prep.currentTrack;
    if (current != null && _hasCards(current.id)) return current.id;
    return _prep.orderedTracks.where((t) => _hasCards(t.id)).firstOrNull?.id;
  }

  /// Picks the questions; true when there are any.
  bool _begin({bool remember = true}) {
    final id = _trackId;
    if (id == null) return false;
    final now = _clock.now;
    final s = MockSession.start(_prep, id, _length, now);
    if (s == null) return false;
    if (remember) AppScope.maybeRead(context)?.setSetting(mockLengthKey, _length);
    _session = s;
    _i = 0;
    _revealed = false;
    _answerTime = null;
    _shownAt = now;
    _endedAt = null;
    _saved = false;
    return true;
  }

  void _start({bool remember = true}) {
    HapticFeedback.mediumImpact();
    setState(() => _begin(remember: remember));
  }

  void _reveal() {
    HapticFeedback.lightImpact();
    setState(() {
      _revealed = true;
      _answerTime = _clock.now.difference(_shownAt);
    });
  }

  void _rate(Recall r) {
    final s = _session;
    if (s == null || s.isOver || !_revealed) return;
    HapticFeedback.selectionClick();
    s.rate(s.cards[_i], r, _clock.now);
    if (_i + 1 < s.cards.length) {
      setState(() {
        _i++;
        _revealed = false;
        _answerTime = null;
        _shownAt = _clock.now;
      });
    } else {
      _finish();
    }
  }

  /// Scores what was answered and counts the time as study, unless a focus
  /// block is running.
  Future<void> _finish() async {
    final s = _session;
    if (s == null || s.isOver) return;
    final now = _clock.now;
    final lesson = _prep.lessonById(s.cards.first.lessonId);
    final today = context.getInheritedWidgetOfExactType<TodayScope>()?.notifier;
    final saving = s.finish(now);
    setState(() => _endedAt = now);
    await saving;
    final minutes = now.difference(s.startedAt).inMinutes;
    if (s.answered > 0 && minutes >= 2 && _prep.live == null) {
      final day = dayOf(s.startedAt);
      if (today != null) {
        await today.logStudy(day: day, minutes: minutes, lesson: lesson, mode: FocusMode.revise);
      } else {
        await _prep.logTime(day: day, minutes: minutes, lesson: lesson, mode: FocusMode.revise);
      }
    }
    if (mounted) setState(() => _saved = true);
  }

  /// Closing part-way asks first, so answers are not lost by accident.
  Future<void> _askToEnd() async {
    final s = _session;
    if (s == null || s.isOver || s.answered == 0) {
      Navigator.of(context).pop();
      return;
    }
    final end = await showGlassSheet<bool>(
      context,
      tint: KColors.study,
      builder: (_) => _EndSheet(answered: s.answered, total: s.cards.length),
    );
    if (end == true) await _finish();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final s = _session;
    return PopScope(
      canPop: s == null || s.isOver || s.answered == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _askToEnd();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: AmbientBackground(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 20),
            child: ListenableBuilder(
              listenable: _prep,
              builder: (context, _) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: s == null
                    ? _setup(context)
                    : s.isOver
                        ? _end(context, s)
                        : _asking(context, s),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---- Setup ----

  Widget _setup(BuildContext context) {
    final k = context.k;
    if (_trackId == null || _prep.trackById(_trackId) == null || !_hasCards(_trackId!)) {
      _trackId = _pickTrack(null);
    }
    final tracks = [for (final t in _prep.orderedTracks) if (_hasCards(t.id)) t];
    final weakIn = {
      for (final t in tracks)
        t.id: cardsOfTrack(_prep, t.id).where((c) => c.lastResult == Recall.missed || c.lastResult == Recall.shaky).length,
    };
    final cardCount = _trackId == null ? 0 : cardsOfTrack(_prep, _trackId!).length;
    return Column(
      key: const ValueKey('setup'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            GlassIconButton(icon: Icons.close_rounded, label: 'Close', onTap: () => Navigator.maybePop(context)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Mock interview',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              GlassCard(
                tint: KColors.study,
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const IconBubble(icon: Icons.record_voice_over_rounded, color: KColors.study, size: 48),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Practise like the real thing',
                            style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Questions come from your flash cards, shaky and missed ones first. Answer out loud '
                            'before you look, then rate yourself honestly.',
                            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (tracks.isEmpty)
                _NoCards(trackId: _prep.currentTrack?.id ?? _prep.orderedTracks.firstOrNull?.id)
              else ...[
                const InterviewLabel('Ask from'),
                for (final t in tracks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _TrackOption(
                      track: t,
                      cards: cardsOfTrack(_prep, t.id).length,
                      weak: weakIn[t.id] ?? 0,
                      selected: t.id == _trackId,
                      onTap: () => setState(() => _trackId = t.id),
                    ),
                  ),
                const SizedBox(height: 10),
                const InterviewLabel('Questions'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final n in mockLengths)
                      ChoicePill(
                        label: '$n questions',
                        color: KColors.study,
                        selected: _length == n,
                        onTap: () => setState(() => _length = n),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    cardCount > 0 && cardCount < _length
                        ? 'This track has $cardCount ${cardCount == 1 ? 'card' : 'cards'}, so you get all of them.'
                        : 'About ${_length * 2} min, up to two minutes a question.',
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (tracks.isNotEmpty) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: TallPill(
              label: 'Start',
              icon: Icons.play_arrow_rounded,
              color: KColors.study,
              filled: true,
              onTap: _start,
            ),
          ),
        ],
      ],
    );
  }

  // ---- Asking ----

  Widget _asking(BuildContext context, MockSession s) {
    final k = context.k;
    final card = s.cards[_i];
    final lesson = _prep.lessonById(card.lessonId);
    return Column(
      key: const ValueKey('asking'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            GlassIconButton(icon: Icons.close_rounded, label: 'End the mock interview', onTap: _askToEnd),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Question ${_i + 1} of ${s.cards.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    s.track.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _AnswerTimer(key: ValueKey('t${card.id}'), shownAt: _shownAt, frozen: _answerTime),
          ],
        ),
        const SizedBox(height: 12),
        KProgressBar(value: _i / s.cards.length, color: KColors.study, height: 6),
        const SizedBox(height: 16),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            child: _QuestionCard(key: ValueKey(card.id), card: card, lesson: lesson, revealed: _revealed),
          ),
        ),
        const SizedBox(height: 14),
        if (!_revealed)
          SizedBox(
            width: double.infinity,
            child: TallPill(
              label: 'Reveal answer',
              icon: Icons.visibility_rounded,
              color: KColors.study,
              filled: true,
              onTap: _reveal,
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
                  child: _RateButton(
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
  }

  // ---- The end ----

  Widget _end(BuildContext context, MockSession s) {
    final k = context.k;
    final counts = s.counts;
    final minutes = (_endedAt ?? _clock.now).difference(s.startedAt).inMinutes;
    final weak = [
      for (final w in s.weak)
        if (_prep.lessonById(w.lessonId) case final l?) (w, l),
    ];
    final pct = (s.fraction * 100).round();
    final verdict = s.answered == 0
        ? 'Nothing answered, so nothing was saved.'
        : s.fraction >= 0.8
            ? 'Interview ready on these.'
            : s.fraction >= 0.5
                ? 'Getting there. A few need another look.'
                : 'Worth another pass through your notes first.';
    return Column(
      key: const ValueKey('end'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            GlassIconButton(icon: Icons.close_rounded, label: 'Close', onTap: () => Navigator.maybePop(context)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'How it went',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              Center(
                child: ProgressRing(
                  fraction: s.fraction,
                  size: 136,
                  stroke: 10,
                  colors: s.fraction >= 0.5
                      ? const [Color(0xFF5EEAD4), KColors.study]
                      : const [KColors.protein, KColors.streak],
                  // With large text the score shrinks to stay inside the
                  // ring instead of breaking onto lines that spill out.
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$pct%', maxLines: 1, style: numberStyle(context, 34)),
                          Text('score', maxLines: 1, style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '${fmtPoints(s.points)} of ${s.answered}',
                textAlign: TextAlign.center,
                style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                verdict,
                textAlign: TextAlign.center,
                style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 28,
                runSpacing: 8,
                children: [
                  for (final (r, color) in const [
                    (Recall.gotIt, KColors.success),
                    (Recall.shaky, KColors.protein),
                    (Recall.missed, KColors.danger),
                  ])
                    Column(
                      children: [
                        Text('${counts[r]}', style: numberStyle(context, 28, color: color)),
                        Text(r.label, style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                minutes < 1 ? 'Took under a minute' : 'Took ${roundLength(minutes)}',
                textAlign: TextAlign.center,
                style: context.text.labelLarge?.copyWith(color: k.inkMuted),
              ),
              if (weak.isNotEmpty) ...[
                const SizedBox(height: 18),
                GlassCard(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const InterviewLabel('Go over these'),
                      for (final (w, l) in weak.take(5))
                        Padding(
                          padding: const EdgeInsets.only(left: 6, bottom: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                    ),
                                    Text(
                                      _prep.placeOf(l),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.text.labelSmall?.copyWith(color: k.inkMuted),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              InfoChip(
                                [
                                  if (w.missed > 0) '${w.missed} missed',
                                  if (w.shaky > 0) '${w.shaky} shaky',
                                ].join(' · '),
                                color: w.missed > 0 ? KColors.danger : KColors.protein,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (s.answered > 0)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 300),
                      opacity: _saved ? 1 : 0.4,
                      child: Icon(
                        _saved ? Icons.cloud_done_rounded : Icons.cloud_upload_rounded,
                        size: 16,
                        color: k.inkMuted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _saved
                            ? 'Saved to your Prep scores. Missed and shaky cards come back sooner.'
                            : 'Saving…',
                        textAlign: TextAlign.center,
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (weak.isNotEmpty)
              TallPill(
                label: 'Revise these',
                icon: Icons.replay_rounded,
                color: KColors.study,
                filled: true,
                onTap: () => Navigator.of(context).pushReplacement(
                  RevisionScreen.route([for (final (_, l) in weak) l.id]),
                ),
              ),
            TallPill(
              label: 'Go again',
              icon: Icons.refresh_rounded,
              color: KColors.study,
              onTap: () => _start(remember: false),
            ),
            TallPill(
              label: 'Done',
              icon: Icons.check_rounded,
              color: KColors.study,
              filled: weak.isEmpty,
              onTap: () => Navigator.maybePop(context),
            ),
          ],
        ),
      ],
    );
  }
}

/// Missed, Shaky or Got it: a pill like the others, whose label shrinks to
/// fit when large text leaves three side by side too little room.
class _RateButton extends StatelessWidget {
  const _RateButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.white : context.k.ink;
    return Semantics(
      button: true,
      child: Material(
        color: filled ? color : color.withValues(alpha: 0.18),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w700),
                      ),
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

/// How long the answer is taking, as a ring that fills over two minutes and
/// turns amber after.
class _AnswerTimer extends StatelessWidget {
  const _AnswerTimer({super.key, required this.shownAt, required this.frozen});

  final DateTime shownAt;
  final Duration? frozen;

  Widget _ring(BuildContext context, Duration d) {
    final over = d.inSeconds >= mockAnswerSec;
    final text = '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    return Semantics(
      label: 'Time on this question, $text',
      excludeSemantics: true,
      child: ProgressRing(
        fraction: math.min(1, d.inSeconds / mockAnswerSec),
        size: 54,
        stroke: 5,
        colors: over ? const [KColors.protein, KColors.streak] : const [Color(0xFF5EEAD4), KColors.study],
        child: Text(
          text,
          textScaler: TextScaler.noScaling,
          style: numberStyle(context, 13, weight: FontWeight.w800, color: over ? KColors.protein : null),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = frozen;
    if (f != null) return _ring(context, f);
    final clock = ClockScope.of(context);
    return ValueListenableBuilder<DateTime>(
      valueListenable: clock.seconds,
      builder: (context, now, _) {
        final d = now.difference(shownAt);
        return _ring(context, d.isNegative ? Duration.zero : d);
      },
    );
  }
}

/// The question, and once revealed the answer.
class _QuestionCard extends StatelessWidget {
  const _QuestionCard({super.key, required this.card, required this.lesson, required this.revealed});

  final PrepCardRow card;
  final PrepLessonRow? lesson;
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final l = lesson;
    return GlassCard(
      tint: KColors.study,
      padding: const EdgeInsets.all(18),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (l != null) ...[
              Text(
                prep.placeOf(l).toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelSmall?.copyWith(
                  color: KColors.study,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              Text(
                l.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              Divider(color: k.glassBorder, height: 26),
            ],
            // With large text the chip drops below the label instead of
            // running off the card.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                sectionLabel(context, 'QUESTION'),
                if (card.lastResult case final last? when last != Recall.gotIt)
                  TopicChip('Last time: ${last.label.toLowerCase()}', color: KColors.protein),
              ],
            ),
            const SizedBox(height: 6),
            Text.rich(
              inlineMarkdown(card.question, context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700), k.ink),
            ),
            if (revealed) ...[
              Divider(color: k.glassBorder, height: 32),
              sectionLabel(context, 'ANSWER'),
              const SizedBox(height: 8),
              MarkdownText(card.answer),
            ] else ...[
              const SizedBox(height: 18),
              Text(
                'Answer out loud, as you would in the room. Then check.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A track to ask from, with its card count.
class _TrackOption extends StatelessWidget {
  const _TrackOption({
    required this.track,
    required this.cards,
    required this.weak,
    required this.selected,
    required this.onTap,
  });

  final PrepTrackRow track;
  final int cards;

  /// Cards last missed or shaky.
  final int weak;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      button: true,
      selected: selected,
      child: GlassCard(
        tint: selected ? KColors.study : null,
        padding: const EdgeInsets.all(12),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Row(
          children: [
            IconBubble(icon: trackIcon(track.iconKey), color: KColors.study, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '$cards ${cards == 1 ? 'card' : 'cards'}${weak > 0 ? ' · $weak shaky or missed' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              color: selected ? KColors.study : k.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// What to do when no track has flash cards yet.
class _NoCards extends StatelessWidget {
  const _NoCards({required this.trackId});

  /// The track to import notes into, if there is one.
  final String? trackId;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final id = trackId;
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          const IconBubble(icon: Icons.style_rounded, color: KColors.study, size: 52),
          const SizedBox(height: 12),
          Text(
            'No flash cards yet',
            textAlign: TextAlign.center,
            style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            id == null
                ? 'Add a track in Prep and import your notes. Each question in them becomes a card to be asked.'
                : 'Import your notes into a track. Questions written as "### Q1. …" become cards to be asked.',
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
          if (id != null) ...[
            const SizedBox(height: 14),
            TallPill(
              label: 'Import notes',
              icon: Icons.upload_file_rounded,
              color: KColors.study,
              filled: true,
              onTap: () => showNotesImport(context, id),
            ),
          ],
        ],
      ),
    );
  }
}

/// "End the mock interview?" with Keep going and End and score.
class _EndSheet extends StatelessWidget {
  const _EndSheet({required this.answered, required this.total});

  final int answered;
  final int total;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const SizedBox(height: 16),
            Text(
              'End the mock interview?',
              style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'You’ve answered $answered of $total. Ending now scores those and saves them.',
              style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TallPill(
                  label: 'Keep going',
                  color: KColors.study,
                  onTap: () => Navigator.pop(context, false),
                ),
                TallPill(
                  label: 'End and score',
                  icon: Icons.flag_rounded,
                  color: KColors.study,
                  filled: true,
                  onTap: () => Navigator.pop(context, true),
                ),
              ],
            ),
          ],
        ),
      );
}
