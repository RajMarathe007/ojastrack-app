import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/time/day_phase.dart';
import '../../../core/time/ojas_clock.dart';
import '../../../core/widgets/glass_card.dart';
import '../../dev/time_preview_sheet.dart';
import '../../photos/profile_avatar.dart';
import '../../profile/profile_settings_screen.dart';
import '../../voice/voice_sheet.dart' show VoiceLogButton;
import '../data/today_models.dart';

class TodayHeader extends StatelessWidget {
  const TodayHeader({
    super.key,
    required this.snap,
    required this.now,
    required this.phase,
    required this.userName,
  });

  final TodaySnapshot snap;
  final DateTime now;
  final DayPhase phase;
  final String userName;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final clock = ClockScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // The time of day gives way first when the row is short of room
            // (a narrow phone or large text).
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _Pill(icon: phase.icon, label: '${phase.label} · ${fmtTime(now)}', color: k.ink, shrinks: true),
              ),
            ),
            const SizedBox(width: 8),
            if (kShowTimePreview) ...[
              _RoundButton(
                icon: Icons.schedule_rounded,
                tooltip: 'Preview time of day',
                highlight: clock.isPreviewing,
                onTap: () => showTimePreviewSheet(context),
              ),
              const SizedBox(width: 8),
            ],
            const VoiceLogButton(),
            const SizedBox(width: 8),
            _Pill(
              icon: Icons.local_fire_department_rounded,
              label: '${snap.streakDays}',
              color: KColors.streak,
            ),
            const SizedBox(width: 8),
            _Avatar(
              name: userName,
              onTap: () => Navigator.of(context).push(ProfileSettingsScreen.route()),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          '${greetingFor(now)},',
          style: context.text.headlineSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w500),
        ),
        Text(
          userName,
          style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w700, height: 1.15),
        ),
        const SizedBox(height: 6),
        Text(
          snap.total == 0
              ? '${fmtDate(now)} · nothing planned'
              : '${fmtDate(now)} · ${snap.doneCount} of ${snap.total} done',
          style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
        ),
        if (clock.isPreviewing) ...[
          const SizedBox(height: 12),
          GlassCard(
            tint: KColors.protein,
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            radius: 18,
            child: Row(
              children: [
                const Icon(Icons.visibility_rounded, size: 18, color: KColors.protein),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Previewing another time', style: context.text.labelLarge),
                ),
                TextButton(onPressed: clock.resetPreview, child: const Text('Back to live')),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Gradient initial; opens Profile & Settings.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Profile and settings',
        child: GestureDetector(
          onTap: onTap,
          child: Hero(tag: 'ojas-avatar', child: ProfileAvatar(name: name, size: 36)),
        ),
      );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.color, this.shrinks = false});

  final IconData icon;
  final String label;
  final Color color;

  /// The label ends in "…" when the pill gets less room than it needs.
  /// Only for a pill whose width is bounded (inside Expanded or Flexible).
  final bool shrinks;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    );
    return GlassCard(
      radius: 20,
      blur: 12,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          if (shrinks) Flexible(child: text) else text,
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.highlight = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: GlassCard(
          radius: 20,
          blur: 12,
          tint: highlight ? KColors.protein : null,
          padding: const EdgeInsets.all(7),
          onTap: onTap,
          child: Icon(icon, size: 18, color: highlight ? KColors.protein : context.k.ink),
        ),
      );
}
