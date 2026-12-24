import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/emoji_catalog.dart';
import '../../core/art/pictures.dart';
import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../domain/activity_types.dart';
import '../interviews/interview_widgets.dart' show ChoicePill, TallPill;
import '../today/data/today_models.dart';
import '../train/train_widgets.dart' show ValueStepper;
import 'activity_type_writes.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';

/// Adds an activity type of your own, its name starting as [name] (or every
/// value from [from], to copy one), or edits [entry]: one of yours or a
/// built-in one. Returns the type's id once saved.
Future<String?> showActivityTypeEditor(
  BuildContext context, {
  ActivityTypeEntry? entry,
  String? name,
  ActivityTypeForm? from,
}) =>
    showGlassSheet<String>(
      context,
      tall: true,
      tint: (from?.category ?? entry?.category ?? KCategory.routine).color,
      builder: (_) => ActivityTypeEditor(entry: entry, name: name, from: from),
    );

/// The alert choices a type can start an activity with.
const _alerts = <(String, int?)>[
  ('Usual', null),
  ('At start', 0),
  ('10 min', 10),
  ('15 min', 15),
  ('30 min', 30),
  ('1 hour', 60),
  ('Off', -1),
];

/// What a type's alert means, in a few words.
String activityTypeAlertLabel(int? alert) => switch (alert) {
      null => 'usual alert',
      -1 => 'no alert',
      0 => 'alert at start',
      final m => 'alert ${m < 60 ? '$m min' : fmtMins(m)} before',
    };

/// The form for one activity type: its name, category, icon, picture, how
/// long it usually takes, its alert, a note and the words that pick it as
/// you type a title. Picking a type copies these into a new activity;
/// changing them later never changes activities you already have.
class ActivityTypeEditor extends StatefulWidget {
  const ActivityTypeEditor({super.key, this.entry, this.name, this.from});

  /// The type to edit; null adds one of your own.
  final ActivityTypeEntry? entry;

  /// A new type's name to start with, such as words typed in a search.
  final String? name;

  /// A new type's values to start with.
  final ActivityTypeForm? from;

  @override
  State<ActivityTypeEditor> createState() => _ActivityTypeEditorState();
}

class _ActivityTypeEditorState extends State<ActivityTypeEditor> {
  late final MastersController _masters = MastersScope.of(context);
  late final ActivityTypeForm _form = widget.from ??
      (widget.entry != null
          ? ActivityTypeForm.of(widget.entry!)
          : ActivityTypeForm(name: widget.name?.trim() ?? '', icon: 'alarm', minutes: 15));

  late final _name = TextEditingController(text: _form.name);
  late final _note = TextEditingController(text: _form.note);
  late final _words = TextEditingController(text: _form.words);
  bool _tried = false;
  bool _saving = false;

  bool get _isNew => widget.entry == null;

  @override
  void dispose() {
    for (final c in [_name, _note, _words]) {
      c.dispose();
    }
    super.dispose();
  }

  ActivityTypeForm _collect() => _form
    ..name = _name.text
    ..note = _note.text
    ..words = _words.text;

  Map<ActivityTypeField, String> _problems() =>
      _collect().problems(_masters.activityTypeBook, id: widget.entry?.id);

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
    final String id;
    try {
      id = await _masters.saveActivityType(widget.entry, _form);
    } catch (_) {
      // Nothing was saved, and Save can be tapped again.
      if (mounted) showKSnack(context, "Couldn't save the activity type", icon: Icons.error_outline_rounded);
      return;
    } finally {
      _saving = false;
    }
    // If the sheet was swiped away while saving, popping now would close
    // the screen under it instead.
    if (!mounted || !(route?.isCurrent ?? false)) return;
    showKSnack(context, '${_isNew ? 'Added' : 'Saved'} ${_form.name.trim()}', icon: Icons.category_rounded);
    nav.pop(id);
  }

  Future<void> _delete() async {
    final e = widget.entry!;
    await _masters.deleteActivityType(e.id);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted ${e.name}. Activities made from it stay as they are.',
      icon: Icons.delete_outline_rounded,
      onAction: () => _masters.restoreActivityType(e.id),
    );
    Navigator.pop(context);
  }

  Future<void> _reset() async {
    final e = widget.entry!;
    await _masters.resetActivityType(e);
    if (!mounted) return;
    showKSnack(
      context,
      '${e.builtin!.name} is back to how the app has it',
      icon: Icons.restart_alt_rounded,
      onAction: () => _masters.undoResetActivityType(e),
    );
    Navigator.pop(context);
  }

  Future<void> _pickPicture() async {
    final got = await showPicturePicker(
      context,
      selected: _form.picture,
      suggested: activityPicture(_name.text, _form.category, iconKey: _form.icon.isEmpty ? null : _form.icon),
      groups: const [EmojiGroup.day, EmojiGroup.move, EmojiGroup.learn, EmojiGroup.food],
      color: _form.category.color,
      fallback: _form.category.icon,
    );
    if (got != null && mounted) setState(() => _form.picture = got.picture);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final entry = widget.entry;
    final color = _form.category.color;
    final problems = _tried ? _problems() : const <ActivityTypeField, String>{};
    // A name already in use shows at once.
    final taken = _collect().problems(_masters.activityTypeBook, id: entry?.id)[ActivityTypeField.name];
    final nameError = problems[ActivityTypeField.name] ?? (_name.text.trim().isEmpty ? null : taken);
    final iconKey = _form.icon.isEmpty ? null : _form.icon;
    final picture = _form.picture ?? activityPicture(_name.text, _form.category, iconKey: iconKey);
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
                  _isNew ? 'New activity type' : 'Edit activity type',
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
                    label: 'Change picture',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: _pickPicture,
                      child: EmojiArt(
                        picture,
                        size: 56,
                        backdrop: color,
                        fallback: activityIcons[iconKey] ?? _form.category.icon,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: TextField(
                      controller: _name,
                      autofocus: _isNew && _name.text.isEmpty,
                      maxLength: activityTypeNameMaxLength,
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
              if (entry != null && entry.isBuiltin)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Comes with the app as ${entry.builtin!.name}. Your changes stay until you reset it.',
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                  ),
                ),
              const MasterFieldLabel('Category'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in KCategory.values)
                    ChoicePill(
                      label: c.label,
                      icon: c.icon,
                      color: c.color,
                      selected: c == _form.category,
                      onTap: () => setState(() => _form.category = c),
                    ),
                ],
              ),
              const MasterFieldLabel('Icon'),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _IconChoice(
                      icon: _form.category.icon,
                      label: 'The category icon',
                      color: color,
                      selected: _form.icon.isEmpty,
                      onTap: () => setState(() => _form.icon = ''),
                    ),
                    for (final e in activityIcons.entries)
                      _IconChoice(
                        icon: e.value,
                        label: activityIconName(e.key),
                        color: color,
                        selected: e.key == _form.icon,
                        onTap: () => setState(() => _form.icon = e.key),
                      ),
                  ],
                ),
              ),
              const MasterFieldLabel('Picture'),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _form.picture == null ? 'The one its name suggests' : 'Your choice',
                      style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TallPill(label: 'Change', icon: Icons.image_rounded, color: color, onTap: _pickPicture),
                ],
              ),
              const MasterFieldLabel('Usually takes'),
              ValueStepper(
                label: 'Minutes',
                value: _form.minutes.toDouble(),
                step: 5,
                min: activityTypeMinMinutes.toDouble(),
                max: activityTypeMaxMinutes.toDouble(),
                format: (v) => fmtMins(v.round()),
                typeUnit: 'min',
                color: color,
                onChanged: (v) => setState(() => _form.minutes = v.round()),
              ),
              MasterQuickPicks(
                values: const [15, 30, 45, 60, 90],
                value: _form.minutes,
                label: fmtMins,
                color: color,
                onPick: (v) => setState(() => _form.minutes = v),
              ),
              const MasterFieldLabel('Alert'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, v) in _alerts)
                    ChoicePill(
                      label: label,
                      icon: v == -1 ? Icons.notifications_off_rounded : null,
                      color: color,
                      selected: _form.alertBefore == v,
                      onTap: () => setState(() => _form.alertBefore = v),
                    ),
                ],
              ),
              const MasterFieldLabel('Note'),
              TextField(
                controller: _note,
                maxLength: activityTypeNoteMaxLength,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: masterField(context, hint: 'Starts every activity of this type, like "Shoes by the door"'),
              ),
              const MasterFieldLabel('Words that pick it'),
              TextField(
                controller: _words,
                maxLength: activityTypeWordsMaxLength,
                minLines: 1,
                maxLines: 3,
                onChanged: (_) {
                  if (_tried) setState(() {});
                },
                decoration: masterField(
                  context,
                  hint: 'run, jog, 5k',
                  error: problems[ActivityTypeField.words],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Typing a title with one of these words, or the name, fills in the rest. '
                'Changing a type never changes activities you already have.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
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
                label: _isNew ? 'Add type' : 'Save',
                icon: Icons.check_rounded,
                color: color,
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

/// One icon to pick, in the editor's row of icons.
class _IconChoice extends StatelessWidget {
  const _IconChoice({
    required this.icon,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Semantics(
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
              decoration: BoxDecoration(
                color: selected ? color.withValues(alpha: 0.25) : context.k.track,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: selected ? color : Colors.transparent, width: 2),
              ),
              child: Icon(icon, size: 22, color: selected ? color : context.k.inkMuted),
            ),
          ),
        ),
      );
}
