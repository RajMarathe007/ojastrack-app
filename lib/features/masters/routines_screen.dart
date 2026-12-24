import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/routines.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../interviews/interview_widgets.dart' show InterviewLabel, TallPill;
import '../prep/track_screen.dart' show prepRoute;
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';
import 'routine_editor.dart';
import 'routine_sheets.dart';
import 'routine_writes.dart';

/// Opens a new routine made from the plan of [day] (your activities that
/// day, at their times), for you to name and save.
void saveDayAsRoutine(BuildContext context, DateTime day, List<RoutineItemDraft> items) {
  Navigator.of(context).push(RoutineEditorScreen.route(
    from: RoutineForm(name: '${DayMask.longNames[day.weekday - 1]} routine', days: routineDaysFor(day.weekday), items: items),
  ));
}

/// Day templates: the built-in Starter routine, shaped around your rhythm,
/// and your own routines. Apply one to add its items to your plan on the
/// days you choose or on one date; copy the Starter routine, or a day of
/// your plan, into a routine of your own to change it.
class RoutinesScreen extends StatefulWidget {
  const RoutinesScreen({super.key});

  static Route<void> route() => prepRoute(const RoutinesScreen());

  @override
  State<RoutinesScreen> createState() => _RoutinesScreenState();
}

class _RoutinesScreenState extends State<RoutinesScreen> {
  late final MastersController _masters = MastersScope.of(context);

  /// Routines swiped away, left out until the list catches up.
  final _gone = <String>{};

  List<RoutineItemDraft> _starter(ProfileRow p) =>
      starterItems(wakeMin: p.wakeMin, sleepMin: p.sleepMin, activity: p.activityLevel);

  Future<void> _fromDay() async {
    final today = TodayScope.of(context);
    final now = ClockScope.of(context).now;
    final weekday = await pickWeekday(
      context,
      title: 'Save a day as a routine',
      body: 'Copies that day\'s plan, at its times. Pick the day of the week:',
      count: (d) => today.planOn(nextWeekday(now, d)).length,
    );
    if (weekday == null || !mounted) return;
    final day = nextWeekday(now, weekday);
    saveDayAsRoutine(context, day, itemsOfDay(today.planOn(day)));
  }

  Future<void> _copyStarter(ProfileRow p) async {
    final items = _starter(p);
    final weekday = await pickWeekday(
      context,
      title: 'Copy the Starter routine',
      body: 'Some of its items are on some days only. Pick the day to copy:',
      count: (d) => itemsOnWeekday(items, d).length,
    );
    if (weekday == null || !mounted) return;
    Navigator.of(context).push(RoutineEditorScreen.route(
      from: RoutineForm(
        name: 'Starter, ${DayMask.longNames[weekday - 1]}',
        days: routineDaysFor(weekday),
        items: itemsOnWeekday(items, weekday),
      ),
    ));
  }

  void _add(ProfileRow? p) {
    HapticFeedback.selectionClick();
    showGlassSheet<void>(
      context,
      tint: KColors.routine,
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text('New routine', style: sheet.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TallPill(
                  label: 'Start empty',
                  icon: Icons.add_rounded,
                  color: KColors.routine,
                  wrap: true,
                  onTap: () {
                    Navigator.pop(sheet);
                    Navigator.of(context).push(RoutineEditorScreen.route());
                  },
                ),
                TallPill(
                  label: 'From a day of your plan',
                  icon: Icons.today_rounded,
                  color: KColors.routine,
                  wrap: true,
                  onTap: () {
                    Navigator.pop(sheet);
                    _fromDay();
                  },
                ),
                if (p != null)
                  TallPill(
                    label: 'Copy the Starter routine',
                    icon: Icons.copy_rounded,
                    color: KColors.routine,
                    wrap: true,
                    onTap: () {
                      Navigator.pop(sheet);
                      _copyStarter(p);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _delete(RoutineRow r) {
    setState(() => _gone.add(r.id));
    _masters.deleteRoutine(r.id).then((at) {
      if (!mounted) return;
      showKSnack(
        context,
        'Deleted ${r.name}',
        icon: Icons.delete_outline_rounded,
        onAction: () {
          _gone.remove(r.id);
          _masters.restoreRoutine(r.id, at);
        },
      );
    });
  }

  List<(Widget, double)> _items(ProfileRow? profile) {
    final k = context.k;
    _gone.removeWhere((id) => _masters.routineById(id) == null);
    final mine = [for (final r in _masters.routines) if (!_gone.contains(r.id)) r];
    return [
      (
        MasterHeader(
          title: 'Routines',
          subtitle: ['Starter built in', mine.isEmpty ? 'none of yours yet' : '${mine.length} yours'].join(' · '),
          onAdd: () => _add(profile),
          addLabel: 'Add a routine',
        ),
        10,
      ),
      (
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'A routine adds its items to your plan in one go: on the days you choose, or once on a date. '
            'What your plan already has is left out, and nothing in it changes.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
        ),
        14,
      ),
      if (profile != null) (_StarterCard(items: _starter(profile), profile: profile, onCopy: () => _copyStarter(profile)), 16),
      (InterviewLabel(mine.isEmpty ? 'Yours' : 'Yours · ${mine.length}'), 0),
      if (mine.isEmpty)
        (
          MasterEmpty(
            icon: Icons.view_day_rounded,
            color: KColors.routine,
            title: 'No routines of your own yet',
            body: 'Save a day of your plan as a routine (in the Plan tab, or here), copy the Starter routine, '
                'or start one from scratch.',
            action: 'New routine',
            onAction: () => _add(profile),
          ),
          16,
        )
      else
        for (final r in mine)
          (
            MasterSwipe(
              key: ValueKey('routine-${r.id}'),
              id: r.id,
              onDelete: () => _delete(r),
              child: _RoutineCard(routine: r, items: [for (final i in _masters.itemsOf(r.id)) RoutineItemDraft.ofRow(i)]),
            ),
            12,
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final profile = AppScope.watch(context).profile;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: _masters,
          builder: (context, _) {
            final items = _items(profile);
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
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

/// The built-in Starter routine, for your rhythm: apply it, or copy it.
class _StarterCard extends StatelessWidget {
  const _StarterCard({required this.items, required this.profile, required this.onCopy});

  final List<RoutineItemDraft> items;
  final ProfileRow profile;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final workouts = items
        .where((i) => i.category == KCategory.workout)
        .fold(0, (n, i) => n + DayMask.weekdaysIn(i.days).length);
    return GlassCard(
      tint: k.glow,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBubble(icon: Icons.auto_awesome_rounded, color: k.glow, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Starter routine', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const MasterBadge('Built in', color: KColors.routine),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Shaped around your ${fmtMinutes(profile.wakeMin)} wake-up and ${fmtMinutes(profile.sleepMin)} bedtime, '
            'with $workouts workouts a week. ${routineSummary(items)}.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TallPill(
                label: 'Apply',
                icon: Icons.playlist_add_rounded,
                color: KColors.routine,
                filled: true,
                onTap: () => showRoutineApplySheet(context, name: 'the Starter routine', items: items),
              ),
              TallPill(label: 'Copy to edit', icon: Icons.copy_rounded, color: KColors.routine, onTap: onCopy),
            ],
          ),
        ],
      ),
    );
  }
}

/// One of your routines: its icon, name and items at a glance. Tap to edit
/// it, Apply to add it to your plan, press and hold for quick changes.
class _RoutineCard extends StatelessWidget {
  const _RoutineCard({required this.routine, required this.items});

  final RoutineRow routine;
  final List<RoutineItemDraft> items;

  void _open(BuildContext context) => Navigator.of(context).push(RoutineEditorScreen.route(routineId: routine.id));

  void _apply(BuildContext context) {
    if (items.isEmpty) {
      showKSnack(context, '${routine.name} has no items yet', icon: Icons.view_day_rounded);
      return;
    }
    showRoutineApplySheet(context, name: routine.name, items: items, days: routine.days);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final icon = activityIcons[routine.icon] ?? Icons.view_day_rounded;
    final names = [for (final i in sortedItems(items).take(5)) i.title].join(', ');
    return Semantics(
      onLongPressHint: 'Quick changes',
      child: GlassCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onLongPress: () {
            HapticFeedback.mediumImpact();
            showGlassSheet<void>(
              context,
              tint: KColors.routine,
              builder: (_) => _RoutineActions(host: context, routine: routine, onApply: () => _apply(context)),
            );
          },
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconBubble(icon: icon, color: KColors.routine, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            routine.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            routineSummary(items, days: routine.days),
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
                if (names.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    items.length > 5 ? '$names…' : names,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall,
                  ),
                ],
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TallPill(
                    label: 'Apply',
                    icon: Icons.playlist_add_rounded,
                    color: KColors.routine,
                    onTap: () => _apply(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Quick changes from a long press: apply, edit, copy, move and delete.
class _RoutineActions extends StatelessWidget {
  const _RoutineActions({required this.host, required this.routine, required this.onApply});

  /// The list's context, which stays after this sheet closes.
  final BuildContext host;
  final RoutineRow routine;
  final VoidCallback onApply;

  Future<void> _move(BuildContext context, int by) async {
    Navigator.pop(context);
    final moved = await MastersScope.of(host).moveRoutine(routine.id, by);
    if (!moved && host.mounted) {
      showKSnack(host, by < 0 ? '${routine.name} is already first' : '${routine.name} is already last',
          icon: Icons.swap_vert_rounded);
    }
  }

  Future<void> _duplicate(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final id = await masters.duplicateRoutine(routine);
    if (!host.mounted) return;
    // Undo takes the copy away again.
    showKSnack(host, 'Copied ${routine.name}', icon: Icons.copy_rounded, onAction: () => masters.deleteRoutine(id));
  }

  Future<void> _delete(BuildContext context) async {
    Navigator.pop(context);
    final masters = MastersScope.of(host);
    final at = await masters.deleteRoutine(routine.id);
    if (!host.mounted) return;
    showKSnack(
      host,
      'Deleted ${routine.name}',
      icon: Icons.delete_outline_rounded,
      onAction: () => masters.restoreRoutine(routine.id, at),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text(
              routine.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TallPill(
                  label: 'Apply',
                  icon: Icons.playlist_add_rounded,
                  color: KColors.routine,
                  onTap: () {
                    Navigator.pop(context);
                    onApply();
                  },
                ),
                TallPill(
                  label: 'Edit',
                  icon: Icons.edit_rounded,
                  color: KColors.routine,
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.of(host).push(RoutineEditorScreen.route(routineId: routine.id));
                  },
                ),
                TallPill(label: 'Duplicate', icon: Icons.copy_rounded, color: KColors.study, onTap: () => _duplicate(context)),
                TallPill(label: 'Move up', icon: Icons.arrow_upward_rounded, color: KColors.focus, onTap: () => _move(context, -1)),
                TallPill(
                  label: 'Move down',
                  icon: Icons.arrow_downward_rounded,
                  color: KColors.focus,
                  onTap: () => _move(context, 1),
                ),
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
