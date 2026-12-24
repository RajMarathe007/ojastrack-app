import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/nutrition.dart';
import '../../domain/voice_intents.dart' show fmtAmount;
import '../interviews/interview_widgets.dart' show ChoicePill;
import '../masters/masters_controller.dart';
import '../masters/meal_editor.dart' show fitText, mealNameMaxLength;
import 'meal_controller.dart';
import 'meal_sheets.dart' show macroLine;

/// What "From my meals" picks: one of your meals, and how many of it.
typedef MealPick = ({SavedMealRow meal, double times});

/// How many of a meal can be picked: half, one, one and a half, two.
const mealTimesChoices = [0.5, 1.0, 1.5, 2.0];

/// [times] × the saved meal [s], as a meal to log: "½ × Protein oats" with
/// half its numbers. One of it keeps its own name. A long name is cut to
/// leave room for "½ × ".
MealValues mealTimes(SavedMealRow s, double times, {required String slot}) {
  int? scaled(int? v) => v == null ? null : (v * times).round();
  final prefix = '${fmtAmount(times)} × ';
  return MealValues(
    slot: slot,
    description: times == 1 ? s.description : '$prefix${fitText(s.description, mealNameMaxLength - prefix.length)}',
    proteinG: (s.proteinG * times).round(),
    carbsG: scaled(s.carbsG),
    fatG: scaled(s.fatG),
    kcal: scaled(s.kcal),
  );
}

/// Lets you pick one of your meals to log, ×½, ×1, ×1½ or ×2. Null when
/// closed without a choice.
Future<MealPick?> showMyMealPicker(BuildContext context) => showGlassSheet<MealPick>(
      context,
      tall: true,
      tint: KColors.protein,
      builder: (_) => const _MyMealPicker(),
    );

class _MyMealPicker extends StatefulWidget {
  const _MyMealPicker();

  @override
  State<_MyMealPicker> createState() => _MyMealPickerState();
}

class _MyMealPickerState extends State<_MyMealPicker> {
  double _times = 1;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final meals = MealScope.of(context);
    final book = MastersScope.maybeOf(context)?.foodBook;
    return ListenableBuilder(
      listenable: meals,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(padding: EdgeInsets.only(top: 12), child: SheetHandle()),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text('From my meals', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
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
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in mealTimesChoices)
                  ChoicePill(
                    label: '×${fmtAmount(t)}',
                    color: KColors.protein,
                    selected: _times == t,
                    onTap: () => setState(() => _times = t),
                  ),
              ],
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
              children: [
                for (final s in meals.saved)
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.pop<MealPick>(context, (meal: s, times: _times));
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                      child: Row(
                        children: [
                          EmojiArt(
                            s.picture ?? foodPicture(s.description, foods: book),
                            size: 36,
                            backdrop: KColors.protein,
                            fallback: Icons.star_rounded,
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
                                  style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  macroLine(mealTimes(s, _times, slot: s.slot ?? 'Snack')),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
