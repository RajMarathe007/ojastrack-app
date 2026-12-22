import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../data/db/database.dart';
import '../../domain/interview_types.dart';
import '../../domain/interviews.dart';
import '../../domain/schedule_types.dart';
import 'interview_widgets.dart';
import 'interviews_controller.dart';

/// Adds a round to [app], or edits [round].
Future<void> showRoundSheet(BuildContext context, {required ApplicationRow app, RoundRow? round}) =>
    showGlassSheet<void>(
      context,
      tall: true,
      tint: KColors.study,
      builder: (_) => RoundSheet(app: app, round: round),
    );

const _lengths = [30, 45, 60, 90, 120];

/// The form for one interview round: what kind, when and for how long, how
/// it went, who you meet, the meeting link, its topics and notes. A result
/// that points to a new stage offers to move the application too.
class RoundSheet extends StatefulWidget {
  const RoundSheet({super.key, required this.app, this.round});

  final ApplicationRow app;

  /// The round to edit; null adds a new one.
  final RoundRow? round;

  @override
  State<RoundSheet> createState() => _RoundSheetState();
}

class _RoundSheetState extends State<RoundSheet> {
  late final InterviewsController _ctrl = InterviewsScope.of(context);
  late final DateTime _today = dayOf(ClockScope.of(context).now);
  late final DateTime _tomorrow = DateTime(_today.year, _today.month, _today.day + 1);

  late RoundKind _kind =
      widget.round?.kind ?? (_ctrl.roundsOf(widget.app.id).isEmpty ? RoundKind.phone : RoundKind.technical);

  /// The day, or null while no time is agreed.
  late DateTime? _day = widget.round == null
      ? _tomorrow
      : (widget.round!.at == null ? null : dayOf(widget.round!.at!));
  late int _minute = switch (widget.round?.at) {
    final at? => at.hour * 60 + at.minute,
    null => 11 * 60,
  };
  late int _duration = widget.round?.durationMin ?? 60;
  late RoundResult _result = widget.round?.result ?? RoundResult.upcoming;
  late final _withWhom = TextEditingController(text: widget.round?.withWhom);
  late final _link = TextEditingController(text: widget.round?.link);
  late final _topics = TextEditingController(text: widget.round?.topics);
  late final _notes = TextEditingController(text: widget.round?.notes);

  /// Whether to move the application as the result suggests.
  bool _move = true;
  bool _saving = false;

  bool get _isNew => widget.round == null;

  @override
  void dispose() {
    for (final c in [_withWhom, _link, _topics, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  DateTime? get _at {
    final d = _day;
    return d == null ? null : DateTime(d.year, d.month, d.day, _minute ~/ 60, _minute % 60);
  }

  /// Where the application could go after this result, if anywhere new.
  AppStage? get _suggestion {
    if (!_isNew && widget.round!.result == _result) return null;
    final a = _ctrl.applicationById(widget.app.id) ?? widget.app;
    final s = suggestedStage(a.stage, _kind, _result);
    return s == a.stage ? null : s;
  }

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    HapticFeedback.mediumImpact();
    final nav = Navigator.of(context);
    final route = ModalRoute.of(context);
    final draft = RoundDraft(
      kind: _kind,
      at: _at,
      durationMin: _duration,
      result: _result,
      topics: _topics.text,
      withWhom: _withWhom.text,
      link: _link.text,
      notes: _notes.text,
    );
    final moveTo = _move ? _suggestion : null;
    final String message;
    if (_isNew) {
      final saved = await _ctrl.addRound(widget.app, draft, moveTo: moveTo);
      message = saved.movedTo == null ? 'Round added' : 'Round added · moved to ${saved.movedTo!.label}';
    } else {
      await _ctrl.updateRound(widget.round!, draft, moveTo: moveTo);
      message = moveTo == null ? 'Round saved' : 'Round saved · moved to ${moveTo.label}';
    }
    // If the sheet was swiped away while saving, popping now would close
    // the application screen under it instead.
    if (!mounted || !(route?.isCurrent ?? false)) return;
    showKSnack(context, message, icon: roundIcon(_kind));
    nav.pop();
  }

  Future<void> _delete() async {
    final r = widget.round!;
    await _ctrl.deleteRound(r);
    if (!mounted) return;
    showKSnack(
      context,
      '${roundName(r.kind)} deleted',
      icon: Icons.delete_outline_rounded,
      onAction: () => _ctrl.restoreRound(r.id),
    );
    Navigator.pop(context);
  }

  Future<void> _pickDay() async {
    final initial = _day ?? _today;
    final first = DateTime(_today.year - 1, _today.month, _today.day);
    final last = DateTime(_today.year + 1, _today.month, _today.day);
    // A round saved more than a year away still opens on its own day; the
    // picker refuses to open on a day outside its range.
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: initial.isBefore(first) ? initial : first,
      lastDate: initial.isAfter(last) ? initial : last,
    );
    if (d != null) setState(() => _day = dayOf(d));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _minute ~/ 60, minute: _minute % 60),
    );
    if (t != null) setState(() => _minute = t.hour * 60 + t.minute);
  }

  InputDecoration _field(BuildContext context, String hint) => InputDecoration(
        hintText: hint,
        counterText: '',
        filled: true,
        fillColor: context.k.track,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final otherDay = _day != null && _day != _today && _day != _tomorrow;
    final at = _at;
    final suggestion = _suggestion;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.only(top: 12), child: SheetHandle()),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
          child: Row(
            children: [
              IconBubble(icon: roundIcon(_kind), color: KColors.study, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isNew ? 'New round' : 'Edit round',
                      style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${widget.app.company} · ${widget.app.role}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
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
              const _FieldLabel('Kind'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final kind in RoundKind.values)
                    ChoicePill(
                      label: kind.label,
                      icon: roundIcon(kind),
                      color: KColors.study,
                      selected: _kind == kind,
                      onTap: () => setState(() => _kind = kind),
                    ),
                ],
              ),
              const _FieldLabel('When'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoicePill(
                    label: 'Today',
                    color: KColors.focus,
                    selected: _day == _today,
                    onTap: () => setState(() => _day = _today),
                  ),
                  ChoicePill(
                    label: 'Tomorrow',
                    color: KColors.focus,
                    selected: _day == _tomorrow,
                    onTap: () => setState(() => _day = _tomorrow),
                  ),
                  ChoicePill(
                    label: otherDay ? fmtShortDate(_day!) : 'Pick a date',
                    icon: Icons.event_rounded,
                    color: KColors.focus,
                    selected: otherDay,
                    onTap: _pickDay,
                  ),
                  ChoicePill(
                    label: 'No time yet',
                    color: KColors.focus,
                    selected: _day == null,
                    onTap: () => setState(() => _day = null),
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                child: at == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(
                          children: [
                            ChoicePill(
                              label: fmtTime(at),
                              icon: Icons.schedule_rounded,
                              color: KColors.focus,
                              selected: true,
                              onTap: _pickTime,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '${roundWhen(at, ClockScope.of(context).now)} – '
                                '${fmtTime(at.add(Duration(minutes: _duration)))}',
                                maxLines: 2,
                                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              const _FieldLabel('Length'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in _lengths)
                    ChoicePill(
                      label: roundLength(m),
                      color: KColors.focus,
                      selected: _duration == m,
                      onTap: () => setState(() => _duration = m),
                    ),
                ],
              ),
              const _FieldLabel('How it went'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in RoundResult.values)
                    ChoicePill(
                      label: r.label,
                      icon: resultLook(r).$1,
                      color: resultLook(r).$2,
                      selected: _result == r,
                      onTap: () => setState(() => _result = r),
                    ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                child: suggestion == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: _MoveRow(
                          stage: suggestion,
                          value: _move,
                          onChanged: (v) => setState(() => _move = v),
                        ),
                      ),
              ),
              const _FieldLabel('With'),
              TextField(
                controller: _withWhom,
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                decoration: _field(context, 'Name and role, like Priya, engineering manager'),
              ),
              const _FieldLabel('Meeting link'),
              TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: _field(context, 'meet.google.com/…'),
              ),
              const _FieldLabel('Topics'),
              TextField(
                controller: _topics,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: _field(context, 'Goroutines, channels, REST APIs'),
              ),
              const SizedBox(height: 6),
              Text(
                'Separate them with commas. They become your last-minute checklist.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted),
              ),
              const _FieldLabel('Notes'),
              TextField(
                controller: _notes,
                minLines: 2,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: _field(context, 'What they asked, how you felt, what to fix'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
          child: Row(
            children: [
              if (!_isNew)
                TallPill(label: 'Delete', icon: Icons.delete_outline_rounded, color: KColors.danger, onTap: _delete),
              const Spacer(),
              TallPill(
                label: _isNew ? 'Add round' : 'Save',
                icon: Icons.check_rounded,
                color: KColors.study,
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

/// "Also move the application to Offer", with a switch.
class _MoveRow extends StatelessWidget {
  const _MoveRow({required this.stage, required this.value, required this.onChanged});

  final AppStage stage;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final color = stageColor(stage);
    return Material(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          child: Row(
            children: [
              IconBubble(icon: stageIcon(stage), color: color, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Also move the application to ${stage.label}',
                  style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Switch(value: value, activeThumbColor: color, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small caps label over a field.
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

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
