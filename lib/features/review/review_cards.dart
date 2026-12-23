import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../domain/progress.dart';
import '../../domain/schedule_types.dart';
import '../../domain/week_review.dart';
import '../../state/app_state.dart';
import '../prep/prep_widgets.dart' show sectionLabel;
import '../progress/progress_charts.dart';
import '../progress/progress_data.dart';
import '../today/data/today_controller.dart';
import 'review_controller.dart';
import 'review_data.dart';
import 'review_flow_screen.dart';
import 'review_widgets.dart';

/// Keeps one [ProgressData] for a card, so day records are worked out once.
mixin _ProgressDataOwner<T extends StatefulWidget> on State<T> {
  ProgressData? _data;

  ProgressData get data => _data!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _data ??= ProgressData(AppScope.read(context), TodayScope.of(context), ClockScope.of(context));
  }
}

void _open(BuildContext context, DateTime week) {
  HapticFeedback.selectionClick();
  Navigator.of(context).push(ReviewFlowScreen.route(week));
}

/// A Day Score's colour on the consistency ramp.
Color _scoreFill(BuildContext context, int score) {
  final bin = scoreBin(score);
  return bin == 0 ? context.k.track : scoreRamp(context)[bin - 1];
}

// ---- Today: the invitation ----

/// Today's invitation to the weekly review, "Your week in review · 3 min",
/// from Sunday 5 PM until Monday night while that week isn't reviewed. It
/// shows the week's Day Scores and its highlight; a tap opens the review.
/// Shows nothing at other times, or without a [ReviewScope] above it.
class ReviewPromptCard extends StatefulWidget {
  const ReviewPromptCard({super.key});

  @override
  State<ReviewPromptCard> createState() => _ReviewPromptCardState();
}

class _ReviewPromptCardState extends State<ReviewPromptCard> with _ProgressDataOwner {
  @override
  Widget build(BuildContext context) {
    final reviews = ReviewScope.maybeWatch(context);
    if (reviews == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: ClockScope.of(context).minutes,
      builder: (context, now, _) {
        final week = reviews.dueWeek(now);
        if (week == null) return const SizedBox.shrink();
        final draft = reviews.reviewOf(week);
        return _PromptBody(
          week: week,
          summary: summarizeWeek(data, week),
          started: draft != null && !draft.isBlank,
        );
      },
    );
  }
}

class _PromptBody extends StatelessWidget {
  const _PromptBody({required this.week, required this.summary, required this.started});

  final DateTime week;
  final WeekSummary summary;

  /// A draft was saved part way.
  final bool started;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final s = summary;
    final avg = s.averageScore;
    final line = s.highlight;
    return GlassCard(
      tint: reviewAccent,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      onTap: () => _open(context, week),
      child: Semantics(
        button: true,
        label: 'Your week in review, about 3 minutes. ${started ? 'Continue' : 'Start'} the review of ${weekRange(week)}.',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconBubble(icon: Icons.auto_awesome_rounded, color: reviewAccent, size: 46),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Your week in review · 3 min',
                          style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        started
                            ? 'Pick up where you left off.'
                            : 'See your week, note what went well and choose one focus.',
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (!s.isEmpty) ...[
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: _MiniWeek(week: week, days: s.days)),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(avg == null ? '–' : '${avg.round()}',
                          style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                      Text('average', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                    ],
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    line == null ? weekRange(week) : line.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(color: k.ink, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 12),
                PillButton(
                  label: started ? 'Continue' : 'Start',
                  icon: Icons.arrow_forward_rounded,
                  color: reviewDeep,
                  filled: true,
                  onTap: () => _open(context, week),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The week's Day Scores as seven small cells with their day letters.
class _MiniWeek extends StatelessWidget {
  const _MiniWeek({required this.week, required this.days});

  final DateTime week;
  final List<DayRecord?> days;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Row(
      children: [
        for (var i = 0; i < 7; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            child: Column(
              children: [
                Container(
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: days[i] == null ? null : heatColor(context, days[i]),
                    borderRadius: BorderRadius.circular(7),
                    border: days[i] == null
                        ? Border.all(color: k.track)
                        : (days[i]!.isToday ? Border.all(color: k.ink, width: 2) : null),
                  ),
                ),
                const SizedBox(height: 4),
                Text(DayMask.letters[i],
                    style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontSize: 10, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ---- Today: this week's focus ----

/// This week's focus and intention, chosen in last Sunday's review, with how
/// the focus area is going so far ("Water: 3 of 5 days so far"). A tap opens
/// that review. Shows nothing when last week's review chose no focus, or
/// without a [ReviewScope] above it.
class WeekFocusCard extends StatefulWidget {
  const WeekFocusCard({super.key});

  @override
  State<WeekFocusCard> createState() => _WeekFocusCardState();
}

class _WeekFocusCardState extends State<WeekFocusCard> with _ProgressDataOwner {
  @override
  Widget build(BuildContext context) {
    final reviews = ReviewScope.maybeWatch(context);
    if (reviews == null) return const SizedBox.shrink();
    final today = TodayScope.of(context);
    return ValueListenableBuilder(
      valueListenable: ClockScope.of(context).minutes,
      builder: (context, now, _) {
        final r = reviews.focusFor(now);
        if (r == null) return const SizedBox.shrink();
        return ListenableBuilder(
          listenable: today,
          builder: (context, _) => _FocusBody(review: r, progress: r.focus == null ? null : focusSoFar(data, r.focus!)),
        );
      },
    );
  }
}

class _FocusBody extends StatelessWidget {
  const _FocusBody({required this.review, required this.progress});

  final WeekReview review;
  final AreaWeek? progress;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final a = review.focus;
    final color = a == null ? reviewAccent : areaColor(context, a);
    final intention = review.hasIntention ? review.intention!.trim() : null;
    final p = progress;
    return GlassCard(
      tint: color,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      onTap: () => _open(context, review.weekStart),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBubble(icon: a == null ? Icons.flag_rounded : areaIcon(a), color: color, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    sectionLabel(context, 'THIS WEEK’S FOCUS', maxLines: 1),
                    Text(a?.label ?? 'Your intention',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ],
          ),
          if (intention != null) ...[
            const SizedBox(height: 12),
            Text('“$intention”', style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
          ],
          if (p != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                // The words beside the dots say the same for screen readers.
                ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const DayLetters(size: 14, gap: 8),
                      const SizedBox(height: 4),
                      MarkDots(marks: p.marks, color: color, size: 14, gap: 8),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${a!.label}: ${p.soFarText}',
                    textAlign: TextAlign.right,
                    style: context.text.bodyMedium?.copyWith(color: k.ink, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---- Progress: past reviews ----

/// Your weekly reviews for the Progress tab: each week's rating dots, Day
/// Score and focus, newest first; tap one to read or edit it. Offers the
/// review of the week due (or last week) when it isn't done, and leads to
/// the full list when there are more than [limit]. Shows nothing without a
/// [ReviewScope] above it.
class ReviewHistory extends StatefulWidget {
  const ReviewHistory({super.key, this.limit = 4});

  /// How many weeks to show before "See all".
  final int limit;

  @override
  State<ReviewHistory> createState() => _ReviewHistoryState();
}

class _ReviewHistoryState extends State<ReviewHistory> with _ProgressDataOwner {
  /// The week to offer: the one due now, or else last week, when it isn't
  /// reviewed and has something tracked.
  DateTime? _pending(ReviewController reviews, DateTime now) {
    final monday = weekStart(now);
    final week = reviewWeekAt(now) ?? DateTime(monday.year, monday.month, monday.day - 7);
    if (reviews.reviewOf(week)?.done ?? false) return null;
    return weekHasData(data, week) ? week : null;
  }

  @override
  Widget build(BuildContext context) {
    final reviews = ReviewScope.maybeWatch(context);
    if (reviews == null) return const SizedBox.shrink();
    // The week on offer changes with the time (Sunday 5 PM, Monday night).
    return ValueListenableBuilder(
      valueListenable: ClockScope.of(context).minutes,
      builder: (context, now, _) => _body(context, reviews, now),
    );
  }

  Widget _body(BuildContext context, ReviewController reviews, DateTime now) {
    final k = context.k;
    final history = reviews.history;
    final pending = reviews.loaded ? _pending(reviews, now) : null;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: sectionLabel(context, 'WEEKLY REVIEWS', maxLines: 1)),
              if (history.length > widget.limit)
                TextButton(
                  onPressed: () => Navigator.of(context).push(ReviewHistoryScreen.route()),
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: k.ink),
                  child: Text('See all ${history.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (pending != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _PendingRow(week: pending, draft: reviews.reviewOf(pending), now: now),
            ),
          if (history.isEmpty && pending == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 4, 2, 12),
              child: Text(
                'Each Sunday evening, a short review of your week shows on Today. Your reviews collect here.',
                style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
              ),
            ),
          for (final r in history.take(widget.limit))
            ReviewHistoryRow(review: r, average: weekAverage(data, r.weekStart)),
        ],
      ),
    );
  }
}

/// The week waiting to be reviewed, as a row that opens it.
class _PendingRow extends StatelessWidget {
  const _PendingRow({required this.week, required this.draft, required this.now});

  final DateTime week;
  final WeekReview? draft;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final thisWeek = dateKey(week) == dateKey(weekStart(now));
    final started = draft != null && !draft!.isBlank;
    return Material(
      color: reviewAccent.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(context, week),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
          child: Row(
            children: [
              const IconBubble(icon: Icons.auto_awesome_rounded, color: reviewAccent, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(thisWeek ? 'Review this week' : 'Review last week',
                        style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    Text(
                      started ? '${weekRange(week)} · draft saved' : '${weekRange(week)} · about 3 min',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: k.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// One past review: its week, rating dots, Day Score and focus. A tap opens it.
class ReviewHistoryRow extends StatelessWidget {
  const ReviewHistoryRow({super.key, required this.review, required this.average});

  final WeekReview review;

  /// The week's average Day Score, from your history.
  final double? average;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final r = review;
    final avg = average?.round();
    final fill = avg == null ? k.track : _scoreFill(context, avg);
    final focus = [
      if (r.focus != null) 'Focus: ${r.focus!.label}',
      if (r.hasIntention) r.intention!.trim(),
    ].join(' · ');
    return Semantics(
      button: true,
      label: 'Week of ${weekRange(r.weekStart)}. ${feelWord(r.rating) ?? 'Not rated'}.'
          '${avg == null ? '' : ' Day Score $avg.'}${focus.isEmpty ? '' : ' $focus.'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _open(context, r.weekStart),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(12)),
                // "100" with large text shrinks to stay inside the square.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(avg == null ? '–' : '$avg',
                      maxLines: 1,
                      style: context.text.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: avg == null || scoreBin(avg) == 0 ? k.inkMuted : inkOn(fill),
                      )),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(weekRange(r.weekStart),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(width: 10),
                        RatingDots(rating: r.rating, size: 7),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      focus.isEmpty ? (feelWord(r.rating) ?? 'No focus chosen') : focus,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
              if (r.focus case final a?) ...[
                const SizedBox(width: 8),
                Icon(areaIcon(a), size: 18, color: areaColor(context, a)),
              ],
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: k.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every weekly review, newest first.
class ReviewHistoryScreen extends StatefulWidget {
  const ReviewHistoryScreen({super.key});

  /// The full list, rising gently into view.
  static Route<void> route() => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const ReviewHistoryScreen(),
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
  State<ReviewHistoryScreen> createState() => _ReviewHistoryScreenState();
}

class _ReviewHistoryScreenState extends State<ReviewHistoryScreen> with _ProgressDataOwner {
  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    final history = ReviewScope.watch(context).history;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, 16),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Semantics(
                      button: true,
                      label: 'Back',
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
                      child: Text('Weekly reviews',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, pad.bottom + 32),
              sliver: SliverList.builder(
                itemCount: history.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: StaggeredEntrance(
                    index: i < 8 ? i : 0,
                    child: GlassCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ReviewHistoryRow(
                        review: history[i],
                        average: weekAverage(data, history[i].weekStart),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
