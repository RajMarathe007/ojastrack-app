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
import '../prep/prep_controller.dart';
import '../prep/prep_widgets.dart' show confirm, trackIcon;
import 'interview_widgets.dart';
import 'interviews_controller.dart';

/// Adds an application, or edits [app]; a new one can start at [stage].
/// Returns the application's id once saved.
Future<String?> showApplicationSheet(BuildContext context, {ApplicationRow? app, AppStage? stage}) =>
    showGlassSheet<String>(
      context,
      tall: true,
      tint: KColors.study,
      builder: (_) => ApplicationSheet(app: app, stage: stage),
    );

/// Role ideas offered while the role is empty.
const _roleIdeas = ['Backend engineer', 'Go developer', 'Software engineer'];

/// The form for one job application: company and role, stage, when you
/// applied, where you found it, location, link, the Prep track to practise
/// with, and notes.
class ApplicationSheet extends StatefulWidget {
  const ApplicationSheet({super.key, this.app, this.stage});

  /// The application to edit; null adds a new one.
  final ApplicationRow? app;

  /// The stage a new application starts at.
  final AppStage? stage;

  @override
  State<ApplicationSheet> createState() => _ApplicationSheetState();
}

class _ApplicationSheetState extends State<ApplicationSheet> {
  late final InterviewsController _ctrl = InterviewsScope.of(context);
  late final PrepController? _prep = context.getInheritedWidgetOfExactType<PrepScope>()?.notifier;
  late final DateTime _today = dayOf(ClockScope.of(context).now);

  late final _company = TextEditingController(text: widget.app?.company);
  late final _role = TextEditingController(text: widget.app?.role);
  late final _location = TextEditingController(text: widget.app?.location);
  late final _link = TextEditingController(text: widget.app?.link);
  late final _notes = TextEditingController(text: widget.app?.notes);

  late AppStage _stage = widget.app?.stage ?? widget.stage ?? AppStage.applied;
  late String? _appliedDay =
      widget.app?.appliedDay ?? (_isNew && _stage != AppStage.wishlist ? dateKey(_today) : null);
  late String? _source = widget.app?.source;
  late String? _trackId = _isNew ? _prep?.currentTrack?.id : widget.app?.trackId;
  bool _saving = false;

  bool get _isNew => widget.app == null;

  @override
  void dispose() {
    for (final c in [_company, _role, _location, _link, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  ApplicationDraft get _draft {
    final prep = _prep;
    return ApplicationDraft(
      company: _company.text,
      role: _role.text,
      stage: _stage,
      appliedDay: _stage == AppStage.wishlist ? null : _appliedDay,
      link: _link.text,
      source: _source,
      location: _location.text,
      notes: _notes.text,
      // A track deleted meanwhile is let go.
      trackId: prep != null && prep.trackById(_trackId) == null ? null : _trackId,
    );
  }

  void _setStage(AppStage s) => setState(() {
        _stage = s;
        if (s != AppStage.wishlist) _appliedDay ??= dateKey(_today);
      });

  Future<void> _save() async {
    final draft = _draft;
    if (!draft.isValid) {
      showKSnack(context, 'Add the company and the role', icon: Icons.edit_rounded);
      return;
    }
    if (_saving) return;
    _saving = true;
    HapticFeedback.mediumImpact();
    final nav = Navigator.of(context);
    final route = ModalRoute.of(context);
    final String id;
    if (_isNew) {
      id = await _ctrl.addApplication(draft);
    } else {
      id = widget.app!.id;
      await _ctrl.updateApplication(widget.app!, draft);
    }
    // If the sheet was swiped away while saving, popping now would close
    // the screen under it instead.
    if (!mounted || !(route?.isCurrent ?? false)) return;
    showKSnack(context, _isNew ? 'Added ${draft.tidy.company}' : 'Saved', icon: Icons.work_rounded);
    nav.pop(id);
  }

  Future<void> _delete() async {
    final a = widget.app!;
    if (!await confirm(context, 'Delete this application?', '${a.company}, with its rounds.', 'Delete')) return;
    final at = await _ctrl.deleteApplication(a);
    if (!mounted) return;
    showKSnack(
      context,
      'Deleted ${a.company}',
      icon: Icons.delete_outline_rounded,
      onAction: () => _ctrl.restoreApplication(a.id, at),
    );
    Navigator.pop(context);
  }

  Future<void> _pickDay() async {
    final current = _appliedDay == null ? _today : parseDateKey(_appliedDay!);
    final initial = current.isAfter(_today) ? _today : current;
    final first = DateTime(_today.year - 2);
    // An application from longer ago still opens on its own day; the
    // picker refuses to open on a day outside its range.
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: initial.isBefore(first) ? initial : first,
      lastDate: _today,
    );
    if (picked != null) setState(() => _appliedDay = dateKey(picked));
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
    final tracks = _prep?.orderedTracks ?? const <PrepTrackRow>[];
    final yesterday = dateKey(_today.subtract(const Duration(days: 1)));
    final otherDay = _appliedDay != null && _appliedDay != dateKey(_today) && _appliedDay != yesterday;
    final valid = _draft.isValid;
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
                  _isNew ? 'New application' : 'Edit application',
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
                  if (_company.text.trim().isEmpty)
                    const IconBubble(icon: Icons.business_rounded, color: KColors.study, size: 56)
                  else
                    CompanyAvatar(company: _company.text, size: 56),
                  const SizedBox(width: 14),
                  Expanded(
                    child: TextField(
                      controller: _company,
                      autofocus: _isNew,
                      maxLength: companyMaxLength,
                      textCapitalization: TextCapitalization.words,
                      style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        counterText: '',
                        hintText: 'Company',
                        hintStyle: context.text.titleLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.6)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _role,
                maxLength: roleMaxLength,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: _field(context, 'Role, like Backend engineer (Go)'),
              ),
              if (_role.text.isEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final r in _roleIdeas)
                      TallPill(
                        label: r,
                        color: KColors.study,
                        onTap: () => setState(() => _role.text = r),
                      ),
                  ],
                ),
              ],
              const _FieldLabel('Stage'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in AppStage.values)
                    ChoicePill(
                      label: s.label,
                      icon: stageIcon(s),
                      color: stageColor(s),
                      selected: _stage == s,
                      onTap: () => _setStage(s),
                    ),
                ],
              ),
              if (_stage != AppStage.wishlist) ...[
                const _FieldLabel('Applied'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoicePill(
                      label: 'Today',
                      color: KColors.study,
                      selected: _appliedDay == dateKey(_today),
                      onTap: () => setState(() => _appliedDay = dateKey(_today)),
                    ),
                    ChoicePill(
                      label: 'Yesterday',
                      color: KColors.study,
                      selected: _appliedDay == yesterday,
                      onTap: () => setState(() => _appliedDay = yesterday),
                    ),
                    ChoicePill(
                      label: otherDay ? fmtShortDate(parseDateKey(_appliedDay!)) : 'Pick a date',
                      icon: Icons.event_rounded,
                      color: KColors.study,
                      selected: otherDay,
                      onTap: _pickDay,
                    ),
                  ],
                ),
              ],
              const _FieldLabel('Found on'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in jobSources)
                    ChoicePill(
                      label: s,
                      color: KColors.focus,
                      selected: _source == s,
                      onTap: () => setState(() => _source = _source == s ? null : s),
                    ),
                ],
              ),
              const _FieldLabel('Location'),
              TextField(
                controller: _location,
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                decoration: _field(context, 'Pune, Bengaluru, remote'),
              ),
              const _FieldLabel('Job link'),
              TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: _field(context, 'https://…'),
              ),
              if (tracks.isNotEmpty) ...[
                const _FieldLabel('Practise with'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final t in tracks)
                      ChoicePill(
                        label: t.name,
                        icon: trackIcon(t.iconKey),
                        color: KColors.study,
                        selected: _trackId == t.id,
                        onTap: () => setState(() => _trackId = t.id),
                      ),
                    ChoicePill(
                      label: 'No track',
                      color: KColors.study,
                      selected: _trackId == null || _prep?.trackById(_trackId) == null,
                      onTap: () => setState(() => _trackId = null),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Its flash cards make your mock interviews for this job.',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                ),
              ],
              const _FieldLabel('Notes'),
              TextField(
                controller: _notes,
                minLines: 2,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: _field(context, 'Salary range, the team, what they asked'),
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
              AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: valid ? 1 : 0.45,
                child: TallPill(
                  label: _isNew ? 'Add application' : 'Save',
                  icon: Icons.check_rounded,
                  color: KColors.study,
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
