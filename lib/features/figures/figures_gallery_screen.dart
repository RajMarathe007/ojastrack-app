import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../domain/exercise_library.dart';
import '../../domain/exercise_muscles.dart';
import 'exercise_figure.dart';
import 'exercise_info_sheet.dart';
import 'muscle_map.dart';

/// Every exercise in the library with its figure and muscle map, to check
/// the drawings at a glance. Tap one for its full guide.
class FiguresGalleryScreen extends StatefulWidget {
  const FiguresGalleryScreen({super.key});

  /// Fades and slides in, like the app's other full pages.
  static Route<void> route() => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const FiguresGalleryScreen(),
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
  State<FiguresGalleryScreen> createState() => _FiguresGalleryScreenState();
}

class _FiguresGalleryScreenState extends State<FiguresGalleryScreen> {
  bool _moving = true;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Semantics(
              container: true,
              button: true,
              label: 'Back',
              child: GlassCard(
                radius: 22,
                padding: const EdgeInsets.all(11),
                onTap: () => Navigator.pop(context),
                child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 22),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text('Exercise figures', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '${exerciseLibrary.length} exercises, each with the muscles it works. Tap one for how to do it.',
          style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
        ),
        const SizedBox(height: 12),
        PillButton(
          label: _moving ? 'Hold still' : 'Move',
          icon: _moving ? Icons.pause_rounded : Icons.play_arrow_rounded,
          color: KColors.workout,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _moving = !_moving);
          },
        ),
      ],
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListView.builder(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 32),
          itemCount: exerciseLibrary.length + 1,
          itemBuilder: (context, i) {
            final item = Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: i == 0 ? header : _FigureCard(info: exerciseLibrary[i - 1], moving: _moving),
            );
            // Only the first screenful arrives in a wave; later cards would wait too long.
            return i < 5 ? StaggeredEntrance(index: i, child: item) : item;
          },
        ),
      ),
    );
  }
}

/// One exercise: its name, its figure and its muscle map.
class _FigureCard extends StatelessWidget {
  const _FigureCard({required this.info, required this.moving});

  final ExerciseInfo info;
  final bool moving;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      onTap: () => showExerciseInfo(context, info.name),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(info.name, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 8),
              Text(info.muscle.label, style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              ExerciseFigure(exercise: info.name, size: 140, animate: moving),
              const SizedBox(width: 8),
              Expanded(child: Center(child: MuscleMap(work: musclesFor(info.name), height: 132))),
            ],
          ),
        ],
      ),
    );
  }
}
