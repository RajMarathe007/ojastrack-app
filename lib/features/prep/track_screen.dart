import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/prep.dart';
import '../../domain/prep_types.dart';
import '../../domain/schedule_types.dart';
import '../train/train_widgets.dart' show InfoChip;
import 'prep_controller.dart';
import 'notes_reader.dart';
import 'prep_log_sheets.dart';
import 'prep_sheets.dart';
import 'prep_widgets.dart';

Route<void> prepRoute(Widget page) => PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 450),
      reverseTransitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.05), end: Offset.zero).animate(curved),
            child: child,
          ),
        );
      },
    );

/// One track: progress, pace and finish date, where you are, and every
/// module and lesson (tap the circle to tick one off).
class TrackScreen extends StatefulWidget {
  const TrackScreen({super.key, required this.trackId});

  final String trackId;

  static Route<void> route(String trackId) => prepRoute(TrackScreen(trackId: trackId));

  @override
  State<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends State<TrackScreen> {
  /// Modules opened or closed by hand; the rest follow where you are.
  final _open = <String, bool>{};
  bool _leaving = false;

  Future<void> _menu(String v, PrepTrackRow t) async {
    final prep = PrepScope.of(context);
    switch (v) {
      case 'rename':
        final name = await askText(context, title: 'Rename track', initial: t.name, maxLength: 60);
        if (name != null) await prep.renameTrack(t, name);
      case 'where':
        await showSetCurrent(context, t.id);
      case 'target':
        await _pickTarget(t);
      case 'style':
        final style = await askText(context,
            title: 'How your tutor teaches',
            initial: t.teachingStyle ?? defaultTeachingStyle,
            maxLength: 3000,
            maxLines: 12);
        if (style != null) await prep.setTeachingStyle(t, style.trim() == defaultTeachingStyle.trim() ? null : style);
      case 'roadmap':
        await showRoadmapImport(context, trackId: t.id);
      case 'notes':
        await showNotesImport(context, t.id);
      case 'read':
        await openNotes(context, t.id);
      case 'summary':
        await copyText(context, prep.summaryFor(t.id), 'Copied · ask your AI tutor to turn it into a post');
      case 'module':
        final title = await askText(context, title: 'New module', hint: 'e.g. Generics', action: 'Add');
        if (title != null) await prep.addModule(t.id, title);
      case 'active':
        await prep.setTrackStatus(t, TrackStatus.active);
      case 'next':
        await prep.setTrackStatus(t, TrackStatus.next);
      case 'delete':
        if (!await confirm(context, 'Delete ${t.name}?', 'Its modules, lessons and cards are removed.', 'Delete')) return;
        if (!mounted) return;
        final nav = Navigator.of(context);
        _leaving = true;
        final at = await prep.deleteTrack(t);
        if (mounted) {
          showKSnack(context, '${t.name} deleted',
              icon: Icons.delete_outline_rounded, onAction: () => prep.restoreTrack(t.id, at));
        }
        nav.pop();
    }
  }

  Future<void> _pickTarget(PrepTrackRow t) async {
    final prep = PrepScope.of(context);
    final today = prep.today;
    final current = t.targetDay == null ? null : parseDateKey(t.targetDay!);
    final d = await showDatePicker(
      context: context,
      initialDate: current ?? prep.forecastOf(t.id),
      firstDate: today.add(const Duration(days: 1)),
      lastDate: today.add(const Duration(days: 730)),
      helpText: 'Finish ${t.name} by',
    );
    if (d != null) await prep.setTargetDay(t, d);
  }

  @override
  Widget build(BuildContext context) {
    final prep = PrepScope.of(context);
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: prep,
          builder: (context, _) {
            final t = prep.trackById(widget.trackId);
            if (t == null) {
              if (!_leaving) {
                _leaving = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) Navigator.of(context).maybePop();
                });
              }
              return const SizedBox.shrink();
            }
            final modules = prep.modulesOf(t.id);
            final current = prep.currentLesson(t.id);
            final sections = <Widget>[
              _TopBar(track: t, onMenu: (v) => _menu(v, t)),
              _ProgressCard(track: t, onTarget: () => _pickTarget(t), onSummary: () => _menu('summary', t)),
              if (current != null) _CurrentCard(lesson: current),
              if (modules.isEmpty)
                GlassCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      const IconBubble(icon: Icons.add_rounded, color: KColors.study, size: 50),
                      const SizedBox(height: 10),
                      Text('Add your first module', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text('Or import a roadmap (Word, PDF or Markdown) from the menu.',
                          style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                      const SizedBox(height: 12),
                      PillButton(
                        label: 'Add module',
                        icon: Icons.add_rounded,
                        color: KColors.study,
                        filled: true,
                        onTap: () => _menu('module', t),
                      ),
                    ],
                  ),
                ),
              for (final (i, m) in modules.indexed)
                _ModuleCard(
                  module: m,
                  number: i + 1,
                  current: current,
                  open: _open[m.id] ?? (current?.moduleId == m.id || modules.length <= 2),
                  onToggle: (v) => setState(() => _open[m.id] = v),
                ),
              if (modules.isNotEmpty)
                Center(
                  child: TextButton.icon(
                    onPressed: () => _menu('module', t),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add module'),
                  ),
                ),
              if (prep.itemsOf(t.id).any((l) => l.kind == LessonKind.project))
                _ProjectsCard(projects: [for (final l in prep.itemsOf(t.id)) if (l.kind == LessonKind.project) l]),
            ];
            return ListView(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
              children: [
                for (final (i, s) in sections.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: StaggeredEntrance(index: math.min(i, 8), child: s),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.track, required this.onMenu});

  final PrepTrackRow track;
  final ValueChanged<String> onMenu;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final t = track;
    return Row(
      children: [
        GlassCard(
          radius: 22,
          padding: const EdgeInsets.all(9),
          onTap: () => Navigator.pop(context),
          child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 24),
        ),
        const SizedBox(width: 12),
        EmojiArt(trackPicture(t.name, iconKey: t.iconKey), size: 40, backdrop: KColors.study, fallback: trackIcon(t.iconKey)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              Text(t.status.label, style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        PopupMenuButton<String>(
          icon: Icon(Icons.more_horiz_rounded, color: k.ink),
          onSelected: onMenu,
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'where', child: Text('Set where I am')),
            PopupMenuItem(value: 'target', child: Text(t.targetDay == null ? 'Set a target date' : 'Change target date')),
            const PopupMenuItem(value: 'module', child: Text('Add module')),
            if (PrepScope.of(context).notePagesOf(t.id).isNotEmpty)
              const PopupMenuItem(value: 'read', child: Text('Read notes')),
            const PopupMenuItem(value: 'notes', child: Text('Import notes')),
            const PopupMenuItem(value: 'roadmap', child: Text('Update from a roadmap')),
            const PopupMenuItem(value: 'summary', child: Text('Copy journey summary')),
            const PopupMenuItem(value: 'style', child: Text('Teaching style')),
            const PopupMenuItem(value: 'rename', child: Text('Rename')),
            if (t.status == TrackStatus.next) const PopupMenuItem(value: 'active', child: Text('Study it now')),
            if (t.status == TrackStatus.active) const PopupMenuItem(value: 'next', child: Text('Move to up next')),
            const PopupMenuItem(value: 'delete', child: Text('Delete track')),
          ],
        ),
      ],
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.track, required this.onTarget, required this.onSummary});

  final PrepTrackRow track;
  final VoidCallback onTarget;
  final VoidCallback onSummary;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final p = prep.progressOf(track.id);
    final pace = prep.paceOf(track.id);
    final today = prep.today;
    final forecast = prep.forecastOf(track.id);
    final target = track.targetDay == null ? null : parseDateKey(track.targetDay!);
    final tp = target == null ? null : targetPace(p.left, pace, today, target);
    final minutes = prep.minutesForTrack(track.id);
    final modulesDone = prep.modulesOf(track.id).where((m) {
      final ls = prep.lessonsOf(m.id);
      return ls.isNotEmpty && ls.every((l) => l.doneAt != null);
    }).length;
    return GlassCard(
      tint: KColors.study,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProgressRing(
                fraction: p.frac,
                size: 104,
                stroke: 10,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${(p.frac * 100).round()}%', style: numberStyle(context, 26)),
                    Text('done', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${p.done} of ${p.total}', style: numberStyle(context, 24)),
                    Text('lessons and projects', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      InfoChip('$modulesDone of ${prep.modulesOf(track.id).length} modules'),
                      if (minutes > 0) InfoChip(fmtMins(minutes), icon: Icons.timer_rounded),
                    ]),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (p.complete) ...[
            Row(children: [
              const Icon(Icons.emoji_events_rounded, color: KColors.study),
              const SizedBox(width: 8),
              Expanded(child: Text('Finished. Revision keeps it fresh.', style: context.text.bodyMedium)),
            ]),
            const SizedBox(height: 10),
            PillButton(
              label: 'Copy journey summary',
              icon: Icons.campaign_rounded,
              color: KColors.study,
              filled: true,
              onTap: onSummary,
            ),
          ] else ...[
            _Line(
              icon: Icons.speed_rounded,
              text: pace > 0
                  ? '${_one(pace)} a week lately · done around ${fmtDay(forecast, today)}'
                  : 'At 3 a week you would finish around ${fmtDay(forecast, today)}',
            ),
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTarget,
              child: _Line(
                icon: Icons.flag_rounded,
                color: switch (tp?.state) {
                  TargetPace.behind || TargetPace.passed => KColors.danger,
                  null => null,
                  _ => KColors.success,
                },
                text: switch (tp) {
                  null => 'Set a target date',
                  (state: TargetPace.passed, needPerWeek: _) => 'Target ${fmtDay(target!, today)} has passed: set a new one',
                  (state: TargetPace.behind, :final needPerWeek) =>
                    'Target ${fmtDay(target!, today)}: needs ${_one(needPerWeek)} a week',
                  (state: TargetPace.ahead, needPerWeek: _) => 'Ahead of your target, ${fmtDay(target!, today)}',
                  _ => 'On track for ${fmtDay(target!, today)}',
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _one(double v) => v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1).replaceAll('.0', '');
}

/// The track's projects: done or not, and their links.
class _ProjectsCard extends StatelessWidget {
  const _ProjectsCard({required this.projects});

  final List<PrepLessonRow> projects;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final done = projects.where((p) => p.doneAt != null).length;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            sectionLabel(context, 'PROJECTS'),
            const Spacer(),
            Text('$done of ${projects.length}',
                style: context.text.labelLarge?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800)),
            const SizedBox(width: 8),
          ]),
          const SizedBox(height: 4),
          for (final p in projects)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => showLessonSheet(context, p.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Icon(p.doneAt != null ? Icons.check_circle_rounded : Icons.construction_rounded,
                        size: 20, color: p.doneAt != null ? KColors.study : k.inkMuted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
                    ),
                    if (p.link != null)
                      IconButton(
                        tooltip: 'Copy link',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => copyText(context, p.link!, 'Link copied'),
                        icon: const Icon(Icons.link_rounded, color: KColors.study, size: 20),
                      )
                    else
                      const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color ?? context.k.inkMuted),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: context.text.bodyMedium?.copyWith(color: color))),
          ],
        ),
      );
}

/// Where you are, with the tutor prompt and your progress to copy.
class _CurrentCard extends StatelessWidget {
  const _CurrentCard({required this.lesson});

  final PrepLessonRow lesson;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final l = lesson;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      onTap: () => showLessonSheet(context, l.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const PulsingDot(color: KColors.study, size: 7),
              const SizedBox(width: 2),
              Expanded(child: sectionLabel(context, 'YOU ARE HERE · ${prep.placeOf(l).toUpperCase()}', maxLines: 1)),
            ],
          ),
          const SizedBox(height: 4),
          Text(l.title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          if (pendingLabel(l.kind, l.ticks) case final p?)
            Text(p[0].toUpperCase() + p.substring(1), style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 10),
          if (l.kind == LessonKind.lesson) TickChips(ticks: l.ticks, compact: true, onToggle: (t) => prep.toggleTick(l, t)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PillButton(
                label: 'Copy lesson prompt',
                icon: Icons.auto_awesome_rounded,
                color: KColors.study,
                filled: true,
                onTap: () => copyText(context, prep.promptFor(l), 'Copied · paste it to your AI tutor'),
              ),
              PillButton(
                label: 'Copy progress',
                icon: Icons.content_copy_rounded,
                color: KColors.study,
                onTap: () => copyText(context, prep.progressFor(l.trackId), 'Progress copied'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({
    required this.module,
    required this.number,
    required this.current,
    required this.open,
    required this.onToggle,
  });

  final PrepModuleRow module;
  final int number;
  final PrepLessonRow? current;
  final bool open;
  final ValueChanged<bool> onToggle;

  Future<void> _menu(BuildContext context, String v) async {
    final prep = PrepScope.of(context);
    switch (v) {
      case 'add':
        final title = await askText(context, title: 'New lesson', hint: 'e.g. Struct embedding', action: 'Add', maxLength: 160);
        if (title != null) {
          await prep.addLesson(module.id, title);
          onToggle(true);
        }
      case 'rename':
        final title = await askText(context, title: 'Rename module', initial: module.title);
        if (title != null) await prep.renameModule(module, title);
      case 'delete':
        if (!context.mounted) return;
        if (await confirm(context, 'Delete "${module.title}"?', 'Its lessons and cards are removed.', 'Delete')) {
          await prep.deleteModule(module);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final lessons = prep.lessonsOf(module.id);
    final done = lessons.where((l) => l.doneAt != null).length;
    final complete = lessons.isNotEmpty && done == lessons.length;
    return GlassCard(
      padding: EdgeInsets.zero,
      radius: 22,
      child: Column(
        children: [
          InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onToggle(!open);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: complete ? KColors.study : KColors.study.withValues(alpha: 0.16),
                    ),
                    child: complete
                        ? const Icon(Icons.check_rounded, color: Colors.white, size: 20)
                        : Text('$number', style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800, color: KColors.study)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(module.title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(child: KProgressBar(value: lessons.isEmpty ? 0 : done / lessons.length, color: KColors.study, height: 5)),
                            const SizedBox(width: 10),
                            Text('$done/${lessons.length}', style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 250),
                    child: Icon(Icons.keyboard_arrow_down_rounded, color: k.inkMuted),
                  ),
                  PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert_rounded, color: k.inkMuted, size: 20),
                    onSelected: (v) => _menu(context, v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'add', child: Text('Add lesson')),
                      PopupMenuItem(value: 'rename', child: Text('Rename')),
                      PopupMenuItem(value: 'delete', child: Text('Delete module')),
                    ],
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 10, 10),
                    child: Column(
                      children: [
                        for (final l in lessons) _LessonRow(lesson: l, current: l.id == current?.id),
                        if (lessons.isEmpty)
                          TextButton.icon(
                            onPressed: () => _menu(context, 'add'),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Add lesson'),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.lesson, required this.current});

  final PrepLessonRow lesson;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final l = lesson;
    final done = l.doneAt != null;
    final due = l.nextReview != null && l.nextReview!.compareTo(prep.todayKey) <= 0;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => showLessonSheet(context, l.id),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 2),
        decoration: current
            ? BoxDecoration(color: KColors.study.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14))
            : null,
        child: Row(
          children: [
            IconButton(
              tooltip: done ? 'Open it again' : 'Tick it off',
              onPressed: () {
                HapticFeedback.mediumImpact();
                prep.setDone(l, !done);
              },
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: done
                    ? const Icon(Icons.check_circle_rounded, key: ValueKey(1), color: KColors.study)
                    : Icon(
                        l.kind == LessonKind.lesson ? Icons.radio_button_unchecked_rounded : lessonKindIcon(l.kind),
                        key: const ValueKey(0),
                        color: current ? KColors.study : k.inkMuted,
                      ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.title,
                      style: context.text.bodyMedium?.copyWith(
                        fontWeight: current ? FontWeight.w800 : FontWeight.w500,
                        color: done ? k.inkMuted : k.ink,
                      )),
                  if (l.kind != LessonKind.lesson || due || pendingLabel(l.kind, l.ticks) != null)
                    Text(
                      [
                        if (l.kind != LessonKind.lesson) l.kind.label,
                        ?pendingLabel(l.kind, l.ticks),
                        if (due) 'revision due',
                      ].join(' · '),
                      style: context.text.labelSmall?.copyWith(color: due ? KColors.study : k.inkMuted, fontWeight: FontWeight.w700),
                    ),
                ],
              ),
            ),
            if (l.kind == LessonKind.lesson) ...[
              const SizedBox(width: 8),
              TickDots(ticks: l.ticks, size: 6),
            ],
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}
