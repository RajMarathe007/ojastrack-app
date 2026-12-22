import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../alerts/alert_service.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/prep.dart';
import '../../domain/prep_types.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../profile/profile_inputs.dart' show PillChoice;
import '../today/data/today_controller.dart';
import '../train/train_widgets.dart' show InfoChip, RoundIconButton;
import 'prep_controller.dart';
import 'prep_widgets.dart';
import 'track_screen.dart' show prepRoute;

/// Opens the focus block in progress, or picks what to study and for how
/// long, then starts one.
Future<void> openFocus(BuildContext context, {PrepLessonRow? lesson, FocusMode? mode}) async {
  final prep = PrepScope.of(context);
  final nav = Navigator.of(context);
  if (prep.live != null) {
    await nav.push(FocusScreen.route());
    return;
  }
  final choice = await showFocusStart(context, lesson: lesson ?? prep.nextUp, mode: mode);
  if (choice == null) return;
  HapticFeedback.mediumImpact();
  await prep.startFocus(lesson: choice.lesson, mode: choice.mode, minutes: choice.minutes);
  await waitForLive(prep);
  await nav.push(FocusScreen.route());
}

/// Waits (briefly) for a block just started to arrive from the database.
Future<void> waitForLive(PrepController prep) async {
  if (prep.live != null) return;
  final done = Completer<void>();
  void check() {
    if (prep.live != null && !done.isCompleted) done.complete();
  }

  prep.addListener(check);
  await done.future.timeout(const Duration(seconds: 2), onTimeout: () {});
  prep.removeListener(check);
}

/// The usual mode for a lesson: learn it, practise it once learned, or
/// revise it when it is due.
FocusMode suggestedMode(PrepLessonRow? l, String todayKey) {
  if (l == null) return FocusMode.learn;
  if (l.doneAt != null) return FocusMode.revise;
  if (l.kind == LessonKind.lesson && Ticks.has(l.ticks, Ticks.learned)) return FocusMode.practise;
  return l.kind == LessonKind.project ? FocusMode.practise : FocusMode.learn;
}

typedef FocusChoice = ({PrepLessonRow? lesson, FocusMode mode, int minutes});

Future<FocusChoice?> showFocusStart(BuildContext context, {PrepLessonRow? lesson, FocusMode? mode}) =>
    showGlassSheet<FocusChoice>(
      context,
      tint: KColors.study,
      builder: (_) => _FocusStart(lesson: lesson, mode: mode),
    );

class _FocusStart extends StatefulWidget {
  const _FocusStart({this.lesson, this.mode});

  final PrepLessonRow? lesson;
  final FocusMode? mode;

  @override
  State<_FocusStart> createState() => _FocusStartState();
}

class _FocusStartState extends State<_FocusStart> {
  late final PrepController _prep = PrepScope.of(context);
  late PrepLessonRow? _lesson = widget.lesson;
  late FocusMode _mode = widget.mode ?? suggestedMode(widget.lesson, _prep.todayKey);

  int _minutes = 50;

  Future<void> _pickLesson() async {
    final picked = await showLessonPicker(context, current: _lesson);
    if (picked == null) return;
    setState(() {
      _lesson = picked.$1;
      _mode = suggestedMode(_lesson, _prep.todayKey);
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final clock = ClockScope.of(context);
    final l = _lesson;
    final ends = clock.now.add(Duration(minutes: _minutes));
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('Start focus', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          GlassCard(
            radius: 18,
            blur: 0,
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            onTap: _pickLesson,
            child: Row(
              children: [
                IconBubble(icon: l == null ? Icons.auto_stories_rounded : lessonKindIcon(l.kind), color: KColors.study, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l == null ? 'ANY STUDY' : _prep.placeOf(l).toUpperCase(),
                          style: context.text.labelSmall?.copyWith(color: KColors.study, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                      Text(l?.title ?? 'No particular lesson',
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                TextButton(onPressed: _pickLesson, child: const Text('Change')),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PillChoice<FocusMode>(
            options: FocusMode.values,
            selected: _mode,
            label: (m) => m.label,
            color: KColors.study,
            onSelected: (m) => setState(() => _mode = m),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              RoundIconButton(Icons.remove_rounded, () => setState(() => _minutes = math.max(5, _minutes - 5)), size: 18),
              Expanded(child: _MinutesText(_minutes)),
              RoundIconButton(Icons.add_rounded, () => setState(() => _minutes = math.min(240, _minutes + 5)), size: 18),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            children: [
              for (final m in const [25, 50, 90])
                ChoiceChip(
                  label: Text('$m min'),
                  selected: _minutes == m,
                  selectedColor: KColors.study.withValues(alpha: 0.3),
                  onSelected: (_) => setState(() => _minutes = m),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Ends around ${fmtTime(ends)}. Pause any time; pauses are left out.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: PillButton(
              label: 'Start $_minutes min',
              icon: Icons.play_arrow_rounded,
              color: KColors.study,
              filled: true,
              onTap: () => Navigator.pop(context, (lesson: _lesson, mode: _mode, minutes: _minutes)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lessons to study: revisions due, then what is next on each active track.
/// Returns the pick (null inside for "no particular lesson").
Future<(PrepLessonRow?,)?> showLessonPicker(BuildContext context, {PrepLessonRow? current}) {
  final prep = PrepScope.of(context);
  final due = prep.dueLessons.take(5).toList();
  final tracks = [for (final t in prep.orderedTracks) if (t.status == TrackStatus.active) t];
  return showGlassSheet<(PrepLessonRow?,)>(
    context,
    tall: true,
    tint: KColors.study,
    builder: (context) {
      Widget row(PrepLessonRow? l, String subtitle) => InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.pop(context, (l,)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                children: [
                  Icon(l == null ? Icons.auto_stories_rounded : lessonKindIcon(l.kind),
                      color: l?.id == current?.id ? KColors.study : context.k.inkMuted, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l?.title ?? 'No particular lesson',
                            style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                        Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                      ],
                    ),
                  ),
                  if (l?.id == current?.id) const Icon(Icons.check_rounded, color: KColors.study),
                ],
              ),
            ),
          );
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('What are you studying?', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          if (due.isNotEmpty) ...[
            const SizedBox(height: 14),
            sectionLabel(context, 'REVISION DUE'),
            for (final l in due) row(l, prep.placeOf(l)),
          ],
          for (final t in tracks) ...[
            const SizedBox(height: 14),
            sectionLabel(context, t.name.toUpperCase()),
            for (final l in prep.itemsOf(t.id).where((x) => x.doneAt == null).take(6)) row(l, prep.placeOf(l)),
          ],
          const SizedBox(height: 10),
          row(null, 'Time still counts toward your daily target'),
        ],
      );
    },
  );
}

// ---- The focus screen ----

/// A focus block in progress: a ring that fills as you go, pause, +5 min
/// and finish; then what you did, and a short break.
class FocusScreen extends StatefulWidget {
  const FocusScreen({super.key});

  static Route<void> route() => prepRoute(const FocusScreen());

  @override
  State<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends State<FocusScreen> {
  late final OjasClock _clock = ClockScope.of(context);
  late final PrepController _prep = PrepScope.of(context);

  /// This screen sounds the end of a block itself.
  late final AlertService? _alerts = AlertScope.maybeOf(context);

  /// The block just finished: (lesson id, mode, minutes, planned minutes).
  ({String? lessonId, FocusMode mode, int minutes, int planned})? _done;

  /// The block whose end was announced, so it is announced once.
  String? _alerted;
  bool _breakOver = false;
  bool _leaving = false;

  /// A block has been on screen; until then an empty state means "starting".
  bool _seen = false;
  Timer? _giveUp;

  @override
  void initState() {
    super.initState();
    _clock.seconds.addListener(_onSecond);
    _alerts?.timerScreenShown();
    _giveUp = Timer(const Duration(seconds: 3), () {
      if (mounted && !_seen && _done == null) Navigator.of(context).maybePop();
    });
  }

  @override
  void dispose() {
    _giveUp?.cancel();
    _clock.seconds.removeListener(_onSecond);
    _alerts?.timerScreenHidden();
    super.dispose();
  }

  void _alert() {
    HapticFeedback.heavyImpact();
    Future.delayed(const Duration(milliseconds: 180), HapticFeedback.heavyImpact);
    SystemSound.play(SystemSoundType.alert);
  }

  /// Announces the end of the block, and of the break.
  void _onSecond() {
    final f = _prep.live;
    if (f != null && !_prep.paused && _alerted != f.id && _prep.secondsLeft(_clock.now) <= 0) {
      _alerted = f.id;
      _alert();
    }
    if (_prep.onBreak && _prep.breakLeft(_clock.now) <= Duration.zero) {
      _prep.skipBreak();
      _alert();
      setState(() => _breakOver = true);
    }
  }

  Future<void> _finish() async {
    final f = _prep.live;
    if (f == null) return;
    final today = TodayScope.of(context);
    _leaving = true;
    final minutes = await today.finishFocus();
    HapticFeedback.heavyImpact();
    if (!mounted) return;
    if (minutes == 0) {
      showKSnack(context, 'Under a minute, so not logged', icon: Icons.timer_off_rounded);
      Navigator.pop(context);
      return;
    }
    setState(() {
      _done = (lessonId: f.lessonId, mode: f.mode, minutes: minutes, planned: f.plannedMin);
      _breakOver = false;
      _leaving = false;
    });
  }

  Future<void> _discard() async {
    if (!await confirm(context, 'Discard this block?', 'Its time is not logged.', 'Discard')) return;
    _leaving = true;
    await _prep.discardFocus();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _again() async {
    final d = _done;
    if (d == null) return;
    final lesson = _prep.lessonById(d.lessonId);
    _prep.skipBreak();
    HapticFeedback.mediumImpact();
    // The live block shows as soon as it arrives; until then this view stays.
    await _prep.startFocus(lesson: lesson, mode: suggestedMode(lesson, _prep.todayKey), minutes: d.planned);
    if (mounted) setState(() => _breakOver = false);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: _prep,
          builder: (context, _) {
            final live = _prep.live;
            if (live != null) _seen = true;
            final Widget body;
            if (live != null) {
              body = _LiveView(key: ValueKey(live.id), focus: live, onFinish: _finish, onDiscard: _discard);
            } else if (_done != null) {
              body = _DoneView(
                key: const ValueKey('done'),
                done: _done!,
                breakOver: _breakOver,
                onAgain: _again,
                onClose: () {
                  _prep.skipBreak();
                  Navigator.pop(context);
                },
              );
            } else if (!_seen) {
              body = const SizedBox.shrink(); // starting
            } else {
              // Finished or discarded elsewhere.
              if (!_leaving) {
                _leaving = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) Navigator.of(context).maybePop();
                });
              }
              body = const SizedBox.shrink();
            }
            return Padding(
              padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 20),
              child: AnimatedSwitcher(duration: const Duration(milliseconds: 400), child: body),
            );
          },
        ),
      ),
    );
  }
}

class _LiveView extends StatelessWidget {
  const _LiveView({super.key, required this.focus, required this.onFinish, required this.onDiscard});

  final FocusRow focus;
  final VoidCallback onFinish;
  final VoidCallback onDiscard;

  Future<void> _change(BuildContext context) async {
    final prep = PrepScope.of(context);
    final picked = await showLessonPicker(context, current: prep.lessonById(focus.lessonId));
    if (picked == null) return;
    await prep.setFocusLesson(picked.$1, suggestedMode(picked.$1, prep.todayKey));
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final clock = ClockScope.of(context);
    final app = AppScope.read(context);
    final target = app.profile?.studyTargetMin ?? 90;
    final lesson = prep.lessonById(focus.lessonId);
    final paused = focus.pausedAt != null;
    return Column(
      children: [
        Row(
          children: [
            GlassCard(
              radius: 22,
              padding: const EdgeInsets.all(9),
              onTap: () => Navigator.pop(context),
              child: Icon(Icons.keyboard_arrow_down_rounded, color: k.ink, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text('Focus', style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700))),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_horiz_rounded, color: k.ink),
              onSelected: (v) => v == 'discard' ? onDiscard() : _change(context),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'change', child: Text('Change lesson')),
                PopupMenuItem(value: 'discard', child: Text('Discard block')),
              ],
            ),
          ],
        ),
        const Spacer(),
        Text(
          lesson == null ? 'ANY STUDY' : prep.placeOf(lesson).toUpperCase(),
          style: context.text.labelMedium?.copyWith(color: KColors.study, fontWeight: FontWeight.w800, letterSpacing: 1.3),
        ),
        const SizedBox(height: 4),
        Text(lesson?.title ?? 'Study time',
            textAlign: TextAlign.center, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        InfoChip(focus.mode.label, icon: _modeIcon(focus.mode), color: KColors.study),
        const SizedBox(height: 28),
        ValueListenableBuilder(
          valueListenable: clock.seconds,
          builder: (context, now, _) {
            final spent = focusSeconds(focus, now);
            final planned = focus.plannedMin * 60;
            final left = planned - spent;
            return ProgressRing(
              fraction: spent / planned,
              size: 260,
              stroke: 14,
              colors: paused ? [k.inkMuted, k.inkMuted] : const [Color(0xFF5EEAD4), KColors.study],
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    left >= 0 ? fmtCountdown(Duration(seconds: left)) : '+${fmtCountdown(Duration(seconds: -left))}',
                    style: numberStyle(context, 56, color: left < 0 ? KColors.study : k.ink),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    paused
                        ? 'Paused'
                        : left >= 0
                            ? 'of ${focus.plannedMin} min'
                            : 'Time is up · finish when ready',
                    style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _LabeledButton(icon: Icons.add_rounded, label: '+5 min', onTap: () => prep.extendFocus(5)),
            const SizedBox(width: 22),
            Material(
              color: KColors.study,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  HapticFeedback.mediumImpact();
                  paused ? prep.resumeFocus() : prep.pauseFocus();
                },
                child: SizedBox.square(
                  dimension: 76,
                  child: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                      color: Colors.white, size: 38, semanticLabel: paused ? 'Resume' : 'Pause'),
                ),
              ),
            ),
            const SizedBox(width: 22),
            _LabeledButton(icon: Icons.check_rounded, label: 'Finish', onTap: onFinish),
          ],
        ),
        const Spacer(),
        if (focus.mode == FocusMode.learn && lesson != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: PillButton(
              label: 'Copy lesson prompt',
              icon: Icons.auto_awesome_rounded,
              color: KColors.study,
              onTap: () => copyText(context, prep.promptFor(lesson), 'Copied · paste it to your AI tutor'),
            ),
          ),
        Text(_tip(focus.mode), textAlign: TextAlign.center, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
        const SizedBox(height: 14),
        ValueListenableBuilder(
          valueListenable: clock.minutes,
          builder: (context, now, _) {
            final today = prep.minutesToday(now: clock.now);
            return Column(
              children: [
                KProgressBar(value: target == 0 ? 0 : today / target, color: KColors.study, height: 6),
                const SizedBox(height: 6),
                Text(
                  '${fmtMins(today)} of ${fmtMins(target)} today${prep.streak > 1 ? ' · ${prep.streak}-day streak' : ''}',
                  style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  static String _tip(FocusMode m) => switch (m) {
        FocusMode.learn => 'Learn with your tutor and keep the notes it gives you. Phone face down.',
        FocusMode.practise => 'Try every exercise before you look anything up.',
        FocusMode.revise => 'Answer out loud first, then check. Recall is what makes it stick.',
      };
}

IconData _modeIcon(FocusMode m) => switch (m) {
      FocusMode.learn => Icons.lightbulb_rounded,
      FocusMode.practise => Icons.code_rounded,
      FocusMode.revise => Icons.replay_rounded,
    };

class _LabeledButton extends StatelessWidget {
  const _LabeledButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RoundIconButton(icon, onTap, size: 26),
          const SizedBox(height: 6),
          Text(label, style: context.text.labelMedium?.copyWith(color: context.k.inkMuted, fontWeight: FontWeight.w700)),
        ],
      );
}

/// After a block: the time logged, the lesson's ticks, and a break.
class _DoneView extends StatelessWidget {
  const _DoneView({
    super.key,
    required this.done,
    required this.breakOver,
    required this.onAgain,
    required this.onClose,
  });

  final ({String? lessonId, FocusMode mode, int minutes, int planned}) done;
  final bool breakOver;
  final VoidCallback onAgain;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final clock = ClockScope.of(context);
    final target = AppScope.read(context).profile?.studyTargetMin ?? 90;
    final lesson = prep.lessonById(done.lessonId);
    final today = prep.minutesToday();
    final reached = target > 0 && today >= target;
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: GlassCard(
            radius: 22,
            padding: const EdgeInsets.all(9),
            onTap: onClose,
            child: Icon(Icons.close_rounded, color: k.ink, size: 24),
          ),
        ),
        const Spacer(),
        const IconBubble(icon: Icons.check_rounded, color: KColors.study, size: 72),
        const SizedBox(height: 14),
        Text('${fmtMins(done.minutes)} logged', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          reached ? '${fmtMins(today)} today · target reached' : '${fmtMins(today)} of ${fmtMins(target)} today',
          style: context.text.bodyLarge?.copyWith(color: reached ? KColors.study : k.inkMuted, fontWeight: FontWeight.w700),
        ),
        if (lesson != null) ...[
          const SizedBox(height: 24),
          GlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                sectionLabel(context, 'HOW FAR DID YOU GET?'),
                const SizedBox(height: 4),
                Text(lesson.title, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                if (lesson.kind == LessonKind.lesson)
                  TickChips(ticks: lesson.ticks, onToggle: (t) => prep.toggleTick(lesson, t))
                else
                  PillButton(
                    label: lesson.doneAt == null ? 'Mark done' : 'Done',
                    icon: Icons.check_rounded,
                    color: KColors.study,
                    filled: lesson.doneAt != null,
                    onTap: () => prep.setDone(lesson, lesson.doneAt == null),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
        if (prep.onBreak)
          ValueListenableBuilder(
            valueListenable: clock.seconds,
            builder: (context, now, _) {
              final left = prep.breakLeft(now);
              return Column(
                children: [
                  ProgressRing(
                    fraction: prep.breakTotalSec == 0 ? 0 : left.inSeconds / prep.breakTotalSec,
                    size: 120,
                    stroke: 8,
                    colors: const [Color(0xFF7DD3FC), KColors.water],
                    child: Text(fmtCountdown(left + const Duration(milliseconds: 999)), style: numberStyle(context, 26)),
                  ),
                  const SizedBox(height: 8),
                  Text('Break · stand up, water, eyes off the screen',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  TextButton(onPressed: prep.skipBreak, child: const Text('Skip break')),
                ],
              );
            },
          )
        else
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!breakOver) ...[
                PillButton(label: '5-min break', icon: Icons.coffee_rounded, color: KColors.water, onTap: () => prep.startBreak(5)),
                PillButton(label: '15 min', icon: Icons.self_improvement_rounded, color: KColors.water, onTap: () => prep.startBreak(15)),
              ],
              PillButton(
                label: breakOver ? 'Break is over · next block' : 'Another block',
                icon: Icons.play_arrow_rounded,
                color: KColors.study,
                filled: breakOver,
                onTap: onAgain,
              ),
            ],
          ),
        const Spacer(),
        PillButton(label: 'Done for now', icon: Icons.check_rounded, color: KColors.study, onTap: onClose),
      ],
    );
  }
}

/// "50 min", big.
class _MinutesText extends StatelessWidget {
  const _MinutesText(this.minutes);

  final int minutes;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(text: '$minutes', style: numberStyle(context, 34)),
          TextSpan(text: ' min', style: context.text.titleMedium?.copyWith(color: context.k.inkMuted)),
        ]),
        textAlign: TextAlign.center,
      );
}

// ---- Log time studied away from the timer ----

Future<void> showLogStudySheet(BuildContext context) => showGlassSheet<void>(
      context,
      tint: KColors.study,
      builder: (_) => const _LogStudy(),
    );

class _LogStudy extends StatefulWidget {
  const _LogStudy();

  @override
  State<_LogStudy> createState() => _LogStudyState();
}

class _LogStudyState extends State<_LogStudy> {
  late final PrepController _prep = PrepScope.of(context);
  late PrepLessonRow? _lesson = _prep.nextUp;
  late FocusMode _mode = suggestedMode(_lesson, _prep.todayKey);
  int _minutes = 60;
  bool _yesterday = false;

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
          Text('Log study time', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          Text('For study done without the timer.', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 14),
          PillChoice<bool>(
            options: const [false, true],
            selected: _yesterday,
            label: (y) => y ? 'Yesterday' : 'Today',
            color: KColors.study,
            onSelected: (y) => setState(() => _yesterday = y),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              RoundIconButton(Icons.remove_rounded, () => setState(() => _minutes = math.max(5, _minutes - 15))),
              Expanded(child: _MinutesText(_minutes)),
              RoundIconButton(Icons.add_rounded, () => setState(() => _minutes = math.min(600, _minutes + 15))),
            ],
          ),
          const SizedBox(height: 14),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () async {
              final picked = await showLessonPicker(context, current: _lesson);
              if (picked != null) {
                setState(() {
                  _lesson = picked.$1;
                  _mode = suggestedMode(_lesson, _prep.todayKey);
                });
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(l == null ? Icons.auto_stories_rounded : lessonKindIcon(l.kind), color: KColors.study),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l?.title ?? 'No particular lesson', style: context.text.bodyMedium)),
                  Text('Change', style: context.text.labelLarge?.copyWith(color: KColors.study)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          PillChoice<FocusMode>(
            options: FocusMode.values,
            selected: _mode,
            label: (m) => m.label,
            color: KColors.study,
            onSelected: (m) => setState(() => _mode = m),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: PillButton(
              label: 'Log ${fmtMins(_minutes)}',
              icon: Icons.check_rounded,
              color: KColors.study,
              filled: true,
              onTap: () async {
                final nav = Navigator.of(context);
                final today = TodayScope.of(context);
                final day = _yesterday ? _prep.today.subtract(const Duration(days: 1)) : _prep.today;
                final id = await today.logStudy(day: dayOf(day), minutes: _minutes, lesson: _lesson, mode: _mode);
                if (context.mounted) {
                  showKSnack(context, '${fmtMins(_minutes)} of study logged',
                      icon: Icons.school_rounded, onAction: () => _prep.removeFocus(id));
                }
                nav.pop();
              },
            ),
          ),
        ],
      ),
    );
  }
}
