import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../data/photo_store.dart';
import '../../domain/body_types.dart';
import '../../state/app_state.dart';
import '../lock/lock_service.dart';

/// The photo store for the app's database.
PhotoStore photoStoreOf(BuildContext context) => PhotoStore(AppScope.read(context).db);

/// A photo's small picture, faded in once it is read; tap to open it.
class PhotoThumb extends StatefulWidget {
  const PhotoThumb({super.key, required this.id, this.size = 56, this.radius = 14, this.onTap, this.hero = true});

  final String id;
  final double size;
  final double radius;
  final VoidCallback? onTap;

  /// Flies into the full-screen viewer (turn off when the same photo shows twice on a screen).
  final bool hero;

  @override
  State<PhotoThumb> createState() => _PhotoThumbState();
}

class _PhotoThumbState extends State<PhotoThumb> {
  late Future<Uint8List?> _bytes = photoStoreOf(context).thumb(widget.id);

  @override
  void didUpdateWidget(PhotoThumb old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _bytes = photoStoreOf(context).thumb(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final box = ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox.square(
        dimension: widget.size,
        child: FutureBuilder<Uint8List?>(
          future: _bytes,
          builder: (context, snap) {
            final bytes = snap.data;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: bytes == null
                  ? ColoredBox(key: const ValueKey('empty'), color: k.track)
                  : Image.memory(bytes, key: const ValueKey('photo'), fit: BoxFit.cover, gaplessPlayback: true),
            );
          },
        ),
      ),
    );
    final child = widget.hero ? Hero(tag: 'photo-${widget.id}', child: box) : box;
    return Semantics(
      image: true,
      label: 'Photo',
      button: widget.onTap != null,
      child: GestureDetector(onTap: widget.onTap, child: child),
    );
  }
}

/// Full screen, swipe between [photos], pinch to zoom. [caption] labels each
/// one; with [onDelete] a delete button removes the one showing.
Future<void> showPhotoViewer(
  BuildContext context, {
  required List<PhotoRow> photos,
  int initial = 0,
  String Function(PhotoRow photo)? caption,
  Future<void> Function(PhotoRow photo)? onDelete,
}) =>
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, _, _) => _PhotoViewer(photos: photos, initial: initial, caption: caption, onDelete: onDelete),
      transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
    ));

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.photos, required this.initial, this.caption, this.onDelete});

  final List<PhotoRow> photos;
  final int initial;
  final String Function(PhotoRow photo)? caption;
  final Future<void> Function(PhotoRow photo)? onDelete;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  String _label(PhotoRow p) => widget.caption?.call(p) ?? '${fmtDate(p.takenAt)} · ${fmtTime(p.takenAt)}';

  @override
  Widget build(BuildContext context) {
    final store = photoStoreOf(context);
    final pad = MediaQuery.paddingOf(context);
    final current = widget.photos[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) {
              final p = widget.photos[i];
              return InteractiveViewer(
                maxScale: 5,
                child: Center(
                  child: Hero(
                    tag: 'photo-${p.id}',
                    child: FutureBuilder<Uint8List?>(
                      future: store.image(p.id),
                      builder: (context, snap) => snap.data != null
                          ? Image.memory(snap.data!, fit: BoxFit.contain, gaplessPlayback: true)
                          : snap.connectionState == ConnectionState.done
                              ? const Icon(Icons.broken_image_outlined,
                                  color: Colors.white54, size: 48, semanticLabel: 'Picture missing')
                              : const SizedBox.square(dimension: 48, child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                  ),
                ),
              );
            },
          ),
          Positioned(
            left: 8,
            right: 8,
            top: pad.top + 6,
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
                Expanded(
                  child: Text(
                    widget.photos.length > 1 ? '${_label(current)} · ${_index + 1} of ${widget.photos.length}' : _label(current),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
                if (widget.onDelete != null)
                  IconButton(
                    tooltip: 'Delete photo',
                    onPressed: () async {
                      HapticFeedback.mediumImpact();
                      await widget.onDelete!(current);
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for a photo from the camera or the gallery and returns its bytes,
/// already shrunk by the picker to a size the app can work with.
Future<Uint8List?> pickPhotoBytes(BuildContext context, {String title = 'Add a photo'}) async {
  final source = kIsWeb
      ? ImageSource.gallery
      : await showGlassSheet<ImageSource>(
          context,
          builder: (context) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SheetHandle(),
                const SizedBox(height: 14),
                Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                _SourceRow(
                  icon: Icons.photo_camera_rounded,
                  label: 'Take a photo',
                  onTap: () => Navigator.pop(context, ImageSource.camera),
                ),
                _SourceRow(
                  icon: Icons.photo_library_rounded,
                  label: 'Choose from your gallery',
                  onTap: () => Navigator.pop(context, ImageSource.gallery),
                ),
              ],
            ),
          ),
        );
  if (source == null || !context.mounted) return null;
  final file = await LockScope.suspendWhile(
    context,
    ImagePicker().pickImage(source: source, maxWidth: 2400, maxHeight: 2400, imageQuality: 92),
  );
  return file?.readAsBytes();
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              IconBubble(icon: icon, color: KColors.focus, size: 40),
              const SizedBox(width: 14),
              Text(label, style: context.text.titleSmall),
            ],
          ),
        ),
      );
}

/// Picks a photo and shrinks it, ready to keep; null when you cancel.
/// Problems show as a message.
Future<PreparedPhoto?> pickPreparedPhoto(BuildContext context, {String title = 'Add a photo'}) async {
  try {
    final bytes = await pickPhotoBytes(context, title: title);
    if (bytes == null) return null;
    return await preparePhoto(bytes);
  } on FormatException catch (e) {
    if (context.mounted) showKSnack(context, e.message, icon: Icons.broken_image_rounded);
  } on PlatformException catch (e) {
    if (context.mounted) {
      showKSnack(
        context,
        e.code.contains('denied') ? 'OjasTrack can’t use the camera. Allow it in Settings › Apps.' : 'The photo could not be added.',
        icon: Icons.no_photography_rounded,
      );
    }
  }
  return null;
}

/// Picks a photo and keeps it as a [kind] photo for [refId]; returns its id,
/// or null when you cancel. Problems show as a message.
Future<String?> addPhoto(
  BuildContext context, {
  required PhotoKind kind,
  String? refId,
  BodyPose? pose,
  DateTime? at,
  String title = 'Add a photo',
}) async {
  final store = photoStoreOf(context);
  final when = at ?? ClockScope.of(context).now;
  final prepared = await pickPreparedPhoto(context, title: title);
  if (prepared == null) return null;
  final id = await store.add(prepared, kind: kind, at: when, refId: refId, pose: pose);
  HapticFeedback.lightImpact();
  return id;
}

/// Gives [builder] the photos of [kind] grouped by what they belong to
/// (refId), newest first, so a list can show a thumbnail per row without a
/// query per row.
class PhotosByRef extends StatefulWidget {
  const PhotosByRef({super.key, required this.kind, required this.builder});

  final PhotoKind kind;
  final Widget Function(BuildContext context, Map<String, List<PhotoRow>> photos) builder;

  @override
  State<PhotosByRef> createState() => _PhotosByRefState();
}

class _PhotosByRefState extends State<PhotosByRef> {
  late final Stream<Map<String, List<PhotoRow>>> _photos = photoStoreOf(context).watch(kind: widget.kind).map((all) {
    final byRef = <String, List<PhotoRow>>{};
    for (final p in all) {
      final ref = p.refId;
      if (ref != null) (byRef[ref] ??= []).add(p);
    }
    return byRef;
  });

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, List<PhotoRow>>>(
        stream: _photos,
        builder: (context, snap) => widget.builder(context, snap.data ?? const {}),
      );
}

/// A row of photos for one thing (a meal, an exercise) with a tile to add
/// another. Tap a photo to open it full screen.
class PhotoStrip extends StatefulWidget {
  const PhotoStrip({
    super.key,
    required this.kind,
    required this.refId,
    this.addLabel = 'Add photo',
    this.size = 64,
    this.color = KColors.focus,
  });

  final PhotoKind kind;
  final String refId;
  final String addLabel;
  final double size;
  final Color color;

  @override
  State<PhotoStrip> createState() => _PhotoStripState();
}

class _PhotoStripState extends State<PhotoStrip> {
  late final PhotoStore store = photoStoreOf(context);
  late Stream<List<PhotoRow>> _photos = store.watch(kind: widget.kind, refId: widget.refId);

  @override
  void didUpdateWidget(PhotoStrip old) {
    super.didUpdateWidget(old);
    if (old.kind != widget.kind || old.refId != widget.refId) {
      _photos = store.watch(kind: widget.kind, refId: widget.refId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PhotoStrip(:kind, :refId, :addLabel, :size, :color) = widget;
    return StreamBuilder<List<PhotoRow>>(
      stream: _photos,
      builder: (context, snap) {
        final photos = snap.data ?? const <PhotoRow>[];
        return SizedBox(
          height: size,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _AddTile(
                size: size,
                color: color,
                label: addLabel,
                onTap: () => addPhoto(context, kind: kind, refId: refId, title: addLabel),
              ),
              for (final (i, p) in photos.indexed)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: PhotoThumb(
                    id: p.id,
                    size: size,
                    onTap: () => showPhotoViewer(
                      context,
                      photos: photos,
                      initial: i,
                      onDelete: (photo) async {
                        await store.remove(photo.id);
                        if (context.mounted) {
                          showKSnack(context, 'Photo deleted', icon: Icons.delete_outline_rounded, onAction: () => store.restore(photo.id));
                        }
                      },
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.size, required this.color, required this.label, required this.onTap});

  final double size;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Material(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: SizedBox.square(
              dimension: size,
              child: Icon(Icons.add_a_photo_rounded, color: color, size: size * 0.38),
            ),
          ),
        ),
      );
}
