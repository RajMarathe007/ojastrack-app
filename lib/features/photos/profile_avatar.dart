import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../data/photo_store.dart';
import '../../domain/body_types.dart';
import '../../domain/profile_crop.dart';
import 'crop_screen.dart';
import 'photo_widgets.dart';

/// Your profile picture in a circle, or your initial on the app's gradient
/// while there is none. Follows changes to the picture.
class ProfileAvatar extends StatefulWidget {
  const ProfileAvatar({super.key, required this.name, this.size = 36, this.ring = true});

  final String name;
  final double size;

  /// A thin light ring, for the avatar over the sky.
  final bool ring;

  @override
  State<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<ProfileAvatar> {
  late final Stream<List<PhotoRow>> _photos = photoStoreOf(context).watch(kind: PhotoKind.profile);

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return StreamBuilder<List<PhotoRow>>(
      stream: _photos,
      builder: (context, snap) {
        final photo = snap.data?.firstOrNull;
        return Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [KColors.routine, KColors.water],
            ),
            border: widget.ring ? Border.all(color: Colors.white.withValues(alpha: 0.6), width: size > 48 ? 2 : 1.5) : null,
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: photo != null
                ? PhotoThumb(key: ValueKey(photo.id), id: photo.id, size: size, radius: size / 2, hero: false)
                : Text(
                    widget.name.isEmpty ? '?' : widget.name.characters.first.toUpperCase(),
                    key: const ValueKey('initial'),
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.42),
                  ),
          ),
        );
      },
    );
  }
}

/// The navigators with a change to the picture under way, from the first
/// tap until it is saved or dropped: another tap meanwhile does nothing.
/// Kept with the navigator, so it can't outlive the screens it waits on.
final _editing = Expando<bool>('editing the profile picture');

/// Takes or chooses a new profile picture and frames it, frames the current
/// one again, or removes it. Only one picture is kept: older ones are
/// removed when a new one is added.
Future<void> editProfilePicture(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (_editing[navigator] ?? false) return;
  _editing[navigator] = true;
  try {
    await _edit(context);
  } finally {
    _editing[navigator] = null;
  }
}

Future<void> _edit(BuildContext context) async {
  final store = photoStoreOf(context);
  final current = await store.list(kind: PhotoKind.profile);
  if (!context.mounted) return;
  if (current.isEmpty) {
    await _newPicture(context, store);
    return;
  }
  final choice = await showGlassSheet<String>(
    context,
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Center(child: SheetHandle()),
          const SizedBox(height: 14),
          Text('Profile picture', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          _Choice(icon: Icons.crop_rounded, color: KColors.focus, label: 'Crop or rotate', value: 'crop'),
          _Choice(icon: Icons.add_a_photo_rounded, color: KColors.routine, label: 'New picture', value: 'new'),
          _Choice(icon: Icons.delete_outline_rounded, color: KColors.danger, label: 'Remove picture', value: 'remove'),
        ],
      ),
    ),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'new') {
    await _newPicture(context, store);
    return;
  }
  // The picture may have changed while the choices were open (a picture
  // saved just before, say): act on the one there is now.
  if (choice == 'crop') {
    final now = await store.list(kind: PhotoKind.profile);
    if (now.isNotEmpty && context.mounted) await _reframe(context, store, now.first);
    return;
  }
  HapticFeedback.mediumImpact();
  final removed = await store.removeAll(kind: PhotoKind.profile);
  if (removed.isNotEmpty && context.mounted) {
    showKSnack(
      context,
      'Picture removed',
      icon: Icons.delete_outline_rounded,
      // Not over a picture added since: only one is kept.
      onAction: () => store.restoreIfNone(removed, kind: PhotoKind.profile),
    );
  }
}

/// Picks a photo, frames it and keeps it in place of the current one.
Future<void> _newPicture(BuildContext context, PhotoStore store) async {
  final prepared = await pickPreparedPhoto(context, title: 'Profile picture');
  if (prepared == null || !context.mounted) return;
  final crop = await cropProfilePicture(context, image: prepared.image, width: prepared.width, height: prepared.height);
  if (crop == null || !context.mounted) return;
  await _keep(context, store, prepared.image, prepared.width, prepared.height, crop, at: ClockScope.of(context).now);
}

/// Frames the current picture again, from the whole photo it was cut from,
/// starting where it was left. Undo brings the old framing back.
Future<void> _reframe(BuildContext context, PhotoStore store, PhotoRow photo) async {
  final bytes = await store.image(photo.id);
  if (!context.mounted) return;
  var (w, h) = (photo.width, photo.height);
  if (bytes != null && (w == null || h == null)) (w, h) = await _sizeOf(bytes);
  if (!context.mounted) return;
  if (bytes == null || w == null || h == null || w <= 0 || h <= 0) {
    showKSnack(context, 'The picture could not be opened.', icon: Icons.broken_image_rounded);
    return;
  }
  final crop = await cropProfilePicture(context, image: bytes, width: w, height: h, initial: ProfileCrop.decode(photo.note));
  if (crop == null || !context.mounted) return;
  await _keep(context, store, bytes, w, h, crop, at: photo.takenAt, undo: 'Picture cropped');
}

/// Keeps [image] as the profile picture framed by [crop], in place of the
/// current one. The whole photo is kept with it, so it can be framed again.
Future<void> _keep(
  BuildContext context,
  PhotoStore store,
  Uint8List image,
  int width,
  int height,
  ProfileCrop crop, {
  required DateTime at,
  String? undo,
}) async {
  final String id;
  final List<String> replaced;
  try {
    final thumb = await cropPhoto(image, crop);
    // Only one picture is kept: every other one goes with the same write.
    (id, replaced) = await store.replace(
      PreparedPhoto(image: image, thumb: thumb, width: width, height: height),
      kind: PhotoKind.profile,
      at: at,
      note: crop.encode(),
    );
  } on FormatException catch (e) {
    if (context.mounted) showKSnack(context, e.message, icon: Icons.broken_image_rounded);
    return;
  }
  HapticFeedback.lightImpact();
  if (!context.mounted) return;
  // An Undo from before would now act on another picture.
  ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
  if (undo != null) {
    showKSnack(
      context,
      undo,
      icon: Icons.crop_rounded,
      // Only while this is still the picture.
      onAction: () => store.undoReplace(id, replaced, kind: PhotoKind.profile),
    );
  }
}

/// The width and height of a picture, for one kept before sizes were.
Future<(int?, int?)> _sizeOf(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final size = (frame.image.width, frame.image.height);
    frame.image.dispose();
    codec.dispose();
    return size;
  } on Object {
    return (null, null);
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.icon, required this.color, required this.label, required this.value});

  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.pop(context, value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: Row(
            children: [
              IconBubble(icon: icon, color: color, size: 40),
              const SizedBox(width: 12),
              Text(label, style: context.text.titleSmall),
            ],
          ),
        ),
      );
}
