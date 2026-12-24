import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../domain/water_sizes.dart';
import '../interviews/interview_widgets.dart' show TallPill;
import '../train/train_widgets.dart' show ValueStepper;
import 'masters_controller.dart';
import 'masters_widgets.dart';
import 'water_size_writes.dart';

/// The icon for a water size's picture key ([WaterIcon]), or for a drink of
/// [ml] when it has none: a glass below 300 ml, a mug up to 400 (the
/// built-in Mug is 300), else a bottle, as the day list names them.
IconData waterIconOf(String? key, int ml) => switch (key) {
      WaterIcon.glass => Icons.local_drink_rounded,
      WaterIcon.cup => Icons.local_cafe_rounded,
      WaterIcon.mug => Icons.coffee_rounded,
      WaterIcon.tea => Icons.emoji_food_beverage_rounded,
      WaterIcon.bottle => Icons.water_drop_rounded,
      _ => ml < 300
          ? Icons.local_drink_rounded
          : ml <= 400
              ? Icons.coffee_rounded
              : Icons.water_drop_rounded,
    };

/// The icon of the water size [e].
IconData waterSizeIcon(WaterSizeEntry e) => waterIconOf(e.icon, e.ml);

/// Adds a water size of your own, its name starting as [name] (or every
/// value from [from], to copy one), or edits [entry]: one of yours or a
/// built-in one. Returns the size's id once saved.
Future<String?> showWaterSizeEditor(
  BuildContext context, {
  WaterSizeEntry? entry,
  String? name,
  WaterSizeForm? from,
}) =>
    showGlassSheet<String>(
      context,
      tall: true,
      tint: KColors.water,
      builder: (_) => WaterSizeEditor(entry: entry, name: name, from: from),
    );

/// The form for one water size: its name, amount, picture, the words you
/// might say for it, and whether one-tap water adds it.
class WaterSizeEditor extends StatefulWidget {
  const WaterSizeEditor({super.key, this.entry, this.name, this.from});

  /// The size to edit; null adds one of your own.
  final WaterSizeEntry? entry;

  /// A new size's name to start with.
  final String? name;

  /// A new size's values to start with.
  final WaterSizeForm? from;

  @override
  State<WaterSizeEditor> createState() => _WaterSizeEditorState();
}

class _WaterSizeEditorState extends State<WaterSizeEditor> {
  late final MastersController _masters = MastersScope.of(context);
  late final WaterSizeForm _form = widget.from ??
      (widget.entry != null ? WaterSizeForm.of(widget.entry!) : WaterSizeForm(name: widget.name?.trim() ?? ''));
  late final _name = TextEditingController(text: _form.name);
  late final _words = TextEditingController(text: _form.words);
  late bool _oneTap = widget.entry != null && _masters.waterSizes.oneTap.id == widget.entry!.id;
  bool _tried = false;
  bool _saving = false;

  bool get _isNew => widget.entry == null;

  @override
  void dispose() {
    _name.dispose();
    _words.dispose();
    super.dispose();
  }

  WaterSizeForm _collect() => _form
    ..name = _name.text
    ..words = _words.text;

  Map<WaterSizeField, String> _problems() => _collect().problems(_masters.waterSizes, id: widget.entry?.id);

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
    final wasOneTap = widget.entry != null && _masters.waterSizes.oneTap.id == widget.entry!.id;
    final String id;
    try {
      if (_oneTap && !wasOneTap) {
        id = await _masters.saveWaterSizeForOneTap(widget.entry, _form);
      } else {
        id = await _masters.saveWaterSize(widget.entry, _form);
        // Back to the built-in glass.
        if (!_oneTap && wasOneTap) await _masters.useForOneTap(null);
      }
    } catch (_) {
      // Save can be tapped again.
      if (mounted) showKSnack(context, "Couldn't save the size", icon: Icons.error_outline_rounded);
      return;
    } finally {
      _saving = false;
    }
    if (!mounted || !(route?.isCurrent ?? false)) return;
    showKSnack(context, '${_isNew ? 'Added' : 'Saved'} ${_form.name.trim()}', icon: Icons.water_drop_rounded);
    nav.pop(id);
  }

  Future<void> _delete() async {
    final e = widget.entry!;
    await _masters.deleteWaterPreset(e.id);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted ${e.name}',
      icon: Icons.delete_outline_rounded,
      onAction: () => _masters.restoreWaterPreset(e.id),
    );
    Navigator.pop(context);
  }

  Future<void> _reset() async {
    final e = widget.entry!;
    await _masters.resetWaterSize(e);
    if (!mounted) return;
    showKSnack(
      context,
      '${e.builtin!.name} is back to how the app has it',
      icon: Icons.restart_alt_rounded,
      onAction: () => _masters.undoResetWaterSize(e),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final entry = widget.entry;
    final problems = _tried ? _problems() : const <WaterSizeField, String>{};
    final taken = _collect().problems(_masters.waterSizes, id: entry?.id)[WaterSizeField.name];
    final nameError = problems[WaterSizeField.name] ?? (_name.text.trim().isEmpty ? null : taken);
    final glassIsDefault = _masters.waterSizes.oneTap.builtin?.name == oneTapBuiltin && entry?.builtin?.name == oneTapBuiltin;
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
                  _isNew ? 'New water size' : 'Edit water size',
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
                  IconBubble(icon: waterIconOf(_form.icon, _form.ml), color: KColors.water, size: 56),
                  const SizedBox(width: 14),
                  Expanded(
                    child: TextField(
                      controller: _name,
                      autofocus: _isNew && _name.text.isEmpty,
                      maxLength: waterSizeNameMaxLength,
                      textCapitalization: TextCapitalization.sentences,
                      style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        counterText: '',
                        hintText: 'Name, like Steel bottle',
                        errorText: nameError,
                        errorMaxLines: 2,
                        hintStyle: context.text.titleLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.6)),
                      ),
                    ),
                  ),
                ],
              ),
              const MasterFieldLabel('Amount'),
              ValueStepper(
                label: 'Amount',
                value: _form.ml.toDouble(),
                step: _form.ml >= 1000 ? 100 : 50,
                min: waterSizeMinMl.toDouble(),
                max: waterSizeMaxMl.toDouble(),
                unit: 'ml',
                format: (v) => fmtInt(v.round()),
                color: KColors.water,
                onChanged: (v) => setState(() => _form.ml = v.round()),
              ),
              MasterQuickPicks(
                values: const [150, 250, 330, 500, 750, 1000],
                value: _form.ml,
                label: fmtMl,
                color: KColors.water,
                onPick: (v) => setState(() => _form.ml = v),
              ),
              if (problems[WaterSizeField.ml] case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(error, style: context.text.bodySmall?.copyWith(color: KColors.danger)),
                ),
              const MasterFieldLabel('Picture'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _IconPick(
                    icon: waterIconOf(null, _form.ml),
                    label: 'By its amount',
                    selected: WaterIcon.of(_form.icon) == null,
                    onTap: () => setState(() => _form.icon = null),
                  ),
                  for (final key in WaterIcon.all)
                    _IconPick(
                      icon: waterIconOf(key, _form.ml),
                      label: key,
                      selected: _form.icon == key,
                      onTap: () => setState(() => _form.icon = key),
                    ),
                ],
              ),
              const MasterFieldLabel('Words you might say'),
              TextField(
                controller: _words,
                maxLength: waterSizeWordsMaxLength,
                minLines: 1,
                maxLines: 3,
                onChanged: (_) {
                  if (_tried) setState(() {});
                },
                decoration: masterField(context, hint: 'flask, my bottle', error: problems[WaterSizeField.words]),
              ),
              const SizedBox(height: 6),
              Text(
                'Saying "drank my ${_name.text.trim().isEmpty ? 'flask' : _name.text.trim().toLowerCase()}" logs '
                '${fmtMl(_form.ml)}.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _oneTap,
                activeThumbColor: KColors.water,
                onChanged: glassIsDefault && _oneTap ? null : (v) => setState(() => _oneTap = v),
                title: const Text('One tap'),
                subtitle: Text(
                  glassIsDefault && _oneTap
                      ? 'The one-tap size until you pick another'
                      : 'The widget and water alerts show "+${fmtMl(_form.ml)}" for it, and saying "drank water" '
                          'adds it',
                ),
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
                label: _isNew ? 'Add size' : 'Save',
                icon: Icons.check_rounded,
                color: KColors.water,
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

/// One picture to pick for a water size.
class _IconPick extends StatelessWidget {
  const _IconPick({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: selected ? KColors.water.withValues(alpha: 0.25) : context.k.track,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? KColors.water : Colors.transparent, width: 2),
            ),
            child: Icon(icon, size: 22, color: selected ? KColors.water : context.k.inkMuted),
          ),
        ),
      );
}
