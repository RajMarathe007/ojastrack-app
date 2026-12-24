import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../domain/food_book.dart';
import '../../domain/food_estimate.dart';
import '../interviews/interview_widgets.dart' show ChoicePill, TallPill;
import 'food_writes.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';

/// Adds a food of your own, its name starting as [name] (or every value
/// from [from], to copy a food), or edits [entry]: one of yours or a
/// built-in one. Returns the food's id once saved.
Future<String?> showFoodEditor(BuildContext context, {FoodEntry? entry, String? name, FoodDraft? from}) =>
    showGlassSheet<String>(
      context,
      tall: true,
      tint: KColors.protein,
      builder: (_) => FoodEditor(entry: entry, name: name, from: from),
    );

/// What the values are typed for: 100 g (or ml), one piece or one serving.
enum ValuesPer { hundred, piece, serving }

/// The values typed in the editor.
enum _Value { protein, carbs, fat, kcal }

/// The form for one food: its names, group, values (typed per 100 g, per
/// piece or per serving, and kept per 100), sizes, picture, and whether it
/// is hidden. A built-in food keeps its name and can go back to the app's
/// values; a food of your own can be deleted.
class FoodEditor extends StatefulWidget {
  const FoodEditor({super.key, this.entry, this.name, this.from});

  /// The food to edit; null adds one of your own.
  final FoodEntry? entry;

  /// A new food's name to start with, such as words typed in a meal.
  final String? name;

  /// A new food's values to start with.
  final FoodDraft? from;

  @override
  State<FoodEditor> createState() => _FoodEditorState();
}

class _FoodEditorState extends State<FoodEditor> {
  late final MastersController _masters = MastersScope.of(context);
  late final FoodDraft _draft =
      widget.from ?? (widget.entry != null ? FoodDraft.of(widget.entry!) : FoodDraft(name: widget.name?.trim() ?? ''));

  late final _name = TextEditingController(text: _draft.name);
  late final _aliases = TextEditingController(text: _draft.aliases);
  late final _servingG = TextEditingController(text: _size(_draft.servingG));
  late final _servingWord = TextEditingController(text: _draft.servingWord);
  late final _pieceG = TextEditingController(text: _size(_draft.pieceG));
  late final _pieceWord = TextEditingController(text: _draft.pieceWord);
  final _values = {for (final v in _Value.values) v: TextEditingController()};

  /// The values per 100 that were not typed in since they were last shown.
  late final _exact = <_Value, double?>{
    _Value.protein: _draft.protein,
    _Value.carbs: _draft.carbs,
    _Value.fat: _draft.fat,
    _Value.kcal: _draft.kcal,
  };

  /// The values typed in: these are read from what is typed.
  final _typed = <_Value>{};
  var _per = ValuesPer.hundred;
  bool _tried = false;
  bool _saving = false;

  bool get _isNew => widget.entry == null;
  bool get _isBuiltin => widget.entry?.isBuiltin ?? false;

  static String _size(double? v) => v == null ? '' : fmtNumber(v);

  static double? _num(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void dispose() {
    for (final c in [_name, _aliases, _servingG, _servingWord, _pieceG, _pieceWord, ..._values.values]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Grams (or ml) the values are typed for; null while that size is unknown.
  double? get _basis => switch (_per) {
        ValuesPer.hundred => 100,
        ValuesPer.piece => _num(_pieceG.text),
        ValuesPer.serving => _num(_servingG.text),
      };

  /// [v] per 100 g: as typed, or as it was.
  double? _per100(_Value v) {
    if (!_typed.contains(v)) return _exact[v];
    final typed = _num(_values[v]!.text);
    final g = _basis;
    if (typed == null || g == null || g <= 0) return null;
    return typed * 100 / g;
  }

  /// Shows the values not typed in for the size they are typed for.
  void _show() {
    final g = _basis;
    for (final v in _Value.values) {
      if (_typed.contains(v)) continue;
      final x = _exact[v];
      _values[v]!.text = x == null || g == null || g <= 0 ? '' : fmtNumber(x * g / 100);
    }
  }

  void _setPer(ValuesPer p) {
    if (p == _per) return;
    HapticFeedback.selectionClick();
    setState(() {
      // Values typed for a size not filled in yet can't be worked out per
      // 100, so they stay as typed, now for the new choice.
      final g = _basis;
      if (g != null && g > 0) {
        for (final v in _typed) {
          _exact[v] = _per100(v);
        }
        _typed.clear();
      }
      _per = p;
      _show();
    });
  }

  /// A size changed: values typed for it stay as typed, the others are
  /// shown for the new size.
  void _sizeChanged() => setState(_show);

  /// Everything typed, into the draft.
  FoodDraft _collect() => _draft
    ..name = _name.text
    ..aliases = _aliases.text
    ..servingG = _num(_servingG.text)
    ..servingWord = _servingWord.text
    ..pieceG = _pieceG.text.trim().isEmpty ? null : _num(_pieceG.text) ?? double.nan
    ..pieceWord = _pieceWord.text
    ..protein = _per100(_Value.protein)
    ..carbs = _per100(_Value.carbs)
    ..fat = _per100(_Value.fat)
    ..kcal = _per100(_Value.kcal);

  Map<FoodField, String> _problems() {
    final draft = _collect();
    final out = draft.problems(_masters.foodBook, id: widget.entry?.id);
    if (_per == ValuesPer.piece && draft.pieceG == null) out[FoodField.piece] = 'Add how much one piece weighs';
    // A value typed for a size that is unknown can't be read yet.
    final basis = _basis;
    if (basis == null || basis <= 0) {
      for (final v in _typed) {
        if (_values[v]!.text.trim().isNotEmpty) out.remove(FoodField.values[v.index + 1]);
      }
    }
    return out;
  }

  Future<void> _save() async {
    final problems = _problems();
    if (problems.isNotEmpty) {
      setState(() => _tried = true);
      showKSnack(context, problems.values.first, icon: Icons.edit_rounded);
      return;
    }
    if (_saving) return;
    _saving = true;
    HapticFeedback.mediumImpact();
    final nav = Navigator.of(context);
    final route = ModalRoute.of(context);
    final name = widget.entry?.name ?? _draft.name.trim();
    final String id;
    try {
      id = await _masters.saveFood(widget.entry, _draft);
    } catch (_) {
      // Nothing was saved, and Save can be tapped again.
      if (mounted) showKSnack(context, "Couldn't save the food", icon: Icons.error_outline_rounded);
      return;
    } finally {
      _saving = false;
    }
    // If the sheet was swiped away while saving, popping now would close
    // the screen under it instead.
    if (!mounted || !(route?.isCurrent ?? false)) return;
    showKSnack(context, _isNew ? 'Added $name' : 'Saved $name', icon: Icons.restaurant_rounded);
    nav.pop(id);
  }

  Future<void> _delete() async {
    final e = widget.entry!;
    await _masters.deleteOwnFood(e.id);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted ${e.name}',
      icon: Icons.delete_outline_rounded,
      onAction: () => _masters.restoreFood(e.id),
    );
    Navigator.pop(context);
  }

  Future<void> _reset() async {
    final b = widget.entry!.builtin!;
    await _masters.resetFood(b);
    if (!mounted) return;
    showKSnack(
      context,
      '${b.name} is back to how the app has it',
      icon: Icons.restart_alt_rounded,
      onAction: () => _masters.undoResetFood(b),
    );
    Navigator.pop(context);
  }

  Future<void> _pickPicture() async {
    final got = await showFoodPicturePicker(context, selected: _draft.picture, suggested: foodPicture(_name.text));
    if (got != null && mounted) setState(() => _draft.picture = got.picture);
  }

  String _perLabel(ValuesPer p) {
    final unit = _draft.liquid ? 'ml' : 'g';
    final piece = _pieceWord.text.trim(), serving = _servingWord.text.trim();
    return switch (p) {
      ValuesPer.hundred => '100 $unit',
      ValuesPer.piece => '1 ${piece.isEmpty ? 'piece' : piece}',
      ValuesPer.serving => '1 ${serving.isEmpty ? 'serving' : serving}',
    };
  }

  Widget _number(_Value v, String label, String suffix, String? error) => TextField(
        controller: _values[v],
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), LengthLimitingTextInputFormatter(7)],
        decoration: masterField(context, label: label, suffix: suffix, error: error),
        onChanged: (_) => setState(() => _typed.add(v)),
      );

  Widget _sizeField(TextEditingController c, String label, String? error) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), LengthLimitingTextInputFormatter(6)],
        decoration: masterField(context, label: label, suffix: _draft.liquid ? 'ml' : 'g', error: error),
        onChanged: (_) => _sizeChanged(),
      );

  Widget _wordField(TextEditingController c, String label, String hint) => TextField(
        controller: c,
        maxLength: foodWordMaxLength,
        textCapitalization: TextCapitalization.none,
        decoration: masterField(context, label: label, hint: hint),
        onChanged: (_) => setState(() {}),
      );

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final entry = widget.entry;
    final problems = _tried ? _problems() : const <FoodField, String>{};
    // A name already in use shows at once.
    final nameTaken = _collect().problems(_masters.foodBook, id: entry?.id)[FoodField.name];
    final nameError = problems[FoodField.name] ?? (_name.text.trim().isEmpty ? null : nameTaken);
    final picture = _draft.picture ?? foodPicture(_name.text);
    final unit = _draft.liquid ? 'ml' : 'g';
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
                  _isNew ? 'New food' : 'Edit food',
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
                      child: EmojiArt(picture, size: 56, backdrop: KColors.protein, fallback: Icons.restaurant_rounded),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _isBuiltin
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry!.name,
                                style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              MasterBadge(entry.isEdited ? 'Changed' : 'Built in', color: KColors.protein),
                            ],
                          )
                        : TextField(
                            controller: _name,
                            autofocus: _isNew && _name.text.isEmpty,
                            maxLength: foodNameMaxLength,
                            textCapitalization: TextCapitalization.sentences,
                            style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              counterText: '',
                              hintText: 'Name',
                              errorText: nameError,
                              errorMaxLines: 2,
                              hintStyle: context.text.titleLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.6)),
                            ),
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _SwitchRow(
                icon: Icons.local_drink_rounded,
                title: 'A drink',
                subtitle: 'Measured in ml',
                value: _draft.liquid,
                onChanged: (on) => setState(() => _draft.liquid = on),
              ),
              const MasterFieldLabel('Values per'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in ValuesPer.values)
                    ChoicePill(
                      label: _perLabel(p),
                      color: KColors.protein,
                      selected: _per == p,
                      onTap: () => _setPer(p),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Type them as the label gives them; they are kept per 100 $unit.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
              const SizedBox(height: 12),
              _number(_Value.protein, 'Protein', 'g', problems[FoodField.protein]),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _number(_Value.carbs, 'Carbs', 'g', problems[FoodField.carbs])),
                  const SizedBox(width: 8),
                  Expanded(child: _number(_Value.fat, 'Fat', 'g', problems[FoodField.fat])),
                ],
              ),
              const SizedBox(height: 10),
              _number(_Value.kcal, 'Calories', 'kcal', problems[FoodField.kcal]),
              const SizedBox(height: 6),
              Text(
                'Carbs, fat and calories can stay empty when you don\'t know them.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
              const MasterFieldLabel('One serving'),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _sizeField(_servingG, 'Size', problems[FoodField.serving])),
                  const SizedBox(width: 8),
                  Expanded(child: _wordField(_servingWord, 'Called', 'bowl, glass')),
                ],
              ),
              const MasterFieldLabel('One piece'),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _sizeField(_pieceG, 'Size', problems[FoodField.piece])),
                  const SizedBox(width: 8),
                  Expanded(child: _wordField(_pieceWord, 'Called', 'roti, scoop')),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Leave the piece empty for a food you don\'t count, like dal.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
              const MasterFieldLabel('Other names'),
              TextField(
                controller: _aliases,
                maxLength: foodAliasesMaxLength,
                onChanged: (_) => setState(() {}),
                decoration: masterField(
                  context,
                  hint: 'With commas between, like chapati, phulka',
                  error: problems[FoodField.aliases],
                ),
              ),
              const MasterFieldLabel('Group'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in FoodCategory.all)
                    ChoicePill(
                      label: FoodCategory.label(c),
                      color: KColors.protein,
                      selected: FoodCategory.of(_draft.category) == c,
                      onTap: () => setState(() => _draft.category = c),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _SwitchRow(
                icon: Icons.visibility_off_rounded,
                title: 'Hide it',
                subtitle: 'Left out of lists; still found in what you type or say',
                value: _draft.hidden,
                onChanged: (on) => setState(() => _draft.hidden = on),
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
              if (entry != null && entry.isYours)
                TallPill(label: 'Delete', icon: Icons.delete_outline_rounded, color: KColors.danger, onTap: _delete),
              if (entry != null && entry.isChanged)
                TallPill(label: 'Reset to built-in', icon: Icons.restart_alt_rounded, color: KColors.focus, onTap: _reset),
              TallPill(
                label: _isNew ? 'Add food' : 'Save',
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
  }
}

/// A setting that is on or off, with a line saying what it does. TalkBack
/// reads the row as one switch, with its name.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                IconBubble(icon: icon, color: KColors.protein, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: context.text.titleSmall),
                      Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                    ],
                  ),
                ),
                Switch(value: value, activeThumbColor: KColors.protein, onChanged: onChanged),
              ],
            ),
          ),
        ),
      );
}
