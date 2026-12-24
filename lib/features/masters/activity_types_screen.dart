import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../domain/activity_types.dart';
import '../../domain/masters.dart';
import '../interviews/interview_widgets.dart' show InterviewLabel, TallPill;
import '../prep/track_screen.dart' show prepRoute;
import '../today/data/today_models.dart';
import 'activity_type_editor.dart';
import 'activity_type_writes.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';

/// Every activity type: the built-in ones, with your changes, and your own,
/// by category in your order. The activity editor's chips and Remind me
/// offer them; typing a title picks one by its words. Tap one to edit it,
/// press and hold for quick changes (moving it among others), and swipe one
/// of yours away to delete it. Hidden types wait in a group at the end.
class ActivityTypesScreen extends StatefulWidget {
  const ActivityTypesScreen({super.key});

  static Route<void> route() => prepRoute(const ActivityTypesScreen());

  @override
  State<ActivityTypesScreen> createState() => _ActivityTypesScreenState();
}

class _ActivityTypesScreenState extends State<ActivityTypesScreen> {
  late final MastersController _masters = MastersScope.of(context);
  final _query = TextEditingController();

  /// Types swiped away, left out until the list catches up.
  final _gone = <String>{};

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _add([String? name]) => showActivityTypeEditor(context, name: name);

  void _delete(ActivityTypeEntry e) {
    setState(() => _gone.add(e.id));
    _masters.deleteActivityType(e.id);
    showKSnack(
      context,
      'Deleted ${e.name}',
      icon: Icons.delete_outline_rounded,
      onAction: () {
        _gone.remove(e.id);
        _masters.restoreActivityType(e.id);
      },
    );
  }

  /// The list, as widgets with the space under each.
  List<(Widget, double)> _items(ActivityTypeBook book) {
    final k = context.k;
    final changed = book.changedCount;
    final out = <(Widget, double)>[
      (
        MasterHeader(
          title: 'Activity types',
          subtitle: [
            '${book.builtInCount} built in',
            '${book.yoursCount} yours',
            if (changed > 0) '$changed changed',
          ].join(' · '),
          onAdd: _add,
          addLabel: 'Add an activity type',
        ),
        10,
      ),
      (
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'The activity editor and Remind me offer these, in this order. Picking one fills in a new activity; '
            'changing a type later never changes activities you already have.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
        ),
        12,
      ),
      (MasterSearchField(controller: _query, hint: 'Search activity types'), 16),
    ];
    _gone.removeWhere((id) => book.byId(id) == null);
    final q = normalizeName(_query.text);
    final found = [for (final e in book.entries) if (!_gone.contains(e.id) && e.matches(q)) e];
    for (final c in KCategory.values) {
      final list = [for (final e in found) if (!e.hidden && e.category == c) e];
      if (list.isEmpty) continue;
      out.add((InterviewLabel('${c.label} · ${list.length}'), 0));
      out.add((_TypeGroup(key: ValueKey('types-${c.name}'), entries: list, onDelete: _delete), 16));
    }
    final hidden = [for (final e in found) if (e.hidden) e];
    if (hidden.isNotEmpty) {
      out.add((InterviewLabel('Hidden · ${hidden.length}'), 0));
      out.add((_TypeGroup(key: const ValueKey('types-hidden'), entries: hidden, onDelete: _delete), 16));
    }
    final typed = _query.text.trim();
    if (typed.isNotEmpty && book.taken(typed) == null) {
      out.add((
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                found.isEmpty ? 'No activity type called "$typed" yet' : 'Not the one you meant?',
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TallPill(
                  label: 'Add "$typed"',
                  icon: Icons.add_rounded,
                  color: KColors.routine,
                  filled: true,
                  wrap: true,
                  onTap: () => _add(typed),
                ),
              ),
            ],
          ),
        ),
        12,
      ));
    }
    return out;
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
            final items = _items(_masters.activityTypeBook);
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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

/// One category's types in a card.
class _TypeGroup extends StatelessWidget {
  const _TypeGroup({super.key, required this.entries, required this.onDelete});

  final List<ActivityTypeEntry> entries;
  final ValueChanged<ActivityTypeEntry> onDelete;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          children: [
            for (final e in entries)
              MasterSwipe(
                key: ValueKey('type-${e.id}'),
                id: e.id,
                enabled: e.isYours,
                onDelete: () => onDelete(e),
                child: ActivityTypeTile(entry: e),
              ),
          ],
        ),
      );
}

/// The picture of a type: the one you chose, else the one its name suggests.
String typePicture(ActivityTypeEntry e) => e.picture ?? activityPicture(e.name, e.category, iconKey: e.iconKey);

/// One activity type in a list: its picture, name, how long it takes, its
/// alert and words. Tap to edit it; press and hold for quick changes.
class ActivityTypeTile extends StatelessWidget {
  const ActivityTypeTile({super.key, required this.entry});

  final ActivityTypeEntry entry;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final e = entry;
    final (badge, color) = e.isYours
        ? ('Yours', KColors.success)
        : e.isChanged
            ? ('Changed', KColors.focus)
            : ('Built in', e.category.color);
    final details = [
      fmtMins(e.minutes),
      activityTypeAlertLabel(e.alertBefore),
      if (e.words.isNotEmpty) 'words: ${e.words.join(', ')}',
    ].join(' · ');
    return Semantics(
      onLongPressHint: 'Quick changes',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showActivityTypeEditor(context, entry: e),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          showGlassSheet<void>(
            context,
            tint: e.category.color,
            builder: (_) => _TypeActions(host: context, entry: e),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Opacity(
                opacity: e.hidden ? 0.5 : 1,
                child: EmojiArt(
                  typePicture(e),
                  size: 40,
                  backdrop: e.category.color,
                  fallback: activityIcons[e.iconKey] ?? e.category.icon,
                ),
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
              Icon(Icons.chevron_right_rounded, color: k.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quick changes from a long press: edit, move up or down among the types
/// of its category, hide or show, copy, reset and delete.
class _TypeActions extends StatelessWidget {
  const _TypeActions({required this.host, required this.entry});

  /// The list's context, which stays after this sheet closes.
  final BuildContext host;
  final ActivityTypeEntry entry;

  Future<void> _move(BuildContext context, int by) async {
    Navigator.pop(context);
    final moved = await MastersScope.of(host).moveActivityType(entry, by);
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
    await masters.hideActivityType(e, hide);
    if (!host.mounted) return;
    showKSnack(
      host,
      hide ? 'Hid ${e.name}' : 'Showing ${e.name} again',
      icon: hide ? Icons.visibility_off_rounded : Icons.visibility_rounded,
      onAction: () {
        final now = masters.activityTypeBook.byId(e.id);
        if (now != null) masters.hideActivityType(now, !hide);
      },
    );
  }

  Future<void> _reset(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final e = entry;
    await masters.resetActivityType(e);
    if (!host.mounted) return;
    showKSnack(
      host,
      '${e.builtin!.name} is back to how the app has it',
      icon: Icons.restart_alt_rounded,
      onAction: () => masters.undoResetActivityType(e),
    );
  }

  Future<void> _delete(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final e = entry;
    await masters.deleteActivityType(e.id);
    if (!host.mounted) return;
    showKSnack(host, 'Deleted ${e.name}', icon: Icons.delete_outline_rounded, onAction: () => masters.restoreActivityType(e.id));
  }

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final color = e.category.color;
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
              EmojiArt(typePicture(e), size: 44, backdrop: color, fallback: activityIcons[e.iconKey] ?? e.category.icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      '${e.category.label} · ${fmtMins(e.minutes)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
                    ),
                  ],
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
                color: color,
                onTap: () {
                  Navigator.pop(context);
                  showActivityTypeEditor(host, entry: e);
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
                  showActivityTypeEditor(host, from: ActivityTypeForm.copyOf(e));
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
