import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/emoji_catalog.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../interviews/interview_widgets.dart' show ChoicePill, GlassIconButton, TallPill;

/// The top of a Masters screen: back, the title with a line under it, and
/// an add button when [onAdd] is given.
class MasterHeader extends StatelessWidget {
  const MasterHeader({super.key, required this.title, required this.subtitle, this.onAdd, this.addLabel = 'Add'});

  final String title;
  final String subtitle;
  final VoidCallback? onAdd;

  /// Read out by screen readers for the add button.
  final String addLabel;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Row(
      children: [
        GlassIconButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.maybePop(context)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        if (onAdd case final add?) ...[
          const SizedBox(width: 8),
          GlassIconButton(icon: Icons.add_rounded, label: addLabel, onTap: add),
        ],
      ],
    );
  }
}

/// The search field at the top of a list.
class MasterSearchField extends StatelessWidget {
  const MasterSearchField({super.key, required this.controller, required this.hint});

  final TextEditingController controller;
  final String hint;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => TextField(
          controller: controller,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 60,
          decoration: InputDecoration(
            hintText: hint,
            counterText: '',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: controller.clear,
                  ),
            filled: true,
            fillColor: context.k.track,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          ),
        ),
      );
}

/// A small word beside a name: "Built in", "Changed", "Yours".
class MasterBadge extends StatelessWidget {
  const MasterBadge(this.label, {super.key, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(10)),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelSmall?.copyWith(color: context.k.ink, fontWeight: FontWeight.w800),
        ),
      );
}

/// A small caps label over a field in an editor. Screen readers can jump
/// between these.
class MasterFieldLabel extends StatelessWidget {
  const MasterFieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Semantics(
          header: true,
          child: Text(
            text.toUpperCase(),
            style: context.text.labelMedium?.copyWith(
              color: context.k.inkMuted,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
        ),
      );
}

/// The look of a text field in a Masters editor.
InputDecoration masterField(BuildContext context, {String? label, String? hint, String? suffix, String? error}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      errorText: error,
      errorMaxLines: 2,
      counterText: '',
      filled: true,
      fillColor: context.k.track,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    );

/// Amounts to pick in one tap under a stepper, such as 15m, 30m and 1h. The
/// one equal to [value] shows as picked, and the row wraps when the text is
/// large.
class MasterQuickPicks extends StatelessWidget {
  const MasterQuickPicks({
    super.key,
    required this.values,
    required this.value,
    required this.label,
    required this.color,
    required this.onPick,
  });

  final List<int> values;
  final int value;
  final String Function(int) label;
  final Color color;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in values)
              ChoicePill(label: label(v), color: color, selected: v == value, onTap: () => onPick(v)),
          ],
        ),
      );
}

/// A row that can be swiped away to the left, over a red background.
class MasterSwipe extends StatelessWidget {
  const MasterSwipe({super.key, required this.id, required this.onDelete, required this.child, this.enabled = true});

  /// What the row stands for, kept while it slides out.
  final String id;
  final VoidCallback onDelete;
  final Widget child;

  /// False for a row that can't be deleted, such as a built-in food.
  final bool enabled;

  @override
  Widget build(BuildContext context) => !enabled
      ? child
      : Dismissible(
          key: ValueKey('swipe-$id'),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 16),
            decoration: BoxDecoration(
              color: KColors.danger.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
          ),
          onDismissed: (_) => onDelete(),
          child: child,
        );
}

/// A list with nothing in it yet: what it is for, and a start.
class MasterEmpty extends StatelessWidget {
  const MasterEmpty({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            IconBubble(icon: icon, color: color, size: 56),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(body, textAlign: TextAlign.center, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
            if (action case final label? when onAction != null) ...[
              const SizedBox(height: 16),
              TallPill(label: label, icon: Icons.add_rounded, color: color, filled: true, onTap: onAction!),
            ],
          ],
        ),
      );
}

/// What the picture picker gives back: a picture key, or null for the one
/// the name suggests.
typedef PictureChoice = ({String? picture});

/// Lets you pick one of the bundled food pictures for [name], or none (the
/// one its name suggests, [suggested]). Null when closed without a choice.
Future<PictureChoice?> showFoodPicturePicker(
  BuildContext context, {
  required String? selected,
  String? suggested,
}) =>
    showPicturePicker(context, selected: selected, suggested: suggested);

/// Lets you pick one of the bundled pictures from [groups], or none (the
/// one its name suggests, [suggested]). Null when closed without a choice.
Future<PictureChoice?> showPicturePicker(
  BuildContext context, {
  required String? selected,
  String? suggested,
  List<EmojiGroup> groups = const [EmojiGroup.food],
  Color color = KColors.protein,
  IconData fallback = Icons.restaurant_rounded,
}) =>
    showGlassSheet<PictureChoice>(
      context,
      tall: true,
      tint: color,
      builder: (context) => _PicturePicker(
        selected: selected,
        suggested: suggested,
        groups: groups,
        color: color,
        fallback: fallback,
      ),
    );

class _PicturePicker extends StatelessWidget {
  const _PicturePicker({
    required this.selected,
    required this.suggested,
    required this.groups,
    required this.color,
    required this.fallback,
  });

  final String? selected;
  final String? suggested;
  final List<EmojiGroup> groups;
  final Color color;
  final IconData fallback;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final pictures = [for (final g in groups) for (final e in emojiCatalog) if (e.group == g) e.key];
    void pick(String? key) {
      HapticFeedback.selectionClick();
      Navigator.pop<PictureChoice>(context, (picture: key));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.only(top: 12), child: SheetHandle()),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text('Picture', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, color: k.inkMuted),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => pick(null),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  EmojiArt(suggested, size: 44, backdrop: color, fallback: fallback),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'The one its name suggests',
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (selected == null) Icon(Icons.check_rounded, color: color),
                ],
              ),
            ),
          ),
        ),
        Flexible(
          child: GridView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 64,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
            ),
            itemCount: pictures.length,
            itemBuilder: (context, i) {
              final key = pictures[i];
              final on = key == selected;
              return Semantics(
                button: true,
                selected: on,
                label: key.replaceAll('_', ' '),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => pick(key),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: on ? color : Colors.transparent, width: 2),
                    ),
                    alignment: Alignment.center,
                    child: EmojiArt(key, size: 44, backdrop: on ? color : null),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
