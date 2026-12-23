import 'dart:async';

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
import 'review_widgets.dart';

/// Opens the review of [week] (its Monday). Without one it opens the week
/// due now; earlier on a Sunday (a reminder set before 5 PM) this week, and
/// on other days last week.
Future<void> openWeekReview(BuildContext context, {DateTime? week}) {
  final now = ClockScope.of(context).now;
  final monday = weekStart(now);
  final target = week ??
      reviewWeekAt(now) ??
      (now.weekday == DateTime.sunday ? monday : DateTime(monday.year, monday.month, monday.day - 7));
  return Navigator.of(context).push(ReviewFlowScreen.route(target));
}

/// The Sunday weekly review: a few calm steps (the week in numbers, how it
/// felt, what went well, what to change, one focus for the week ahead) and then
/// a summary. Swipe, or use Next and Back.
///
/// Saving at the last step marks the review done. Leaving part way keeps
/// what you wrote as a draft, so you can pick it up later. Opening a
/// finished review shows its summary, ready to edit.
class ReviewFlowScreen extends StatefulWidget {
  const ReviewFlowScreen({super.key, required this.week});

  /// Monday of the week to review (any day of the week finds its Monday).
  final DateTime week;

  /// The review of the week starting [weekStart], rising gently into view.
  static Route<void> route(DateTime weekStart) => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => ReviewFlowScreen(week: weekStart),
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
  State<ReviewFlowScreen> createState() => _ReviewFlowScreenState();
}

class _ReviewFlowScreenState extends State<ReviewFlowScreen> {
  static const _stepCount = 5;

  PageController _pages = PageController();

  /// Page controllers replaced on the way back from the summary, disposed
  /// at the end (the old page view may still be fading out).
  final _retired = <PageController>[];
  final _wentWell = TextEditingController();
  final _toChange = TextEditingController();
  final _intention = TextEditingController();
  late final ReviewController _reviews;
  late final WeekSummary _summary;
  bool _started = false;

  int _step = 0;
  int? _rating;
  Area? _focus;

  /// What's in the database, to tell whether anything changed.
  WeekReview? _saved;

  /// Showing the summary rather than the steps.
  bool _showSummary = false;

  /// The summary follows a save made just now (not an opened review).
  bool _justSaved = false;
  bool _saving = false;

  DateTime get _week => weekStart(widget.week);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reviews = ReviewScope.of(context);
    final data = ProgressData(AppScope.read(context), TodayScope.of(context), ClockScope.of(context));
    _summary = summarizeWeek(data, _week);
    if (_reviews.reviewOf(_week) case final r?) {
      _take(r);
      _showSummary = r.done;
    }
    _reviews.addListener(_follow);
  }

  /// Puts the saved review [r] in the steps and the summary.
  void _take(WeekReview r) {
    _saved = r;
    _rating = r.rating;
    _focus = r.focus;
    _wentWell.text = r.wentWell ?? '';
    _toChange.text = r.toChange ?? '';
    _intention.text = r.intention ?? '';
  }

  /// Takes in a newer copy of this week's review while nothing here has
  /// been changed: the reviews still loading when the screen opened, a draft
  /// saved a moment later by a review screen that just closed (an alert
  /// tapped part way through opens a fresh one), or a sync. A finished
  /// review arriving at a blank screen opens to read, as it would have.
  void _follow() {
    if (!mounted || _saving) return;
    final r = _reviews.reviewOf(_week);
    if (r == null || _changed || _same(r, _saved)) return;
    final blank = _saved == null;
    setState(() {
      _take(r);
      if (blank && r.done) _showSummary = true;
    });
  }

  WeekReview get _current => WeekReview(
        weekStart: _week,
        rating: _rating,
        wentWell: _wentWell.text,
        toChange: _toChange.text,
        focus: _focus,
        intention: _intention.text,
        doneAt: _saved?.doneAt,
      );

  /// Whether [a] and [b] say the same (text compared without outer spaces).
  static bool _same(WeekReview a, WeekReview? b) {
    if (b == null) return false;
    String t(String? x) => x?.trim() ?? '';
    return a.rating == b.rating &&
        a.focus == b.focus &&
        a.done == b.done &&
        t(a.wentWell) == t(b.wentWell) &&
        t(a.toChange) == t(b.toChange) &&
        t(a.intention) == t(b.intention);
  }

  /// Something here differs from what's saved.
  bool get _changed {
    final s = _saved;
    return s == null ? !_current.isBlank : !_same(_current, s);
  }

  @override
  void dispose() {
    _reviews.removeListener(_follow);
    // Leaving part way keeps a draft (a finished review stays finished).
    if (_changed) unawaited(_reviews.save(_current).then((_) {}, onError: (Object _) {}));
    _pages.dispose();
    for (final p in _retired) {
      p.dispose();
    }
    _wentWell.dispose();
    _toChange.dispose();
    _intention.dispose();
    super.dispose();
  }

  void _go(int step) {
    FocusManager.instance.primaryFocus?.unfocus();
    _pages.animateToPage(step, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  void _next() {
    HapticFeedback.selectionClick();
    if (_step < _stepCount - 1) {
      _go(_step + 1);
    } else {
      _finish();
    }
  }

  void _back() {
    HapticFeedback.selectionClick();
    if (_step > 0) _go(_step - 1);
  }

  Future<void> _finish() async {
    if (_saving) return;
    HapticFeedback.mediumImpact();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    final review = _current;
    try {
      await _reviews.save(review, finish: true);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        showKSnack(context, 'Couldn’t save your review. Try again.', icon: Icons.error_outline_rounded);
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = WeekReview(
        weekStart: _week,
        rating: review.rating,
        wentWell: review.wentWell,
        toChange: review.toChange,
        focus: review.focus,
        intention: review.intention,
        doneAt: review.doneAt ?? ClockScope.of(context).now,
      );
      _justSaved = true;
      _showSummary = true;
    });
  }

  /// Back from the summary to the steps, at "How did it feel".
  void _edit() {
    HapticFeedback.selectionClick();
    setState(() {
      _retired.add(_pages);
      _pages = PageController(initialPage: 1);
      _step = 1;
      _showSummary = false;
    });
  }

  Future<void> _delete() async {
    HapticFeedback.mediumImpact();
    final reviews = _reviews, week = _week;
    try {
      await reviews.remove(week);
    } catch (_) {
      if (mounted) {
        showKSnack(context, 'Couldn’t delete this review. Try again.', icon: Icons.error_outline_rounded);
      }
      return;
    }
    // The text controllers are gone once the screen has closed. Otherwise
    // empty them, so there's nothing left to keep as a draft on the way out.
    if (!mounted) return;
    _saved = null;
    _rating = null;
    _focus = null;
    _wentWell.clear();
    _toChange.clear();
    _intention.clear();
    showKSnack(context, 'Review of ${weekRange(week)} deleted',
        icon: Icons.delete_outline_rounded, onAction: () => reviews.restore(week));
    Navigator.pop(context);
  }

  /// Where the saved focus will show: on Sunday it's for next week, on
  /// Monday (reviewing the week just gone) it's for this one.
  String _savedLine(DateTime now) {
    final r = _saved;
    if (r != null && (r.focus != null || r.hasIntention)) {
      final current = dateKey(weekStart(now));
      if (current == dateKey(_week)) return 'Saved. Your focus shows on Today all next week.';
      final after = DateTime(_week.year, _week.month, _week.day + 7);
      if (current == dateKey(after)) return 'Saved. Your focus shows on Today all this week.';
    }
    return 'Saved. Your next review opens on Sunday evening.';
  }

  String get _nextLabel => switch (_step) {
        1 => _rating == null ? 'Skip' : 'Next',
        2 => _wentWell.text.trim().isEmpty ? 'Skip' : 'Next',
        3 => _toChange.text.trim().isEmpty ? 'Skip' : 'Next',
        4 => 'Save review',
        _ => 'Next',
      };

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _showSummary || _step == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: AmbientBackground(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 450),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: ScaleTransition(scale: Tween(begin: 0.98, end: 1.0).animate(anim), child: child),
              ),
              child: _showSummary
                  ? KeyedSubtree(key: const ValueKey('summary'), child: _summaryView(context))
                  : KeyedSubtree(key: ValueKey(_pages), child: _stepsView(context)),
            ),
          ),
        ),
      );

  Widget _stepsView(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Column(
      children: [
        _Header(week: _week, step: _step, total: _stepCount),
        Expanded(
          child: PageView(
            controller: _pages,
            physics: const BouncingScrollPhysics(),
            onPageChanged: (i) {
              FocusManager.instance.primaryFocus?.unfocus();
              setState(() => _step = i);
            },
            children: [
              _NumbersStep(summary: _summary),
              _FeelStep(
                summary: _summary,
                rating: _rating,
                onChanged: (r) {
                  HapticFeedback.selectionClick();
                  setState(() => _rating = r == _rating ? null : r);
                },
              ),
              _TextStep(
                title: 'What went well?',
                hint: 'A line or two about what worked',
                controller: _wentWell,
                ideas: _summary.wentWellIdeas,
                prompt: _summary.highlight,
                promptLabel: 'Highlight',
                promptColor: KColors.success,
              ),
              _TextStep(
                title: 'What will you change?',
                hint: 'One thing to do differently',
                controller: _toChange,
                ideas: _summary.changeIdeas,
                prompt: _summary.watchOut,
                promptLabel: 'Watch out',
                promptColor: KColors.protein,
              ),
              _FocusStep(
                summary: _summary,
                focus: _focus,
                intention: _intention,
                onFocus: (a) {
                  HapticFeedback.selectionClick();
                  setState(() => _focus = a);
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 14 + bottom),
          child: Row(
            children: [
              AnimatedOpacity(
                duration: const Duration(milliseconds: 250),
                opacity: _step == 0 ? 0 : 1,
                child: IgnorePointer(
                  ignoring: _step == 0,
                  child: ReviewButton(label: 'Back', icon: Icons.arrow_back_rounded, onTap: _back),
                ),
              ),
              const SizedBox(width: 12),
              // The main button keeps to the room that's left, so large
              // text can't push it off the screen.
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ListenableBuilder(
                    listenable: Listenable.merge([_wentWell, _toChange]),
                    builder: (context, _) => ReviewButton(
                      primary: true,
                      label: _nextLabel,
                      icon: _step == _stepCount - 1 ? Icons.check_rounded : Icons.arrow_forward_rounded,
                      iconAfter: _step < _stepCount - 1,
                      onTap: _saving ? null : _next,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryView(BuildContext context) {
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    final saved = _saved;
    final done = saved?.doneAt;
    return Column(
      children: [
        _Header(
          week: _week,
          trailing: saved == null
              ? null
              : _RoundButton(icon: Icons.delete_outline_rounded, label: 'Delete review', onTap: _delete),
        ),
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              const Center(child: _DoneBadge()),
              const SizedBox(height: 16),
              Text(
                _justSaved ? 'Week reviewed' : 'Your review',
                textAlign: TextAlign.center,
                style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                _justSaved
                    ? _savedLine(ClockScope.of(context).now)
                    : done == null
                        ? 'Not finished yet'
                        : 'Done ${fmtShortDate(done)} at ${fmtTime(done)}',
                textAlign: TextAlign.center,
                style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
              ),
              const SizedBox(height: 20),
              StaggeredEntrance(index: 1, child: _SummaryCard(review: _current, summary: _summary)),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 14 + pad.bottom),
          child: Row(
            children: [
              ReviewButton(label: 'Edit', icon: Icons.edit_rounded, onTap: _edit),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ReviewButton(
                    primary: true,
                    label: 'Done',
                    icon: Icons.check_rounded,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.pop(context);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Close button, the week, and the steps as a segmented bar.
class _Header extends StatelessWidget {
  const _Header({required this.week, this.step, this.total = 5, this.trailing});

  final DateTime week;

  /// The step showing, or null on the summary.
  final int? step;
  final int total;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final top = MediaQuery.paddingOf(context).top;
    final s = step;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, top + 10, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _RoundButton(
                icon: Icons.close_rounded,
                label: 'Close',
                onTap: () => Navigator.maybeOf(context)?.pop(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    sectionLabel(context, 'WEEKLY REVIEW', maxLines: 1),
                    Text(
                      weekRange(week),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              if (s != null)
                Text('${s + 1} of $total',
                    style: context.text.labelLarge?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
              ?trailing,
            ],
          ),
          if (s != null) ...[
            const SizedBox(height: 14),
            Semantics(
              label: 'Step ${s + 1} of $total',
              excludeSemantics: true,
              child: Row(
                children: [
                  for (var i = 0; i < total; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeOutCubic,
                        height: 5,
                        decoration: BoxDecoration(
                          color: i < s ? reviewAccent.withValues(alpha: 0.55) : (i == s ? reviewAccent : k.track),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A round glass button with an icon only, 44 px.
class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          child: GlassCard(
            radius: 22,
            padding: const EdgeInsets.all(11),
            onTap: onTap,
            child: Icon(icon, color: context.k.ink, size: 22),
          ),
        ),
      );
}

/// A step: its question, a line under it, and what to fill in.
class _StepPage extends StatelessWidget {
  const _StepPage({required this.title, this.subtitle, required this.children});

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        children: [
          Text(title, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(subtitle!, style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted)),
            ),
          const SizedBox(height: 6),
          for (final (i, w) in children.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: StaggeredEntrance(index: i + 1, child: w),
            ),
        ],
      );
}

// ---- Step 1: the week in numbers ----

class _NumbersStep extends StatelessWidget {
  const _NumbersStep({required this.summary});

  final WeekSummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final k = context.k;
    if (s.isEmpty) {
      return _StepPage(
        title: 'Your week in numbers',
        children: [
          GlassCard(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                const IconBubble(icon: Icons.insights_rounded, color: reviewAccent),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Nothing was logged from Monday to Sunday, so there’s nothing to count. You can still note how the week went.',
                    style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final n = s.trackedDays;
    return _StepPage(
      title: 'Your week in numbers',
      subtitle: '$n ${n == 1 ? 'day' : 'days'} tracked'
          '${s.strongDays > 0 ? ' · ${s.strongDays} strong ${s.strongDays == 1 ? 'day' : 'days'}' : ''}',
      children: [
        _ScoreCard(summary: s),
        if (_Totals.any(s)) _Totals(summary: s),
        _HitsCard(summary: s),
        _LinesCard(summary: s),
      ],
    );
  }
}

/// The average Day Score with the change on the week before, and the days.
class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.summary});

  final WeekSummary summary;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final s = summary;
    final avg = s.averageScore;
    final change = s.scoreChange;
    final today = s.days.any((d) => d?.isToday ?? false);
    return GlassCard(
      tint: reviewAccent,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionLabel(context, 'DAY SCORE'),
          const SizedBox(height: 4),
          // The average on the left and the change on the right; with large
          // text the change moves to a line of its own.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (avg == null)
                    Text('–', style: numberStyle(context, 52))
                  else
                    CountUp(
                      value: avg,
                      format: (v) => '${v.round()}',
                      style: numberStyle(context, 52),
                      semanticsLabel: 'Average Day Score ${avg.round()}',
                    ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('average', style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: change == null
                    ? Text(avg == null ? 'Too early to average' : 'First week to compare',
                        style: context.text.labelMedium?.copyWith(color: k.inkMuted))
                    : _Change(delta: change),
              ),
            ],
          ),
          const SizedBox(height: 14),
          WeekStrip(weekStart: s.weekStart, days: s.days, best: s.best),
          const SizedBox(height: 10),
          Row(
            children: [
              if (s.best != null) ...[
                const Icon(Icons.star_rounded, size: 14, color: KColors.streak),
                const SizedBox(width: 4),
                Text('Best day', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                const SizedBox(width: 14),
              ],
              if (today) ...[
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: k.ink, width: 2),
                  ),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text('Today so far, not in the average',
                      style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Up or down on the week before: an arrow, the number and words.
class _Change extends StatelessWidget {
  const _Change({required this.delta});

  final int delta;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final up = delta > 0, flat = delta == 0;
    final color = flat ? k.inkMuted : (up ? KColors.success : KColors.danger);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(flat ? Icons.trending_flat_rounded : (up ? Icons.trending_up_rounded : Icons.trending_down_rounded),
                size: 18, color: color),
            const SizedBox(width: 4),
            Text(flat ? 'Same' : '${up ? '+' : '−'}${delta.abs()}',
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          ],
        ),
        Text('vs the week before', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
      ],
    );
  }
}

/// Water, protein, study, workouts and focus time as counting tiles.
class _Totals extends StatelessWidget {
  const _Totals({required this.summary});

  final WeekSummary summary;

  /// Whether [s] has anything to total.
  static bool any(WeekSummary s) =>
      s.waterMl > 0 || s.proteinAvgG != null || s.studyMin > 0 || s.workouts > 0 || s.workoutsPlanned > 0 || s.focusMin > 0;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final tiles = <_Tile>[
      if (s.waterMl > 0)
        _Tile(
          icon: Icons.water_drop_rounded,
          color: areaColor(context, Area.water),
          value: s.waterMl / 1000,
          format: (v) => '${v.toStringAsFixed(1)} L',
          label: s.waterAvgMl == null ? 'Water' : 'Water · ${litres(s.waterAvgMl!.toDouble())} a day',
        ),
      if (s.proteinAvgG case final p?)
        _Tile(
          icon: Icons.restaurant_rounded,
          color: areaColor(context, Area.protein),
          value: p.toDouble(),
          format: (v) => '${v.round()} g',
          label: 'Protein a day',
        ),
      if (s.studyMin > 0)
        _Tile(
          icon: Icons.school_rounded,
          color: areaColor(context, Area.study),
          value: s.studyMin.toDouble(),
          format: (v) => fmtMins(v.round()),
          label: s.previousStudyMin > 0 ? 'Study · ${fmtMins(s.previousStudyMin)} the week before' : 'Study',
        ),
      if (s.workouts > 0 || s.workoutsPlanned > 0)
        _Tile(
          icon: Icons.fitness_center_rounded,
          color: areaColor(context, Area.workout),
          value: s.workouts.toDouble(),
          format: (v) => '${v.round()}',
          label: s.workoutsPlanned > 0
              ? '${s.workouts == 1 ? 'Workout' : 'Workouts'} · ${s.workoutsPlanned} planned'
              : (s.workouts == 1 ? 'Workout' : 'Workouts'),
        ),
      if (s.focusMin > 0)
        _Tile(
          icon: Icons.psychology_rounded,
          color: KColors.focus,
          value: s.focusMin.toDouble(),
          format: (v) => fmtMins(v.round()),
          label: 'Focus time · deep work and reading',
        ),
    ];
    // Two tiles a row, each row as tall as its taller tile; an odd one out
    // takes the whole row rather than leave a gap.
    const gap = 12.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < tiles.length; i += 2)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
            child: i + 1 == tiles.length
                ? tiles[i].wide()
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: tiles[i]),
                        const SizedBox(width: gap),
                        Expanded(child: tiles[i + 1]),
                      ],
                    ),
                  ),
          ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.color,
    required this.value,
    required this.format,
    required this.label,
    this.isWide = false,
  });

  final IconData icon;
  final Color color;
  final double value;
  final String Function(double) format;
  final String label;

  /// Icon beside the number, for a tile as wide as the card.
  final bool isWide;

  _Tile wide() => _Tile(icon: icon, color: color, value: value, format: format, label: label, isWide: true);

  @override
  Widget build(BuildContext context) {
    final number = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: CountUp(value: value, format: format, style: numberStyle(context, 24)),
    );
    final caption = Text(label,
        maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted));
    return GlassCard(
      tint: color,
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Semantics(
        label: '$label: ${format(value)}',
        excludeSemantics: true,
        child: isWide
            ? Row(
                children: [
                  IconBubble(icon: icon, color: color, size: 40),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [number, const SizedBox(height: 2), caption],
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBubble(icon: icon, color: color, size: 32),
                  const SizedBox(height: 10),
                  number,
                  const SizedBox(height: 2),
                  caption,
                ],
              ),
      ),
    );
  }
}

/// Each area's days hit, Monday to Sunday, against the week before.
class _HitsCard extends StatelessWidget {
  const _HitsCard({required this.summary});

  final WeekSummary summary;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: sectionLabel(context, 'TARGETS MET', maxLines: 1)),
                const DayLetters(),
              ],
            ),
            const SizedBox(height: 6),
            for (final a in Area.values) _HitRow(week: summary.areas[a]!),
          ],
        ),
      );
}

class _HitRow extends StatelessWidget {
  const _HitRow({required this.week});

  final AreaWeek week;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final w = week;
    final color = areaColor(context, w.area);
    final applies = w.counted > 0 || w.marks.contains(DayMark.open);
    final pts = w.changePts;
    final vs = pts == null
        ? null
        : pts.abs() < 5
            ? 'same as the week before'
            : '${pts > 0 ? '▲' : '▼'} from ${w.prevHit} of ${w.prevCounted} the week before';
    return Semantics(
      label: '${w.area.label}: ${applies ? 'met on ${w.daysText}' : 'nothing to count'}${vs == null ? '' : ', $vs'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(areaIcon(w.area), size: 18, color: applies ? color : k.inkMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(w.area.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700, color: applies ? k.ink : k.inkMuted)),
                ),
                MarkDots(marks: w.marks, color: color),
              ],
            ),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Row(
                children: [
                  Text(
                    !applies ? 'Nothing to count' : (w.counted == 0 ? 'Today’s the first day' : w.daysText),
                    style: context.text.bodySmall?.copyWith(
                        color: applies ? k.ink : k.inkMuted, fontWeight: FontWeight.w600),
                  ),
                  if (vs != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(vs,
                          textAlign: TextAlign.right,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The highlight and what to watch out for, in plain words.
class _LinesCard extends StatelessWidget {
  const _LinesCard({required this.summary});

  final WeekSummary summary;

  @override
  Widget build(BuildContext context) {
    final h = summary.highlight, w = summary.watchOut;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (h != null) _LineRow(icon: lineIcon(h.kind), color: KColors.success, label: 'HIGHLIGHT', text: h.text),
          if (w != null)
            _LineRow(icon: lineIcon(w.kind), color: KColors.protein, label: 'WATCH OUT', text: w.text)
          else
            const _LineRow(
              icon: Icons.spa_rounded,
              color: KColors.study,
              label: 'WATCH OUT',
              text: 'Nothing stands out. A steady week.',
            ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.icon, required this.color, required this.label, required this.text});

  final IconData icon;
  final Color color;
  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(icon: icon, color: color, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  sectionLabel(context, label),
                  const SizedBox(height: 2),
                  Text(text, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ),
      );
}

// ---- Step 2: how did it feel ----

class _FeelStep extends StatelessWidget {
  const _FeelStep({required this.summary, required this.rating, required this.onChanged});

  final WeekSummary summary;
  final int? rating;
  final ValueChanged<int> onChanged;

  static const _lines = [
    'Some weeks are like that. Next week is a fresh start.',
    'Not your best, not your worst.',
    'A steady week, with room to grow.',
    'A good week. Worth noting what helped.',
    'A great week. Note what made it work.',
  ];

  String get _context {
    final avg = summary.averageScore;
    if (avg == null) return 'Go with your gut. There’s no wrong answer.';
    final d = summary.scoreChange;
    final change = d == null || d.abs() < 3 ? '' : (d > 0 ? ', up $d on the week before' : ', down ${-d} on the week before');
    return 'Your Day Score averaged ${avg.round()}$change. Numbers aside, go with your gut.';
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final r = rating;
    return _StepPage(
      title: 'How did the week feel?',
      subtitle: _context,
      children: [
        Row(
          children: [
            for (var i = 1; i <= 5; i++) ...[
              if (i > 1) const SizedBox(width: 8),
              Expanded(child: _FeelTile(rating: i, selected: r == i, onTap: () => onChanged(i))),
            ],
          ],
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(anim),
              child: child,
            ),
          ),
          child: r == null
              ? Padding(
                  key: const ValueKey(0),
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Tap the face that fits best. You can skip this.',
                      textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                )
              : GlassCard(
                  key: ValueKey(r),
                  tint: reviewAccent,
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      children: [
                        Icon(feelIcon(r), size: 54, color: reviewAccent),
                        const SizedBox(height: 8),
                        Text(feelWords[r - 1],
                            style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        RatingDots(rating: r, size: 9),
                        const SizedBox(height: 10),
                        Text(_lines[r - 1],
                            textAlign: TextAlign.center,
                            style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _FeelTile extends StatelessWidget {
  const _FeelTile({required this.rating, required this.selected, required this.onTap});

  final int rating;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      button: true,
      selected: selected,
      label: '${feelWords[rating - 1]}, $rating of 5',
      excludeSemantics: true,
      child: AnimatedScale(
        scale: selected ? 1.06 : 1,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          decoration: BoxDecoration(
            color: selected ? Color.alphaBlend(reviewAccent.withValues(alpha: 0.22), k.glassFill) : k.glassFill,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? reviewAccent : k.glassBorder, width: selected ? 2 : 1),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 92),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(feelIcon(rating), size: 32, color: selected ? reviewAccent : k.inkMuted),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          feelWords[rating - 1],
                          style: context.text.labelLarge?.copyWith(
                            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                            color: selected ? k.ink : k.inkMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- Steps 3 and 4: what went well, what to change ----

class _TextStep extends StatelessWidget {
  const _TextStep({
    required this.title,
    required this.hint,
    required this.controller,
    required this.ideas,
    required this.prompt,
    required this.promptLabel,
    required this.promptColor,
  });

  final String title;
  final String hint;
  final TextEditingController controller;
  final List<String> ideas;

  /// A line from the numbers to think about, with its label and colour.
  final WeekLine? prompt;
  final String promptLabel;
  final Color promptColor;

  /// Adds [idea] to the end of what's written.
  void _add(String idea) {
    final t = controller.text.trimRight();
    controller.text = t.isEmpty ? idea : (RegExp(r'[.!?]$').hasMatch(t) ? '$t $idea' : '$t. $idea');
    controller.selection = TextSelection.collapsed(offset: controller.text.length);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final line = prompt;
    return _StepPage(
      title: title,
      subtitle: 'Optional. A line or two is plenty.',
      children: [
        if (line != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(lineIcon(line.kind), size: 18, color: promptColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '$promptLabel: ', style: const TextStyle(fontWeight: FontWeight.w800)),
                    TextSpan(text: line.text),
                  ]),
                  style: context.text.bodyMedium?.copyWith(color: k.ink),
                ),
              ),
            ],
          ),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: TextField(
            controller: controller,
            minLines: 4,
            maxLines: 8,
            maxLength: 400,
            textCapitalization: TextCapitalization.sentences,
            style: context.text.bodyLarge,
            decoration: InputDecoration(
              border: InputBorder.none,
              counterText: '',
              hintText: hint,
              hintStyle: context.text.bodyLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.7)),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final left = [for (final i in ideas) if (!controller.text.contains(i)) i];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionLabel(context, left.isEmpty ? 'ALL IDEAS ADDED' : 'IDEAS FROM YOUR WEEK'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [for (final i in left) IdeaChip(label: i, onTap: () => _add(i))],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

// ---- Step 5: focus for the week ahead ----

class _FocusStep extends StatelessWidget {
  const _FocusStep({required this.summary, required this.focus, required this.intention, required this.onFocus});

  final WeekSummary summary;
  final Area? focus;
  final TextEditingController intention;
  final ValueChanged<Area?> onFocus;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final suggested = summary.suggestedFocus;
    final idea = summary.intentionIdea(focus);
    return _StepPage(
      title: 'Focus for the week ahead',
      subtitle: 'Pick one area to give a little extra care, and one intention to go with it.',
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final tiles = [
            for (final a in Area.values)
              _FocusTile(
                icon: areaIcon(a),
                color: areaColor(context, a),
                label: a.label,
                note: _note(summary.areas[a]!, suggested == a),
                selected: focus == a,
                onTap: () => onFocus(focus == a ? null : a),
              ),
            _FocusTile(
              icon: Icons.remove_circle_outline_rounded,
              color: k.inkMuted,
              label: 'No focus',
              note: 'Just the intention',
              selected: focus == null,
              onTap: () => onFocus(null),
            ),
          ];
          const gap = 10.0;
          // Two tiles a row, each row as tall as its taller tile; one a row
          // when the names don't fit side by side (large text).
          final perRow = _FocusTile.namesFit(context, [for (final t in tiles) t.label], (constraints.maxWidth - gap) / 2)
              ? 2
              : 1;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < tiles.length; i += perRow)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
                  child: perRow == 1
                      ? tiles[i]
                      : IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: tiles[i]),
                              const SizedBox(width: gap),
                              Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox.shrink()),
                            ],
                          ),
                        ),
                ),
            ],
          );
        }),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            sectionLabel(context, 'ONE INTENTION'),
            const SizedBox(height: 10),
            GlassCard(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: TextField(
                controller: intention,
                minLines: 1,
                maxLines: 3,
                maxLength: 120,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  counterText: '',
                  hintText: 'One line to carry into the week',
                  hintStyle: context.text.bodyLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.7)),
                ),
              ),
            ),
            ListenableBuilder(
              listenable: intention,
              builder: (context, _) => intention.text.trim().isNotEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: IdeaChip(
                          label: idea,
                          icon: Icons.auto_awesome_rounded,
                          color: focus == null ? reviewAccent : areaColor(context, focus!),
                          onTap: () {
                            intention.text = idea;
                            intention.selection = TextSelection.collapsed(offset: idea.length);
                          },
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
  }

  static String _note(AreaWeek w, bool suggested) {
    final days = w.counted == 0 ? 'Nothing to count' : '${w.hit} of ${w.counted} days';
    return suggested ? 'Suggested · $days' : days;
  }
}

class _FocusTile extends StatelessWidget {
  const _FocusTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.note,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String note;
  final bool selected;
  final VoidCallback onTap;

  static TextStyle? _labelStyle(BuildContext context) =>
      context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800);

  /// Whether every one of [labels] fits on one line in a tile [width] wide,
  /// at the phone's text size.
  static bool namesFit(BuildContext context, Iterable<String> labels, double width) {
    // Padding, the icon and its gap, and room for the check in the corner.
    final room = width - 10 * 2 - 36 - 10 - 16;
    final scaler = MediaQuery.textScalerOf(context);
    final style = _labelStyle(context);
    final direction = Directionality.of(context);
    for (final l in labels) {
      final p = TextPainter(
        text: TextSpan(text: l, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width;
      p.dispose();
      if (w > room) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label. $note',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        decoration: BoxDecoration(
          color: selected ? Color.alphaBlend(color.withValues(alpha: 0.18), k.glassFill) : k.glassFill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? color : k.glassBorder, width: selected ? 2 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 64),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        IconBubble(icon: icon, color: color, size: 36),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 16),
                                child: Text(label,
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: _labelStyle(context)),
                              ),
                              Text(note,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                PositionedDirectional(
                  top: 8,
                  end: 8,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: selected ? 1 : 0,
                    child: Icon(Icons.check_circle_rounded, size: 18, color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---- The summary ----

/// A check in a soft glow that settles in.
class _DoneBadge extends StatelessWidget {
  const _DoneBadge();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 750),
        curve: Curves.easeOutBack,
        builder: (context, t, child) => Transform.scale(scale: 0.6 + 0.4 * t, child: Opacity(opacity: t.clamp(0.0, 1.0), child: child)),
        child: Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFE879F9), reviewDeep],
            ),
            boxShadow: [BoxShadow(color: reviewAccent.withValues(alpha: 0.45), blurRadius: 28, spreadRadius: 2)],
          ),
          child: const Icon(Icons.check_rounded, size: 44, color: Colors.white),
        ),
      );
}

/// What you wrote, with how the week felt and the focus that followed.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.review, required this.summary});

  final WeekReview review;
  final WeekSummary summary;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final r = review;
    final avg = summary.averageScore;
    String? text(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    final divider = Divider(color: k.glassBorder, height: 26);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBubble(
                icon: r.rating == null ? Icons.sentiment_neutral_rounded : feelIcon(r.rating!),
                color: r.rating == null ? k.inkMuted : reviewAccent,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    sectionLabel(context, 'HOW IT FELT'),
                    Text(feelWord(r.rating) ?? 'Not rated',
                        style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              RatingDots(rating: r.rating, size: 9),
            ],
          ),
          if (avg != null) ...[
            divider,
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                sectionLabel(context, 'DAY SCORE'),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: '${avg.round()} average',
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (summary.scoreChange case final d? when d != 0)
                      TextSpan(
                        text: '  ${d > 0 ? '▲' : '▼'} ${d.abs()}',
                        style: context.text.labelMedium?.copyWith(color: k.inkMuted),
                      ),
                  ]),
                ),
              ],
            ),
          ],
          divider,
          _Written(label: 'WENT WELL', text: text(r.wentWell)),
          const SizedBox(height: 14),
          _Written(label: 'TO CHANGE', text: text(r.toChange)),
          divider,
          sectionLabel(context, 'FOCUS'),
          const SizedBox(height: 8),
          if (r.focus == null && text(r.intention) == null)
            Text('No focus chosen', style: context.text.bodyMedium?.copyWith(color: k.inkMuted))
          else
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (r.focus case final a?) AreaTag(area: a),
                if (text(r.intention) case final i?)
                  Text(i, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
        ],
      ),
    );
  }
}

class _Written extends StatelessWidget {
  const _Written({required this.label, required this.text});

  final String label;
  final String? text;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionLabel(context, label),
          const SizedBox(height: 4),
          Text(
            text ?? 'Nothing noted',
            style: text == null
                ? context.text.bodyMedium?.copyWith(color: context.k.inkMuted)
                : context.text.bodyLarge,
          ),
        ],
      );
}
