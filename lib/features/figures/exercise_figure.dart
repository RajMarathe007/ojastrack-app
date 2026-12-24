import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../domain/exercise_motion.dart';
import '../../domain/training.dart';
import '../masters/exercise_scope.dart';
import 'exercise_info_sheet.dart';
import 'figure_painter.dart';

/// The key an exercise's own photos are filed under: its name without case
/// or extra spaces, the same key its history and records go by. Not the
/// library's match: that is a guess which lumps different exercises together
/// ("Hack squat" with "Back squat") and can change as the library grows,
/// which would move photos away from the exercise they were taken for.
String exercisePhotoKey(String exercise) => exerciseKey(exercise);

/// An exercise's figure, moving through the exercise while it is on screen.
///
/// It only ticks while visible: it stops when scrolled out of view, when its
/// route is covered, and when the system asks for less motion. Each tick
/// repaints just the figure, with no layout.
class ExerciseFigure extends StatefulWidget {
  const ExerciseFigure({
    super.key,
    required this.exercise,
    this.size = 160,
    this.color,
    this.highlight,
    this.animate = true,
    this.speed = 1,
  });

  /// The exercise's name, matched to your exercises and the library like
  /// everywhere else; names they don't know get a simple standing figure.
  final String exercise;

  /// Width and height of the square it draws in.
  final double size;

  /// The figure's colour; the theme's ink unless given.
  final Color? color;

  /// The colour of the working limbs; the workout colour unless given.
  final Color? highlight;

  /// Moves through the motion, or holds still at its clearest moment.
  final bool animate;

  /// How fast it moves: 1 is the natural pace, 0.5 half as fast.
  final double speed;

  @override
  State<ExerciseFigure> createState() => _ExerciseFigureState();
}

class _ExerciseFigureState extends State<ExerciseFigure> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this);
  late Motion _motion = motionFor(widget.exercise);
  ScrollPosition? _position;
  bool _visible = true;
  bool _calm = false;
  bool _checkPending = false;

  @override
  void initState() {
    super.initState();
    _setDuration();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Your exercises come first, and can change while it shows.
    _setMotion(exercisesOf(context).motionFor(widget.exercise));
    _calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_scheduleCheck);
      _position = position;
      _position?.addListener(_scheduleCheck);
    }
    _scheduleCheck();
    _sync();
  }

  @override
  void didUpdateWidget(ExerciseFigure old) {
    super.didUpdateWidget(old);
    if (old.exercise != widget.exercise) _motion = exercisesOf(context, listen: false).motionFor(widget.exercise);
    if (old.exercise != widget.exercise || old.speed != widget.speed) {
      _setDuration();
      if (_clock.isAnimating) _clock.repeat();
    }
    _sync();
  }

  /// Draws [motion] from now on, if it is a different one.
  void _setMotion(Motion motion) {
    if (identical(motion, _motion)) return;
    _motion = motion;
    _setDuration();
    if (_clock.isAnimating) _clock.repeat();
  }

  @override
  void dispose() {
    _position?.removeListener(_scheduleCheck);
    _clock.dispose();
    super.dispose();
  }

  void _setDuration() {
    final seconds = _motion.duration / math.max(0.1, widget.speed);
    _clock.duration = Duration(microseconds: (seconds * 1e6).round());
  }

  bool get _moving => widget.animate && !_calm;

  void _sync() {
    final run = _moving && _visible;
    if (run && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!run && _clock.isAnimating) {
      _clock.stop();
    }
  }

  /// Checks where it sits once the coming frame is laid out: a scroll moves
  /// it only at layout, so measuring straight away would see the old place.
  void _scheduleCheck() {
    if (_checkPending) return;
    _checkPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPending = false;
      if (mounted) _checkVisible();
    });
  }

  void _checkVisible() {
    final visible = _onScreen();
    if (visible != _visible) {
      _visible = visible;
      _sync();
    }
  }

  /// Whether any of it shows in the nearest scrolling view.
  bool _onScreen() {
    final box = context.findRenderObject();
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (box is! RenderBox || viewport is! RenderBox || !box.attached || !box.hasSize || !viewport.hasSize) {
      return true;
    }
    final rect = box.localToGlobal(Offset.zero, ancestor: viewport) & box.size;
    return rect.overlaps(Offset.zero & viewport.size);
  }

  @override
  Widget build(BuildContext context) {
    final style = FigureStyle.of(context, color: widget.color, highlight: widget.highlight);
    return Semantics(
      container: true,
      image: true,
      label: 'Figure doing ${widget.exercise}',
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.size,
          child: CustomPaint(
            painter: FigurePainter(
              rig: rigFor(_motion),
              style: style,
              clock: _moving ? _clock : null,
              seconds: _motion.stillTime,
            ),
          ),
        ),
      ),
    );
  }
}

/// A small still figure of an exercise in a rounded tile, for lists.
///
/// Tapping it opens the exercise's guide ([showExerciseInfo]) unless
/// [onTap] is given or [opensInfo] is false. A tappable thumb takes at least
/// 44 × 44 so it is easy to hit.
class ExerciseThumb extends StatelessWidget {
  const ExerciseThumb({
    super.key,
    required this.exercise,
    this.size = 44,
    this.color = KColors.workout,
    this.onTap,
    this.opensInfo = true,
  });

  /// The exercise's name; one of yours shows the figure of the built-in
  /// exercise it moves like, and names nothing knows get a simple standing
  /// figure.
  final String exercise;

  /// The tile's width and height.
  final double size;

  /// Tints the tile and the working limbs.
  final Color color;

  /// What a tap does, instead of opening the guide.
  final VoidCallback? onTap;

  /// Whether a tap opens the guide when [onTap] isn't given.
  final bool opensInfo;

  @override
  Widget build(BuildContext context) {
    final motion = exercisesOf(context).motionFor(exercise);
    final tile = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      clipBehavior: Clip.antiAlias,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: FigurePainter(
            rig: rigFor(motion),
            style: FigureStyle.of(context, highlight: color),
            seconds: motion.stillTime,
            fit: FigureFit.still,
            padding: 0.1,
          ),
        ),
      ),
    );
    final tap = onTap ?? (opensInfo ? () => showExerciseInfo(context, exercise) : null);
    if (tap == null) return ExcludeSemantics(child: tile);
    final hit = math.max(size, 44.0);
    return Semantics(
      container: true,
      button: true,
      label: 'How to do $exercise',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: SizedBox.square(dimension: hit, child: Center(child: tile)),
      ),
    );
  }
}
