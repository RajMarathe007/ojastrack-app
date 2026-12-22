import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/interview_types.dart';
import '../../domain/interviews.dart';
import '../../domain/schedule_types.dart';
import '../prep/prep_widgets.dart' show confirm, fmtDay;
import '../prep/track_screen.dart' show prepRoute;
import '../train/train_widgets.dart' show InfoChip;
import 'application_sheet.dart';
import 'interview_widgets.dart';
import 'interviews_controller.dart';
import 'mock_interview_screen.dart';
import 'round_sheet.dart';

/// One application: the company and role, where it stands, every round on a
/// timeline, and your notes. Practise opens a mock interview with the track
/// linked to it.
class ApplicationScreen extends StatefulWidget {
  const ApplicationScreen({super.key, required this.applicationId});

  final String applicationId;

  static Route<void> route(String applicationId) => prepRoute(ApplicationScreen(applicationId: applicationId));

  @override
  State<ApplicationScreen> createState() => _ApplicationScreenState();
}

class _ApplicationScreenState extends State<ApplicationScreen> {
  late final InterviewsController _ctrl = InterviewsScope.of(context);
  late final OjasClock _clock = ClockScope.of(context);
  bool _leaving = false;

  Future<void> _menu(String v, ApplicationRow a) async {
    switch (v) {
      case 'up':
        await _ctrl.moveApplication(a, -1);
      case 'down':
        await _ctrl.moveApplication(a, 1);
      case 'delete':
        final nav = Navigator.of(context);
        if (!await confirm(context, 'Delete this application?', '${a.company}, with its rounds.', 'Delete')) return;
        _leaving = true;
        final at = await _ctrl.deleteApplication(a);
        if (!mounted) return;
        showKSnack(
          context,
          'Deleted ${a.company}',
          icon: Icons.delete_outline_rounded,
          onAction: () => _ctrl.restoreApplication(a.id, at),
        );
        nav.pop();
    }
  }

  Future<void> _setStage(ApplicationRow a, AppStage s) async {
    if (s == a.stage) return;
    HapticFeedback.selectionClick();
    await _ctrl.setStage(a, s);
    if (mounted) showKSnack(context, 'Moved to ${s.label}', icon: stageIcon(s));
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: Listenable.merge([_ctrl, _clock.minutes]),
          builder: (context, _) {
            final a = _ctrl.applicationById(widget.applicationId);
            if (a == null) {
              if (_ctrl.loaded && !_leaving) {
                _leaving = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) Navigator.of(context).maybePop();
                });
              }
              return const SizedBox.shrink();
            }
            final now = _clock.now;
            final inStage = _ctrl.inStage(a.stage);
            final i = inStage.indexWhere((x) => x.id == a.id);
            final sections = <Widget>[
              _TopBar(
                canMoveUp: i > 0,
                canMoveDown: i >= 0 && i < inStage.length - 1,
                onEdit: () => showApplicationSheet(context, app: a),
                onMenu: (v) => _menu(v, a),
              ),
              _Hero(app: a, step: _ctrl.nextStepOf(a, now), idle: _ctrl.idleDays(a, now), now: now),
              _StageStepper(stage: a.stage, onStage: (s) => _setStage(a, s)),
              _RoundsCard(app: a, rounds: _ctrl.roundsOf(a.id), now: now),
              if ((a.notes ?? '').trim().isNotEmpty) _NotesCard(app: a),
            ];
            return ListView(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
              children: [
                for (final (i, s) in sections.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: StaggeredEntrance(index: math.min(i, 8), child: s),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.canMoveUp, required this.canMoveDown, required this.onEdit, required this.onMenu});

  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onEdit;
  final ValueChanged<String> onMenu;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Row(
      children: [
        GlassIconButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.maybePop(context)),
        const Spacer(),
        GlassIconButton(icon: Icons.edit_rounded, label: 'Edit application', onTap: onEdit),
        const SizedBox(width: 4),
        PopupMenuButton<String>(
          tooltip: 'More',
          icon: Icon(Icons.more_horiz_rounded, color: k.ink),
          onSelected: onMenu,
          itemBuilder: (_) => [
            if (canMoveUp) const PopupMenuItem(value: 'up', child: Text('Move up')),
            if (canMoveDown) const PopupMenuItem(value: 'down', child: Text('Move down')),
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ],
    );
  }
}

/// Company, role and where it stands, with what to do next.
class _Hero extends StatelessWidget {
  const _Hero({required this.app, required this.step, required this.idle, required this.now});

  final ApplicationRow app;
  final NextStep step;
  final int idle;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final a = app;
    final meta = [?a.location, ?a.source].join(' · ');
    final applied = a.appliedDay == null ? null : parseDateKey(a.appliedDay!);
    return GlassCard(
      tint: stageColor(a.stage),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CompanyAvatar(company: a.company, size: 60),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.company,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      a.role,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        meta,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StagePill(stage: a.stage),
              if (applied != null) InfoChip('Applied ${fmtDay(applied, now)}', icon: Icons.send_rounded),
              InfoChip('Updated ${daysAgo(idle)}', icon: Icons.update_rounded),
            ],
          ),
          const SizedBox(height: 14),
          NextStepLine(step: step, maxLines: 3),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TallPill(
                label: 'Add round',
                icon: Icons.add_rounded,
                color: KColors.study,
                filled: true,
                onTap: () => showRoundSheet(context, app: a),
              ),
              TallPill(
                label: 'Practise',
                icon: Icons.record_voice_over_rounded,
                color: KColors.study,
                onTap: () => Navigator.of(context).push(MockInterviewScreen.route(trackId: a.trackId)),
              ),
              if (a.link != null)
                TallPill(
                  label: 'Job link',
                  icon: Icons.open_in_new_rounded,
                  color: KColors.focus,
                  onTap: () => openLink(context, a.link!),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The way through a hiring process, from the wishlist to an accepted offer.
const _path = [
  AppStage.wishlist,
  AppStage.applied,
  AppStage.screening,
  AppStage.interviewing,
  AppStage.offer,
  AppStage.accepted,
];

/// Short names that fit under the stepper's dots.
String _shortName(AppStage s) => switch (s) {
      AppStage.screening => 'Screen',
      AppStage.interviewing => 'Interview',
      _ => s.label,
    };

/// The stages as dots on a line; tap one to move there. Rejected and
/// withdrawn sit below, apart from the path.
class _StageStepper extends StatelessWidget {
  const _StageStepper({required this.stage, required this.onStage});

  final AppStage stage;
  final ValueChanged<AppStage> onStage;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final reached = _path.indexOf(stage);
    final closed = reached < 0;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 16, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: InterviewLabel('Stage')),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, s) in _path.indexed)
                Expanded(
                  child: _Step(
                    stage: s,
                    index: i,
                    reached: reached,
                    onTap: () => onStage(s),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                Text(
                  closed ? 'Closed' : 'Close it',
                  style: context.text.labelLarge?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in const [AppStage.rejected, AppStage.withdrawn])
                        ChoicePill(
                          label: s.label,
                          icon: stageIcon(s),
                          color: stageColor(s),
                          selected: stage == s,
                          onTap: () => onStage(s),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (closed)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
              child: Text(
                'Tap a stage above to open it again.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
            ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.stage, required this.index, required this.reached, required this.onTap});

  final AppStage stage;
  final int index;

  /// The index of the current stage on the path, or -1 when closed.
  final int reached;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final color = stageColor(stage);
    final done = index <= reached;
    final current = index == reached;
    Widget line(bool on, bool show) => Expanded(
          child: Container(
            height: 3,
            decoration: BoxDecoration(
              color: !show ? Colors.transparent : (on ? color.withValues(alpha: 0.7) : k.track),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
    return Semantics(
      button: !current,
      selected: current,
      label: current ? '${stage.label}, the stage now' : 'Move to ${stage.label}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: current ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Column(
            children: [
              SizedBox(
                height: 28,
                child: Row(
                  children: [
                    line(index <= reached, index > 0),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      width: current ? 26 : 16,
                      height: current ? 26 : 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: done ? color : Colors.transparent,
                        border: Border.all(color: done ? color : k.inkMuted.withValues(alpha: 0.45), width: 2),
                        boxShadow: current ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 12)] : null,
                      ),
                      child: current ? Icon(stageIcon(stage), size: 14, color: Colors.white) : null,
                    ),
                    line(index < reached, index < _path.length - 1),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _shortName(stage),
                    maxLines: 1,
                    style: context.text.labelSmall?.copyWith(
                      color: current ? k.ink : k.inkMuted,
                      fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every round, on a timeline.
class _RoundsCard extends StatelessWidget {
  const _RoundsCard({required this.app, required this.rounds, required this.now});

  final ApplicationRow app;
  final List<RoundRow> rounds;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final movesOnFirst = app.stage.isOpen && app.stage.index < AppStage.interviewing.index;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InterviewLabel(
            rounds.isEmpty ? 'Rounds' : 'Rounds · ${rounds.length}',
            trailing: rounds.isEmpty
                ? null
                : TallPill(
                    label: 'Add',
                    icon: Icons.add_rounded,
                    color: KColors.study,
                    onTap: () => showRoundSheet(context, app: app),
                  ),
          ),
          if (rounds.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('No rounds yet', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    'Add one as soon as a call, test or interview is set; you get a reminder the evening '
                    'before and an hour before.${movesOnFirst ? ' The first round moves this application to '
                        'Interviewing.' : ''}',
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                  ),
                  const SizedBox(height: 12),
                  TallPill(
                    label: 'Add round',
                    icon: Icons.add_rounded,
                    color: KColors.study,
                    filled: true,
                    onTap: () => showRoundSheet(context, app: app),
                  ),
                ],
              ),
            )
          else
            for (final (i, r) in rounds.indexed)
              _RoundTile(app: app, round: r, now: now, first: i == 0, last: i == rounds.length - 1),
        ],
      ),
    );
  }
}

/// One round on the timeline: tap to edit it.
class _RoundTile extends StatelessWidget {
  const _RoundTile({
    required this.app,
    required this.round,
    required this.now,
    required this.first,
    required this.last,
  });

  final ApplicationRow app;
  final RoundRow round;
  final DateTime now;
  final bool first;
  final bool last;

  static const _bubble = 40.0;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final r = round;
    final (_, color) = resultLook(r.result);
    final at = r.at;
    final end = at?.add(Duration(minutes: r.durationMin));
    final open = r.result == RoundResult.upcoming;
    final live = open && at != null && !now.isBefore(at) && now.isBefore(end!);
    final ahead = open && (end == null || end.isAfter(now));
    final needsResult = open && end != null && !end.isAfter(now);
    final topics = topicsOf(r.topics);
    final when = at == null
        ? 'Time not set'
        : live
            ? 'Under way · ends ${fmtTime(end)}'
            : '${roundWhen(at, now)} · ${roundLength(r.durationMin)}';
    return Stack(
      children: [
        // The line runs between the bubbles, leaving a little air around each.
        if (!first)
          Positioned(
            left: _bubble / 2 - 1,
            top: 0,
            height: 4,
            child: Container(width: 2, color: k.track),
          ),
        if (!last)
          Positioned(
            left: _bubble / 2 - 1,
            top: 8 + _bubble + 4,
            bottom: 0,
            child: Container(width: 2, color: k.track),
          ),
        Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => showRoundSheet(context, app: app, round: r),
            child: Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBubble(icon: roundIcon(r.kind), color: color, size: _bubble),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                roundName(r.kind),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            // Over and not marked yet: the question below says so.
                            if (!needsResult) ...[
                              const SizedBox(width: 8),
                              ResultChip(result: r.result),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (live) ...[
                              const PulsingDot(color: KColors.study, size: 7),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Text(
                                when,
                                style: context.text.bodySmall?.copyWith(
                                  color: live ? k.ink : k.inkMuted,
                                  fontWeight: live ? FontWeight.w700 : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (r.withWhom != null) ...[
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(Icons.person_rounded, size: 14, color: k.inkMuted),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  r.withWhom!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (topics.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final t in topics.take(6)) TopicChip(t),
                              if (topics.length > 6) TopicChip('+${topics.length - 6}'),
                            ],
                          ),
                        ],
                        if (r.notes != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            r.notes!,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                          ),
                        ],
                        if (needsResult) ...[
                          const SizedBox(height: 10),
                          RoundResultPrompt(round: r),
                        ],
                        if (ahead && r.link != null) ...[
                          const SizedBox(height: 10),
                          TallPill(
                            label: 'Join',
                            icon: Icons.videocam_rounded,
                            color: KColors.study,
                            filled: live,
                            onTap: () => openLink(context, r.link!),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NotesCard extends StatelessWidget {
  const _NotesCard({required this.app});

  final ApplicationRow app;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.all(16),
        onTap: () => showApplicationSheet(context, app: app),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const InterviewLabel('Notes'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(app.notes!.trim(), style: context.text.bodyMedium),
            ),
          ],
        ),
      );
}
