import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../domain/interview_types.dart';
import '../../domain/interviews.dart';
import 'application_screen.dart';
import 'application_sheet.dart';
import 'interview_widgets.dart';
import 'interviews_controller.dart';
import 'interviews_screen.dart';
import 'mock_interview_screen.dart';

/// A small caps line at the top of a card, in the study colour, with a
/// pulsing dot while a round is under way.
class _Kicker extends StatelessWidget {
  const _Kicker(this.text, {this.live = false, this.trailing});

  final String text;
  final bool live;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          if (live) ...[
            const PulsingDot(color: KColors.study, size: 7),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelMedium?.copyWith(
                color: toneColor(context, StepTone.soon),
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      );
}

/// The countdown or end time shown beside a round's heading.
Widget _timeBeside(BuildContext context, ScheduledRound s, DateTime now) => s.isLive(now)
    ? Text(
        'ends ${fmtTime(s.end)}',
        style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w800),
      )
    : LiveCountdown(
        at: s.at,
        style: numberStyle(context, 16, weight: FontWeight.w800, color: toneColor(context, StepTone.soon)),
      );

/// The next round: when, a live countdown, and Join and Practise.
class NextInterviewCard extends StatelessWidget {
  const NextInterviewCard({super.key, required this.next});

  final ScheduledRound next;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final now = ClockScope.of(context).now;
    final r = next.round;
    final a = next.app;
    final live = next.isLive(now);
    return GlassCard(
      tint: KColors.study,
      padding: const EdgeInsets.all(16),
      onTap: () => Navigator.of(context).push(ApplicationScreen.route(a.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Kicker(live ? 'INTERVIEW NOW' : 'NEXT INTERVIEW', live: live, trailing: _timeBeside(context, next, now)),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CompanyAvatar(company: a.company, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      roundName(r.kind),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      '${a.company} · ${a.role}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [roundWhen(next.at, now), if (r.withWhom != null) 'with ${r.withWhom}'].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (r.link != null)
                TallPill(
                  label: 'Join',
                  icon: Icons.videocam_rounded,
                  color: KColors.study,
                  filled: true,
                  onTap: () => openLink(context, r.link!),
                ),
              TallPill(
                label: 'Practise',
                icon: Icons.record_voice_over_rounded,
                color: KColors.study,
                filled: r.link == null,
                onTap: () => Navigator.of(context).push(MockInterviewScreen.route(trackId: a.trackId)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- Prep tab ----

/// The Interviews section of the Prep tab: the next interview with its
/// countdown, the pipeline at a glance, and the way into mock interviews.
/// Shows nothing until the interviews controller is in place.
class PrepInterviewsCard extends StatelessWidget {
  const PrepInterviewsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = InterviewsScope.maybeOf(context);
    if (ctrl == null) return const SizedBox.shrink();
    final clock = ClockScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([ctrl, clock.minutes]),
      builder: (context, _) => _PrepInterviews(ctrl: ctrl, now: clock.now),
    );
  }
}

class _PrepInterviews extends StatelessWidget {
  const _PrepInterviews({required this.ctrl, required this.now});

  final InterviewsController ctrl;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final apps = ctrl.applications;
    final next = ctrl.next(now);
    final counts = ctrl.counts;
    final stale = ctrl.stale(now);
    final week = ctrl.roundsThisWeek(now);
    final offers = ctrl.offerCount;
    final subtitle = apps.isEmpty
        ? 'Track the jobs you apply for and practise with mock interviews.'
        : [
            '${ctrl.activeCount} active',
            if (week > 0) '$week this week',
            if (offers > 0) offers == 1 ? '1 offer' : '$offers offers',
          ].join(' · ');
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconBubble(icon: Icons.work_rounded, color: KColors.study, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Interviews', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
              if (apps.isNotEmpty)
                IconButton(
                  tooltip: 'All applications',
                  onPressed: () => Navigator.of(context).push(InterviewsScreen.route()),
                  icon: Icon(Icons.chevron_right_rounded, color: k.inkMuted),
                ),
            ],
          ),
          if (next != null) ...[
            const SizedBox(height: 12),
            _NextRow(next: next, now: now),
          ],
          if (apps.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in const [AppStage.applied, AppStage.screening, AppStage.interviewing, AppStage.offer])
                  if (counts[s]! > 0)
                    ChoicePill(
                      label: '${s.label} · ${counts[s]}',
                      icon: stageIcon(s),
                      color: stageColor(s),
                      selected: false,
                      onTap: () => Navigator.of(context).push(InterviewsScreen.route(stage: s)),
                    ),
              ],
            ),
          ],
          if (stale.isNotEmpty) ...[
            const SizedBox(height: 10),
            NextStepLine(
              step: NextStep(
                '${stale.length == 1 ? '1 application' : '${stale.length} applications'} quiet for two weeks '
                '· follow up or close',
                StepTone.nudge,
              ),
              maxLines: 2,
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TallPill(
                label: 'Mock interview',
                icon: Icons.record_voice_over_rounded,
                color: KColors.study,
                filled: true,
                onTap: () => Navigator.of(context).push(MockInterviewScreen.route(trackId: next?.app.trackId)),
              ),
              if (apps.isEmpty)
                TallPill(
                  label: 'Add application',
                  icon: Icons.add_rounded,
                  color: KColors.study,
                  onTap: () => showApplicationSheet(context),
                )
              else
                TallPill(
                  label: 'Applications',
                  icon: Icons.work_outline_rounded,
                  color: KColors.study,
                  onTap: () => Navigator.of(context).push(InterviewsScreen.route()),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The next round in one line, with its countdown.
class _NextRow extends StatelessWidget {
  const _NextRow({required this.next, required this.now});

  final ScheduledRound next;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final live = next.isLive(now);
    return Material(
      color: KColors.study.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).push(ApplicationScreen.route(next.app.id)),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              CompanyAvatar(company: next.app.company, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${roundName(next.round.kind)} · ${next.app.company}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      live ? 'Under way · ends ${fmtTime(next.end)}' : roundWhen(next.at, now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (live)
                const PulsingDot(color: KColors.study, size: 8)
              else
                LiveCountdown(
                  at: next.at,
                  style: numberStyle(context, 15, weight: FontWeight.w800, color: toneColor(context, StepTone.soon)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Today tab ----

/// The Today card for an interview today or tomorrow: when and with whom, a
/// last-minute checklist from its topics, Join, and a 10-minute practice.
/// Once a round today is over, it asks how it went. Shows nothing when no
/// round is that close.
class TodayInterviewCard extends StatelessWidget {
  const TodayInterviewCard({super.key});

  /// Whether the card has something to show at [now].
  static bool showsAt(InterviewsController ctrl, DateTime now) => ctrl.forToday(now) != null;

  @override
  Widget build(BuildContext context) {
    final ctrl = InterviewsScope.maybeOf(context);
    if (ctrl == null) return const SizedBox.shrink();
    final clock = ClockScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([ctrl, clock.minutes]),
      builder: (context, _) {
        final now = clock.now;
        final s = ctrl.forToday(now);
        return s == null ? const SizedBox.shrink() : _TodayInterview(ctrl: ctrl, s: s, now: now);
      },
    );
  }
}

class _TodayInterview extends StatelessWidget {
  const _TodayInterview({required this.ctrl, required this.s, required this.now});

  final InterviewsController ctrl;
  final ScheduledRound s;
  final DateTime now;

  /// Practise 10 min: five questions at about two minutes each.
  static const _practiceQuestions = 5;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final r = s.round;
    final a = s.app;
    final live = s.isLive(now);
    final ended = !s.end.isAfter(now);
    final kicker = ended
        ? 'EARLIER TODAY'
        : live
            ? 'INTERVIEW NOW'
            : daysBetween(now, s.at) == 0
                ? 'INTERVIEW TODAY'
                : 'INTERVIEW TOMORROW';
    final checklist = roundChecklist(r).take(6).toList();
    final ticked = ctrl.checked(r.id);
    final more = ended ? 0 : ctrl.moreSoon(now, s);
    return GlassCard(
      tint: KColors.study,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Kicker(kicker, live: live, trailing: ended ? null : _timeBeside(context, s, now)),
          const SizedBox(height: 10),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.of(context).push(ApplicationScreen.route(a.id)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CompanyAvatar(company: a.company, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            roundName(r.kind),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '${a.company} · ${a.role}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              '${fmtTime(s.at)} – ${fmtTime(s.end)}',
                              if (r.withWhom != null) 'with ${r.withWhom}',
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (ended) ...[
            const SizedBox(height: 12),
            RoundResultPrompt(round: r),
          ] else ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'LAST-MINUTE CHECK',
                    style: context.text.labelSmall?.copyWith(
                      color: k.inkMuted,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                Text(
                  '${ticked.where((i) => i < checklist.length).length} of ${checklist.length}',
                  style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 2),
            for (final (i, item) in checklist.indexed)
              _CheckRow(
                text: item,
                done: ticked.contains(i),
                onTap: () {
                  HapticFeedback.selectionClick();
                  ctrl.toggleCheck(r.id, i);
                },
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (r.link != null)
                  TallPill(
                    label: 'Join',
                    icon: Icons.videocam_rounded,
                    color: KColors.study,
                    filled: true,
                    onTap: () => openLink(context, r.link!),
                  ),
                TallPill(
                  label: 'Practise 10 min',
                  icon: Icons.record_voice_over_rounded,
                  color: KColors.study,
                  filled: r.link == null,
                  onTap: () => Navigator.of(context).push(
                    MockInterviewScreen.route(trackId: a.trackId, questions: _practiceQuestions),
                  ),
                ),
              ],
            ),
            if (more > 0) ...[
              const SizedBox(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.of(context).push(InterviewsScreen.route()),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Icon(Icons.event_note_rounded, size: 18, color: k.inkMuted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          more == 1 ? '1 more round today or tomorrow' : '$more more rounds today or tomorrow',
                          style: context.text.labelLarge?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: k.inkMuted),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// One line of the last-minute checklist: tap to tick it.
class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.text, required this.done, required this.onTap});

  final String text;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      checked: done,
      label: text,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  key: ValueKey(done),
                  size: 22,
                  color: done ? KColors.success : k.inkMuted,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: context.text.bodyMedium?.copyWith(
                    color: done ? k.inkMuted : k.ink,
                    decoration: done ? TextDecoration.lineThrough : null,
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
