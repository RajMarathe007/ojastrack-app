import 'package:drift/drift.dart' show Value;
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
import '../../domain/activity_types.dart';
import '../../domain/schedule.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../masters/masters_controller.dart';
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';

/// Quick add → Remind me: a one-off item in your plan that alerts on time.
Future<void> showReminderSheet(BuildContext context) =>
    showGlassSheet<void>(context, builder: (_) => const ReminderSheet());

class ReminderSheet extends StatefulWidget {
  const ReminderSheet({super.key});

  @override
  State<ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<ReminderSheet> {
  final _title = TextEditingController();
  late DateTime _at;
  String _preset = 'In 30 min';

  /// The type picked as an idea, while the title is still its name.
  ActivityTypeEntry? _picked;

  DateTime get _now => ClockScope.of(context).now;

  @override
  void initState() {
    super.initState();
    _at = _presets(ClockScope.of(context).now)['In 30 min']!;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// Quick times, on the next whole minute (or tidy hour).
  static Map<String, DateTime> _presets(DateTime now) {
    DateTime inMin(int m) {
      final t = now.add(Duration(minutes: m));
      return DateTime(t.year, t.month, t.day, t.hour, t.minute);
    }

    final today = dayOf(now);
    final evening = DateTime(today.year, today.month, today.day, 19);
    final morning = DateTime(today.year, today.month, today.day + 1, 9);
    return {
      'In 15 min': inMin(15),
      'In 30 min': inMin(30),
      'In 1 hour': inMin(60),
      if (now.isBefore(evening.subtract(const Duration(minutes: 30)))) 'This evening': evening,
      'Tomorrow morning': morning,
    };
  }

  Future<void> _pick() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t == null || !mounted) return;
    final now = _now;
    var at = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    // A time that has passed today means tomorrow.
    if (!at.isAfter(now)) at = DateTime(now.year, now.month, now.day + 1, t.hour, t.minute);
    setState(() {
      _at = at;
      _preset = '';
    });
  }

  /// Your activity types, the ideas offered and smart entry's first guess.
  ActivityTypeBook get _types => MastersScope.maybeOf(context)?.activityTypeBook ?? ActivityTypeBook.builtIn;

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    HapticFeedback.mediumImpact();
    // A type picked as an idea, or one whose words are in the title, gives
    // its category and icon (and a picked one its note); a reminder stays a
    // five-minute item that alerts on time.
    final picked = _picked != null && _picked!.name == title ? _picked : null;
    final type = picked ?? _types.match(title);
    final guess = type == null ? guessActivity(title) : null;
    final ctrl = TodayScope.of(context);
    await ctrl.addActivity(ActivitiesCompanion.insert(
      title: title,
      category: type?.category ?? guess?.category ?? KCategory.routine,
      iconKey: Value(type != null ? type.iconKey : guess?.iconKey ?? 'alarm'),
      note: Value(picked?.note),
      startMin: _at.hour * 60 + _at.minute,
      durationMin: 5,
      repeat: RepeatKind.once,
      onceDay: Value(dateKey(_at)),
      alertBefore: const Value(0),
    ));
    if (!mounted) return;
    showKSnack(context, 'Reminder set: $title, ${_when(_at, _now)}', icon: Icons.alarm_on_rounded);
    Navigator.pop(context);
  }

  static String _when(DateTime at, DateTime now) {
    final days = dayOf(at).difference(dayOf(now)).inHours ~/ 24;
    final day = switch (days) {
      0 => 'today',
      1 => 'tomorrow',
      _ => fmtShortDate(at),
    };
    return '$day at ${fmtTime(at)}';
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final now = _now;
    final presets = _presets(now);
    final prefs = AppScope.maybeRead(context)?.settings.alerts;
    final silent = prefs != null && (!prefs.on || !prefs.activities);
    final left = _at.difference(now);
    final book = MastersScope.maybeWatch(context)?.activityTypeBook ?? ActivityTypeBook.builtIn;
    final color = (book.match(_title.text)?.category ?? guessActivity(_title.text)?.category)?.color ?? KColors.focus;
    // Short ones first: a reminder is a five-minute item.
    final visible = book.visible;
    final ideas = [
      for (final t in visible) if (t.minutes <= 15) t,
      for (final t in visible) if (t.minutes > 15) t,
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('Remind me', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          Text('A one-off in your plan, with an alert on time',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              hintText: 'What to remember',
              counterText: '',
              filled: true,
              fillColor: k.track,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            ),
          ),
          if (_title.text.isEmpty && ideas.isNotEmpty) ...[
            const SizedBox(height: 10),
            // One row that scrolls sideways, so the sheet stays short above
            // the keyboard however many types you have.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                children: [
                  for (final t in ideas)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: PillButton(
                        label: t.name,
                        color: t.category.color,
                        onTap: () => setState(() {
                          _picked = t;
                          _title.text = t.name;
                        }),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(fmtTime(_at), key: ValueKey(_at), style: numberStyle(context, 34, color: color)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '${_when(_at, now).split(' at ').first} · in ${fmtDuration(left + const Duration(seconds: 59))}',
                    style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in presets.entries)
                PillButton(
                  label: e.key,
                  color: color,
                  filled: _preset == e.key,
                  onTap: () => setState(() {
                    _at = e.value;
                    _preset = e.key;
                  }),
                ),
              PillButton(
                label: 'Pick a time',
                icon: Icons.schedule_rounded,
                color: color,
                filled: _preset.isEmpty,
                onTap: _pick,
              ),
            ],
          ),
          if (silent) ...[
            const SizedBox(height: 12),
            Text('Activity alerts are off in Settings › Alerts, so this only shows in your plan.',
                style: context.text.bodySmall?.copyWith(color: KColors.danger)),
          ],
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: _title.text.trim().isEmpty ? 0.45 : 1,
              child: PillButton(
                label: 'Set reminder',
                icon: Icons.alarm_add_rounded,
                color: color,
                filled: true,
                onTap: _save,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
