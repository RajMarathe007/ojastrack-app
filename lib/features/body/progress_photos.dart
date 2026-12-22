import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../data/photo_store.dart';
import '../../domain/body.dart';
import '../../domain/body_types.dart';
import '../photos/photo_widgets.dart';
import '../prep/prep_widgets.dart' show sectionLabel;
import '../progress/progress_charts.dart' show dayMonth;
import 'body_controller.dart';
import 'body_widgets.dart';
import 'photo_compare.dart';

/// Asks which pose a progress photo is (front, side or back).
Future<BodyPose?> pickPose(BuildContext context) => showGlassSheet<BodyPose>(
      context,
      tint: bodyColor,
      builder: (context) => const _PosePicker(),
    );

class _PosePicker extends StatelessWidget {
  const _PosePicker();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final body = BodyScope.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('Which pose?', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            'The same pose, spot and light each time make before and after line up.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (final (i, pose) in BodyPose.values.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: _PoseTile(
                    pose: pose,
                    last: poseTimeline(body.photos, pose).lastOrNull?.takenAt,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.pop(context, pose);
                    },
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _PoseTile extends StatelessWidget {
  const _PoseTile({required this.pose, required this.last, required this.onTap});

  final BodyPose pose;
  final DateTime? last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final when = last;
    final caption = when == null
        ? 'None yet'
        : daysBetween(when, ClockScope.of(context).now) == 0
            ? 'Done today'
            : 'Last ${dayMonth(when)}';
    return Semantics(
      container: true,
      button: true,
      label: '${pose.label} photo, $caption',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: bodyColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 6),
            child: Column(
              children: [
                Icon(poseIcon(pose), size: 34, color: bodyColor),
                const SizedBox(height: 8),
                Text(pose.label, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelSmall?.copyWith(color: k.inkMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for the pose (unless given), then a photo from the camera or the
/// gallery, and returns it shrunk and ready to keep; null when you cancel.
/// Problems show as a message.
Future<(BodyPose, PreparedPhoto)?> pickProgressPhoto(BuildContext context, {BodyPose? pose}) async {
  final chosen = pose ?? await pickPose(context);
  if (chosen == null || !context.mounted) return null;
  try {
    final bytes = await pickPhotoBytes(context, title: 'Add a ${chosen.label.toLowerCase()} photo');
    if (bytes == null) return null;
    return (chosen, await preparePhoto(bytes));
  } on FormatException catch (e) {
    if (context.mounted) showKSnack(context, e.message, icon: Icons.broken_image_rounded);
  } on PlatformException catch (e) {
    if (context.mounted) {
      showKSnack(
        context,
        e.code.contains('denied')
            ? 'OjasTrack can’t use the camera. Allow it in Settings › Apps.'
            : 'The photo could not be added.',
        icon: Icons.no_photography_rounded,
      );
    }
  } on MissingPluginException {
    if (context.mounted) {
      showKSnack(context, 'Photos can’t be added on this device.', icon: Icons.no_photography_rounded);
    }
  }
  return null;
}

/// Adds a progress photo: asks for the pose and the photo, keeps it (linked
/// to today's weigh-in when there is one) and offers undo.
Future<void> addProgressPhoto(BuildContext context, {BodyPose? pose}) async {
  final body = BodyScope.of(context);
  final picked = await pickProgressPhoto(context, pose: pose);
  if (picked == null) return;
  final (chosen, photo) = picked;
  final id = await body.addPhoto(photo, pose: chosen, refId: body.todayWeight?.log.id);
  HapticFeedback.lightImpact();
  if (context.mounted) {
    showKSnack(context, '${chosen.label} photo added',
        icon: Icons.photo_camera_rounded, onAction: () => body.removePhoto(id));
  }
}

/// Opens [photos] full screen at [initial], each labelled with its pose, day
/// and that day's weight, with delete and undo.
Future<void> openProgressPhotos(BuildContext context, List<PhotoRow> photos, int initial) {
  final body = BodyScope.of(context);
  return showPhotoViewer(
    context,
    photos: photos,
    initial: initial,
    caption: (p) {
      final w = body.on(p.takenAt)?.weightKg;
      return '${p.pose?.label ?? 'Photo'} · ${fmtShortDate(p.takenAt)}${w == null ? '' : ' · ${fmtKg(w)}'}';
    },
    onDelete: (p) async {
      await body.removePhoto(p.id);
      if (context.mounted) {
        showKSnack(context, 'Photo deleted',
            icon: Icons.delete_outline_rounded, onAction: () => body.restorePhoto(p.id));
      }
    },
  );
}

/// A progress photo's small picture in portrait (3:4), with its pose in the
/// corner. Flies into the full-screen viewer when [hero] is on.
class PoseThumb extends StatefulWidget {
  const PoseThumb({
    super.key,
    required this.photo,
    required this.width,
    this.onTap,
    this.hero = true,
    this.showPose = true,
    this.selected,
  });

  final PhotoRow photo;
  final double width;
  final VoidCallback? onTap;

  /// Off when the same photo can show twice on a screen.
  final bool hero;
  final bool showPose;

  /// Whether it is the one picked, ringed in the Body accent; null for
  /// photos that are not picked from.
  final bool? selected;

  @override
  State<PoseThumb> createState() => _PoseThumbState();
}

class _PoseThumbState extends State<PoseThumb> {
  late Future<Uint8List?> _bytes = photoStoreOf(context).thumb(widget.photo.id);

  @override
  void didUpdateWidget(PoseThumb old) {
    super.didUpdateWidget(old);
    if (old.photo.id != widget.photo.id) _bytes = photoStoreOf(context).thumb(widget.photo.id);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final w = widget.width;
    final pose = widget.photo.pose;
    Widget box = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: w,
        height: w * 4 / 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder<Uint8List?>(
              future: _bytes,
              builder: (context, snap) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: snap.data == null
                    ? ColoredBox(key: const ValueKey('empty'), color: k.track)
                    : Image.memory(snap.data!, key: const ValueKey('photo'), fit: BoxFit.cover, gaplessPlayback: true),
              ),
            ),
            if (widget.showPose && pose != null)
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.48),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    pose.label,
                    style: context.text.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (widget.hero) box = Hero(tag: 'photo-${widget.photo.id}', child: box);
    final selected = widget.selected;
    if (selected != null) {
      box = AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18.5),
          border: Border.all(color: selected ? bodyColor : Colors.transparent, width: 2.5),
        ),
        child: box,
      );
    }
    return Semantics(
      image: true,
      button: widget.onTap != null,
      selected: selected ?? false,
      label: '${pose?.label ?? 'Progress'} photo, ${fmtShortDate(widget.photo.takenAt)}',
      child: GestureDetector(onTap: widget.onTap, child: box),
    );
  }
}

/// One day of progress photos: the day, its weight and the pictures.
class PhotoDayRow extends StatelessWidget {
  const PhotoDayRow({super.key, required this.group, required this.onOpen});

  final PhotoDay group;

  /// Opens a photo of this day full screen.
  final ValueChanged<PhotoRow> onOpen;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final body = BodyScope.of(context);
    final weight = body.on(group.day)?.weightKg;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                dayLabel(group.day, body.today),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (weight != null) ...[
              const SizedBox(width: 8),
              Text(fmtKg(weight), style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
            ],
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, c) {
          const gap = 8.0;
          final w = ((c.maxWidth - 2 * gap) / 3).clamp(56.0, 112.0);
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final p in group.photos) PoseThumb(photo: p, width: w, onTap: () => onOpen(p)),
            ],
          );
        }),
      ],
    );
  }
}

/// The progress photos section: a timeline by day with pose filters, add a
/// photo, compare two days and the full-screen viewer.
class ProgressPhotosCard extends StatefulWidget {
  const ProgressPhotosCard({super.key, this.days = 2});

  /// Days shown here; the rest are a tap away.
  final int days;

  @override
  State<ProgressPhotosCard> createState() => _ProgressPhotosCardState();
}

class _ProgressPhotosCardState extends State<ProgressPhotosCard> {
  BodyPose? _pose;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    // Watched, so a photo added or deleted shows at once wherever the card sits.
    final body = BodyScope.watch(context);
    final all = body.photos;
    final groups = photosByDay(all, pose: _pose);
    final shown = groups.take(widget.days).toList();
    final flat = [for (final g in groups) ...g.photos];
    final comparable = [
      for (final p in BodyPose.values)
        if (poseTimeline(all, p).length >= 2) p,
    ];
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: sectionLabel(context, 'PROGRESS PHOTOS', maxLines: 1)),
              PillButton(
                label: 'Add photo',
                icon: Icons.add_a_photo_rounded,
                color: bodyColor,
                onTap: () => addProgressPhoto(context, pose: _pose),
              ),
            ],
          ),
          if (all.isEmpty) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconBubble(icon: Icons.photo_camera_front_rounded, color: bodyColor, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Front, side and back every few weeks show change the scale can’t. '
                    'They stay on this phone and in your backups, never on a server.',
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted, height: 1.4),
                  ),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 14),
            Segmented<BodyPose?>(
              options: const [null, ...BodyPose.values],
              selected: _pose,
              label: (p) => p?.label ?? 'All',
              semanticPrefix: 'Show ',
              onSelected: (p) => setState(() => _pose = p),
            ),
            const SizedBox(height: 16),
            if (groups.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('No ${_pose!.label.toLowerCase()} photos yet.',
                    style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
              ),
            for (final (i, g) in shown.indexed) ...[
              if (i > 0) const SizedBox(height: 16),
              PhotoDayRow(group: g, onOpen: (p) => openProgressPhotos(context, flat, flat.indexOf(p))),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              children: [
                if (comparable.isNotEmpty)
                  PillButton(
                    label: 'Compare',
                    icon: Icons.compare_rounded,
                    color: bodyColor,
                    filled: true,
                    onTap: () => Navigator.push(
                      context,
                      PhotoCompareScreen.route(pose: comparable.contains(_pose) ? _pose : comparable.first),
                    ),
                  ),
                if (groups.length > widget.days)
                  PillButton(
                    label: 'All ${groups.length} days',
                    icon: Icons.photo_library_rounded,
                    color: bodyColor,
                    onTap: () => Navigator.push(context, ProgressPhotosScreen.route(pose: _pose)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Every progress photo, by day, newest first, with the pose filter.
class ProgressPhotosScreen extends StatefulWidget {
  const ProgressPhotosScreen({super.key, this.pose});

  /// The pose shown first; null shows them all.
  final BodyPose? pose;

  static Route<void> route({BodyPose? pose}) => bodyRoute((_) => ProgressPhotosScreen(pose: pose));

  @override
  State<ProgressPhotosScreen> createState() => _ProgressPhotosScreenState();
}

class _ProgressPhotosScreenState extends State<ProgressPhotosScreen> {
  late BodyPose? _pose = widget.pose;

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
            final groups = photosByDay(body.photos, pose: _pose);
            final flat = [for (final g in groups) ...g.photos];
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 32),
              itemCount: groups.length + 2,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: BodyTopBar(
                      title: 'Progress photos',
                      trailing: RoundAction(
                        icon: Icons.add_a_photo_rounded,
                        label: 'Add a progress photo',
                        onTap: () => addProgressPhoto(context, pose: _pose),
                      ),
                    ),
                  );
                }
                if (i == 1) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Segmented<BodyPose?>(
                      options: const [null, ...BodyPose.values],
                      selected: _pose,
                      label: (p) => p?.label ?? 'All',
                      semanticPrefix: 'Show ',
                      onSelected: (p) => setState(() => _pose = p),
                    ),
                  );
                }
                final g = groups[i - 2];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: StaggeredEntrance(
                    index: (i - 2).clamp(0, 6),
                    child: GlassCard(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: PhotoDayRow(group: g, onOpen: (p) => openProgressPhotos(context, flat, flat.indexOf(p))),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
