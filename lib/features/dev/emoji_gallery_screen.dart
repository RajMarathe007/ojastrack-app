import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/emoji_catalog.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../profile/profile_inputs.dart' show PillChoice;

/// The accent each shelf of pictures is shown in.
Color _shelfColor(EmojiGroup group) => switch (group) {
      EmojiGroup.food => KColors.protein,
      EmojiGroup.day => KColors.routine,
      EmojiGroup.move => KColors.workout,
      EmojiGroup.learn => KColors.study,
    };

/// Every bundled picture with its key, shelf by shelf, to check them on the
/// phone: pick the size they are drawn at in lists, plain or on soft tiles,
/// and tap one to see it at every size.
class EmojiGalleryScreen extends StatefulWidget {
  const EmojiGalleryScreen({super.key});

  static Route<void> route() => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const EmojiGalleryScreen(),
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
  State<EmojiGalleryScreen> createState() => _EmojiGalleryScreenState();
}

class _EmojiGalleryScreenState extends State<EmojiGalleryScreen> {
  double _size = 32;
  bool _tiles = false;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    final sections = <Widget>[
      Row(
        children: [
          Semantics(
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
            child: Text('Pictures',
                style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
      _IntroCard(
        size: _size,
        tiles: _tiles,
        onSize: (s) => setState(() => _size = s),
        onTiles: (t) => setState(() => _tiles = t),
      ),
      for (final group in EmojiGroup.values)
        _Shelf(
          group: group,
          entries: [for (final e in emojiCatalog) if (e.group == group) e],
          size: _size,
          tiles: _tiles,
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          'Noto Emoji by Google, under the SIL Open Font License 1.1. Its full text is in Settings › Licenses.',
          textAlign: TextAlign.center,
          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
        ),
      ),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListView.builder(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 32),
          itemCount: sections.length,
          itemBuilder: (context, i) => Padding(
            padding: const EdgeInsets.only(bottom: 16),
            // Only the first screenful glides in; shelves further down just appear.
            child: i < 3 ? StaggeredEntrance(index: i, child: sections[i]) : sections[i],
          ),
        ),
      ),
    );
  }
}

/// How many pictures there are, where they come from, and the size and tile
/// choices for the shelves below.
class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.size, required this.tiles, required this.onSize, required this.onTiles});

  final double size;
  final bool tiles;
  final ValueChanged<double> onSize;
  final ValueChanged<bool> onTiles;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      tint: KColors.progress,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const EmojiArt('sparkles', size: 52, backdrop: KColors.progress),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('NOTO EMOJI',
                        style: context.text.labelMedium?.copyWith(
                            color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
                    Text('${emojiCatalog.length} pictures',
                        style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text('Part of the app, so they work offline.',
                        style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          PillChoice<double>(
            options: const [24, 32, 48],
            selected: size,
            label: (s) => '${s.round()} px',
            color: KColors.progress,
            onSelected: onSize,
          ),
          const SizedBox(height: 8),
          PillChoice<bool>(
            options: const [false, true],
            selected: tiles,
            label: (t) => t ? 'On tiles' : 'Plain',
            color: KColors.progress,
            onSelected: onTiles,
          ),
        ],
      ),
    );
  }
}

/// One shelf of pictures in a glass card, each with its key underneath.
class _Shelf extends StatelessWidget {
  const _Shelf({required this.group, required this.entries, required this.size, required this.tiles});

  final EmojiGroup group;
  final List<EmojiEntry> entries;
  final double size;
  final bool tiles;

  @override
  Widget build(BuildContext context) {
    final color = _shelfColor(group);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 8),
          child: Text('${group.label.toUpperCase()} · ${entries.length}',
              style: context.text.labelMedium?.copyWith(
                color: context.k.inkMuted,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
              )),
        ),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
          child: LayoutBuilder(builder: (context, constraints) {
            // Fewer, wider cells with larger text, so keys stay whole.
            final cell = MediaQuery.textScalerOf(context).scale(84);
            final columns = math.max(2, (constraints.maxWidth / cell).floor());
            final width = constraints.maxWidth / columns;
            return Wrap(
              children: [
                for (final e in entries)
                  SizedBox(
                    width: width,
                    child: _Cell(entry: e, size: size, backdrop: tiles ? color : null),
                  ),
              ],
            );
          }),
        ),
      ],
    );
  }
}

/// A picture and its key; tap for a closer look.
class _Cell extends StatelessWidget {
  const _Cell({required this.entry, required this.size, required this.backdrop});

  final EmojiEntry entry;
  final double size;
  final Color? backdrop;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          _showPicture(context, entry);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 48,
                child: Center(child: EmojiArt(entry.key, size: size, backdrop: backdrop)),
              ),
              const SizedBox(height: 6),
              Text(
                // A long key may wrap after an underscore, never mid-word.
                entry.key.replaceAll('_', '_\u200B'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: context.text.labelSmall?.copyWith(color: context.k.inkMuted, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      );
}

/// One picture large, then at 24, 32 and 48 px, plain and on its tile.
Future<void> _showPicture(BuildContext context, EmojiEntry entry) {
  final color = _shelfColor(entry.group);
  final codes = [for (final c in entry.codepoints.split('_')) 'U+${c.toUpperCase()}'].join(' ');
  return showGlassSheet<void>(
    context,
    tint: color,
    builder: (context) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 18),
          Center(child: EmojiArt(entry.key, size: 96, semanticLabel: entry.key)),
          const SizedBox(height: 14),
          Text(entry.key,
              textAlign: TextAlign.center, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text('$codes · ${entry.group.label}',
              textAlign: TextAlign.center, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
          const SizedBox(height: 20),
          _SizeRow(picture: entry.key, backdrop: null),
          const SizedBox(height: 10),
          _SizeRow(picture: entry.key, backdrop: color),
        ],
      ),
    ),
  );
}

/// The picture at the three sizes lists use, each named underneath.
class _SizeRow extends StatelessWidget {
  const _SizeRow({required this.picture, required this.backdrop});

  final String picture;
  final Color? backdrop;

  @override
  Widget build(BuildContext context) => GlassCard(
        radius: 18,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final s in const [24.0, 32.0, 48.0])
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(height: 52, child: Center(child: EmojiArt(picture, size: s, backdrop: backdrop))),
                  const SizedBox(height: 4),
                  Text('${s.round()} px', style: context.text.labelSmall?.copyWith(color: context.k.inkMuted)),
                ],
              ),
          ],
        ),
      );
}
