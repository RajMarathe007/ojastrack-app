import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../domain/prep_types.dart';

IconData trackIcon(String? key) => switch (key) {
      'go' => Icons.terminal_rounded,
      'dsa' => Icons.account_tree_rounded,
      'sql' => Icons.storage_rounded,
      'design' => Icons.hub_rounded,
      'docker' => Icons.inventory_2_rounded,
      'kafka' => Icons.bolt_rounded,
      'grpc' => Icons.lan_rounded,
      'talk' => Icons.record_voice_over_rounded,
      _ => Icons.menu_book_rounded,
    };

IconData lessonKindIcon(LessonKind k) => switch (k) {
      LessonKind.lesson => Icons.school_rounded,
      LessonKind.project => Icons.construction_rounded,
      LessonKind.assessment => Icons.quiz_rounded,
      LessonKind.milestone => Icons.flag_rounded,
    };

/// Each of a lesson's four ticks keeps its own colour.
Color tickColor(int tick) => switch (tick) {
      Ticks.learned => KColors.study,
      Ticks.practised => KColors.focus,
      Ticks.notes => KColors.protein,
      _ => KColors.routine,
    };

IconData tickIcon(int tick) => switch (tick) {
      Ticks.learned => Icons.lightbulb_rounded,
      Ticks.practised => Icons.code_rounded,
      Ticks.notes => Icons.sticky_note_2_rounded,
      _ => Icons.forum_rounded,
    };

const tickOrder = [Ticks.learned, Ticks.practised, Ticks.notes, Ticks.qa];

/// "Tue 22 Dec", with the year when it isn't this year's.
String fmtDay(DateTime d, DateTime today) => d.year == today.year ? fmtShortDate(d) : '${fmtShortDate(d)} ${d.year}';

/// Copies [text] and says so.
Future<void> copyText(BuildContext context, String text, String message) async {
  await Clipboard.setData(ClipboardData(text: text));
  HapticFeedback.selectionClick();
  if (context.mounted) showKSnack(context, message, icon: Icons.content_copy_rounded);
}

/// A small caps heading. With [maxLines], a long one (an imported track's
/// name, say) ends in "…" instead of running off the card.
Widget sectionLabel(BuildContext context, String text, {int? maxLines}) => Text(text,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
    style: context.text.labelMedium?.copyWith(color: context.k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.4));

/// Four small dots, one per tick, filled when ticked.
class TickDots extends StatelessWidget {
  const TickDots({super.key, required this.ticks, this.size = 7});

  final int ticks;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final t in tickOrder)
            Container(
              width: size,
              height: size,
              margin: EdgeInsets.only(left: size * 0.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Ticks.has(ticks, t) ? tickColor(t) : context.k.track,
              ),
            ),
        ],
      );
}

const _short = {Ticks.learned: 'Learned', Ticks.practised: 'Practised', Ticks.notes: 'Notes', Ticks.qa: 'Q&A'};

/// A lesson's four ticks as toggles.
class TickChips extends StatelessWidget {
  const TickChips({super.key, required this.ticks, required this.onToggle, this.compact = false});

  final int ticks;
  final ValueChanged<int> onToggle;
  final bool compact;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final t in tickOrder)
            _TickChip(
              label: compact ? _short[t]! : Ticks.labels[t]!,
              icon: tickIcon(t),
              color: tickColor(t),
              on: Ticks.has(ticks, t),
              onTap: () {
                HapticFeedback.selectionClick();
                onToggle(t);
              },
            ),
        ],
      );
}

class _TickChip extends StatelessWidget {
  const _TickChip({required this.label, required this.icon, required this.color, required this.on, required this.onTap});

  final String label;
  final IconData icon;
  final Color color;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      button: true,
      toggled: on,
      child: Material(
        color: on ? color.withValues(alpha: 0.22) : k.track,
        shape: StadiumBorder(side: BorderSide(color: on ? color.withValues(alpha: 0.6) : Colors.transparent)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Icon(on ? Icons.check_circle_rounded : icon,
                      key: ValueKey(on), size: 15, color: on ? color : k.inkMuted),
                ),
                const SizedBox(width: 5),
                Text(label,
                    style: context.text.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: on ? k.ink : k.inkMuted,
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A ring that fills with [fraction], over a faint track.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.fraction,
    required this.child,
    this.size = 92,
    this.stroke = 8,
    this.colors = const [Color(0xFF5EEAD4), KColors.study],
  });

  final double fraction;
  final Widget child;
  final double size;
  final double stroke;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: fraction.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, f, child) => CustomPaint(
            painter: _RingPainter(f, stroke, colors, context.k.track),
            child: child,
          ),
          child: Center(child: child),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.f, this.stroke, this.colors, this.track);

  final double f;
  final double stroke;
  final List<Color> colors;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - stroke / 2);
    canvas.drawArc(rect, 0, 2 * math.pi, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = track);
    if (f <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * f,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(colors: colors, transform: const GradientRotation(-math.pi / 2)).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.f != f || old.track != track || old.stroke != stroke || old.colors != colors;
}

/// Minutes studied on each day, as bars against the daily target.
class StudyWeekBars extends StatelessWidget {
  const StudyWeekBars({super.key, required this.days, required this.minutes, required this.target, this.height = 64});

  final List<DateTime> days;
  final List<int> minutes;
  final int target;
  final double height;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final top = math.max(target, minutes.fold(0, math.max)).toDouble();
    return SizedBox(
      height: height + 18,
      child: Stack(
        children: [
          if (target > 0 && top > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 18 + height * target / top,
              child: Container(height: 1, color: KColors.study.withValues(alpha: 0.35)),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, d) in days.indexed)
                Expanded(
                  child: Tooltip(
                    message: '${fmtShortDate(d)} · ${fmtMins(minutes[i])}',
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TweenAnimationBuilder<double>(
                          tween: Tween(end: top == 0 ? 0 : minutes[i] / top),
                          duration: const Duration(milliseconds: 800),
                          curve: Curves.easeOutCubic,
                          builder: (context, f, _) => Container(
                            width: 18,
                            height: math.max(4, height * f),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              color: minutes[i] == 0
                                  ? k.track
                                  : target > 0 && minutes[i] >= target
                                      ? KColors.study
                                      : KColors.study.withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          weekdayName(d).substring(0, 1),
                          style: context.text.labelSmall?.copyWith(
                            color: i == days.length - 1 ? k.ink : k.inkMuted,
                            fontWeight: i == days.length - 1 ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A text field in a dialog. Returns the trimmed text, or null.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  String action = 'Save',
  int maxLength = 120,
  int maxLines = 1,
}) async {
  final c = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        maxLength: maxLength,
        maxLines: maxLines,
        minLines: 1,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: maxLines == 1 ? (v) => Navigator.pop(context, v) : null,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, c.text), child: Text(action)),
      ],
    ),
  );
  // The dialog still shows the field while it animates away.
  Future.delayed(const Duration(milliseconds: 500), c.dispose);
  final t = r?.trim();
  return t == null || t.isEmpty ? null : t;
}

Future<bool> confirm(BuildContext context, String title, String body, String action, {Color color = KColors.danger}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    ) ??
    false;
