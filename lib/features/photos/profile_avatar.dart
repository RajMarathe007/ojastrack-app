import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/body_types.dart';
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

/// Takes or chooses a new profile picture, or removes the current one. Only
/// one picture is kept: older ones are removed when a new one is added.
Future<void> editProfilePicture(BuildContext context) async {
  final store = photoStoreOf(context);
  final current = await store.list(kind: PhotoKind.profile);
  if (!context.mounted) return;
  if (current.isEmpty) {
    await addPhoto(context, kind: PhotoKind.profile, title: 'Profile picture');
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
          _Choice(icon: Icons.add_a_photo_rounded, color: KColors.routine, label: 'New picture', value: 'new'),
          _Choice(icon: Icons.delete_outline_rounded, color: KColors.danger, label: 'Remove picture', value: 'remove'),
        ],
      ),
    ),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'new') {
    final id = await addPhoto(context, kind: PhotoKind.profile, title: 'Profile picture');
    if (id == null) return;
    for (final old in current) {
      await store.remove(old.id);
    }
  } else {
    HapticFeedback.mediumImpact();
    for (final old in current) {
      await store.remove(old.id);
    }
    if (context.mounted) {
      showKSnack(
        context,
        'Picture removed',
        icon: Icons.delete_outline_rounded,
        onAction: () async {
          for (final old in current) {
            await store.restore(old.id);
          }
        },
      );
    }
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
