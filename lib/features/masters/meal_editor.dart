import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/food_book.dart';
import '../../domain/masters.dart';
import '../../domain/nutrition.dart';
import '../interviews/interview_widgets.dart' show ChoicePill, TallPill;
import '../meals/meal_controller.dart';
import '../meals/meal_sheets.dart' show slotIcon;
import '../prep/prep_widgets.dart' show askText;
import 'food_editor.dart';
import 'food_writes.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';

/// The longest a meal's name can be.
const mealNameMaxLength = 200;

/// [text] cut at a whole character so that it is at most [max] long as the
/// database counts it (String.length, in UTF-16 units), ending in "…" when
/// anything was cut.
String fitText(String text, int max) {
  if (text.length <= max) return text;
  final kept = StringBuffer();
  for (final c in text.characters) {
    if (kept.length + c.length >= max) break;
    kept.write(c);
  }
  return '${kept.toString().trimRight()}…';
}

/// "Protein oats (copy)", cut to fit a meal's name.
String copyMealName(String name) {
  const tail = ' (copy)';
  return '${fitText(name.trim(), mealNameMaxLength - tail.length)}$tail';
}

/// Adds one of your meals, or edits [meal]. A new one can start from
/// [name], [slot] and [parts] (a typed meal's estimate), or as a copy of
/// [meal] with [copy]. Returns the meal's id once saved.
Future<String?> showMealEditor(
  BuildContext context, {
  SavedMealRow? meal,
  bool copy = false,
  String? name,
  String? slot,
  List<MealPartDraft>? parts,
}) =>
    showGlassSheet<String>(
      context,
      tall: true,
      tint: KColors.protein,
      builder: (_) => MealEditor(meal: meal, copy: copy, name: name, slot: slot, parts: parts),
    );

/// The form for one of your meals: its name, usual meal, picture, and
/// either the foods in it, each with an amount, or its totals alone. The
/// totals of a meal made of foods are worked out as you go.
class MealEditor extends StatefulWidget {
  const MealEditor({super.key, this.meal, this.copy = false, this.name, this.slot, this.parts});

  /// The meal to edit (or to copy, with [copy]); null adds a new one.
  final SavedMealRow? meal;
  final bool copy;
  final String? name;
  final String? slot;
  final List<MealPartDraft>? parts;

  @override
  State<MealEditor> createState() => _MealEditorState();
}

class _MealEditorState extends State<MealEditor> {
  late final MastersController _masters = MastersScope.of(context);
  late final MealController _meals = MealScope.of(context);

  late final SavedMealRow? _meal = widget.meal;
  late final String? _id = widget.copy ? null : _meal?.id;

  late final _name = TextEditingController(
    text: widget.copy && _meal != null ? copyMealName(_meal.description) : _meal?.description ?? widget.name ?? '',
  );
  late final _protein = TextEditingController(text: _meal?.proteinG.toString() ?? '');
  late final _carbs = TextEditingController(text: _meal?.carbsG?.toString() ?? '');
  late final _fat = TextEditingController(text: _meal?.fatG?.toString() ?? '');
  late final _kcal = TextEditingController(text: _meal?.kcal?.toString() ?? '');

  late String? _slot = _meal?.slot ?? widget.slot;
  late String? _picture = _meal?.picture;
  late final List<MealPartDraft> _parts = [
    if (_meal != null)
      for (final p in _masters.partsOf(_meal.id))
        widget.copy
            ? MealPartDraft(foodId: p.foodId, foodName: p.foodName, amount: p.amount, unit: p.unit, was: p)
            : MealPartDraft.ofRow(p),
    ...?widget.parts,
  ];
  late bool _byFoods = _meal == null || _parts.isNotEmpty;
  bool _tried = false;
  bool _saving = false;

  bool get _isNew => _id == null;

  @override
  void dispose() {
    for (final c in [_name, _protein, _carbs, _fat, _kcal]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  /// A name longer than the database keeps, as it counts (emoji count
  /// twice).
  static const _tooLong = 'At most $mealNameMaxLength letters';

  /// What is wrong; empty when it can be saved.
  List<String> _problems() {
    final out = <String>[];
    final name = _name.text.trim();
    if (name.isEmpty) {
      out.add('Give it a name');
    } else if (name.length > mealNameMaxLength) {
      out.add(_tooLong);
    } else if (_taken(name) case final other?) {
      out.add('You already have a meal called $other');
    }
    if (_byFoods) {
      if (_parts.isEmpty) out.add('Add a food, or keep totals only');
    } else if (_int(_protein) == null) {
      out.add('Add the protein');
    }
    return out;
  }

  /// The name of another of your meals called [name], if there is one.
  String? _taken(String name) {
    final key = normalizeMeal(name);
    for (final s in _meals.saved) {
      if (s.id != _id && normalizeMeal(s.description) == key) return s.description;
    }
    return null;
  }

  Future<void> _save() async {
    final problems = _problems();
    if (problems.isNotEmpty) {
      setState(() => _tried = true);
      showKSnack(context, problems.first, icon: Icons.edit_rounded);
      return;
    }
    if (_saving) return;
    _saving = true;
    HapticFeedback.mediumImpact();
    final nav = Navigator.of(context);
    final route = ModalRoute.of(context);
    final book = _masters.foodBook;
    final name = _name.text.trim();
    final totals = _byFoods
        ? mealTotals(totalOf(_parts, book))
        : SavedMealsCompanion(
            proteinG: Value(_int(_protein)!.clamp(0, 999)),
            carbsG: Value(_int(_carbs)),
            fatG: Value(_int(_fat)),
            kcal: Value(_int(_kcal)),
          );
    final String id;
    try {
      id = await _masters.saveMeal(
        id: _id,
        meal: totals.copyWith(description: Value(name), slot: Value(_slot), picture: Value(_picture)),
        parts: _byFoods ? [for (final p in _parts) p.toCompanion(book)] : const [],
      );
    } catch (_) {
      // Nothing was saved, and Save can be tapped again.
      if (mounted) showKSnack(context, "Couldn't save the meal", icon: Icons.error_outline_rounded);
      return;
    } finally {
      _saving = false;
    }
    if (!mounted || !(route?.isCurrent ?? false)) return;
    showKSnack(context, _isNew ? 'Saved $name to my meals' : 'Saved $name', icon: Icons.star_rounded);
    nav.pop(id);
  }

  Future<void> _delete() async {
    final m = _meal!;
    final at = await _masters.deleteSavedMeal(m.id);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted ${m.description}',
      icon: Icons.delete_outline_rounded,
      onAction: () => _masters.restoreSavedMeal(m.id, at),
    );
    Navigator.pop(context);
  }

  Future<void> _pickPicture() async {
    final got = await showFoodPicturePicker(
      context,
      selected: _picture,
      suggested: foodPicture(_name.text, foods: _masters.foodBook),
    );
    if (got != null && mounted) setState(() => _picture = got.picture);
  }

  Future<void> _addFood() async {
    final e = await showFoodPicker(context);
    if (e == null || !mounted) return;
    HapticFeedback.selectionClick();
    setState(() => _parts.add(MealPartDraft.of(e)));
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final problems = _tried ? _problems() : const <String>[];
    final typed = _name.text.trim();
    final taken = typed.isEmpty ? null : _taken(typed);
    final slots = [..._meals.slots];
    if (_slot != null && !slots.any((s) => s.toLowerCase() == _slot!.toLowerCase())) slots.add(_slot!);
    return ListenableBuilder(
      listenable: _masters,
      builder: (context, _) {
        final book = _masters.foodBook;
        final picture = _picture ?? foodPicture(typed, foods: book);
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
                    child: Text(
                      _isNew ? 'New meal' : 'Edit meal',
                      style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: k.inkMuted),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        button: true,
                        label: 'Choose a picture',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: _pickPicture,
                          child: EmojiArt(
                            picture,
                            size: 56,
                            backdrop: KColors.protein,
                            fallback: slotIcon(_slot ?? ''),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: TextField(
                          controller: _name,
                          autofocus: _isNew && _name.text.isEmpty,
                          maxLength: mealNameMaxLength,
                          minLines: 1,
                          maxLines: 3,
                          textCapitalization: TextCapitalization.sentences,
                          style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            counterText: '',
                            hintText: 'Name, like Protein oats',
                            errorText: taken != null
                                ? 'You already have a meal called $taken'
                                : problems.contains('Give it a name')
                                    ? 'Give it a name'
                                    : problems.contains(_tooLong)
                                        ? _tooLong
                                        : null,
                            errorMaxLines: 2,
                            hintStyle: context.text.titleLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.6)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const MasterFieldLabel('Usually eaten at'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in slots)
                        ChoicePill(
                          label: s,
                          icon: slotIcon(s),
                          color: KColors.protein,
                          selected: _slot?.toLowerCase() == s.toLowerCase(),
                          onTap: () => setState(() => _slot = _slot?.toLowerCase() == s.toLowerCase() ? null : s),
                        ),
                      ChoicePill(
                        label: 'Any time',
                        color: KColors.protein,
                        selected: _slot == null,
                        onTap: () => setState(() => _slot = null),
                      ),
                    ],
                  ),
                  const MasterFieldLabel("What's in it"),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoicePill(
                        label: 'Made of foods',
                        icon: Icons.restaurant_rounded,
                        color: KColors.protein,
                        selected: _byFoods,
                        onTap: () => setState(() => _byFoods = true),
                      ),
                      ChoicePill(
                        label: 'Totals only',
                        icon: Icons.calculate_rounded,
                        color: KColors.protein,
                        selected: !_byFoods,
                        onTap: () => setState(() {
                          // The totals of its foods are where totals only starts.
                          if (_byFoods && _parts.isNotEmpty) {
                            final t = totalOf(_parts, book);
                            _protein.text = '${t.protein.round()}';
                            _carbs.text = t.carbs?.round().toString() ?? '';
                            _fat.text = t.fat?.round().toString() ?? '';
                            _kcal.text = t.kcal?.round().toString() ?? '';
                          }
                          _byFoods = false;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_byFoods) ...[
                    for (final (i, p) in _parts.indexed)
                      _PartRow(
                        key: ObjectKey(p),
                        part: p,
                        book: book,
                        onChanged: () => setState(() {}),
                        onRemove: () => setState(() => _parts.removeAt(i)),
                      ),
                    if (_parts.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Add the foods in it, each with how much. The totals add up as you go.',
                          style: context.text.bodySmall?.copyWith(
                            color: problems.isNotEmpty ? KColors.danger : k.inkMuted,
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TallPill(label: 'Add food', icon: Icons.add_rounded, color: KColors.protein, onTap: _addFood),
                    ),
                    if (_parts.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _Totals(total: totalOf(_parts, book)),
                    ],
                  ] else
                    _TotalsFields(
                      protein: _protein,
                      carbs: _carbs,
                      fat: _fat,
                      kcal: _kcal,
                      proteinError: _tried && _int(_protein) == null ? 'Add the protein' : null,
                      onChanged: () => setState(() {}),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!_isNew)
                    TallPill(label: 'Delete', icon: Icons.delete_outline_rounded, color: KColors.danger, onTap: _delete),
                  TallPill(
                    label: _isNew ? 'Save meal' : 'Save',
                    icon: Icons.check_rounded,
                    color: KColors.protein,
                    filled: true,
                    onTap: _save,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A part of a meal in words: "2 rotis", "1 bowl of dal", "150 g paneer".
String partLabelOf(MealPartDraft p, FoodBook book) =>
    partLabel(p.entryIn(book), p.entryIn(book)?.name ?? p.foodName, p.amount, p.unit);

/// One food in a meal: how much of it, in its own unit, and what it gives.
class _PartRow extends StatelessWidget {
  const _PartRow({super.key, required this.part, required this.book, required this.onChanged, required this.onRemove});

  final MealPartDraft part;
  final FoodBook book;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  double get _step => switch (part.unit) {
        PartUnit.g || PartUnit.ml => part.amount >= 100 ? 25 : 10,
        // Small pieces, like raisins, are counted whole.
        PartUnit.piece when part.entryIn(book)?.smallPieces ?? false => 1,
        _ => 0.5,
      };

  void _bump(int sign) {
    HapticFeedback.selectionClick();
    final step = _step;
    final next = ((part.amount + sign * step) / step).round() * step;
    part.amount = next < step ? step : next;
    onChanged();
  }

  /// The next unit the food can be counted in, keeping the same amount.
  void _nextUnit(FoodEntry e) {
    HapticFeedback.selectionClick();
    final units = e.units;
    final i = units.indexOf(part.unit);
    final unit = units[(i + 1) % units.length];
    final grams = gramsIn(e.food, part.amount, part.unit);
    final each = gramsIn(e.food, 1, unit);
    final amount = grams / each;
    final whole = unit == PartUnit.g || unit == PartUnit.ml || (unit == PartUnit.piece && e.smallPieces);
    part
      ..unit = unit
      ..amount = whole
          ? (amount.round() < 1 ? 1 : amount.roundToDouble())
          : ((amount * 2).round() / 2 < 0.5 ? 0.5 : (amount * 2).round() / 2);
    onChanged();
  }

  Future<void> _type(BuildContext context) async {
    final got = await askText(
      context,
      title: 'How much?',
      initial: fmtNumber(part.amount),
      hint: switch (part.unit) {
        PartUnit.piece => 'Pieces',
        PartUnit.serving => 'Servings',
        final u => u,
      },
      action: 'Use',
      maxLength: 7,
    );
    final n = double.tryParse((got ?? '').trim().replaceAll(',', '.'));
    if (n == null || !n.isFinite || n <= 0 || n > 99999) return;
    part.amount = n;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final e = part.entryIn(book);
    final (grams, n) = part.worked(book);
    final unit = e?.unit ?? (part.unit == PartUnit.ml ? 'ml' : 'g');
    final gives = [
      '${fmtNumber(grams)} $unit',
      '${fmtNumber(n.protein)} g protein',
      if (n.kcal case final kcal?) '${kcal.round()} kcal',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
        decoration: BoxDecoration(color: k.track, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                EmojiArt(
                  foodPicture(e?.name ?? part.foodName, foods: book),
                  size: 32,
                  backdrop: KColors.protein,
                  fallback: Icons.restaurant_rounded,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        partLabelOf(part, book),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        e == null ? '${part.foodName} is no longer in Foods · $gives' : gives,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove ${e?.name ?? part.foodName}',
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    onRemove();
                  },
                  icon: Icon(Icons.close_rounded, color: k.inkMuted),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _Round(icon: Icons.remove_rounded, label: 'Less ${e?.name ?? part.foodName}', onTap: () => _bump(-1)),
                Semantics(
                  button: true,
                  label: 'Type how much',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _type(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      child: Text(fmtNumber(part.amount), style: numberStyle(context, 22)),
                    ),
                  ),
                ),
                _Round(icon: Icons.add_rounded, label: 'More ${e?.name ?? part.foodName}', onTap: () => _bump(1)),
                if (e != null)
                  PillButton(
                    label: switch (part.unit) {
                      PartUnit.piece => countOf(e.pieceWord ?? 'piece', part.amount),
                      PartUnit.serving => countOf(e.servingWord, part.amount),
                      final u => u,
                    },
                    icon: Icons.swap_horiz_rounded,
                    color: KColors.protein,
                    onTap: () => _nextUnit(e),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What the meal adds up to; a value a food leaves unknown is said so.
class _Totals extends StatelessWidget {
  const _Totals({required this.total});

  final Nutrients total;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    String part(double? v, String unit, String what) => v == null ? '$what unknown' : '${v.round()}$unit $what';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: KColors.protein.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('TOTAL', style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('${total.protein.round()} g protein', style: numberStyle(context, 24, color: KColors.protein)),
          const SizedBox(height: 4),
          Text(
            [part(total.carbs, ' g', 'carbs'), part(total.fat, ' g', 'fat'), part(total.kcal, '', 'kcal')].join(' · '),
            style: context.text.bodySmall?.copyWith(color: k.ink),
          ),
        ],
      ),
    );
  }
}

/// The totals of a meal without foods, typed in.
class _TotalsFields extends StatelessWidget {
  const _TotalsFields({
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.kcal,
    required this.proteinError,
    required this.onChanged,
  });

  final TextEditingController protein;
  final TextEditingController carbs;
  final TextEditingController fat;
  final TextEditingController kcal;
  final String? proteinError;
  final VoidCallback onChanged;

  Widget _field(BuildContext context, TextEditingController c, String label, String suffix, {String? error}) =>
      TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
        decoration: masterField(context, label: label, suffix: suffix, error: error),
        onChanged: (_) => onChanged(),
      );

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(context, protein, 'Protein', 'g', error: proteinError),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _field(context, carbs, 'Carbs', 'g')),
              const SizedBox(width: 8),
              Expanded(child: _field(context, fat, 'Fat', 'g')),
            ],
          ),
          const SizedBox(height: 10),
          _field(context, kcal, 'Calories', 'kcal'),
        ],
      );
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: Material(
          color: KColors.protein.withValues(alpha: 0.16),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, size: 18, color: context.k.ink)),
          ),
        ),
      );
}

/// Lets you pick a food for a meal: search the foods that aren't hidden,
/// or add a new one. Null when closed without a choice.
Future<FoodEntry?> showFoodPicker(BuildContext context) => showGlassSheet<FoodEntry>(
      context,
      tall: true,
      tint: KColors.protein,
      builder: (_) => const _FoodPicker(),
    );

class _FoodPicker extends StatefulWidget {
  const _FoodPicker();

  @override
  State<_FoodPicker> createState() => _FoodPickerState();
}

class _FoodPickerState extends State<_FoodPicker> {
  late final MastersController _masters = MastersScope.of(context);
  final _query = TextEditingController();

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

  Future<void> _newFood() async {
    final nav = Navigator.of(context);
    final id = await showFoodEditor(context, name: _query.text.trim());
    if (id == null || !mounted) return;
    final e = await foodOnceSaved(_masters, id);
    if (e != null && mounted) nav.pop(e);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return ListenableBuilder(
      listenable: _masters,
      builder: (context, _) {
        final book = _masters.foodBook;
        final q = normalizeName(_query.text);
        final list = [
          for (final e in book.visible)
            if (e.foundBy(q)) e,
        ]..sort((a, b) {
            if (a.isYours != b.isYours) return a.isYours ? -1 : 1;
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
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
                    child: Text('Add a food', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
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
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: MasterSearchField(controller: _query, hint: 'Search foods'),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                children: [
                  for (final e in list)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.pop(context, e);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                        child: Row(
                          children: [
                            EmojiArt(
                              foodPicture(e.name, foods: book),
                              size: 36,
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
                                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    e.summary,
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
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TallPill(
                      label: _query.text.trim().isEmpty ? 'New food' : 'New food "${_query.text.trim()}"',
                      icon: Icons.add_rounded,
                      color: KColors.protein,
                      wrap: true,
                      onTap: _newFood,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The food [id] from Foods once it shows there: a food just saved reaches
/// the list a moment after the save. Null if it doesn't within a few
/// seconds.
Future<FoodEntry?> foodOnceSaved(MastersController masters, String id) async {
  final now = masters.foodBook.byId(id);
  if (now != null) return now;
  final done = Completer<FoodEntry?>();
  void check() {
    final e = masters.foodBook.byId(id);
    if (e != null && !done.isCompleted) done.complete(e);
  }

  masters.addListener(check);
  try {
    return await done.future.timeout(const Duration(seconds: 3), onTimeout: () => masters.foodBook.byId(id));
  } finally {
    masters.removeListener(check);
  }
}

/// One of your meals, [id], once it shows in [meals], as [foodOnceSaved]
/// waits for a food.
Future<SavedMealRow?> mealOnceSaved(MealController meals, String id) async {
  SavedMealRow? find() => meals.saved.where((s) => s.id == id).firstOrNull;
  final now = find();
  if (now != null) return now;
  final done = Completer<SavedMealRow?>();
  void check() {
    final s = find();
    if (s != null && !done.isCompleted) done.complete(s);
  }

  meals.addListener(check);
  try {
    return await done.future.timeout(const Duration(seconds: 3), onTimeout: find);
  } finally {
    meals.removeListener(check);
  }
}
