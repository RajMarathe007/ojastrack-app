import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/body.dart';
import '../../domain/body_types.dart';
import '../photos/photo_widgets.dart' show photoStoreOf;
import '../progress/progress_charts.dart' show dayMonth;
import 'body_controller.dart';
import 'body_widgets.dart';
import 'progress_photos.dart';

/// Before and after: two days of the same pose in one frame, with a divider
/// you drag across. Pick the days underneath.
class PhotoCompareScreen extends StatefulWidget {
  const PhotoCompareScreen({super.key, this.pose});

  /// The pose to start with; null picks the first one with two days.
  final BodyPose? pose;

  static Route<void> route({BodyPose? pose}) => bodyRoute((_) => PhotoCompareScreen(pose: pose));

  @override
  State<PhotoCompareScreen> createState() => _PhotoCompareScreenState();
}

class _PhotoCompareScreenState extends State<PhotoCompareScreen> {
  BodyPose? _pose;
  String? _beforeId;
  String? _afterId;

  BodyPose _startPose(List<PhotoRow> photos) {
    final wanted = widget.pose;
    if (wanted != null) return wanted;
    return BodyPose.values.where((p) => poseTimeline(photos, p).length >= 2).firstOrNull ?? BodyPose.front;
  }

  /// Picks [p] for one side; the earlier of the two always shows as before.
  /// The photo already on the other side is left there, so the two differ.
  void _pick(PhotoRow p, {required bool before, required PhotoRow other}) {
    if (p.id == other.id) return;
    HapticFeedback.selectionClick();
    setState(() {
      final swap = before ? p.takenAt.isAfter(other.takenAt) : p.takenAt.isBefore(other.takenAt);
      if (swap) {
        _beforeId = before ? other.id : p.id;
        _afterId = before ? p.id : other.id;
      } else {
        before ? _beforeId = p.id : _afterId = p.id;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final body = BodyScope.of(context);
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: body,
          builder: (context, _) {
            final pose = _pose ??= _startPose(body.photos);
            final line = poseTimeline(body.photos, pose);
            final before = line.where((p) => p.id == _beforeId).firstOrNull ?? line.firstOrNull;
            final after = line.where((p) => p.id == _afterId).firstOrNull ?? line.lastOrNull;
            final sections = <Widget>[
              const BodyTopBar(title: 'Before and after'),
              Segmented<BodyPose>(
                options: BodyPose.values,
                selected: pose,
                label: (p) => p.label,
                onSelected: (p) => setState(() {
                  _pose = p;
                  _beforeId = _afterId = null;
                }),
              ),
              if (line.length < 2 || before == null || after == null)
                _NotYet(pose: pose, count: line.length)
              else ...[
                GlassCard(
                  radius: 28,
                  padding: const EdgeInsets.all(8),
                  child: BeforeAfterSlider(before: before, after: after),
                ),
                _Summary(before: before, after: after),
                _DayStrip(
                  label: 'Before',
                  photos: line,
                  selected: before.id,
                  onSelected: (p) => _pick(p, before: true, other: after),
                ),
                _DayStrip(
                  label: 'After',
                  photos: line,
                  selected: after.id,
                  onSelected: (p) => _pick(p, before: false, other: before),
                ),
              ],
            ];
            return ListView(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 32),
              children: [
                for (final (i, w) in sections.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: StaggeredEntrance(index: i, child: w),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Fewer than two days of this pose: what to do about it.
class _NotYet extends StatelessWidget {
  const _NotYet({required this.pose, required this.count});

  final BodyPose pose;
  final int count;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final name = pose.label.toLowerCase();
    return GlassCard(
      tint: bodyColor,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBubble(icon: poseIcon(pose), color: bodyColor, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  count == 0 ? 'No $name photos yet' : 'One $name photo so far',
                  style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Comparing needs $name photos from two different days. Take one now and another in a few weeks, '
            'in the same spot and light.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted, height: 1.4),
          ),
          const SizedBox(height: 14),
          PillButton(
            label: 'Add a $name photo',
            icon: Icons.add_a_photo_rounded,
            color: bodyColor,
            filled: true,
            onTap: () => addProgressPhoto(context, pose: pose),
          ),
        ],
      ),
    );
  }
}

/// The two days side by side with their weights, and the change between.
class _Summary extends StatelessWidget {
  const _Summary({required this.before, required this.after});

  final PhotoRow before;
  final PhotoRow after;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final body = BodyScope.of(context);
    final w0 = body.on(before.takenAt)?.weightKg;
    final w1 = body.on(after.takenAt)?.weightKg;
    final days = daysBetween(before.takenAt, after.takenAt);
    final weeks = (days / 7).round();
    final span = days < 14 ? '$days ${days == 1 ? 'day' : 'days'}' : '$weeks weeks';

    Widget side(String label, PhotoRow p, double? w, CrossAxisAlignment align) => Column(
          crossAxisAlignment: align,
          children: [
            Text(label.toUpperCase(),
                style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
            const SizedBox(height: 2),
            Text(dayMonth(p.takenAt), style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            Text(w == null ? 'No weigh-in' : fmtKg(w), style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ],
        );

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          side('Before', before, w0, CrossAxisAlignment.start),
          Expanded(
            child: Column(
              children: [
                Text(
                  w0 == null || w1 == null ? span : fmtKgChange(w1 - w0),
                  textAlign: TextAlign.center,
                  style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
                Text(
                  w0 == null || w1 == null ? 'apart' : 'over $span',
                  textAlign: TextAlign.center,
                  style: context.text.labelSmall?.copyWith(color: k.inkMuted),
                ),
              ],
            ),
          ),
          side('After', after, w1, CrossAxisAlignment.end),
        ],
      ),
    );
  }
}

/// A sideways row of one pose's days to pick from, the picked one ringed.
class _DayStrip extends StatefulWidget {
  const _DayStrip({required this.label, required this.photos, required this.selected, required this.onSelected});

  final String label;

  /// Oldest first.
  final List<PhotoRow> photos;
  final String selected;
  final ValueChanged<PhotoRow> onSelected;

  @override
  State<_DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<_DayStrip> {
  static const _thumb = 58.0, _gap = 8.0, _extent = _thumb + 10 + _gap;
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label, style: context.text.labelLarge?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, c) {
          // Start with the picked day in view.
          _scroll ??= ScrollController(
            initialScrollOffset: () {
              final i = widget.photos.indexWhere((p) => p.id == widget.selected);
              final max = math.max(0.0, widget.photos.length * _extent - _gap - c.maxWidth);
              return (i * _extent - (c.maxWidth - _extent) / 2).clamp(0.0, max);
            }(),
          );
          return SizedBox(
            height: _thumb * 4 / 3 + 10 + 22,
            child: ListView.separated(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: widget.photos.length,
              separatorBuilder: (_, _) => const SizedBox(width: _gap),
              itemBuilder: (context, i) {
                final p = widget.photos[i];
                final picked = p.id == widget.selected;
                return Column(
                  children: [
                    PoseThumb(
                      photo: p,
                      width: _thumb,
                      hero: false,
                      showPose: false,
                      selected: picked,
                      onTap: () => widget.onSelected(p),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      dayMonth(p.takenAt),
                      style: context.text.labelSmall?.copyWith(
                        color: picked ? k.ink : k.inkMuted,
                        fontWeight: picked ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        }),
      ],
    );
  }
}

/// Two photos in one 3:4 frame: before on the left of the divider, after on
/// the right. Drag anywhere, or tap, to move the divider.
class BeforeAfterSlider extends StatefulWidget {
  const BeforeAfterSlider({super.key, required this.before, required this.after});

  final PhotoRow before;
  final PhotoRow after;

  @override
  State<BeforeAfterSlider> createState() => _BeforeAfterSliderState();
}

class _BeforeAfterSliderState extends State<BeforeAfterSlider> {
  double _split = 0.5;
  late Widget _beforeImage = _image(widget.before.id);
  late Widget _afterImage = _image(widget.after.id);

  Widget _image(String id) => _FullPhoto(key: ValueKey(id), id: id);

  @override
  void didUpdateWidget(BeforeAfterSlider old) {
    super.didUpdateWidget(old);
    if (old.before.id != widget.before.id) _beforeImage = _image(widget.before.id);
    if (old.after.id != widget.after.id) _afterImage = _image(widget.after.id);
  }

  void _move(double x, double width) {
    final next = (x / width).clamp(0.0, 1.0);
    if ((next * 20).round() != (_split * 20).round()) HapticFeedback.selectionClick();
    setState(() => _split = next);
  }

  void _nudge(double by) => setState(() => _split = (_split + by).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 3 / 4,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(21),
          child: LayoutBuilder(builder: (context, c) {
            final w = c.maxWidth, h = c.maxHeight;
            final x = _split * w;
            final pct = (_split * 100).round();
            return Semantics(
              slider: true,
              label: 'Before and after divider',
              value: '$pct% before',
              increasedValue: '${math.min(100, pct + 10)}% before',
              decreasedValue: '${math.max(0, pct - 10)}% before',
              onIncrease: () => _nudge(0.1),
              onDecrease: () => _nudge(-0.1),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _move(d.localPosition.dx, w),
                onHorizontalDragStart: (d) => _move(d.localPosition.dx, w),
                onHorizontalDragUpdate: (d) => _move(d.localPosition.dx, w),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _afterImage,
                    ClipRect(clipper: _LeftOf(x), child: _beforeImage),
                    Positioned(
                      left: x - 1,
                      top: 0,
                      bottom: 0,
                      width: 2,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 6)],
                        ),
                      ),
                    ),
                    Positioned(
                      left: x - 22,
                      top: h / 2 - 22,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 3))],
                        ),
                        child: const Icon(Icons.compare_arrows_rounded, color: Color(0xFF1A1020), size: 24),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      top: 10,
                      child: _Tag('Before', visible: _split > 0.18),
                    ),
                    Positioned(
                      right: 10,
                      top: 10,
                      child: _Tag('After', visible: _split < 0.82),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      );
}

class _LeftOf extends CustomClipper<Rect> {
  _LeftOf(this.x);

  final double x;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, 0, x.clamp(0, size.width), size.height);

  @override
  bool shouldReclip(_LeftOf old) => old.x != x;
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {required this.visible});

  final String text;
  final bool visible;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: visible ? 1 : 0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(text,
              style: context.text.labelMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
        ),
      );
}

/// A photo's full picture, filling its box, faded in once it is read.
class _FullPhoto extends StatefulWidget {
  const _FullPhoto({super.key, required this.id});

  final String id;

  @override
  State<_FullPhoto> createState() => _FullPhotoState();
}

class _FullPhotoState extends State<_FullPhoto> {
  late final Future<Uint8List?> _bytes = photoStoreOf(context).image(widget.id);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: _bytes,
        builder: (context, snap) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: snap.data == null
              ? ColoredBox(key: const ValueKey('empty'), color: context.k.track)
              : Image.memory(snap.data!,
                  key: const ValueKey('photo'), fit: BoxFit.cover, gaplessPlayback: true, width: double.infinity),
        ),
      );
}
