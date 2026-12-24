import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../domain/activity_types.dart';
import '../../domain/routines.dart';
import '../../domain/schedule.dart' show guessActivity;
import '../../domain/schedule_types.dart';
import '../interviews/interview_widgets.dart' show ChoicePill, TallPill;
import '../plan/activity_editor.dart' show DayToggles;
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';
import '../train/train_widgets.dart' show ValueStepper;
import 'activity_type_editor.dart' show activityTypeAlertLabel;
import 'masters_controller.dart';
import 'masters_widgets.dart';
import 'routine_writes.dart';

/// "8 items · Weekdays · 6:30 AM – 9:00 PM".
String routineSummary(List<RoutineItemDraft> items, {int? days}) {
  final sorted = sortedItems(items);
  return [
    sorted.length == 1 ? '1 item' : '${sorted.length} items',
    if (days != null) DayMask.describe(days),
    if (sorted.isNotEmpty) '${fmtMinutes(sorted.first.startMin)} – ${fmtMinutes(sorted.last.endMin % 1440)}',
  ].join(' · ');
}

/// The weekday after today (or today) that is [weekday], for a plan to copy.
DateTime nextWeekday(DateTime today, int weekday) => dayOf(today).add(Duration(days: (weekday - today.weekday) % 7));

/// Asks which day of the week to copy, showing how many items each has;
/// days with none can't be picked. Null when closed without a choice.
Future<int?> pickWeekday(
  BuildContext context, {
  required String title,
  required String body,
  required int Function(int weekday) count,
}) =>
    showGlassSheet<int>(
      context,
      tint: KColors.routine,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(body, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var d = 1; d <= 7; d++)
                  if (count(d) case final n)
                    Opacity(
                      opacity: n == 0 ? 0.45 : 1,
                      child: TallPill(
                        label: '${DayMask.longNames[d - 1]} · $n',
                        color: KColors.routine,
                        onTap: () {
                          if (n == 0) return;
                          HapticFeedback.selectionClick();
                          Navigator.pop(context, d);
                        },
                      ),
                    ),
              ],
            ),
          ],
        ),
      ),
    );

// ---- Applying a routine ----

/// Adds [items] (a routine called [name]) to your plan: on the days you
/// choose, starting with [days], or once on a date. Shows what is already
/// there and what would clash before anything is added.
Future<void> showRoutineApplySheet(
  BuildContext context, {
  required String name,
  required List<RoutineItemDraft> items,
  int? days,
}) =>
    showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.routine,
      builder: (_) => RoutineApplySheet(name: name, items: items, days: days),
    );

/// Day choices for applying a routine; any other mask is "Custom".
const _dayPresets = [
  ('Every day', DayMask.everyDay),
  ('Weekdays', DayMask.weekdays),
  ('Weekends', DayMask.weekends),
];

class RoutineApplySheet extends StatefulWidget {
  const RoutineApplySheet({super.key, required this.name, required this.items, this.days});

  final String name;
  final List<RoutineItemDraft> items;

  /// The days it is usually for; null for every day.
  final int? days;

  @override
  State<RoutineApplySheet> createState() => _RoutineApplySheetState();
}

class _RoutineApplySheetState extends State<RoutineApplySheet> {
  late final OjasClock _clock = ClockScope.of(context);
  late int _mask = widget.days == null || widget.days == 0 ? DayMask.everyDay : widget.days!;
  bool _custom = false;
  bool _once = false;
  late DateTime _day = dayOf(_clock.now);
  bool _leaveOut = false;

  /// On today's date alone, items whose time has passed would show as
  /// missed at once, so they are left out unless you keep them.
  bool _leavePassed = true;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    _custom = !_dayPresets.any((p) => p.$2 == _mask);
    // Which items' time today has passed changes as the minutes go by.
    _clock.minutes.addListener(_onMinute);
  }

  @override
  void dispose() {
    _clock.minutes.removeListener(_onMinute);
    super.dispose();
  }

  void _onMinute() => setState(() {});

  RoutineTarget get _target => _once ? RoutineTarget.once(dateKey(_day)) : RoutineTarget.days(_mask);

  Future<void> _apply(RoutineApplyPlan plan) async {
    final leavePassed = _once && _leavePassed;
    final count = plan.activities(leaveOutClashes: _leaveOut, leaveOutPassed: leavePassed).length;
    if (count == 0 || _adding) return;
    _adding = true;
    HapticFeedback.mediumImpact();
    final today = TodayScope.of(context);
    final nav = Navigator.of(context);
    final route = ModalRoute.of(context);
    final List<String> ids;
    try {
      ids = await applyRoutinePlan(today, plan, leaveOutClashes: _leaveOut, leaveOutPassed: leavePassed);
    } catch (_) {
      // They go in one write, so nothing was added, and Add can be tapped
      // again.
      _adding = false;
      if (mounted) showKSnack(context, "Couldn't add the routine", icon: Icons.error_outline_rounded);
      return;
    }
    if (!mounted || !(route?.isCurrent ?? false)) return;
    final where = _once ? 'on ${fmtShortDate(_day)}' : DayMask.phrase(_mask);
    showKSnack(
      context,
      ids.length == 1 ? 'Added 1 activity, $where' : 'Added ${ids.length} activities, $where',
      icon: Icons.event_available_rounded,
      // Takes back exactly what this added, and nothing else.
      onAction: () => today.deleteActivities(ids),
    );
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final ctrl = TodayScope.of(context);
    final now = _clock.now;
    final today = dayOf(now);
    final plan = planRoutineApply(
      widget.items,
      ctrl.activities,
      _target,
      today: dateKey(today),
      nowMin: now.hour * 60 + now.minute,
    );
    final clashing = plan.clashing;
    // Today's items whose time has passed: on days, the ones added start
    // next time; on today's date alone, they can be left out.
    final passed = _once
        ? plan.passed
        : [for (final a in plan.chosen(leaveOutClashes: _leaveOut)) if (a.passedToday) a];
    final count = plan.activities(leaveOutClashes: _leaveOut, leaveOutPassed: _once && _leavePassed).length;
    final tomorrow = today.add(const Duration(days: 1));
    final otherDay = _day != today && _day != tomorrow;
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
                  'Add to your plan',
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
              // The routine's name scrolls with the rest, so a long one is
              // never cut short.
              Text(widget.name, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                'Adds activities to your plan; nothing you already have changes.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
              const MasterFieldLabel('On'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, mask) in _dayPresets)
                    ChoicePill(
                      label: label,
                      color: KColors.routine,
                      selected: !_once && !_custom && _mask == mask,
                      onTap: () => setState(() {
                        _once = false;
                        _custom = false;
                        _mask = mask;
                      }),
                    ),
                  ChoicePill(
                    label: 'Custom',
                    color: KColors.routine,
                    selected: !_once && _custom,
                    onTap: () => setState(() {
                      _once = false;
                      _custom = true;
                    }),
                  ),
                  ChoicePill(
                    label: 'One date',
                    icon: Icons.event_rounded,
                    color: KColors.routine,
                    selected: _once,
                    onTap: () => setState(() => _once = true),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_once)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoicePill(
                      label: 'Today',
                      color: KColors.routine,
                      selected: _day == today,
                      onTap: () => setState(() => _day = today),
                    ),
                    ChoicePill(
                      label: 'Tomorrow',
                      color: KColors.routine,
                      selected: _day == tomorrow,
                      onTap: () => setState(() => _day = tomorrow),
                    ),
                    ChoicePill(
                      label: otherDay ? fmtShortDate(_day) : 'Pick a date',
                      icon: Icons.event_rounded,
                      color: KColors.routine,
                      selected: otherDay,
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _day.isBefore(today) ? today : _day,
                          firstDate: today,
                          lastDate: today.add(const Duration(days: 365)),
                        );
                        if (picked != null && mounted) setState(() => _day = dayOf(picked));
                      },
                    ),
                  ],
                )
              else if (_custom)
                DayToggles(mask: _mask, color: KColors.routine, onChanged: (m) => setState(() => _mask = m)),
              const SizedBox(height: 14),
              _Preview(plan: plan, passed: passed, once: _once),
              if (_once && passed.isNotEmpty) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ChoicePill(
                    label: passed.length == 1
                        ? 'Leave out the earlier one'
                        : 'Leave out the ${passed.length} earlier ones',
                    icon: Icons.filter_alt_rounded,
                    color: KColors.routine,
                    selected: _leavePassed,
                    onTap: () => setState(() => _leavePassed = !_leavePassed),
                  ),
                ),
              ],
              if (clashing.isNotEmpty) ...[
                const SizedBox(height: 12),
                _Clashes(adds: clashing),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ChoicePill(
                    label: clashing.length == 1 ? 'Leave out the one that overlaps' : 'Leave out the ${clashing.length} that overlap',
                    icon: Icons.filter_alt_rounded,
                    color: KColors.danger,
                    selected: _leaveOut,
                    onTap: () => setState(() => _leaveOut = !_leaveOut),
                  ),
                ),
              ],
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
              Opacity(
                opacity: count == 0 ? 0.45 : 1,
                child: TallPill(
                  label: count == 0
                      ? 'Nothing to add'
                      : count == 1
                          ? 'Add 1 activity'
                          : 'Add $count activities',
                  icon: Icons.playlist_add_rounded,
                  color: KColors.routine,
                  filled: true,
                  onTap: () => _apply(plan),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What applying would add, and what it leaves out.
class _Preview extends StatelessWidget {
  const _Preview({required this.plan, required this.passed, required this.once});

  final RoutineApplyPlan plan;

  /// The adds whose time today has passed, and whether they go on one date.
  final List<RoutineAdd> passed;
  final bool once;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    String names(List<RoutineItemDraft> items) {
      final shown = [for (final i in items.take(4)) i.title];
      return items.length > 4 ? '${shown.join(', ')} and ${items.length - 4} more' : shown.join(', ');
    }

    final earlier = names([for (final a in passed) a.item]);

    return GlassCard(
      radius: 18,
      blur: 0,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            plan.adds.isEmpty
                ? 'Your plan already has all of it'
                : plan.adds.length == 1
                    ? '1 new activity'
                    : '${plan.adds.length} new activities',
            style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          for (final a in plan.adds.take(8))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(activityIcons[a.item.icon] ?? a.item.category.icon, size: 18, color: a.item.category.color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      [
                        a.item.title,
                        fmtMinutes(a.item.startMin),
                        if (a.activity.repeat.value == RepeatKind.days) DayMask.describe(a.activity.daysMask.value),
                      ].join(' · '),
                      style: context.text.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          if (plan.adds.length > 8)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('and ${plan.adds.length - 8} more', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            ),
          if (passed.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                switch ((once, passed.length)) {
                  (true, 1) => '1 is earlier today and would show as missed: $earlier.',
                  (true, final n) => '$n are earlier today and would show as missed: $earlier.',
                  (false, 1) => '1 starts next time, as its time today has passed.',
                  (false, final n) => '$n start next time, as their time today has passed.',
                },
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
            ),
          if (plan.existing.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Already in your plan: ${names(plan.existing)}',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
            ),
          if (plan.offDays.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Not on these days: ${names(plan.offDays)}',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
            ),
        ],
      ),
    );
  }
}

/// The new activities that overlap your plan, with what they overlap.
class _Clashes extends StatelessWidget {
  const _Clashes({required this.adds});

  final List<RoutineAdd> adds;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    String line(RoutineAdd a) {
      final (other, days) = a.clashes.first;
      final when = '${fmtMinutes(other.startMin)}–${fmtMinutes((other.startMin + other.durationMin) % 1440)}';
      final on = days.isEmpty || days.length == 7
          ? ''
          : ' on ${DayMask.describe(days.fold(0, (m, d) => m | DayMask.bit(d))).replaceFirst('Only ', '')}';
      final more = a.clashes.length > 1 ? ' and ${a.clashes.length - 1} more' : '';
      return '${a.item.title} overlaps ${other.title} · $when$on$more';
    }

    return GlassCard(
      radius: 18,
      blur: 0,
      tint: KColors.danger,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: KColors.danger, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  adds.length == 1 ? '1 overlaps your plan' : '${adds.length} overlap your plan',
                  style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          for (final a in adds.take(5))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(line(a), style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            ),
          if (adds.length > 5)
            Text('and ${adds.length - 5} more', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 4),
          Text('You can still add them as they are.', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
        ],
      ),
    );
  }
}

// ---- One item of a routine ----

/// What the item sheet gives back: the item as saved, or null to remove it.
typedef RoutineItemResult = ({RoutineItemDraft? item});

/// Adds an item to a routine (starting at [startMin]) or edits [item].
/// Null when closed without saving.
Future<RoutineItemResult?> showRoutineItemSheet(BuildContext context, {RoutineItemDraft? item, int? startMin}) =>
    showGlassSheet<RoutineItemResult>(
      context,
      tall: true,
      tint: (item?.category ?? KCategory.routine).color,
      builder: (_) => RoutineItemSheet(item: item, startMin: startMin),
    );

/// The alert choices an item can have.
const _alerts = <(String, int?)>[
  ('Usual', null),
  ('At start', 0),
  ('10 min', 10),
  ('15 min', 15),
  ('30 min', 30),
  ('1 hour', 60),
  ('Off', -1),
];

class RoutineItemSheet extends StatefulWidget {
  const RoutineItemSheet({super.key, this.item, this.startMin});

  final RoutineItemDraft? item;
  final int? startMin;

  @override
  State<RoutineItemSheet> createState() => _RoutineItemSheetState();
}

class _RoutineItemSheetState extends State<RoutineItemSheet> {
  late final _title = TextEditingController(text: widget.item?.title ?? '');
  late final _note = TextEditingController(text: widget.item?.note ?? '');
  late KCategory _category = widget.item?.category ?? KCategory.routine;
  late String? _icon = widget.item?.icon;
  late int _start = widget.item?.startMin ?? widget.startMin ?? 8 * 60;
  late int _minutes = widget.item?.minutes ?? 30;
  late int? _alert = widget.item?.alertBefore;

  /// Fields picked by hand, which smart entry and type chips leave alone;
  /// all of them on an item being edited.
  late bool _touchedCategory = !_isNew, _touchedIcon = !_isNew, _touchedMinutes = !_isNew, _touchedAlert = !_isNew;

  bool get _isNew => widget.item == null;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  ActivityTypeBook get _types => MastersScope.maybeOf(context)?.activityTypeBook ?? ActivityTypeBook.builtIn;

  void _onTitle(String text) {
    // Smart entry, as in the activity editor: each field follows the title
    // until it is picked by hand.
    final hit = _types.match(text);
    final g = hit == null ? guessActivity(text) : null;
    setState(() {
      // A type's own alert goes with it: a title that no longer matches the
      // type is back to the usual alert.
      if (!_touchedAlert) _alert = hit?.alertBefore;
      if (hit != null) {
        if (!_touchedCategory) _category = hit.category;
        if (!_touchedIcon) _icon = hit.iconKey;
        if (!_touchedMinutes) _minutes = hit.minutes;
        return;
      }
      if (g == null) return;
      if (!_touchedCategory) _category = g.category;
      if (!_touchedIcon) _icon = g.iconKey.isEmpty ? null : g.iconKey;
      if (!_touchedMinutes) _minutes = g.durationMin;
    });
  }

  /// Picking a type fills in what you haven't picked by hand, and the note
  /// if it is empty. What it fills in stays, whatever the title becomes.
  void _pickType(ActivityTypeEntry t) {
    HapticFeedback.selectionClick();
    setState(() {
      _title.text = t.name;
      if (!_touchedCategory) _category = t.category;
      if (!_touchedIcon) _icon = t.iconKey;
      if (!_touchedMinutes) _minutes = t.minutes;
      if (!_touchedAlert) _alert = t.alertBefore;
      _touchedCategory = _touchedIcon = _touchedMinutes = _touchedAlert = true;
      if (t.note case final n? when _note.text.trim().isEmpty) {
        _note.text = n.length > routineItemNoteMaxLength ? n.substring(0, routineItemNoteMaxLength) : n;
      }
    });
  }

  void _done() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      showKSnack(context, 'Give it a title', icon: Icons.edit_rounded);
      return;
    }
    // Measured as the database does, so emoji count twice.
    if (title.length > routineItemTitleMaxLength) {
      showKSnack(context, 'At most $routineItemTitleMaxLength letters', icon: Icons.edit_rounded);
      return;
    }
    HapticFeedback.mediumImpact();
    final note = _note.text.trim();
    final base = widget.item;
    final item = RoutineItemDraft(
      id: base?.id,
      title: title,
      category: _category,
      icon: _icon,
      startMin: _start,
      minutes: _minutes,
      note: note.isEmpty ? null : note,
      alertBefore: _alert,
    );
    Navigator.pop<RoutineItemResult>(context, (item: item));
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final color = _category.color;
    final types = _types.visible;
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
                  _isNew ? 'New item' : 'Edit item',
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
                children: [
                  IconBubble(icon: activityIcons[_icon] ?? _category.icon, color: color, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _title,
                      autofocus: _isNew,
                      maxLength: routineItemTitleMaxLength,
                      textCapitalization: TextCapitalization.sentences,
                      style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                      onChanged: _onTitle,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        counterText: '',
                        hintText: 'What happens then?',
                        hintStyle: context.text.titleMedium?.copyWith(color: k.inkMuted.withValues(alpha: 0.6)),
                      ),
                    ),
                  ),
                ],
              ),
              if (_isNew && _title.text.isEmpty && types.isNotEmpty) ...[
                const SizedBox(height: 8),
                // One row that scrolls sideways, as in the activity editor,
                // so a long name fits and the sheet stays short however
                // many types you have.
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  child: Row(
                    children: [
                      for (final t in types)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: PillButton(label: t.name, color: t.category.color, onTap: () => _pickType(t)),
                        ),
                    ],
                  ),
                ),
              ],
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
                      selected: c == _category,
                      onTap: () => setState(() {
                        _category = c;
                        _touchedCategory = true;
                      }),
                    ),
                ],
              ),
              const MasterFieldLabel('Icon'),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final e in activityIcons.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Semantics(
                          button: true,
                          selected: e.key == _icon,
                          label: activityIconName(e.key),
                          child: GestureDetector(
                            onTap: () => setState(() {
                              HapticFeedback.selectionClick();
                              _icon = e.key;
                              _touchedIcon = true;
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              width: 48,
                              decoration: BoxDecoration(
                                color: e.key == _icon ? color.withValues(alpha: 0.25) : k.track,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: e.key == _icon ? color : Colors.transparent, width: 2),
                              ),
                              child: Icon(e.value, size: 22, color: e.key == _icon ? color : k.inkMuted),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const MasterFieldLabel('Starts'),
              GlassCard(
                radius: 18,
                blur: 0,
                tint: color,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: _start ~/ 60, minute: _start % 60),
                  );
                  if (t != null && mounted) setState(() => _start = t.hour * 60 + t.minute);
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${fmtMinutes(_start)} – ${fmtMinutes((_start + _minutes) % 1440)}',
                        style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Icon(Icons.schedule_rounded, color: color, size: 20),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              ValueStepper(
                label: 'Takes',
                value: _minutes.toDouble(),
                step: 5,
                min: 5,
                max: 600,
                format: (v) => fmtMins(v.round()),
                typeUnit: 'min',
                color: color,
                onChanged: (v) => setState(() {
                  _minutes = v.round();
                  _touchedMinutes = true;
                }),
              ),
              MasterQuickPicks(
                values: const [15, 30, 45, 60, 90],
                value: _minutes,
                label: fmtMins,
                color: color,
                onPick: (v) => setState(() {
                  _minutes = v;
                  _touchedMinutes = true;
                }),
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
                      selected: _alert == v,
                      onTap: () => setState(() {
                        _alert = v;
                        _touchedAlert = true;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(activityTypeAlertLabel(_alert), style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
              const MasterFieldLabel('Note'),
              TextField(
                controller: _note,
                maxLength: routineItemNoteMaxLength,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: masterField(context, hint: 'Details, like "500 ml water"'),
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
                TallPill(
                  label: 'Remove',
                  icon: Icons.delete_outline_rounded,
                  color: KColors.danger,
                  onTap: () => Navigator.pop<RoutineItemResult>(context, (item: null)),
                ),
              TallPill(
                label: _isNew ? 'Add item' : 'Done',
                icon: Icons.check_rounded,
                color: color,
                filled: true,
                onTap: _done,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
