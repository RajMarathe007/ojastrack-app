import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../domain/body_types.dart';
import '../../domain/exercise_book.dart';
import '../../state/app_state.dart';
import '../masters/exercise_scope.dart';
import '../photos/photo_widgets.dart';
import 'exercise_figure.dart';
import 'exercise_guide.dart';
import 'muscle_map.dart';

/// Opens a tall sheet about [exercise]: a large moving figure, the muscles
/// it works, how to do it, the usual mistakes, and your own photos of it.
Future<void> showExerciseInfo(BuildContext context, String exercise) {
  HapticFeedback.selectionClick();
  return showGlassSheet<void>(
    context,
    tall: true,
    tint: KColors.workout,
    builder: (_) => ExerciseInfoSheet(exercise: exercise),
  );
}

/// What [showExerciseInfo] shows: the figure with play and speed controls,
/// the muscle map, the how-to cues, the common mistakes and your photos.
class ExerciseInfoSheet extends StatelessWidget {
  const ExerciseInfoSheet({super.key, required this.exercise});

  /// The exercise's name, as you typed it, as you named it in Masters, or as
  /// the library has it.
  final String exercise;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    // Your exercises first, then the library.
    final book = exercisesOf(context);
    final entry = book.find(exercise);
    final muscles = book.musclesFor(exercise);
    final guide = guideFor(exercise, book: book);
    final notes = entry?.notes;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Text(exercise, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        Text(_subtitle(entry), style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
        const SizedBox(height: 14),
        _FigurePanel(exercise: exercise),
        _Section(
          title: 'Muscles worked',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!muscles.isEmpty) ...[
                Center(child: MuscleMap(work: muscles, height: 190)),
                const SizedBox(height: 12),
              ],
              MuscleLegend(work: muscles),
            ],
          ),
        ),
        _Section(
          title: 'How to do it',
          child: Column(
            children: [
              for (final (i, cue) in guide.cues.indexed)
                _Point(
                  lead: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: KColors.workout.withValues(alpha: 0.16), shape: BoxShape.circle),
                    child: Text(
                      '${i + 1}',
                      style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w700, color: KColors.workout),
                    ),
                  ),
                  text: cue,
                ),
            ],
          ),
        ),
        _Section(
          title: 'Common mistakes',
          child: Column(
            children: [
              for (final mistake in guide.mistakes)
                _Point(
                  lead: const Icon(Icons.do_not_disturb_on_rounded, size: 22, color: KColors.danger),
                  text: mistake,
                ),
            ],
          ),
        ),
        if (notes != null) _Section(title: 'Your notes', child: Text(notes, style: context.text.bodyMedium)),
        // Photos live in the app's database; previews without one leave them out.
        if (AppScope.maybeRead(context) != null)
          _Section(
            title: 'Your photos',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your setup, grip or form, to check against next time.',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                ),
                const SizedBox(height: 10),
                PhotoStrip(kind: PhotoKind.exercise, refId: exercisePhotoKey(exercise), color: KColors.workout),
              ],
            ),
          ),
      ],
    );
  }

  /// Its muscle group, and whether it is one of yours.
  static String _subtitle(ExerciseEntry? e) {
    if (e == null) return 'Not in the exercise library yet';
    final group = e.muscle?.label;
    if (!e.isYours) return group ?? '';
    return group == null ? 'Your exercise' : '$group · Your exercise';
  }
}

/// The big moving figure, with play or pause and slow motion under it unless
/// the phone asks for less motion.
class _FigurePanel extends StatefulWidget {
  const _FigurePanel({required this.exercise});

  final String exercise;

  @override
  State<_FigurePanel> createState() => _FigurePanelState();
}

class _FigurePanelState extends State<_FigurePanel> {
  bool _playing = true;
  bool _slow = false;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    // The sheet sits 10 in from each side, with 20 of padding and 8 more around the figure.
    final size = (MediaQuery.sizeOf(context).width - 76).clamp(120.0, 300.0);
    // When the phone asks for less motion the figure holds still, so play and
    // slow motion would have nothing to do.
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: k.glassFill,
        border: Border.all(color: k.glassBorder),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, 8, 8, still ? 8 : 4),
        child: Column(
          children: [
            Center(
              child: ExerciseFigure(exercise: widget.exercise, size: size, animate: _playing, speed: _slow ? 0.5 : 1),
            ),
            if (!still)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _RoundButton(
                    icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    label: _playing ? 'Pause' : 'Play',
                    onTap: () => setState(() => _playing = !_playing),
                  ),
                  const SizedBox(width: 8),
                  _RoundButton(
                    icon: Icons.slow_motion_video_rounded,
                    label: 'Slow motion',
                    selected: _slow,
                    onTap: () => setState(() => _slow = !_slow),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A titled part of the sheet.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      );
}

/// One cue or mistake: a marker, then the words.
class _Point extends StatelessWidget {
  const _Point({required this.lead, required this.text});

  final Widget lead;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 24, height: 24, child: Center(child: ExcludeSemantics(child: lead))),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(text, style: context.text.bodyMedium),
              ),
            ),
          ],
        ),
      );
}

/// A round icon button with a spoken label, 44 across.
class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.selected});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// On or off for a switch-like button; null for a plain one.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final on = selected ?? false;
    return Semantics(
      container: true,
      button: true,
      toggled: selected,
      label: label,
      child: Material(
        color: on ? KColors.workout.withValues(alpha: 0.18) : Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox.square(
            dimension: 44,
            child: Icon(icon, size: 24, color: on ? KColors.workout : k.ink),
          ),
        ),
      ),
    );
  }
}
