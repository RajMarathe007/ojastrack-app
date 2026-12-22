import 'dart:async';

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
import '../../domain/body.dart';
import '../../domain/body_types.dart';
import 'body_controller.dart';
import 'body_widgets.dart';
import 'progress_photos.dart';

/// Opens the weigh-in sheet: a new weigh-in, starting at your last weight,
/// or [entry] to change or delete.
Future<void> showWeighInSheet(BuildContext context, {BodyLogRow? entry}) => showGlassSheet<void>(
      context,
      tint: bodyColor,
      builder: (_) => WeighInSheet(entry: entry),
    );

/// Fast entry: a big number to type or nudge by 0.1 kg (hold to repeat),
/// when it was, waist and body fat folded away, a note and progress photos.
class WeighInSheet extends StatefulWidget {
  const WeighInSheet({super.key, this.entry});

  final BodyLogRow? entry;

  @override
  State<WeighInSheet> createState() => _WeighInSheetState();
}

class _WeighInSheetState extends State<WeighInSheet> {
  static const minKg = 20.0, maxKg = 300.0;

  late final BodyController _body;
  late final TextEditingController _kg;
  late final TextEditingController _waist;
  late final TextEditingController _fat;
  late final TextEditingController _note;
  final _kgFocus = FocusNode();
  late bool _more;

  /// Null means "now".
  DateTime? _at;
  final _pending = <(BodyPose, PreparedPhoto)>[];
  Timer? _repeat;
  bool _busy = false;

  /// [v] with at most two decimals and no trailing zeros ("84", "84.5",
  /// "84.25"), so the box shows what it can keep and stays editable.
  static String _num(double? v) => v == null ? '' : v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  /// A weight as the box starts with it: one decimal, or two when it has
  /// them, so saving an unchanged weigh-in does not round it.
  static String _kgText(double kg) {
    final two = kg.toStringAsFixed(2);
    return two.endsWith('0') ? kg.toStringAsFixed(1) : two;
  }

  static double? _parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  /// Up to three digits and two decimals, with a point or a comma.
  static final _decimal = TextInputFormatter.withFunction(
    (old, next) => RegExp(r'^\d{0,3}([.,]\d{0,2})?$').hasMatch(next.text) ? next : old,
  );

  @override
  void initState() {
    super.initState();
    _body = BodyScope.of(context);
    final e = widget.entry;
    _kg = TextEditingController(text: _kgText(e?.weightKg ?? _body.startWeight));
    _waist = TextEditingController(text: _num(e?.waistCm));
    _fat = TextEditingController(text: _num(e?.bodyFatPct));
    _note = TextEditingController(text: e?.note ?? '');
    _more = e?.waistCm != null || e?.bodyFatPct != null;
    _at = e?.loggedAt;
    // Typing replaces the number rather than adding to it.
    _kgFocus.addListener(() {
      if (!_kgFocus.hasFocus) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _kg.selection = TextSelection(baseOffset: 0, extentOffset: _kg.text.length);
      });
    });
  }

  @override
  void dispose() {
    _repeat?.cancel();
    _kgFocus.dispose();
    _kg.dispose();
    _waist.dispose();
    _fat.dispose();
    _note.dispose();
    super.dispose();
  }

  double? get _weight {
    final v = _parse(_kg.text);
    return v == null || v < minKg || v > maxKg ? null : v;
  }

  /// The optional measurement in [c], or null when empty; NaN when it is out
  /// of [min]..[max].
  double? _measure(TextEditingController c, double min, double max) {
    if (c.text.trim().isEmpty) return null;
    final v = _parse(c.text);
    return v == null || v < min || v > max ? double.nan : v;
  }

  double? get _waistCm => _measure(_waist, 30, 250);
  double? get _fatPct => _measure(_fat, 2, 75);

  bool get _valid => _weight != null && !(_waistCm?.isNaN ?? false) && !(_fatPct?.isNaN ?? false);

  void _step(double delta) {
    final base = _parse(_kg.text) ?? _body.startWeight;
    final v = (base + delta).clamp(minKg, maxKg);
    final text = v.toStringAsFixed(1);
    HapticFeedback.selectionClick();
    setState(() => _kg.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)));
  }

  void _hold(double delta) {
    _repeat?.cancel();
    _repeat = Timer.periodic(const Duration(milliseconds: 90), (_) => _step(delta));
  }

  void _release() => _repeat?.cancel();

  Future<void> _pickWhen() async {
    final now = ClockScope.of(context).now;
    final base = _at == null || _at!.isAfter(now) ? now : _at!;
    // Reaches back far enough for an old reading being edited.
    final earliest = DateTime(now.year - 5);
    final day = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: base.isBefore(earliest) ? DateTime(base.year, base.month, base.day) : earliest,
      lastDate: now,
    );
    if (day == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (t == null || !mounted) return;
    final at = DateTime(day.year, day.month, day.day, t.hour, t.minute);
    setState(() => _at = at.isAfter(now) ? now : at);
  }

  Future<void> _addPhoto() async {
    FocusScope.of(context).unfocus();
    final picked = await pickProgressPhoto(context);
    if (picked != null && mounted) setState(() => _pending.add(picked));
  }

  Future<void> _save() async {
    final kg = _weight;
    if (kg == null || !_valid || _busy) return;
    _busy = true;
    HapticFeedback.mediumImpact();
    final e = widget.entry;
    final at = _at ?? _body.now;
    final String id;
    final List<String> photos;
    try {
      (id, photos) = await _body.save(
        entry: e,
        weightKg: kg,
        at: at,
        waistCm: _waistCm,
        bodyFatPct: _fatPct,
        note: _note.text,
        photos: [..._pending],
      );
    } finally {
      // A failed save keeps nothing and leaves the sheet open to try again.
      _busy = false;
    }
    if (!mounted) return;
    final body = _body;
    showKSnack(
      context,
      e != null ? 'Weigh-in updated' : 'Weighed in at ${fmtKg(kg)}',
      icon: Icons.monitor_weight_rounded,
      onAction: e != null
          ? null
          : () {
              body.remove(id);
              for (final p in photos) {
                body.removePhoto(p);
              }
            },
    );
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final e = widget.entry!;
    final body = _body;
    HapticFeedback.mediumImpact();
    await body.remove(e.id);
    if (!mounted) return;
    showKSnack(context, 'Removed ${fmtKg(e.weightKg)}',
        icon: Icons.delete_outline_rounded, onAction: () => body.restore(e.id));
    Navigator.pop(context);
  }

  /// How the number compares with your last weigh-in.
  String? _hint() {
    final e = widget.entry;
    final v = _weight;
    if (v == null) return 'Enter a weight between 20 and 300 kg';
    if (e != null) return e.source == BodySource.health ? 'Read from Samsung Health' : null;
    final last = _body.latest;
    if (last == null) return 'Your first weigh-in starts your trend';
    final gap = daysBetween(last.day, _body.today);
    final when = gap == 0
        ? 'earlier today'
        : gap == 1
            ? 'yesterday'
            : 'on ${fmtShortDate(last.day)}';
    final d = v - last.weightKg;
    return d.abs() < 0.05 ? 'Same as $when' : '${fmtKgChange(d)} since $when';
  }

  String _whenText(DateTime now) {
    final at = _at;
    if (at == null) return 'Now';
    return '${dayLabel(at, now)}, ${fmtTime(at)}';
  }

  InputDecoration _box(BuildContext context, {String? label, String? hint, String? suffix, String? helper, String? error}) {
    final k = context.k;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      helperText: helper,
      errorText: error,
      counterText: '',
      isDense: true,
      // Without a label the box keeps a comfortable height to tap.
      contentPadding: label == null ? const EdgeInsets.symmetric(horizontal: 14, vertical: 14) : null,
      filled: true,
      fillColor: k.track,
      // A filled box with no line: the label floats inside it.
      border: UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final isEdit = widget.entry != null;
    final now = ClockScope.of(context).now;
    final trend = _body.trendKg;
    final kg = _weight;
    final hint = _hint();
    final existing = isEdit
        ? (_body.photosFor(widget.entry!.id)..sort((a, b) => (a.pose?.index ?? 9).compareTo(b.pose?.index ?? 9)))
        : const <PhotoRow>[];
    final lastWaist = _body.lastWaist?.waistCm;
    final lastFat = _body.lastBodyFat?.bodyFatPct;
    final waistBad = _waistCm?.isNaN ?? false;
    final fatBad = _fatPct?.isNaN ?? false;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text(isEdit ? 'Edit weigh-in' : 'Weigh in',
              style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          Text(
            isEdit
                ? '${dayLabel(widget.entry!.loggedAt, now)} · ${fmtTime(widget.entry!.loggedAt)}'
                : trend == null
                    ? 'Starts at your profile weight'
                    : 'Trend ${fmtKg(trend)}',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _StepButton(
                icon: Icons.remove_rounded,
                label: 'Less 0.1 kg',
                onTap: () => _step(-0.1),
                onHold: () => _hold(-0.1),
                onRelease: _release,
              ),
              Expanded(
                // The number shrinks rather than overflow with large text.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      IntrinsicWidth(
                        child: TextField(
                          key: const ValueKey('weigh-in-kg'),
                          controller: _kg,
                          focusNode: _kgFocus,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [_decimal],
                          textAlign: TextAlign.center,
                          style: numberStyle(context, 56),
                          cursorColor: bodyColor,
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            hintText: '0.0',
                          ),
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _kgFocus.unfocus(),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text('kg', style: context.text.titleLarge?.copyWith(color: k.inkMuted)),
                    ],
                  ),
                ),
              ),
              _StepButton(
                icon: Icons.add_rounded,
                label: 'More 0.1 kg',
                onTap: () => _step(0.1),
                onHold: () => _hold(0.1),
                onRelease: _release,
              ),
            ],
          ),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: context.text.bodySmall?.copyWith(
                color: kg == null ? KColors.danger : k.inkMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 14),
          _Row(
            icon: Icons.schedule_rounded,
            title: 'When',
            value: _whenText(now),
            onTap: _pickWhen,
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_more
                ? _Row(
                    icon: Icons.straighten_rounded,
                    title: 'Waist and body fat',
                    value: 'Optional',
                    trailing: Icons.add_rounded,
                    onTap: () => setState(() => _more = true),
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('weigh-in-waist'),
                            controller: _waist,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [_decimal],
                            decoration: _box(
                              context,
                              label: 'Waist',
                              suffix: 'cm',
                              helper: lastWaist == null ? 'At the navel' : 'Last ${_num(lastWaist)} cm',
                              error: waistBad ? '30 to 250 cm' : null,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            key: const ValueKey('weigh-in-fat'),
                            controller: _fat,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [_decimal],
                            decoration: _box(
                              context,
                              label: 'Body fat',
                              suffix: '%',
                              helper: lastFat == null ? 'From a smart scale' : 'Last ${_num(lastFat)}%',
                              error: fatBad ? '2 to 75%' : null,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('weigh-in-note'),
            controller: _note,
            maxLength: 120,
            minLines: 1,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            style: context.text.bodyMedium,
            decoration: _box(context, hint: 'Note (optional), such as “after travel”'),
          ),
          const SizedBox(height: 6),
          _Row(
            icon: Icons.add_a_photo_rounded,
            title: 'Add progress photo',
            subtitle: _pending.isEmpty
                ? 'Stays on this phone and in your backups'
                : '${_pending.length} to keep when you save',
            onTap: _addPhoto,
          ),
          if (existing.isNotEmpty || _pending.isNotEmpty)
            SizedBox(
              height: 96,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final p in existing)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: PoseThumb(photo: p, width: 66, hero: false),
                    ),
                  for (final (i, (pose, photo)) in _pending.indexed)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _PendingThumb(
                        pose: pose,
                        photo: photo,
                        onRemove: () => setState(() => _pending.removeAt(i)),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 14),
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
                opacity: _valid ? 1 : 0.45,
                child: SizedBox(
                  height: 44,
                  child: PillButton(
                    label: isEdit || kg == null ? 'Save' : 'Save ${fmtKg(kg)}',
                    icon: Icons.check_rounded,
                    color: bodyColor,
                    filled: true,
                    onTap: _save,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A round − or + that steps once on a tap and keeps stepping while held.
class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.onHold,
    required this.onRelease,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback onHold;
  final VoidCallback onRelease;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: GestureDetector(
          onLongPressStart: (_) => onHold(),
          onLongPressEnd: (_) => onRelease(),
          onLongPressCancel: onRelease,
          child: Material(
            color: context.k.track,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox.square(dimension: 52, child: Icon(icon, size: 26, color: context.k.ink)),
            ),
          ),
        ),
      );
}

/// A tappable row: an icon, a title (with a line under it, or its value on
/// the right) and a chevron.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.onTap,
    this.value,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? value;
  final String? subtitle;
  final VoidCallback onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final value = this.value;
    final subtitle = this.subtitle;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Row(
            children: [
              IconBubble(icon: icon, color: bodyColor, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: context.text.titleSmall),
                    if (subtitle != null)
                      Text(subtitle, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
              const SizedBox(width: 2),
              Icon(trailing ?? Icons.chevron_right_rounded, color: k.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// A photo picked in the sheet, kept when you save; × drops it.
class _PendingThumb extends StatelessWidget {
  const _PendingThumb({required this.pose, required this.photo, required this.onRemove});

  final BodyPose pose;
  final PreparedPhoto photo;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 66,
        height: 88,
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.memory(photo.thumb, fit: BoxFit.cover, gaplessPlayback: true),
              ),
            ),
            Positioned(
              left: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.48),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(pose.label,
                    style: context.text.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
            ),
            Positioned(
              right: -4,
              top: -4,
              child: IconButton(
                tooltip: 'Remove photo',
                onPressed: onRemove,
                icon: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      );
}
