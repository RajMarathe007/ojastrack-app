import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/routines.dart';
import '../../domain/schedule_types.dart';
import '../interviews/interview_widgets.dart' show ChoicePill, GlassIconButton, InterviewLabel, TallPill;
import '../plan/activity_editor.dart' show DayToggles;
import '../prep/track_screen.dart' show prepRoute;
import '../today/data/today_models.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';
import 'routine_sheets.dart';
import 'routine_writes.dart';

/// The days a routine can usually be for; any other mask is "Custom".
const _dayPresets = [
  ('Every day', DayMask.everyDay),
  ('Weekdays', DayMask.weekdays),
  ('Weekends', DayMask.weekends),
];

/// Adds a routine or edits one: its name, icon, the days it is usually
/// for, and its items on a timeline. Opened for [routine] to edit it, or
/// with [from] to save something new, such as a day of your plan.
class RoutineEditorScreen extends StatefulWidget {
  const RoutineEditorScreen({super.key, this.routineId, this.from});

  /// The routine to edit; null adds one.
  final String? routineId;

  /// A new routine's name, days and items to start with.
  final RoutineForm? from;

  static Route<void> route({String? routineId, RoutineForm? from}) =>
      prepRoute(RoutineEditorScreen(routineId: routineId, from: from));

  @override
  State<RoutineEditorScreen> createState() => _RoutineEditorScreenState();
}

class _RoutineEditorScreenState extends State<RoutineEditorScreen> {
  late final MastersController _masters = MastersScope.of(context);
  late final RoutineForm _form = _start();
  late final _name = TextEditingController(text: _form.name);
  late bool _custom = _form.days != null && !_dayPresets.any((p) => p.$2 == _form.days);
  bool _tried = false;
  bool _saving = false;

  bool get _isNew => widget.routineId == null;

  RoutineForm _start() {
    final row = _masters.routineById(widget.routineId);
    if (row != null) return _masters.routineForm(row);
    final from = widget.from;
    return RoutineForm(name: from?.name ?? '', icon: from?.icon, days: from?.days, items: sortedItems(from?.items ?? []));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _editItem(int? index) async {
    final items = _form.items;
    final item = index == null ? null : items[index];
    final last = items.isEmpty ? null : items.last;
    final got = await showRoutineItemSheet(
      context,
      item: item,
      startMin: last == null ? 7 * 60 : (last.endMin + 15) % 1440 ~/ 5 * 5,
    );
    if (got == null || !mounted) return;
    setState(() {
      if (index != null) items.removeAt(index);
      if (got.item case final i?) items.add(i);
      _form.items = sortedItems(items);
    });
  }

  void _remove(int index) {
    final removed = _form.items[index];
    setState(() => _form.items = [..._form.items]..removeAt(index));
    showKSnack(
      context,
      'Removed ${removed.title}',
      icon: Icons.delete_outline_rounded,
      onAction: () {
        if (mounted) setState(() => _form.items = sortedItems([..._form.items, removed]));
      },
    );
  }

  Future<void> _save() async {
    _form.name = _name.text;
    final problem = _form.problem;
    if (problem != null) {
      setState(() => _tried = true);
      showKSnack(context, problem, icon: Icons.edit_rounded);
      return;
    }
    if (_saving) return;
    _saving = true;
    HapticFeedback.mediumImpact();
    final nav = Navigator.of(context);
    final route = ModalRoute.of(context);
    await _masters.saveRoutineForm(widget.routineId, _form);
    if (!mounted || !(route?.isCurrent ?? false)) return;
    showKSnack(context, '${_isNew ? 'Saved' : 'Updated'} ${_form.name.trim()}', icon: Icons.view_day_rounded);
    nav.pop();
  }

  Future<void> _delete() async {
    final id = widget.routineId!;
    final name = _form.name.trim();
    final nav = Navigator.of(context);
    final at = await _masters.deleteRoutine(id);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted $name. Activities you added from it stay in your plan.',
      icon: Icons.delete_outline_rounded,
      onAction: () => _masters.restoreRoutine(id, at),
    );
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    final nameError = _tried && _name.text.trim().isEmpty ? 'Give it a name' : null;
    final items = _form.items;
    final children = <Widget>[
      Row(
        children: [
          GlassIconButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.maybePop(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _isNew ? 'New routine' : 'Edit routine',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: _isNew && _name.text.isEmpty,
              maxLength: routineNameMaxLength,
              textCapitalization: TextCapitalization.sentences,
              style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
              onChanged: (_) {
                if (_tried) setState(() {});
              },
              decoration: InputDecoration(
                border: InputBorder.none,
                counterText: '',
                hintText: 'Name, like Office day',
                errorText: nameError,
                hintStyle: context.text.titleLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.6)),
              ),
            ),
            const MasterFieldLabel('Icon'),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _IconPick(
                    icon: Icons.view_day_rounded,
                    label: 'No icon',
                    selected: _form.icon == null,
                    onTap: () => setState(() => _form.icon = null),
                  ),
                  for (final e in activityIcons.entries)
                    _IconPick(
                      icon: e.value,
                      label: e.key,
                      selected: _form.icon == e.key,
                      onTap: () => setState(() => _form.icon = e.key),
                    ),
                ],
              ),
            ),
            const MasterFieldLabel('Usually for'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, mask) in _dayPresets)
                  ChoicePill(
                    label: label,
                    color: KColors.routine,
                    selected: !_custom && (_form.days ?? DayMask.everyDay) == mask,
                    onTap: () => setState(() {
                      _custom = false;
                      _form.days = mask == DayMask.everyDay ? null : mask;
                    }),
                  ),
                ChoicePill(
                  label: 'Custom',
                  color: KColors.routine,
                  selected: _custom,
                  onTap: () => setState(() {
                    _custom = true;
                    _form.days ??= DayMask.everyDay;
                  }),
                ),
              ],
            ),
            if (_custom) ...[
              const SizedBox(height: 12),
              DayToggles(
                mask: _form.days ?? DayMask.everyDay,
                color: KColors.routine,
                onChanged: (m) => setState(() => _form.days = m == 0 ? null : m),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Applying it starts with these days; you can pick others then.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      InterviewLabel(items.isEmpty ? 'Items' : 'Items · ${routineSummary(items)}'),
      GlassCard(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  _tried ? 'Add at least one item.' : 'No items yet. Add what happens, and when.',
                  style: context.text.bodyMedium?.copyWith(color: _tried ? KColors.danger : k.inkMuted),
                ),
              ),
            for (final (i, item) in items.indexed)
              MasterSwipe(
                key: ValueKey('item-$i-${item.title}-${item.startMin}'),
                id: '$i-${item.title}-${item.startMin}',
                onDelete: () => _remove(i),
                child: _ItemRow(item: item, onTap: () => _editItem(i)),
              ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TallPill(label: 'Add item', icon: Icons.add_rounded, color: KColors.routine, onTap: () => _editItem(null)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: [
          if (!_isNew)
            TallPill(label: 'Delete', icon: Icons.delete_outline_rounded, color: KColors.danger, onTap: _delete),
          if (!_isNew && items.isNotEmpty)
            TallPill(
              label: 'Apply',
              icon: Icons.playlist_add_rounded,
              color: KColors.routine,
              onTap: () => showRoutineApplySheet(
                context,
                name: _name.text.trim().isEmpty ? 'this routine' : _name.text.trim(),
                items: items,
                days: _form.days,
              ),
            ),
          TallPill(label: 'Save', icon: Icons.check_rounded, color: KColors.routine, filled: true, onTap: _save),
        ],
      ),
    ];
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
          children: children,
        ),
      ),
    );
  }
}

/// One item on the routine's timeline: its time, icon, title and length.
class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.onTap});

  final RoutineItemDraft item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final color = item.category.color;
    final details = [
      '${fmtMinutes(item.startMin)} – ${fmtMinutes(item.endMin % 1440)}',
      fmtMins(item.minutes),
      ?item.note,
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            IconBubble(icon: activityIcons[item.icon] ?? item.category.icon, color: color, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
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
    );
  }
}

class _IconPick extends StatelessWidget {
  const _IconPick({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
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
                color: selected ? KColors.routine.withValues(alpha: 0.25) : context.k.track,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: selected ? KColors.routine : Colors.transparent, width: 2),
              ),
              child: Icon(icon, size: 22, color: selected ? KColors.routine : context.k.inkMuted),
            ),
          ),
        ),
      );
}
