import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../data/db/database.dart';
import '../../domain/interview_types.dart';
import '../../domain/interviews.dart';
import '../lock/lock_service.dart';
import 'interviews_controller.dart';
import 'links.dart';

// ---- Colours and icons ----

const _slate = Color(0xFF94A3B8);

/// Each stage keeps its colour: cool while you wait, teal in interviews,
/// gold for an offer, green once accepted.
Color stageColor(AppStage s) => switch (s) {
      AppStage.wishlist => KColors.routine,
      AppStage.applied => KColors.focus,
      AppStage.screening => KColors.water,
      AppStage.interviewing => KColors.study,
      AppStage.offer => KColors.protein,
      AppStage.accepted => KColors.success,
      AppStage.rejected => KColors.danger,
      AppStage.withdrawn => _slate,
    };

IconData stageIcon(AppStage s) => switch (s) {
      AppStage.wishlist => Icons.bookmark_border_rounded,
      AppStage.applied => Icons.send_rounded,
      AppStage.screening => Icons.manage_search_rounded,
      AppStage.interviewing => Icons.forum_rounded,
      AppStage.offer => Icons.workspace_premium_rounded,
      AppStage.accepted => Icons.verified_rounded,
      AppStage.rejected => Icons.do_not_disturb_on_rounded,
      AppStage.withdrawn => Icons.undo_rounded,
    };

/// The order groups appear in on the Interviews screen: what needs you most
/// first, decided ones last.
const stageGroupOrder = [
  AppStage.offer,
  AppStage.interviewing,
  AppStage.screening,
  AppStage.applied,
  AppStage.wishlist,
  AppStage.accepted,
  AppStage.rejected,
  AppStage.withdrawn,
];

IconData roundIcon(RoundKind k) => switch (k) {
      RoundKind.onlineTest => Icons.quiz_rounded,
      RoundKind.phone => Icons.call_rounded,
      RoundKind.technical => Icons.terminal_rounded,
      RoundKind.coding => Icons.code_rounded,
      RoundKind.systemDesign => Icons.hub_rounded,
      RoundKind.managerial => Icons.groups_rounded,
      RoundKind.hr => Icons.handshake_rounded,
      RoundKind.other => Icons.event_rounded,
    };

/// A round's length: "45 min", "1h 30m".
String roundLength(int minutes) => minutes < 60 ? '$minutes min' : fmtMins(minutes);

/// Icon and colour for how a round went.
(IconData, Color) resultLook(RoundResult r) => switch (r) {
      RoundResult.upcoming => (Icons.schedule_rounded, KColors.focus),
      RoundResult.waiting => (Icons.hourglass_top_rounded, KColors.protein),
      RoundResult.passed => (Icons.check_circle_rounded, KColors.success),
      RoundResult.failed => (Icons.cancel_rounded, KColors.danger),
    };

bool _dark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

/// The colour of a next-step line, deeper on light backgrounds so it reads.
Color toneColor(BuildContext context, StepTone t) {
  final dark = _dark(context);
  return switch (t) {
    StepTone.calm || StepTone.closed => context.k.inkMuted,
    StepTone.soon => dark ? KColors.study : const Color(0xFF0F766E),
    StepTone.nudge => dark ? KColors.protein : const Color(0xFFB45309),
    StepTone.good => dark ? KColors.success : const Color(0xFF15803D),
  };
}

IconData toneIcon(StepTone t) => switch (t) {
      StepTone.calm => Icons.schedule_rounded,
      StepTone.soon => Icons.event_available_rounded,
      StepTone.nudge => Icons.flag_rounded,
      StepTone.good => Icons.celebration_rounded,
      StepTone.closed => Icons.inventory_2_rounded,
    };

// ---- Pieces ----

/// A company's first letter on a tile coloured from its name, so the same
/// company always looks the same.
class CompanyAvatar extends StatelessWidget {
  const CompanyAvatar({super.key, required this.company, this.size = 44});

  final String company;
  final double size;

  static const _palette = [
    KColors.routine,
    KColors.focus,
    KColors.water,
    KColors.protein,
    KColors.workout,
    KColors.streak,
    KColors.study,
    KColors.progress,
    KColors.success,
  ];

  /// The colour for [company]; capitals and spaces around it don't matter.
  static Color colorFor(String company) {
    var h = 7;
    for (final c in company.trim().toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0x3FFFFFFF;
    }
    return _palette[h % _palette.length];
  }

  /// The first letter or digit, in capitals ("?" when there is none).
  static String initialOf(String company) {
    final m = RegExp(r'[\p{L}\p{N}]', unicode: true).firstMatch(company);
    return m == null ? '?' : m[0]!.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final color = colorFor(company);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.34),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.30), color.withValues(alpha: 0.14)],
        ),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: ExcludeSemantics(
        child: Text(
          initialOf(company),
          textScaler: TextScaler.noScaling,
          style: numberStyle(context, size * 0.44, weight: FontWeight.w800, color: color),
        ),
      ),
    );
  }
}

/// A stage as a small rounded label in its colour.
class StagePill extends StatelessWidget {
  const StagePill({super.key, required this.stage});

  final AppStage stage;

  @override
  Widget build(BuildContext context) {
    final color = stageColor(stage);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
          const SizedBox(width: 5),
          Text(stage.label, style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

/// How a round went, as a small rounded label.
class ResultChip extends StatelessWidget {
  const ResultChip({super.key, required this.result});

  final RoundResult result;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = resultLook(result);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(result.label, style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

/// A topic as a small rounded label; a long one ends in "…". With [color],
/// it is tinted and written in that colour.
class TopicChip extends StatelessWidget {
  const TopicChip(this.label, {super.key, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: color?.withValues(alpha: 0.15) ?? context.k.ink.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w700, color: color),
        ),
      );
}

/// A next-step line: an icon and a short sentence in the tone's colour.
class NextStepLine extends StatelessWidget {
  const NextStepLine({super.key, required this.step, this.maxLines = 1});

  final NextStep step;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final color = toneColor(context, step.tone);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(toneIcon(step.tone), size: 15, color: color),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            step.text,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: context.text.labelLarge?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

/// A [PillButton] at least 44 px tall, so it is easy to hit.
class TallPill extends StatelessWidget {
  const TallPill({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
    this.icon,
    this.filled = false,
    this.wrap = false,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;
  final IconData? icon;
  final bool filled;

  /// See [PillButton.wrap]. Only for a pill whose width is bounded.
  final bool wrap;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: PillButton(
          label: label,
          color: color,
          onTap: onTap,
          icon: icon,
          filled: filled,
          wrap: wrap,
        ),
      );
}

/// One option in a row of choices. Long labels end in "…" instead of running
/// off the sheet. With large text a label may take two lines and the whole
/// row, so the words that tell the options apart stay in view.
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
    this.icon,
    this.maxWidth = 260,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;
  final IconData? icon;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : context.k.ink;
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;
    // Two lines of large text need squarer corners than a stadium, or the
    // first and last words run past its curved ends.
    final ShapeBorder shape =
        large ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)) : const StadiumBorder();
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? color : color.withValues(alpha: 0.14),
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 44, maxWidth: large ? double.infinity : maxWidth),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: large ? 2 : 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(selected ? Icons.check_rounded : icon, size: 16, color: selected ? fg : color),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: large ? 2 : 1,
                      softWrap: true,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w700),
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

/// The round glass button at the top of a full-screen page, 44 px.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;

  /// Read out by screen readers.
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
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

/// A small caps heading over a section. Screen readers can jump between
/// these.
class InterviewLabel extends StatelessWidget {
  const InterviewLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 8),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  text.toUpperCase(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelMedium?.copyWith(
                    color: context.k.inkMuted,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      );
}

/// Opens a meeting or job link; where it can't, copies it and says so.
Future<void> openLink(BuildContext context, String url) async {
  HapticFeedback.lightImpact();
  if (await LockScope.suspendForLaunch(context, openExternalLink(url))) return;
  await Clipboard.setData(ClipboardData(text: normalizeLink(url) ?? url.trim()));
  if (context.mounted) {
    showKSnack(context, 'Link copied · paste it in your browser', icon: Icons.link_rounded);
  }
}

/// Time left until [at] ("in 2:14:05"), ticking each second while it is on
/// screen.
class LiveCountdown extends StatefulWidget {
  const LiveCountdown({super.key, required this.at, this.style});

  final DateTime at;
  final TextStyle? style;

  @override
  State<LiveCountdown> createState() => _LiveCountdownState();
}

class _LiveCountdownState extends State<LiveCountdown> {
  OjasClock? _clock;
  bool _ticking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clock ??= ClockScope.of(context);
    final on = TickerMode.valuesOf(context).enabled;
    if (on == _ticking) return;
    _ticking = on;
    if (on) {
      _clock!.seconds.addListener(_tick);
    } else {
      _clock!.seconds.removeListener(_tick);
    }
  }

  void _tick() => setState(() {});

  @override
  void dispose() {
    if (_ticking) _clock!.seconds.removeListener(_tick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
        countdownText(widget.at, _clock!.now),
        maxLines: 1,
        style: widget.style,
      );
}

/// "How did it go?" with Passed, Waiting to hear and Not through, for a
/// round that is over but not marked yet.
class RoundResultPrompt extends StatelessWidget {
  const RoundResultPrompt({super.key, required this.round});

  final RoundRow round;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How did it go?',
            style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in const [RoundResult.passed, RoundResult.waiting, RoundResult.failed])
                ChoicePill(
                  label: r.label,
                  icon: resultLook(r).$1,
                  color: resultLook(r).$2,
                  selected: false,
                  onTap: () => recordRoundResult(context, round, r),
                ),
            ],
          ),
        ],
      );
}

/// Saves how [round] went, then offers the move its result points to, such
/// as Rejected after "Not through".
Future<void> recordRoundResult(BuildContext context, RoundRow round, RoundResult result) async {
  final ctrl = InterviewsScope.of(context);
  // The prompt goes away once the round is marked; the navigator stays.
  final host = Navigator.of(context).context;
  final a = ctrl.applicationById(round.applicationId);
  await ctrl.setRoundResult(round, result);
  if (!host.mounted) return;
  final what = '${roundName(round.kind)}: ${result.label.toLowerCase()}';
  final s = a == null ? null : suggestedStage(a.stage, round.kind, result);
  if (a == null || s == null || s == a.stage) {
    showKSnack(host, what, icon: resultLook(result).$1);
    return;
  }
  showKSnack(
    host,
    '$what · move ${a.company} to ${s.label}?',
    icon: resultLook(result).$1,
    actionLabel: 'Move',
    onAction: () => ctrl.setStage(ctrl.applicationById(a.id) ?? a, s),
  );
}
