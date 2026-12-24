import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/activity_types.dart';
import '../../domain/schedule.dart';
import '../../domain/settings.dart';
import '../../state/app_state.dart';
import '../../domain/schedule_types.dart';
import '../masters/masters_controller.dart';
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';

/// Opens the editor for a new activity, or for [activity] when given.
/// [onDay] starts a new activity as a one-time item on that day.
Future<void> showActivityEditor(
  BuildContext context, {
  ActivityRow? activity,
  DateTime? onDay,
  int? startMin,
}) =>
    showGlassSheet<void>(
      context,
      tall: true,
      builder: (_) => ActivityEditor(activity: activity, onDay: onDay, startMin: startMin),
    );

const _durations = [5, 10, 15, 20, 30, 45, 60, 75, 90, 120, 180];

/// Day-rule presets shown as pills. Any other mask counts as "Custom".
const _presets = [
  ('Every day', DayMask.everyDay),
  ('Weekdays', DayMask.weekdays),
  ('Weekends', DayMask.weekends),
];

class ActivityEditor extends StatefulWidget {
  const ActivityEditor({super.key, this.activity, this.onDay, this.startMin});

  final ActivityRow? activity;
  final DateTime? onDay;
  final int? startMin;

  @override
  State<ActivityEditor> createState() => _ActivityEditorState();
}

class _ActivityEditorState extends State<ActivityEditor> {
  late final TextEditingController _title;
  late final TextEditingController _note;
  late KCategory _category;
  String? _iconKey;
  late int _start;
  late int _duration;
  late RepeatKind _repeat;
  late int _mask;
  late DateTime _onceDay;
  late bool _active;

  /// Minutes before the start to alert; null follows your usual lead time.
  int? _alertBefore;

  /// Fields the user picked by hand are never overwritten by auto-detect.
  bool _touchedCategory = false, _touchedIcon = false, _touchedDuration = false, _touchedAlert = false;
  ActivityGuess? _guess;

  /// Your activity types: the chips, and smart entry's first guess.
  ActivityTypeBook get _types => MastersScope.maybeOf(context)?.activityTypeBook ?? ActivityTypeBook.builtIn;

  bool get _isNew => widget.activity == null;

  String get _todayKey => TodayScope.of(context).todayKey;

  @override
  void initState() {
    super.initState();
    final a = widget.activity;
    final now = ClockScope.of(context).now;
    _title = TextEditingController(text: a?.title ?? '');
    _note = TextEditingController(text: a?.note ?? '');
    _category = a?.category ?? KCategory.routine;
    _iconKey = a?.iconKey;
    final nextQuarter = ((now.hour * 60 + now.minute) ~/ 15 + 1) * 15;
    _start = a?.startMin ?? widget.startMin ?? nextQuarter.clamp(0, 1425);
    _duration = a?.durationMin ?? 30;
    _repeat = a?.repeat ?? (widget.onDay == null ? RepeatKind.days : RepeatKind.once);
    _mask = a?.daysMask ?? DayMask.everyDay;
    _onceDay = a?.onceDay != null ? parseDateKey(a!.onceDay!) : dayOf(widget.onDay ?? now);
    _active = a?.active ?? true;
    _alertBefore = a?.alertBefore;
    if (!_isNew) _touchedCategory = _touchedIcon = _touchedDuration = _touchedAlert = true;
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Smart entry: your types first (by their names and words), then the
  /// built-in rules.
  void _onTitle(String text) {
    final hit = _types.match(text);
    final g = hit == null ? guessActivity(text) : ActivityGuess(hit.category, hit.icon, hit.minutes);
    setState(() {
      _guess = g;
      // A type's own alert goes with it: a title that no longer matches the
      // type is back to your usual alert.
      if (!_touchedAlert) _alertBefore = hit?.alertBefore;
      if (g == null) return;
      if (!_touchedCategory) _category = g.category;
      if (!_touchedIcon) _iconKey = g.iconKey.isEmpty ? null : g.iconKey;
      if (!_touchedDuration) _duration = g.durationMin;
    });
  }

  /// Picking a type fills in a copy of it: its name, and its category,
  /// icon, length and alert where you haven't picked them by hand, and its
  /// note if yours is empty; all still yours to change. What it fills in
  /// stays, whatever the title becomes. The activity keeps no link to the
  /// type.
  void _pickType(ActivityTypeEntry t) {
    HapticFeedback.selectionClick();
    final note = t.note;
    setState(() {
      _title.text = t.name;
      _guess = ActivityGuess(t.category, t.icon, t.minutes);
      if (!_touchedCategory) _category = t.category;
      if (!_touchedIcon) _iconKey = t.iconKey;
      if (!_touchedDuration) _duration = t.minutes;
      if (!_touchedAlert) _alertBefore = t.alertBefore;
      _touchedCategory = _touchedIcon = _touchedDuration = _touchedAlert = true;
      if (note != null && _note.text.trim().isEmpty) _note.text = note.length > 120 ? note.substring(0, 120) : note;
    });
  }

  ActivityDraft get _draft => ActivityDraft(
        id: widget.activity?.id,
        startMin: _start,
        durationMin: _duration,
        repeat: _repeat,
        daysMask: _mask,
        onceDay: _repeat == RepeatKind.once ? dateKey(_onceDay) : null,
      );

  /// The nearest start after the current one with no clash, if any.
  int? _clashFreeStart(List<ActivityRow> all) {
    for (var t = _start + 5; t + _duration <= 24 * 60; t += 5) {
      final d = ActivityDraft(
        id: widget.activity?.id,
        startMin: t,
        durationMin: _duration,
        repeat: _repeat,
        daysMask: _mask,
        onceDay: _draft.onceDay,
      );
      if (findConflicts(d, all, fromDay: _todayKey).isEmpty) return t;
    }
    return null;
  }

  bool get _canSave =>
      _title.text.trim().isNotEmpty && (_repeat == RepeatKind.once || _mask != 0);

  String get _ruleText => _repeat == RepeatKind.once ? _relativeDay(_onceDay) : DayMask.phrase(_mask);

  Future<void> _save() async {
    if (!_canSave) return;
    HapticFeedback.mediumImpact();
    final ctrl = TodayScope.of(context);
    final title = _title.text.trim();
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final onceDay = _repeat == RepeatKind.once ? dateKey(_onceDay) : null;
    final a = widget.activity;
    if (a == null) {
      await ctrl.addActivity(ActivitiesCompanion.insert(
        title: title,
        category: _category,
        iconKey: Value(_iconKey),
        note: Value(note),
        startMin: _start,
        durationMin: _duration,
        repeat: _repeat,
        daysMask: Value(_mask),
        onceDay: Value(onceDay),
        alertBefore: Value(_alertBefore),
      ));
    } else {
      await ctrl.updateActivity(
        a.id,
        ActivitiesCompanion(
          title: Value(title),
          category: Value(_category),
          iconKey: Value(_iconKey),
          note: Value(note),
          startMin: Value(_start),
          durationMin: Value(_duration),
          repeat: Value(_repeat),
          daysMask: Value(_mask),
          onceDay: Value(onceDay),
          active: Value(_active),
          alertBefore: Value(_alertBefore),
        ),
      );
    }
    if (!mounted) return;
    showKSnack(
      context,
      '${_isNew ? 'Added' : 'Saved'} "$title" · ${fmtMinutes(_start)} $_ruleText',
      icon: Icons.event_available_rounded,
    );
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final a = widget.activity!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${a.title}"?'),
        content: const Text('It disappears from every day. Its history stays in your stats.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: KColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final ctrl = TodayScope.of(context);
    await ctrl.deleteActivity(a.id);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted "${a.title}"',
      icon: Icons.delete_outline_rounded,
      onAction: () => ctrl.updateActivity(a.id, const ActivitiesCompanion(deletedAt: Value(null))),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final ctrl = TodayScope.of(context);
    final color = _category.color;
    final conflicts = findConflicts(_draft, ctrl.activities, fromDay: _todayKey);
    final icon = activityIcons[_iconKey] ?? _category.icon;
    // Your visible types, in your order; rebuilt when they change.
    final types = (MastersScope.maybeWatch(context)?.activityTypeBook ?? ActivityTypeBook.builtIn).visible;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.only(top: 12), child: SheetHandle()),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
          child: Row(
            children: [
              Text(_isNew ? 'New activity' : 'Edit activity',
                  style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const Spacer(),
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
              // Live preview: icon and color follow what you type.
              Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOutCubic,
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(19),
                      boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 18)],
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                      child: Icon(icon, key: ValueKey(icon), color: color, size: 30),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: TextField(
                      controller: _title,
                      autofocus: _isNew,
                      maxLength: 60,
                      textCapitalization: TextCapitalization.sentences,
                      style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        counterText: '',
                        hintText: 'What will you do?',
                        hintStyle: context.text.titleLarge
                            ?.copyWith(color: k.inkMuted.withValues(alpha: 0.6)),
                      ),
                      onChanged: _onTitle,
                    ),
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                child: _guess == null || _isNew == false
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Icon(Icons.auto_awesome_rounded, size: 15, color: color),
                            const SizedBox(width: 6),
                            Text(
                              'Auto-set: ${_guess!.category.label} · ${fmtMins(_guess!.durationMin)}',
                              style: context.text.labelMedium?.copyWith(color: k.inkMuted),
                            ),
                          ],
                        ),
                      ),
              ),
              if (_isNew && _title.text.isEmpty && types.isNotEmpty) ...[
                const SizedBox(height: 12),
                // One row that scrolls sideways, so the sheet stays short
                // however many types you have.
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  child: Row(
                    children: [
                      for (final t in types)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: PillButton(
                            label: t.name,
                            color: t.category.color,
                            onTap: () => _pickType(t),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              _Label('Category'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in KCategory.values)
                    PillButton(
                      label: c.label,
                      icon: c.icon,
                      color: c.color,
                      filled: c == _category,
                      onTap: () => setState(() {
                        HapticFeedback.selectionClick();
                        _category = c;
                        _touchedCategory = true;
                      }),
                    ),
                ],
              ),
              _Label('Icon'),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final e in activityIcons.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _IconChoice(
                          icon: e.value,
                          label: activityIconName(e.key),
                          color: color,
                          selected: e.key == _iconKey,
                          onTap: () => setState(() {
                            HapticFeedback.selectionClick();
                            _iconKey = e.key;
                            _touchedIcon = true;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
              _Label('When'),
              Row(
                children: [
                  Expanded(
                    child: _TimeBox(
                      label: 'Starts',
                      minute: _start,
                      color: color,
                      onTap: () async {
                        final t = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(hour: _start ~/ 60, minute: _start % 60),
                        );
                        if (t != null) setState(() => _start = t.hour * 60 + t.minute);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _TimeBox(label: 'Ends', minute: (_start + _duration) % 1440, color: color),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Sized by its pills, so they fit at any text size.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                child: Row(
                  children: [
                    for (final d in _durations)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: PillButton(
                          label: fmtMins(d),
                          color: color,
                          filled: d == _duration,
                          onTap: () => setState(() {
                            HapticFeedback.selectionClick();
                            _duration = d;
                            _touchedDuration = true;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
              _Label('Repeat'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, mask) in _presets)
                    PillButton(
                      label: label,
                      color: color,
                      filled: _repeat == RepeatKind.days && _mask == mask,
                      onTap: () => setState(() {
                        _repeat = RepeatKind.days;
                        _mask = mask;
                      }),
                    ),
                  PillButton(
                    label: 'Custom',
                    color: color,
                    filled: _repeat == RepeatKind.days && !_presets.any((p) => p.$2 == _mask),
                    onTap: () => setState(() {
                      _repeat = RepeatKind.days;
                      if (_presets.any((p) => p.$2 == _mask)) _mask = DayMask.bit(_onceDay.weekday);
                    }),
                  ),
                  PillButton(
                    label: 'Once',
                    color: color,
                    filled: _repeat == RepeatKind.once,
                    onTap: () => setState(() => _repeat = RepeatKind.once),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: _repeat == RepeatKind.days
                    ? DayToggles(
                        key: const ValueKey('days'),
                        mask: _mask,
                        color: color,
                        onChanged: (m) => setState(() => _mask = m),
                      )
                    : _OnceDayPicker(
                        key: const ValueKey('once'),
                        day: _onceDay,
                        color: color,
                        onChanged: (d) => setState(() => _onceDay = d),
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                _repeat == RepeatKind.days && _mask == 0
                    ? 'Pick at least one day.'
                    : 'Happens $_ruleText, ${fmtMinutes(_start)} – ${fmtMinutes((_start + _duration) % 1440)}.',
                style: context.text.bodySmall?.copyWith(
                    color: _repeat == RepeatKind.days && _mask == 0 ? KColors.danger : k.inkMuted),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                child: conflicts.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: _ConflictCard(
                          conflicts: conflicts,
                          fixStart: _clashFreeStart(ctrl.activities),
                          onFix: (t) => setState(() => _start = t),
                        ),
                      ),
              ),
              _Label('Alert'),
              _AlertChoice(
                value: _alertBefore,
                startMin: _start,
                color: color,
                onChanged: (v) => setState(() {
                  _alertBefore = v;
                  _touchedAlert = true;
                }),
              ),
              _Label('Note'),
              TextField(
                controller: _note,
                maxLength: 120,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: 'Details, like "500 ml water" or "Chest & triceps"',
                  counterText: '',
                  filled: true,
                  fillColor: k.track,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (!_isNew) ...[
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  activeThumbColor: color,
                  onChanged: (v) => setState(() => _active = v),
                  title: const Text('Active'),
                  subtitle: Text(_active ? 'Shows up in your day' : 'Paused: kept, but hidden from your day'),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
          child: Row(
            children: [
              if (!_isNew)
                PillButton(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  color: KColors.danger,
                  onTap: _delete,
                ),
              const Spacer(),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: _canSave ? 1 : 0.45,
                child: PillButton(
                  label: _isNew ? 'Add to plan' : 'Save',
                  icon: Icons.check_rounded,
                  color: color,
                  filled: true,
                  onTap: _save,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _relativeDay(DateTime day) {
  final today = dayOf(DateTime.now());
  final diff = dayOf(day).difference(today).inDays;
  return switch (diff) {
    0 => 'today',
    1 => 'tomorrow',
    _ => 'on ${fmtShortDate(day)}',
  };
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 10),
        child: Text(
          text.toUpperCase(),
          style: context.text.labelMedium?.copyWith(
            color: context.k.inkMuted,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
      );
}

/// When to be alerted: your usual lead time, a custom one, or not at all.
class _AlertChoice extends StatelessWidget {
  const _AlertChoice({required this.value, required this.startMin, required this.color, required this.onChanged});

  final int? value;
  final int startMin;
  final Color color;
  final ValueChanged<int?> onChanged;

  static String _lead(int m) => m == 0 ? 'At start' : m < 60 ? '$m min' : fmtMins(m);

  @override
  Widget build(BuildContext context) {
    final prefs = AppScope.maybeRead(context)?.settings.alerts ?? const AlertPrefs();
    final lead = value ?? prefs.leadMin;
    final options = <(String, int?)>[
      ('Usual · ${_lead(prefs.leadMin).toLowerCase()}', null),
      for (final m in const [0, 10, 15, 30, 60])
        if (m != prefs.leadMin) (_lead(m), m),
      ('Off', -1),
    ];
    final off = !prefs.on || !prefs.activities;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, v) in options)
              PillButton(
                label: label,
                color: color,
                filled: value == v,
                icon: v == -1 ? Icons.notifications_off_rounded : null,
                onTap: () => onChanged(v),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          off
              ? 'Activity alerts are off in Settings › Alerts.'
              : lead < 0
                  ? 'No alert for this one.'
                  : 'Alerts at ${fmtMinutes(startMin - lead + 1440)}${lead == 0 ? ', as it starts' : ', ${_lead(lead)} before'}.',
          style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
        ),
      ],
    );
  }
}

class _IconChoice extends StatelessWidget {
  const _IconChoice({
    required this.icon,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;

  /// What a screen reader calls it.
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          onTap: onTap,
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
      );
}

class _TimeBox extends StatelessWidget {
  const _TimeBox({required this.label, required this.minute, required this.color, this.onTap});

  final String label;
  final int minute;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GlassCard(
        radius: 18,
        blur: 0,
        tint: onTap == null ? null : color,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.text.labelMedium?.copyWith(color: context.k.inkMuted)),
                  const SizedBox(height: 2),
                  Text(fmtMinutes(minute), style: numberStyle(context, 22)),
                ],
              ),
            ),
            if (onTap != null) Icon(Icons.schedule_rounded, color: color, size: 20),
          ],
        ),
      );
}

/// Seven round day toggles, Monday first.
class DayToggles extends StatelessWidget {
  const DayToggles({super.key, required this.mask, required this.color, required this.onChanged});

  final int mask;
  final Color color;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var d = 1; d <= 7; d++)
            Semantics(
              button: true,
              selected: DayMask.has(mask, d),
              label: DayMask.longNames[d - 1],
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(DayMask.toggle(mask, d));
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  // No overshooting curve here: it would give the glow a negative blur.
                  curve: Curves.easeOutCubic,
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: DayMask.has(mask, d) ? color : context.k.track,
                    boxShadow: DayMask.has(mask, d)
                        ? [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 10)]
                        : null,
                  ),
                  child: Text(
                    DayMask.letters[d - 1],
                    style: context.text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: DayMask.has(mask, d) ? Colors.white : context.k.inkMuted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
}

class _OnceDayPicker extends StatelessWidget {
  const _OnceDayPicker({super.key, required this.day, required this.color, required this.onChanged});

  final DateTime day;
  final Color color;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final today = dayOf(ClockScope.of(context).now);
    final tomorrow = today.add(const Duration(days: 1));
    final isOther = day != today && day != tomorrow;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        PillButton(label: 'Today', color: color, filled: day == today, onTap: () => onChanged(today)),
        PillButton(label: 'Tomorrow', color: color, filled: day == tomorrow, onTap: () => onChanged(tomorrow)),
        PillButton(
          label: isOther ? fmtShortDate(day) : 'Pick a date',
          icon: Icons.event_rounded,
          color: color,
          filled: isOther,
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: day.isBefore(today) ? today : day,
              firstDate: today,
              lastDate: today.add(const Duration(days: 365)),
            );
            if (picked != null) onChanged(dayOf(picked));
          },
        ),
      ],
    );
  }
}

/// Shows which activities overlap and offers the nearest clash-free time.
class _ConflictCard extends StatelessWidget {
  const _ConflictCard({required this.conflicts, required this.fixStart, required this.onFix});

  final List<(ActivityRow, List<int>)> conflicts;
  final int? fixStart;
  final ValueChanged<int> onFix;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    String line((ActivityRow, List<int>) c) {
      final (a, days) = c;
      final when = '${fmtMinutes(a.startMin)}–${fmtMinutes((a.startMin + a.durationMin) % 1440)}';
      final on = days.isEmpty || days.length == 7
          ? ''
          : ' on ${DayMask.describe(days.fold(0, (m, d) => m | DayMask.bit(d))).replaceFirst('Only ', '')}';
      return '${a.title} · $when$on';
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
              Text(
                conflicts.length == 1 ? 'Overlaps 1 activity' : 'Overlaps ${conflicts.length} activities',
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final c in conflicts.take(3))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(line(c), style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            ),
          if (conflicts.length > 3)
            Text('and ${conflicts.length - 3} more',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          if (fixStart != null) ...[
            const SizedBox(height: 10),
            PillButton(
              label: 'Shift to ${fmtMinutes(fixStart!)}',
              icon: Icons.auto_fix_high_rounded,
              color: KColors.danger,
              onTap: () {
                HapticFeedback.selectionClick();
                onFix(fixStart!);
              },
            ),
          ],
          const SizedBox(height: 4),
          Text('You can still save it as is.',
              style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
        ],
      ),
    );
  }
}
