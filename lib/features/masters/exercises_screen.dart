import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../domain/exercise_book.dart';
import '../../domain/masters.dart';
import '../../domain/training.dart';
import '../../domain/training_types.dart';
import '../figures/exercise_figure.dart';
import '../interviews/interview_widgets.dart' show ChoicePill, InterviewLabel, TallPill;
import '../prep/track_screen.dart' show prepRoute;
import 'exercise_editor.dart';
import 'exercise_writes.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';

/// Every exercise: the built-in ones, with your changes, and your own.
/// Search, filter by muscle group (and by equipment, once yours have some),
/// tap one to edit it, press and hold for quick changes, and swipe one of
/// yours away to delete it. Hidden exercises wait in a group of their own
/// at the end.
class ExercisesScreen extends StatefulWidget {
  const ExercisesScreen({super.key});

  static Route<void> route() => prepRoute(const ExercisesScreen());

  @override
  State<ExercisesScreen> createState() => _ExercisesScreenState();
}

class _ExercisesScreenState extends State<ExercisesScreen> {
  late final MastersController _masters = MastersScope.of(context);
  final _query = TextEditingController();

  /// The muscle group shown alone, or null for all; [_none] for yours
  /// without one.
  Object? _muscle;
  String? _equipment;

  /// Exercises swiped away, left out until the list catches up.
  final _gone = <String>{};

  static const _none = 'none';

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _add([String? name]) => showExerciseMasterEditor(context, name: name);

  void _delete(ExerciseEntry e) {
    setState(() => _gone.add(e.id));
    _masters.deleteExercise(e.id);
    showKSnack(
      context,
      'Deleted ${e.name}',
      icon: Icons.delete_outline_rounded,
      onAction: () {
        _gone.remove(e.id);
        _masters.restoreExercise(e.id);
      },
    );
  }

  /// The list, as widgets with the space under each.
  List<(Widget, double)> _items(ExerciseBook book) {
    final yours = book.yoursCount, changed = book.changedCount;
    final out = <(Widget, double)>[
      (
        MasterHeader(
          title: 'Exercises',
          subtitle: [
            '${book.builtInCount} built in',
            '$yours yours',
            if (changed > 0) '$changed changed',
          ].join(' · '),
          onAdd: _add,
          addLabel: 'Add an exercise',
        ),
        14,
      ),
      (MasterSearchField(controller: _query, hint: 'Search exercises'), 10),
    ];
    _gone.removeWhere((id) => book.byId(id) == null);
    final q = normalizeName(_query.text);
    final found = [
      for (final e in book.entries)
        if (!_gone.contains(e.id) && e.matches(q) && (_equipment == null || e.equipment == _equipment)) e,
    ];
    final shown = [for (final e in found) if (!e.hidden) e];
    final counts = <Object, int>{};
    for (final e in shown) {
      counts.update(e.muscle ?? _none, (n) => n + 1, ifAbsent: () => 1);
    }
    out.add((
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          children: [
            ChoicePill(
              label: 'All · ${shown.length}',
              color: KColors.workout,
              selected: _muscle == null,
              onTap: () => setState(() => _muscle = null),
            ),
            for (final m in <Object>[...Muscle.values, _none])
              if (counts[m] != null || m == _muscle) ...[
                const SizedBox(width: 8),
                ChoicePill(
                  label: '${_groupLabel(m)} · ${counts[m] ?? 0}',
                  color: KColors.workout,
                  selected: _muscle == m,
                  onTap: () => setState(() => _muscle = _muscle == m ? null : m),
                ),
              ],
          ],
        ),
      ),
      10,
    ));
    // Equipment comes from your own exercises; the built-in ones don't say.
    final kit = {for (final e in book.yours) ?e.equipment};
    if (kit.isNotEmpty || _equipment != null) {
      out.add((
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              ChoicePill(
                label: 'Any equipment',
                color: KColors.workout,
                selected: _equipment == null,
                onTap: () => setState(() => _equipment = null),
              ),
              for (final e in Equipment.all)
                if (kit.contains(e) || e == _equipment) ...[
                  const SizedBox(width: 8),
                  ChoicePill(
                    label: Equipment.label(e),
                    color: KColors.workout,
                    selected: _equipment == e,
                    onTap: () => setState(() => _equipment = _equipment == e ? null : e),
                  ),
                ],
            ],
          ),
        ),
        10,
      ));
    }
    out.add((const SizedBox.shrink(), 6));
    for (final m in <Object>[...Muscle.values, _none]) {
      if (_muscle != null && _muscle != m) continue;
      final list = [for (final e in shown) if ((e.muscle ?? _none) == m) e];
      if (list.isEmpty) continue;
      out.add((InterviewLabel('${_groupLabel(m)} · ${list.length}'), 0));
      out.add((_ExerciseGroup(key: ValueKey('group-$m'), entries: list, onDelete: _delete), 16));
    }
    final hidden = [for (final e in found) if (e.hidden) e];
    if (_muscle == null && hidden.isNotEmpty) {
      out.add((InterviewLabel('Hidden · ${hidden.length}'), 0));
      out.add((_ExerciseGroup(key: const ValueKey('group-hidden'), entries: hidden, onDelete: _delete), 16));
    }
    final typed = _query.text.trim();
    if (typed.isNotEmpty && book.exact(typed) == null) {
      out.add((
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                found.isEmpty ? 'No exercise called "$typed" yet' : 'Not the one you meant?',
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TallPill(
                  label: 'Add "$typed"',
                  icon: Icons.add_rounded,
                  color: KColors.workout,
                  filled: true,
                  wrap: true,
                  onTap: () => _add(typed),
                ),
              ),
            ],
          ),
        ),
        12,
      ));
    }
    return out;
  }

  static String _groupLabel(Object m) => m is Muscle ? m.label : 'No muscle group';

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: _masters,
          builder: (context, _) {
            final items = _items(_masters.exerciseBook);
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final (item, gap) = items[i];
                return Padding(
                  padding: EdgeInsets.only(bottom: gap),
                  child: i < 6 ? StaggeredEntrance(index: i, child: item) : item,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// One group of exercises in a card.
class _ExerciseGroup extends StatelessWidget {
  const _ExerciseGroup({super.key, required this.entries, required this.onDelete});

  final List<ExerciseEntry> entries;
  final ValueChanged<ExerciseEntry> onDelete;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          children: [
            for (final e in entries)
              MasterSwipe(
                key: ValueKey('exercise-${e.id}'),
                id: e.id,
                enabled: e.isYours,
                onDelete: () => onDelete(e),
                child: ExerciseRow(entry: e),
              ),
          ],
        ),
      );
}

/// One exercise in a list: its figure, name, how it is measured and what a
/// plan starts it with. Tap to edit it; press and hold for quick changes.
class ExerciseRow extends StatelessWidget {
  const ExerciseRow({super.key, required this.entry});

  final ExerciseEntry entry;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final e = entry;
    final (badge, color) = e.isYours
        ? ('Yours', KColors.success)
        : e.isEdited
            ? ('Changed', KColors.focus)
            : ('Built in', KColors.workout);
    final details = [
      e.kind.label,
      ExerciseDraft.ofEntry(e).summary,
      if (e.equipment case final kit?) Equipment.label(kit),
    ].join(' · ');
    return Semantics(
      onLongPressHint: 'Quick changes',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showExerciseMasterEditor(context, entry: e),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          showGlassSheet<void>(
            context,
            tint: KColors.workout,
            builder: (_) => _ExerciseActions(host: context, entry: e),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Opacity(
                opacity: e.hidden ? 0.5 : 1,
                child: ExerciseThumb(exercise: e.name, size: 40, opensInfo: false),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          e.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        MasterBadge(badge, color: color),
                      ],
                    ),
                    const SizedBox(height: 2),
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
      ),
    );
  }
}

/// Quick changes from a long press: edit, hide or show, copy, reset and
/// delete.
class _ExerciseActions extends StatelessWidget {
  const _ExerciseActions({required this.host, required this.entry});

  /// The list's context, which stays after this sheet closes.
  final BuildContext host;
  final ExerciseEntry entry;

  Future<void> _hide(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final e = entry;
    final hide = !e.hidden;
    await masters.saveExercise(e, ExerciseForm.of(e)..hidden = hide);
    if (!host.mounted) return;
    showKSnack(
      host,
      hide ? 'Hid ${e.name}' : 'Showing ${e.name} again',
      icon: hide ? Icons.visibility_off_rounded : Icons.visibility_rounded,
      onAction: () {
        final now = masters.exerciseBook.byId(e.id);
        if (now != null) masters.saveExercise(now, ExerciseForm.of(now)..hidden = !hide);
      },
    );
  }

  Future<void> _reset(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final b = entry.builtin!;
    await masters.resetExercise(b);
    if (!host.mounted) return;
    showKSnack(
      host,
      '${b.name} is back to how the app has it',
      icon: Icons.restart_alt_rounded,
      onAction: () => masters.undoResetExercise(b),
    );
  }

  Future<void> _delete(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final e = entry;
    await masters.deleteExercise(e.id);
    if (!host.mounted) return;
    showKSnack(host, 'Deleted ${e.name}', icon: Icons.delete_outline_rounded, onAction: () => masters.restoreExercise(e.id));
  }

  @override
  Widget build(BuildContext context) {
    final e = entry;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Row(
            children: [
              ExerciseThumb(exercise: e.name, size: 44, opensInfo: false),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      [?e.muscle?.label, e.kind.label].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TallPill(
                label: 'Edit',
                icon: Icons.edit_rounded,
                color: KColors.workout,
                onTap: () {
                  Navigator.pop(context);
                  showExerciseMasterEditor(host, entry: e);
                },
              ),
              TallPill(
                label: e.hidden ? 'Show' : 'Hide',
                icon: e.hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                color: KColors.focus,
                onTap: () => _hide(context),
              ),
              TallPill(
                label: 'Duplicate',
                icon: Icons.copy_rounded,
                color: KColors.study,
                onTap: () {
                  Navigator.pop(context);
                  showExerciseMasterEditor(host, from: ExerciseForm.copyOf(e));
                },
              ),
              if (e.isChanged)
                TallPill(
                  label: 'Reset to built-in',
                  icon: Icons.restart_alt_rounded,
                  color: KColors.focus,
                  onTap: () => _reset(context),
                ),
              if (e.isYours)
                TallPill(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  color: KColors.danger,
                  onTap: () => _delete(context),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
