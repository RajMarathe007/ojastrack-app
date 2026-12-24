import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../domain/food_book.dart';
import '../../domain/food_estimate.dart';
import '../../domain/masters.dart';
import '../interviews/interview_widgets.dart' show ChoicePill, InterviewLabel, TallPill;
import '../prep/track_screen.dart' show prepRoute;
import 'food_editor.dart';
import 'food_writes.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';

/// Every food: the built-in ones, with your changes, and your own. Search,
/// filter by group, tap a food to edit it, press and hold for quick
/// changes, and swipe one of yours away to delete it. Hidden foods wait in
/// a group of their own at the end.
class FoodsScreen extends StatefulWidget {
  const FoodsScreen({super.key});

  static Route<void> route() => prepRoute(const FoodsScreen());

  @override
  State<FoodsScreen> createState() => _FoodsScreenState();
}

class _FoodsScreenState extends State<FoodsScreen> {
  late final MastersController _masters = MastersScope.of(context);
  final _query = TextEditingController();
  String? _group;

  /// Foods swiped away, left out until the list catches up.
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

  void _add([String? name]) => showFoodEditor(context, name: name);

  static int _byName(FoodEntry a, FoodEntry b) {
    if (a.isYours != b.isYours) return a.isYours ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  void _delete(FoodEntry e) {
    setState(() => _gone.add(e.id));
    _masters.deleteOwnFood(e.id);
    showKSnack(
      context,
      'Deleted ${e.name}',
      icon: Icons.delete_outline_rounded,
      onAction: () {
        _gone.remove(e.id);
        _masters.restoreFood(e.id);
      },
    );
  }

  /// The list, as widgets with the space under each.
  List<(Widget, double)> _items(FoodBook book) {
    final yours = book.yoursCount, changed = book.changedCount;
    final out = <(Widget, double)>[
      (
        MasterHeader(
          title: 'Foods',
          subtitle: [
            '${book.builtInCount} built in',
            '$yours yours',
            if (changed > 0) '$changed changed',
          ].join(' · '),
          onAdd: _add,
          addLabel: 'Add a food',
        ),
        14,
      ),
      (MasterSearchField(controller: _query, hint: 'Search foods'), 10),
    ];
    _gone.removeWhere((id) => book.byId(id) == null);
    final q = normalizeName(_query.text);
    final found = [
      for (final e in book.entries)
        if (!_gone.contains(e.id) && e.foundBy(q)) e,
    ]..sort(_byName);
    final shown = [for (final e in found) if (!e.hidden) e];
    final counts = <String, int>{};
    for (final e in shown) {
      counts.update(e.food.category, (n) => n + 1, ifAbsent: () => 1);
    }
    out.add((
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          children: [
            ChoicePill(
              label: 'All · ${shown.length}',
              color: KColors.protein,
              selected: _group == null,
              onTap: () => setState(() => _group = null),
            ),
            for (final c in FoodCategory.all)
              if (counts[c] != null || c == _group) ...[
                const SizedBox(width: 8),
                ChoicePill(
                  label: '${FoodCategory.label(c)} · ${counts[c] ?? 0}',
                  color: KColors.protein,
                  selected: _group == c,
                  onTap: () => setState(() => _group = _group == c ? null : c),
                ),
              ],
          ],
        ),
      ),
      16,
    ));
    for (final c in FoodCategory.all) {
      if (_group != null && _group != c) continue;
      final list = [for (final e in shown) if (e.food.category == c) e];
      if (list.isEmpty) continue;
      out.add((InterviewLabel('${FoodCategory.label(c)} · ${list.length}'), 0));
      out.add((_FoodGroup(key: ValueKey('group-$c'), entries: list, book: book, onDelete: _delete), 16));
    }
    final hidden = [for (final e in found) if (e.hidden) e];
    if (_group == null && hidden.isNotEmpty) {
      out.add((InterviewLabel('Hidden · ${hidden.length}'), 0));
      out.add((_FoodGroup(key: const ValueKey('group-hidden'), entries: hidden, book: book, onDelete: _delete), 16));
    }
    final typed = _query.text.trim();
    if (typed.isNotEmpty && book.named(typed) == null) {
      out.add((
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                found.isEmpty ? 'No food called "$typed" yet' : 'Not the one you meant?',
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TallPill(
                  label: 'Add "$typed"',
                  icon: Icons.add_rounded,
                  color: KColors.protein,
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
            final items = _items(_masters.foodBook);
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

/// One group of foods in a card.
class _FoodGroup extends StatelessWidget {
  const _FoodGroup({super.key, required this.entries, required this.book, required this.onDelete});

  final List<FoodEntry> entries;
  final FoodBook book;
  final ValueChanged<FoodEntry> onDelete;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          children: [
            for (final e in entries)
              MasterSwipe(
                key: ValueKey('food-${e.id}'),
                id: e.id,
                enabled: e.isYours,
                onDelete: () => onDelete(e),
                child: FoodRow(entry: e, book: book),
              ),
          ],
        ),
      );
}

/// One food in a list: its picture, name, what it is, and one usual amount
/// with what it gives. Tap to edit it; press and hold for quick changes.
class FoodRow extends StatelessWidget {
  const FoodRow({super.key, required this.entry, required this.book});

  final FoodEntry entry;
  final FoodBook book;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final e = entry;
    final (badge, color) = e.isYours
        ? ('Yours', KColors.success)
        : e.isEdited
            ? ('Changed', KColors.focus)
            : ('Built in', KColors.protein);
    return Semantics(
      onLongPressHint: 'Quick changes',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showFoodEditor(context, entry: e),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          showGlassSheet<void>(
            context,
            tint: KColors.protein,
            builder: (_) => _FoodActions(host: context, entry: e),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Opacity(
                opacity: e.hidden ? 0.5 : 1,
                child: EmojiArt(
                  foodPicture(e.name, foods: book),
                  size: 40,
                  backdrop: KColors.protein,
                  fallback: Icons.restaurant_rounded,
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
                      e.summary,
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

/// Quick changes from a long press: edit, hide or show, copy, reset and
/// delete.
class _FoodActions extends StatelessWidget {
  const _FoodActions({required this.host, required this.entry});

  /// The list's context, which stays after this sheet closes.
  final BuildContext host;
  final FoodEntry entry;

  Future<void> _hide(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final e = entry;
    final hide = !e.hidden;
    await masters.saveFood(e, FoodDraft.of(e)..hidden = hide);
    if (!host.mounted) return;
    showKSnack(
      host,
      hide ? 'Hid ${e.name}' : 'Showing ${e.name} again',
      icon: hide ? Icons.visibility_off_rounded : Icons.visibility_rounded,
      onAction: () {
        final now = masters.foodBook.byId(e.id);
        if (now != null) masters.saveFood(now, FoodDraft.of(now)..hidden = !hide);
      },
    );
  }

  Future<void> _reset(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final b = entry.builtin!;
    await masters.resetFood(b);
    if (!host.mounted) return;
    showKSnack(
      host,
      '${b.name} is back to how the app has it',
      icon: Icons.restart_alt_rounded,
      onAction: () => masters.undoResetFood(b),
    );
  }

  Future<void> _delete(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final e = entry;
    await masters.deleteOwnFood(e.id);
    if (!host.mounted) return;
    showKSnack(host, 'Deleted ${e.name}', icon: Icons.delete_outline_rounded, onAction: () => masters.restoreFood(e.id));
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
              EmojiArt(
                foodPicture(e.name, foods: MastersScope.of(host).foodBook),
                size: 44,
                backdrop: KColors.protein,
                fallback: Icons.restaurant_rounded,
              ),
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
                      e.summary,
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
                color: KColors.protein,
                onTap: () {
                  Navigator.pop(context);
                  showFoodEditor(host, entry: e);
                },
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
                  // Its other names stay with it: a copy with them would
                  // claim them in typed and spoken meals.
                  final copy = FoodDraft.of(e)
                    ..name = copyFoodName(e.name)
                    ..aliases = ''
                    ..hidden = false;
                  showFoodEditor(host, from: copy);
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
