import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../data/photo_store.dart';
import '../../domain/body_types.dart';
import '../../domain/food_book.dart';
import '../../domain/food_estimate.dart';
import '../../domain/nutrition.dart';
import '../../domain/schedule_types.dart';
import '../masters/food_editor.dart';
import '../masters/food_writes.dart';
import '../masters/masters_controller.dart';
import '../masters/meal_editor.dart';
import '../photos/photo_widgets.dart';
import '../today/data/today_controller.dart';
import 'meal_controller.dart';
import 'my_meal_picker.dart';

/// Icon for a meal slot.
IconData slotIcon(String slot) => switch (slot.toLowerCase()) {
      'breakfast' => Icons.free_breakfast_rounded,
      'lunch' => Icons.lunch_dining_rounded,
      'dinner' => Icons.dinner_dining_rounded,
      'snack' => Icons.cookie_rounded,
      'post-workout' || 'pre-workout' => Icons.bolt_rounded,
      final s when s.contains('shake') => Icons.local_drink_rounded,
      _ => Icons.restaurant_rounded,
    };

/// "32 g protein · 45 g carbs · 380 kcal", leaving out what was not logged.
String macroLine(MealValues v) => [
      '${v.proteinG} g protein',
      if (v.carbsG != null) '${v.carbsG} g carbs',
      if (v.fatG != null) '${v.fatG} g fat',
      if (v.kcal != null) '${v.kcal} kcal',
    ].join(' · ');

/// Logs a meal on [day] (today by default), edits [entry], or starts from [prefill].
Future<void> showMealEntrySheet(
  BuildContext context, {
  DateTime? day,
  MealLogRow? entry,
  MealValues? prefill,
}) =>
    showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.protein,
      builder: (_) => _MealEntrySheet(day: day, entry: entry, prefill: prefill),
    );

/// Logs [v] now in one tap, with undo.
Future<void> quickLogMeal(BuildContext context, MealValues v) async {
  HapticFeedback.lightImpact();
  final today = TodayScope.of(context);
  final slot = today.guessSlotNow();
  final id = await today.addMeal(v.withSlot(slot));
  if (!context.mounted) return;
  showKSnack(context, '+${v.proteinG} g protein · $slot',
      icon: slotIcon(slot), onAction: () => today.removeMeal(id));
}

enum _Source { none, known, estimate, picked }

class _MealEntrySheet extends StatefulWidget {
  const _MealEntrySheet({this.day, this.entry, this.prefill});

  final DateTime? day;
  final MealLogRow? entry;
  final MealValues? prefill;

  @override
  State<_MealEntrySheet> createState() => _MealEntrySheetState();
}

class _MealEntrySheetState extends State<_MealEntrySheet> {
  final _desc = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _kcal = TextEditingController();

  late String _slot;
  late DateTime _day;
  late bool _isToday;

  /// Null means "now" (only for today).
  int? _minute;

  /// A photo picked for a new meal, kept once the meal is logged.
  PreparedPhoto? _photo;

  /// Filled in from your history or the estimate until you type a number.
  bool _proteinAuto = true;
  bool _macrosAuto = true;
  bool _showMacros = false;
  bool _saveMeal = false;

  /// "Save to my meals" was turned on here, by you: a meal already saved
  /// under this name then takes these numbers. When it is on because the
  /// meal is saved, the saved meal stays as it is.
  bool _saveTurnedOn = false;
  String? _wasSavedId;

  var _source = _Source.none;
  MealValues? _known;
  MealEstimate? _estimate;

  /// Masters, when it is around: your foods for the estimate, and the
  /// editors behind "Add food" and "Save these foods as a meal".
  late final MastersController? _masters = MastersScope.maybeOf(context);

  /// The foods the estimate was worked out with.
  int? _bookVersion;

  /// One of your meals picked with "From my meals", while the text is still
  /// its name.
  ({String label, MealValues values})? _picked;

  @override
  void initState() {
    super.initState();
    _masters?.addListener(_onFoods);
    final meals = MealScope.of(context);
    final e = widget.entry;
    _day = e != null ? parseDateKey(e.day) : dayOf(widget.day ?? meals.today);
    _isToday = _day == meals.today;
    _minute = e != null
        ? e.loggedAt.hour * 60 + e.loggedAt.minute
        : _isToday
            ? null
            : 13 * 60;
    final v = e != null ? MealValues.ofLog(e) : widget.prefill;
    _slot = v?.slot ?? (_isToday ? TodayScope.of(context).guessSlotNow() : 'Lunch');
    if (v != null) {
      _desc.text = v.description;
      _fill(v);
      _proteinAuto = widget.prefill != null && e == null;
      _macrosAuto = _proteinAuto;
      _wasSavedId = meals.savedFor(v.description)?.id;
      _saveMeal = _wasSavedId != null;
    }
    _showMacros = _carbs.text.isNotEmpty || _fat.text.isNotEmpty || _kcal.text.isNotEmpty;
    _desc.addListener(_onText);
    _lookUp();
  }

  @override
  void dispose() {
    _masters?.removeListener(_onFoods);
    for (final c in [_desc, _protein, _carbs, _fat, _kcal]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Your foods changed (one added with "Add food", say): the estimate is
  /// worked out again.
  void _onFoods() {
    if (!mounted || _masters!.foodBook.version == _bookVersion) return;
    setState(_lookUp);
    _applyAuto();
  }

  void _fill(MealValues v) {
    _protein.text = '${v.proteinG}';
    _carbs.text = v.carbsG?.toString() ?? '';
    _fat.text = v.fatG?.toString() ?? '';
    _kcal.text = v.kcal?.toString() ?? '';
  }

  void _lookUp() {
    final text = _desc.text;
    if (_picked case final p? when p.label == text) {
      _known = p.values;
      _estimate = null;
      _source = _Source.picked;
      return;
    }
    _picked = null;
    _known = MealScope.of(context).known(text);
    final book = _masters?.foodBook;
    _bookVersion = book?.version;
    _estimate = _known == null ? estimateMeal(text, matchers: book?.typed) : null;
    _source = _known != null
        ? _Source.known
        : _estimate != null
            ? _Source.estimate
            : _Source.none;
  }

  void _onText() {
    setState(_lookUp);
    _applyAuto();
  }

  /// Copies the remembered or estimated values into the fields you have not typed in.
  void _applyAuto() {
    final k = _known;
    final e = _estimate;
    setState(() {
      if (_proteinAuto) {
        _protein.text = k != null ? '${k.proteinG}' : e != null ? '${e.proteinG}' : '';
      }
      if (_macrosAuto) {
        // A value a food leaves unknown stays empty rather than too low.
        _carbs.text = (k != null ? k.carbsG : e?.carbsG)?.toString() ?? '';
        _fat.text = (k != null ? k.fatG : e?.fatG)?.toString() ?? '';
        _kcal.text = (k != null ? k.kcal : e?.kcal)?.toString() ?? '';
      }
    });
  }

  /// Adds the first food the estimate didn't know (or the whole text) to
  /// Foods; once it is saved, the estimate runs again with it.
  Future<void> _addFood() async {
    final masters = _masters;
    if (masters == null) return;
    final text = _desc.text.trim();
    final unknown = unknownFoods(text, matchers: masters.foodBook.typed);
    var name = unknown.isEmpty ? text : unknown.first;
    if (name.length > foodNameMaxLength) name = name.substring(0, foodNameMaxLength).trim();
    if (name.isNotEmpty) name = '${name[0].toUpperCase()}${name.substring(1)}';
    final id = await showFoodEditor(context, name: name);
    if (id == null || !mounted) return;
    await foodOnceSaved(masters, id);
    if (!mounted) return;
    _proteinAuto = true;
    _macrosAuto = true;
    setState(_lookUp);
    _applyAuto();
  }

  /// Saves the estimated foods as one of your meals, made of them; the meal
  /// being logged then goes by its name.
  Future<void> _saveCombination() async {
    final masters = _masters;
    if (masters == null) return;
    final meals = MealScope.of(context);
    final book = masters.foodBook;
    final text = _desc.text.trim();
    final parts = [
      for (final p in estimateMeal(text, matchers: book.typed)?.parts ?? const <EstimatePart>[])
        if (book.entryOf(p.food) case final e?)
          switch (partAmountOf(p.food, p.grams, liquid: e.liquid)) {
            (final amount, final unit) => MealPartDraft.of(e, amount: amount, unit: unit),
          },
    ];
    final name = text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';
    final id = await showMealEditor(
      context,
      name: fitText(name, mealNameMaxLength),
      slot: _slot,
      parts: parts,
    );
    if (id == null || !mounted) return;
    final saved = await mealOnceSaved(meals, id);
    if (saved == null || !mounted) return;
    _wasSavedId = saved.id;
    _saveMeal = true;
    _saveTurnedOn = false;
    _proteinAuto = true;
    _macrosAuto = true;
    _desc.text = saved.description;
    _desc.selection = TextSelection.collapsed(offset: _desc.text.length);
    setState(_lookUp);
    _applyAuto();
  }

  /// Logs one of your meals, or a part or a multiple of it.
  Future<void> _fromMyMeals() async {
    final pick = await showMyMealPicker(context);
    if (pick == null || !mounted) return;
    final values = mealTimes(pick.meal, pick.times, slot: _slot);
    _picked = (label: values.description, values: values);
    _proteinAuto = true;
    _macrosAuto = true;
    // Only the meal itself is the saved one; half of it is just logged.
    _wasSavedId = pick.times == 1 ? pick.meal.id : null;
    _saveMeal = pick.times == 1;
    _saveTurnedOn = false;
    _desc.text = values.description;
    _desc.selection = TextSelection.collapsed(offset: _desc.text.length);
    setState(_lookUp);
    _applyAuto();
  }

  void _useSuggestion(MealSuggestion s) {
    HapticFeedback.selectionClick();
    _proteinAuto = true;
    _macrosAuto = true;
    _desc.text = s.values.description;
    _desc.selection = TextSelection.collapsed(offset: _desc.text.length);
    if (s.isSaved) {
      _saveMeal = true;
      _saveTurnedOn = false;
    }
    _lookUp();
    setState(() => _fill(_known ?? s.values));
  }

  int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  /// You turned "Save to my meals" on or off.
  void _setSaveMeal(bool on) => setState(() {
        _saveMeal = on;
        _saveTurnedOn = on;
      });

  MealValues get _values => MealValues(
        slot: _slot,
        // What a meal log keeps, as the database counts it.
        description: fitText(_desc.text.trim(), mealNameMaxLength),
        proteinG: (_int(_protein) ?? 0).clamp(0, 999),
        carbsG: _int(_carbs),
        fatG: _int(_fat),
        kcal: _int(_kcal),
      );

  Future<void> _pickSlot(String slot) async {
    HapticFeedback.selectionClick();
    setState(() => _slot = slot);
  }

  Future<void> _customSlot() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Meal name'),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 30,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'e.g. Pre-workout, Brunch'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Use')),
        ],
      ),
    );
    c.dispose();
    final n = name?.trim() ?? '';
    if (n.isNotEmpty) setState(() => _slot = n);
  }

  Future<void> _save() async {
    final v = _values;
    if (v.description.isEmpty) return;
    HapticFeedback.mediumImpact();
    final meals = MealScope.of(context);
    final today = TodayScope.of(context);
    final photos = photoStoreOf(context);
    final now = ClockScope.of(context).now;
    final e = widget.entry;
    String? id;
    if (e != null) {
      await meals.update(e, v, minute: _minute!);
    } else if (_isToday && _minute == null) {
      // Logging "now" goes through Today, which also ticks off the planned meal.
      id = await today.addMeal(v);
    } else {
      id = await meals.add(v, day: _day, minute: _minute);
    }
    // Turning the star off takes the meal out of My meals, and the snack's
    // Undo puts it back.
    VoidCallback? putBack;
    if (_saveMeal) {
      await meals.save(v, update: _saveTurnedOn);
    } else if (_wasSavedId case final saved?) {
      // Through Masters, a meal made of foods goes with its parts and comes
      // back with them.
      final masters = _masters;
      if (masters != null) {
        final at = await masters.deleteSavedMeal(saved);
        putBack = () => masters.restoreSavedMeal(saved, at);
      } else {
        await meals.unsave(saved);
        putBack = () => meals.resave(saved);
      }
    }
    final photo = _photo;
    if (photo != null && id != null) {
      final minute = _minute;
      final at = minute == null ? now : DateTime(_day.year, _day.month, _day.day, minute ~/ 60, minute % 60);
      await photos.add(photo, kind: PhotoKind.meal, refId: id, at: at);
    }
    if (!mounted) return;
    final removed = putBack == null ? '' : ' · removed from my meals';
    if (e != null) {
      showKSnack(context, 'Meal updated$removed', icon: slotIcon(v.slot), onAction: putBack);
    } else {
      showKSnack(
        context,
        '+${v.proteinG} g protein · ${v.slot}${_isToday ? '' : ' on ${fmtShortDate(_day)}'}$removed',
        icon: slotIcon(v.slot),
        onAction: () {
          meals.remove(id!);
          putBack?.call();
        },
      );
    }
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final meals = MealScope.of(context);
    final e = widget.entry!;
    await meals.remove(e.id);
    if (!mounted) return;
    showKSnack(context, 'Removed "${e.description}"',
        icon: Icons.delete_outline_rounded, onAction: () => meals.restore(e.id));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final meals = MealScope.of(context);
    final isEdit = widget.entry != null;
    final title = isEdit
        ? 'Edit meal'
        : _isToday
            ? 'Log a meal'
            : 'Log a meal · ${fmtShortDate(_day)}';
    final text = _desc.text.trim();
    final slots = [...meals.slots];
    if (!slots.any((s) => s.toLowerCase() == _slot.toLowerCase())) slots.add(_slot);
    final suggestions = [
      for (final s in meals.suggestions(slot: _slot, query: text, count: 5))
        if (normalizeMeal(s.values.description) != normalizeMeal(text)) s,
    ].take(text.isEmpty ? 4 : 3).toList();
    final v = _values;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          // One row that scrolls sideways, as tall as the chips need, so
          // large text isn't cut.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (final s in slots)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _SlotChip(
                      label: s,
                      selected: s.toLowerCase() == _slot.toLowerCase(),
                      onTap: () => _pickSlot(s),
                    ),
                  ),
                _SlotChip(label: 'Other', icon: Icons.edit_rounded, selected: false, onTap: _customSlot),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _desc,
            autofocus: !isEdit && widget.prefill == null,
            minLines: 1,
            maxLines: 3,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            style: context.text.titleMedium,
            decoration: InputDecoration(
              labelText: 'What did you eat?',
              hintText: 'e.g. 3 eggs and 2 slices whole wheat toast',
              counterText: '',
              filled: true,
              fillColor: k.track,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              suffixIcon: text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => _desc.clear(),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          _AutoHint(
            source: _source,
            known: _known,
            estimate: _estimate,
            proteinAuto: _proteinAuto,
            hasText: text.isNotEmpty,
            onUse: () {
              HapticFeedback.selectionClick();
              _proteinAuto = true;
              _macrosAuto = true;
              _applyAuto();
            },
            onAddFood: _masters != null &&
                    (_source == _Source.none || (_source == _Source.estimate && !_estimate!.complete))
                ? _addFood
                : null,
            onSaveCombination: _masters != null && _source == _Source.estimate ? _saveCombination : null,
          ),
          if (meals.saved.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _fromMyMeals,
                icon: const Icon(Icons.star_rounded, size: 18),
                label: const Text('From my meals'),
              ),
            ),
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(text.isEmpty ? 'Your usual ${_slot.toLowerCase()}' : 'Matching meals',
                style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
            const SizedBox(height: 6),
            for (final s in suggestions) _SuggestionRow(s, onTap: () => _useSuggestion(s)),
          ],
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Protein', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text(_proteinAuto && v.proteinG > 0 ? 'Filled in for you · edit any time' : 'Grams in this meal',
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              _Round(Icons.remove_rounded, 'Less protein', () => _bump(_protein, -1)),
              // Grows with the number at larger text sizes, so "999 g"
              // still shows whole.
              SizedBox(
                width: 86 * MediaQuery.textScalerOf(context).scale(34) / 34,
                child: TextField(
                  controller: _protein,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                  textAlign: TextAlign.center,
                  style: numberStyle(context, 34),
                  decoration: const InputDecoration(border: InputBorder.none, hintText: '0', suffixText: 'g'),
                  onChanged: (_) => setState(() => _proteinAuto = false),
                ),
              ),
              _Round(Icons.add_rounded, 'More protein', () => _bump(_protein, 1)),
            ],
          ),
          const SizedBox(height: 4),
          if (!_showMacros)
            TextButton.icon(
              onPressed: () => setState(() => _showMacros = true),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Carbs, fat & calories (optional)'),
            )
          else
            Row(
              children: [
                for (final (label, c, suffix) in [
                  ('Carbs', _carbs, 'g'),
                  ('Fat', _fat, 'g'),
                  ('Calories', _kcal, 'kcal'),
                ]) ...[
                  Expanded(
                    child: TextField(
                      controller: c,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                      decoration: InputDecoration(
                        labelText: label,
                        suffixText: suffix,
                        isDense: true,
                        filled: true,
                        fillColor: k.track,
                        border:
                            OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      ),
                      onChanged: (_) => setState(() => _macrosAuto = false),
                    ),
                  ),
                  if (c != _kcal) const SizedBox(width: 8),
                ],
              ],
            ),
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              final now = ClockScope.of(context).now;
              final m = _minute ?? now.hour * 60 + now.minute;
              final t = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
              );
              if (t != null) setState(() => _minute = t.hour * 60 + t.minute);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Row(
                children: [
                  const IconBubble(icon: Icons.schedule_rounded, color: KColors.protein, size: 36),
                  const SizedBox(width: 12),
                  Expanded(child: Text('When', style: context.text.titleSmall)),
                  Text(_minute == null ? 'Now' : fmtMinutes(_minute!),
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  Icon(Icons.chevron_right_rounded, color: k.inkMuted),
                ],
              ),
            ),
          ),
          // One stop for TalkBack: the switch with its name.
          MergeSemantics(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _setSaveMeal(!_saveMeal),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  children: [
                    IconBubble(
                      icon: _saveMeal ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: KColors.protein,
                      size: 36,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Save to my meals', style: context.text.titleSmall),
                          Text('Log it again in one tap',
                              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                        ],
                      ),
                    ),
                    Switch(
                      value: _saveMeal,
                      activeThumbColor: KColors.protein,
                      onChanged: _setSaveMeal,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.entry case final e?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: PhotoStrip(kind: PhotoKind.meal, refId: e.id, addLabel: 'Add photo', size: 56, color: KColors.protein),
            )
          else
            _NewMealPhoto(
              photo: _photo,
              onPick: () async {
                final picked = await pickPreparedPhoto(context, title: 'Photo of your meal');
                if (picked != null && mounted) setState(() => _photo = picked);
              },
              onClear: () => setState(() => _photo = null),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (isEdit)
                PillButton(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  color: KColors.danger,
                  onTap: _delete,
                ),
              const Spacer(),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: v.description.isEmpty ? 0.45 : 1,
                child: PillButton(
                  label: isEdit ? 'Save' : 'Log ${v.proteinG} g',
                  icon: Icons.check_rounded,
                  color: KColors.protein,
                  filled: true,
                  onTap: _save,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _bump(TextEditingController c, int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      c.text = '${((int.tryParse(c.text) ?? 0) + delta).clamp(0, 999)}';
      _proteinAuto = false;
    });
  }
}

/// Adds a photo to a meal being logged, or shows the one picked.
class _NewMealPhoto extends StatelessWidget {
  const _NewMealPhoto({required this.photo, required this.onPick, required this.onClear});

  final PreparedPhoto? photo;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final picked = photo;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: picked == null ? onPick : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          children: [
            if (picked == null)
              const IconBubble(icon: Icons.add_a_photo_rounded, color: KColors.protein, size: 36)
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(picked.thumb, width: 36, height: 36, fit: BoxFit.cover),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(picked == null ? 'Add a photo' : 'Photo added', style: context.text.titleSmall),
                  Text('Stays on this phone', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
            if (picked != null)
              IconButton(
                tooltip: 'Remove photo',
                onPressed: onClear,
                icon: Icon(Icons.close_rounded, color: k.inkMuted),
              ),
          ],
        ),
      ),
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        // 40 high, and taller when large text needs it.
        constraints: const BoxConstraints(minHeight: 40),
        decoration: BoxDecoration(
          color: selected ? KColors.protein : KColors.protein.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon ?? slotIcon(label), size: 16, color: selected ? Colors.white : KColors.protein),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: context.text.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : context.k.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Where the protein number came from, with the estimate's breakdown, and
/// with Masters around, a way to add a food the list doesn't know or to
/// save the estimated foods as one of your meals.
class _AutoHint extends StatelessWidget {
  const _AutoHint({
    required this.source,
    required this.known,
    required this.estimate,
    required this.proteinAuto,
    required this.hasText,
    required this.onUse,
    this.onAddFood,
    this.onSaveCombination,
  });

  final _Source source;
  final MealValues? known;
  final MealEstimate? estimate;
  final bool proteinAuto;
  final bool hasText;
  final VoidCallback onUse;
  final VoidCallback? onAddFood;
  final VoidCallback? onSaveCombination;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    if (!hasText) return const SizedBox.shrink();
    final (String text, bool canUse) = switch (source) {
      _Source.known => ('You logged this before: ${macroLine(known!)}', true),
      _Source.picked => ('From my meals: ${macroLine(known!)}', true),
      _Source.estimate => (
          'Estimate: ${estimate!.parts.map((p) => '${p.label} ${p.macros.protein.round()} g').join(' + ')}'
              ' ≈ ${estimate!.proteinG} g protein'
              '${estimate!.complete ? '' : ' · some foods not recognised, adjust if needed'}',
          true,
        ),
      _Source.none => ('Not in the food list. Enter the protein from the label or your best guess.', false),
    };
    final actions = [
      if (onAddFood case final add?)
        TextButton.icon(onPressed: add, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add food')),
      if (onSaveCombination case final save?)
        TextButton.icon(
          onPressed: save,
          icon: const Icon(Icons.star_outline_rounded, size: 18),
          label: const Text('Save these foods as a meal'),
        ),
    ];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Container(
        key: ValueKey(text),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
        decoration: BoxDecoration(
          color: KColors.protein.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(source == _Source.none ? Icons.info_outline_rounded : Icons.auto_awesome_rounded,
                    size: 16, color: KColors.protein),
                const SizedBox(width: 8),
                Expanded(child: Text(text, style: context.text.bodySmall?.copyWith(color: k.ink))),
                if (canUse && !proteinAuto)
                  TextButton(onPressed: onUse, child: const Text('Use')),
              ],
            ),
            if (actions.isNotEmpty) Wrap(alignment: WrapAlignment.end, spacing: 4, children: actions),
          ],
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow(this.s, {required this.onTap});

  final MealSuggestion s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Row(
            children: [
              Icon(s.isSaved ? Icons.star_rounded : Icons.history_rounded, size: 18, color: KColors.protein),
              const SizedBox(width: 10),
              Expanded(
                child: Text(s.values.description,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
              ),
              Text('${s.values.proteinG} g', style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      );
}

class _Round extends StatelessWidget {
  const _Round(this.icon, this.label, this.onTap);

  final IconData icon;

  /// What it does, such as "More protein": its tooltip and what TalkBack
  /// reads.
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(
          container: true,
          button: true,
          label: label,
          onTap: onTap,
          excludeSemantics: true,
          child: Material(
            color: context.k.track,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Padding(padding: const EdgeInsets.all(9), child: Icon(icon, size: 18, color: context.k.ink)),
            ),
          ),
        ),
      );
}
