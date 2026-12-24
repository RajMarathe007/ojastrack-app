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
import '../../data/db/database.dart';
import '../../domain/food_book.dart';
import '../../domain/nutrition.dart';
import '../interviews/interview_widgets.dart' show TallPill;
import '../meals/meal_controller.dart';
import '../meals/meal_sheets.dart' show macroLine, quickLogMeal, slotIcon;
import '../prep/track_screen.dart' show prepRoute;
import 'masters_controller.dart';
import 'masters_widgets.dart';
import 'meal_editor.dart';

/// Your meals, to log in one tap from Fuel: each made of foods or with its
/// totals alone. Tap one to edit it, press and hold for quick changes, and
/// swipe one away to delete it.
class MyMealsScreen extends StatefulWidget {
  const MyMealsScreen({super.key});

  static Route<void> route() => prepRoute(const MyMealsScreen());

  @override
  State<MyMealsScreen> createState() => _MyMealsScreenState();
}

class _MyMealsScreenState extends State<MyMealsScreen> {
  late final MealController _meals = MealScope.of(context);
  late final MastersController _masters = MastersScope.of(context);

  /// Meals swiped away, left out until the list catches up.
  final _gone = <String>{};

  void _add() => showMealEditor(context);

  Future<void> _delete(SavedMealRow s) async {
    setState(() => _gone.add(s.id));
    final at = await _masters.deleteSavedMeal(s.id);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted ${s.description}',
      icon: Icons.delete_outline_rounded,
      onAction: () {
        _gone.remove(s.id);
        _masters.restoreSavedMeal(s.id, at);
      },
    );
  }

  List<(Widget, double)> _items() {
    final saved = _meals.saved;
    _gone.removeWhere((id) => !saved.any((s) => s.id == id));
    final list = [for (final s in saved) if (!_gone.contains(s.id)) s];
    final out = <(Widget, double)>[
      (
        MasterHeader(
          title: 'My meals',
          subtitle: list.isEmpty ? 'None yet' : (list.length == 1 ? '1 saved' : '${list.length} saved'),
          onAdd: _add,
          addLabel: 'Add a meal',
        ),
        16,
      ),
    ];
    if (!_meals.loaded) return out;
    if (list.isEmpty) {
      return [
        ...out,
        (
          MasterEmpty(
            icon: Icons.star_rounded,
            color: KColors.protein,
            title: 'Meals you eat often',
            body: 'Put one together from foods, or give its totals, and log it in one tap from Fuel. '
                'You can also turn on "Save to my meals" when you log a meal.',
            action: 'Add a meal',
            onAction: _add,
          ),
          12,
        ),
      ];
    }
    final book = _masters.foodBook;
    for (final s in list) {
      out.add((
        _MealCard(key: ValueKey(s.id), meal: s, parts: _masters.partsOf(s.id), book: book, onDelete: () => _delete(s)),
        10,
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
          listenable: Listenable.merge([_meals, _masters]),
          builder: (context, _) {
            final items = _items();
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final (item, gap) = items[i];
                return Padding(
                  padding: EdgeInsets.only(bottom: gap),
                  child: i < 8 ? StaggeredEntrance(index: i, child: item) : item,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// The foods in a meal, in a line: "2 rotis · 1 bowl of dal".
String partsLine(List<SavedMealPartRow> parts, FoodBook book) {
  final words = [
    for (final p in parts.take(3)) partLabel(book.byId(p.foodId), book.byId(p.foodId)?.name ?? p.foodName, p.amount, p.unit),
  ];
  if (parts.length > 3) words.add('${parts.length - 3} more');
  return words.join(' · ');
}

/// One of your meals: its picture, name, numbers and foods, with a pill
/// that logs it now.
class _MealCard extends StatelessWidget {
  const _MealCard({super.key, required this.meal, required this.parts, required this.book, required this.onDelete});

  final SavedMealRow meal;
  final List<SavedMealPartRow> parts;
  final FoodBook book;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final s = meal;
    // With large text the pill goes under the words, which keeps the name
    // wide enough to read.
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;
    final log = PillButton(
      label: '+ ${s.proteinG} g',
      semanticLabel: 'Log ${s.description}, ${s.proteinG} g protein',
      color: KColors.protein,
      onTap: () => quickLogMeal(context, MealValues.ofSaved(s)),
    );
    return Semantics(
      onLongPressHint: 'Quick changes',
      child: GestureDetector(
        onLongPress: () {
          HapticFeedback.mediumImpact();
          showGlassSheet<void>(
            context,
            tint: KColors.protein,
            builder: (_) => _MealActions(host: context, meal: s, onDelete: onDelete),
          );
        },
        child: MasterSwipe(
          id: s.id,
          onDelete: onDelete,
          child: GlassCard(
            padding: const EdgeInsets.all(14),
            onTap: () => showMealEditor(context, meal: s),
            child: Row(
              children: [
                EmojiArt(
                  s.picture ?? foodPicture(s.description, foods: book),
                  size: 44,
                  backdrop: KColors.protein,
                  fallback: slotIcon(s.slot ?? ''),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        macroLine(MealValues.ofSaved(s)),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          ?s.slot,
                          parts.isEmpty ? 'Totals only' : partsLine(parts, book),
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.labelSmall?.copyWith(color: k.inkMuted),
                      ),
                      if (large) ...[
                        const SizedBox(height: 8),
                        log,
                      ],
                    ],
                  ),
                ),
                if (!large) ...[
                  const SizedBox(width: 8),
                  log,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Quick changes from a long press: log it now, edit, copy and delete.
class _MealActions extends StatelessWidget {
  const _MealActions({required this.host, required this.meal, required this.onDelete});

  /// The list's context, which stays after this sheet closes.
  final BuildContext host;
  final SavedMealRow meal;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final s = meal;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text(
            s.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          Text(
            macroLine(MealValues.ofSaved(s)),
            style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TallPill(
                label: 'Log now',
                icon: Icons.add_rounded,
                color: KColors.protein,
                filled: true,
                onTap: () {
                  Navigator.pop(context);
                  quickLogMeal(host, MealValues.ofSaved(s));
                },
              ),
              TallPill(
                label: 'Edit',
                icon: Icons.edit_rounded,
                color: KColors.protein,
                onTap: () {
                  Navigator.pop(context);
                  showMealEditor(host, meal: s);
                },
              ),
              TallPill(
                label: 'Duplicate',
                icon: Icons.copy_rounded,
                color: KColors.study,
                onTap: () {
                  Navigator.pop(context);
                  showMealEditor(host, meal: s, copy: true);
                },
              ),
              TallPill(
                label: 'Delete',
                icon: Icons.delete_outline_rounded,
                color: KColors.danger,
                onTap: () {
                  Navigator.pop(context);
                  onDelete();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
