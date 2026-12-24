import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../domain/water_sizes.dart';
import '../interviews/interview_widgets.dart' show InterviewLabel, TallPill;
import '../prep/track_screen.dart' show prepRoute;
import 'masters_controller.dart';
import 'masters_widgets.dart';
import 'water_size_editor.dart';
import 'water_size_writes.dart';

/// Every water size: the built-in ones, with your changes, and your own,
/// in your order, with the one-tap size marked. The Log water sheet shows
/// them as pills; Quick add offers yours first; voice knows their names
/// and words. Tap one to edit it, tap its round mark to make it the one-tap
/// size, press and hold for quick changes, and swipe one of yours away to
/// delete it.
class WaterSizesScreen extends StatefulWidget {
  const WaterSizesScreen({super.key});

  static Route<void> route() => prepRoute(const WaterSizesScreen());

  @override
  State<WaterSizesScreen> createState() => _WaterSizesScreenState();
}

class _WaterSizesScreenState extends State<WaterSizesScreen> {
  late final MastersController _masters = MastersScope.of(context);

  /// Sizes swiped away, left out until the list catches up.
  final _gone = <String>{};

  void _add() => showWaterSizeEditor(context);

  void _delete(WaterSizeEntry e) {
    setState(() => _gone.add(e.id));
    _masters.deleteWaterPreset(e.id);
    showKSnack(
      context,
      'Deleted ${e.name}',
      icon: Icons.delete_outline_rounded,
      onAction: () {
        _gone.remove(e.id);
        _masters.restoreWaterPreset(e.id);
      },
    );
  }

  List<(Widget, double)> _items(WaterSizeBook book) {
    final k = context.k;
    final changed = book.changedCount;
    _gone.removeWhere((id) => book.byId(id) == null);
    final shown = [for (final e in book.entries) if (!_gone.contains(e.id) && !e.hidden) e];
    final hidden = [for (final e in book.entries) if (!_gone.contains(e.id) && e.hidden) e];
    final tap = book.oneTap;
    return [
      (
        MasterHeader(
          title: 'Water sizes',
          subtitle: [
            '${book.builtInCount} built in',
            '${book.yoursCount} yours',
            if (changed > 0) '$changed changed',
          ].join(' · '),
          onAdd: _add,
          addLabel: 'Add a water size',
        ),
        14,
      ),
      (
        GlassCard(
          tint: KColors.water,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              IconBubble(icon: Icons.touch_app_rounded, color: KColors.water, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'One tap adds ${tap.label}',
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    // Names the button as it reads on the widget and on alerts.
                    Text(
                      'The "+${fmtMl(tap.ml)}" button on the home-screen widget and on water alerts, and saying '
                      '"drank water", add it. Tap the round mark beside a size to change it.',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        16,
      ),
      if (shown.isNotEmpty) ...[
        (InterviewLabel('In the Log water sheet · ${shown.length}'), 0),
        (_SizeGroup(key: const ValueKey('sizes-shown'), entries: shown, oneTapId: tap.id, onDelete: _delete), 16),
      ],
      if (hidden.isNotEmpty) ...[
        (InterviewLabel('Hidden · ${hidden.length}'), 0),
        (_SizeGroup(key: const ValueKey('sizes-hidden'), entries: hidden, oneTapId: tap.id, onDelete: _delete), 16),
      ],
      (
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Quick add offers the sizes you made or changed first, then the amounts you log most. '
            'Say a size\'s name or one of its words, like "drank my flask", and it logs that amount.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
        ),
        12,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: _masters,
          builder: (context, _) {
            final items = _items(_masters.waterSizes);
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final (item, gap) = items[i];
                return Padding(
                  padding: EdgeInsets.only(bottom: gap),
                  child: i < 6 ? StaggeredEntrance(index: i, child: item) : item,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _SizeGroup extends StatelessWidget {
  const _SizeGroup({super.key, required this.entries, required this.oneTapId, required this.onDelete});

  final List<WaterSizeEntry> entries;
  final String oneTapId;
  final ValueChanged<WaterSizeEntry> onDelete;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          children: [
            for (final e in entries)
              MasterSwipe(
                key: ValueKey('size-${e.id}'),
                id: e.id,
                enabled: e.isYours,
                onDelete: () => onDelete(e),
                child: _SizeRow(entry: e, oneTap: e.id == oneTapId),
              ),
          ],
        ),
      );
}

/// One water size: its icon, name, amount and words, and the round mark
/// that makes it the one-tap size.
class _SizeRow extends StatelessWidget {
  const _SizeRow({required this.entry, required this.oneTap});

  final WaterSizeEntry entry;
  final bool oneTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final e = entry;
    final (badge, color) = e.isYours
        ? ('Yours', KColors.success)
        : e.isChanged
            ? ('Changed', KColors.focus)
            : ('Built in', KColors.water);
    final details = [
      fmtMl(e.ml),
      if (e.words.isNotEmpty) 'words: ${e.words.join(', ')}',
    ].join(' · ');
    return Semantics(
      onLongPressHint: 'Quick changes',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showWaterSizeEditor(context, entry: e),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          showGlassSheet<void>(
            context,
            tint: KColors.water,
            builder: (_) => _SizeActions(host: context, entry: e, oneTap: oneTap),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              Opacity(
                opacity: e.hidden ? 0.5 : 1,
                child: IconBubble(icon: waterSizeIcon(e), color: KColors.water, size: 40),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          e.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        MasterBadge(badge, color: color),
                        if (oneTap) const MasterBadge('One tap', color: KColors.water),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: oneTap ? '${e.name} is the one-tap size' : 'Use ${e.name} for one tap',
                onPressed: oneTap
                    ? null
                    : () async {
                        HapticFeedback.selectionClick();
                        final masters = MastersScope.of(context);
                        await masters.useWaterSizeForOneTap(e);
                        if (context.mounted) {
                          showKSnack(context, 'One tap adds ${e.label}', icon: Icons.touch_app_rounded);
                        }
                      },
                icon: Icon(
                  oneTap ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  color: oneTap ? KColors.water : k.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quick changes from a long press: edit, move, hide or show, one tap,
/// copy, reset and delete.
class _SizeActions extends StatelessWidget {
  const _SizeActions({required this.host, required this.entry, required this.oneTap});

  /// The list's context, which stays after this sheet closes.
  final BuildContext host;
  final WaterSizeEntry entry;
  final bool oneTap;

  Future<void> _move(BuildContext context, int by) async {
    Navigator.pop(context);
    final moved = await MastersScope.of(host).moveWaterSize(entry, by);
    if (!moved && host.mounted) {
      showKSnack(host, by < 0 ? '${entry.name} is already first' : '${entry.name} is already last',
          icon: Icons.swap_vert_rounded);
    }
  }

  Future<void> _hide(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final e = entry;
    final hide = !e.hidden;
    await masters.hideWaterSize(e, hide);
    if (!host.mounted) return;
    showKSnack(
      host,
      hide ? 'Hid ${e.name}' : 'Showing ${e.name} again',
      icon: hide ? Icons.visibility_off_rounded : Icons.visibility_rounded,
      onAction: () {
        final now = masters.waterSizes.byId(e.id);
        if (now != null) masters.hideWaterSize(now, !hide);
      },
    );
  }

  Future<void> _reset(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final e = entry;
    await masters.resetWaterSize(e);
    if (!host.mounted) return;
    showKSnack(
      host,
      '${e.builtin!.name} is back to how the app has it',
      icon: Icons.restart_alt_rounded,
      onAction: () => masters.undoResetWaterSize(e),
    );
  }

  Future<void> _delete(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final e = entry;
    await masters.deleteWaterPreset(e.id);
    if (!host.mounted) return;
    showKSnack(host, 'Deleted ${e.name}', icon: Icons.delete_outline_rounded, onAction: () => masters.restoreWaterPreset(e.id));
  }

  @override
  Widget build(BuildContext context) {
    final e = entry;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Row(
            children: [
              IconBubble(icon: waterSizeIcon(e), color: KColors.water, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  e.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TallPill(
                label: 'Edit',
                icon: Icons.edit_rounded,
                color: KColors.water,
                onTap: () {
                  Navigator.pop(context);
                  showWaterSizeEditor(host, entry: e);
                },
              ),
              if (!oneTap)
                TallPill(
                  label: 'Use for one tap',
                  icon: Icons.touch_app_rounded,
                  color: KColors.water,
                  onTap: () {
                    Navigator.pop(context);
                    MastersScope.of(host).useWaterSizeForOneTap(e);
                  },
                ),
              TallPill(label: 'Move up', icon: Icons.arrow_upward_rounded, color: KColors.focus, onTap: () => _move(context, -1)),
              TallPill(
                label: 'Move down',
                icon: Icons.arrow_downward_rounded,
                color: KColors.focus,
                onTap: () => _move(context, 1),
              ),
              TallPill(
                label: e.hidden ? 'Show' : 'Hide',
                icon: e.hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                color: KColors.focus,
                onTap: () => _hide(context),
              ),
              TallPill(
                label: 'Duplicate',
                icon: Icons.copy_rounded,
                color: KColors.study,
                onTap: () {
                  Navigator.pop(context);
                  showWaterSizeEditor(host, from: WaterSizeForm.copyOf(e));
                },
              ),
              if (e.isChanged)
                TallPill(
                  label: 'Reset to built-in',
                  icon: Icons.restart_alt_rounded,
                  color: KColors.focus,
                  onTap: () => _reset(context),
                ),
              if (e.isYours)
                TallPill(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  color: KColors.danger,
                  onTap: () => _delete(context),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
