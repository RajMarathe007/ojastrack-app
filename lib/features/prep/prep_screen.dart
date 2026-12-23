import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/art/pictures.dart';
import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/prep.dart';
import '../../domain/prep_library.dart';
import '../../domain/prep_types.dart';
import '../../domain/schedule_types.dart' show parseDateKey;
import '../../state/app_state.dart';
import '../dev/time_preview_sheet.dart' show devInitialScroll;
import '../interviews/interview_cards.dart';
import '../train/train_widgets.dart' show InfoChip, TrendLine;
import 'focus_screen.dart';
import 'notes_reader.dart';
import 'prep_log_sheets.dart';
import 'prep_controller.dart';
import 'prep_sheets.dart';
import 'prep_widgets.dart';
import 'revision_screen.dart';
import 'track_screen.dart';

/// Study and interview prep: focus time running now, what to learn next,
/// today's study, your tracks and how far along they are.
class PrepScreen extends StatefulWidget {
  const PrepScreen({super.key});

  @override
  State<PrepScreen> createState() => _PrepScreenState();
}

class _PrepScreenState extends State<PrepScreen> {
  final _scroll = ScrollController(initialScrollOffset: devInitialScroll());

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prep = PrepScope.of(context);
    final app = AppScope.watch(context);
    if (app.profile == null) return const SizedBox.shrink();
    final top = MediaQuery.paddingOf(context).top;

    return ListenableBuilder(
      listenable: prep,
      builder: (context, _) {
        if (!prep.loaded) return const SizedBox.shrink();
        final track = prep.currentTrack;
        final next = prep.nextUp;
        final Widget hero;
        if (prep.tracks.isEmpty) {
          hero = const _StarterCard();
        } else if (track != null && next != null) {
          hero = _NextUpCard(track: track, lesson: next);
        } else {
          hero = const _AllDoneCard();
        }
        final live = prep.live;
        final target = app.profile!.studyTargetMin;
        // Sections get their data passed in, so they rebuild when it changes.
        final sections = <(String, Widget)>[
          ('header', _Header(track: track, progress: track == null ? null : prep.progressOf(track.id))),
          if (live != null) ('live', _LiveFocusCard(focus: live, target: target)),
          ('hero', hero),
          if (prep.dueLessons.isNotEmpty || prep.nextReviewLesson != null)
            ('revision', _RevisionCard(due: prep.dueLessons, next: prep.nextReviewLesson)),
          ('interviews', const PrepInterviewsCard()),
          if (prep.tracks.isNotEmpty) ('notes', _NotesCard(track: prep.notesTrack, fallback: prep.currentTrack ?? prep.orderedTracks.first)),
          if (prep.tracks.isNotEmpty || prep.focus.isNotEmpty)
            ('today', _StudyTodayCard(target: target, minutes: prep.minutesToday(), streak: prep.streak, live: live != null)),
          if (prep.tracks.isNotEmpty) ...[
            ('tracks', _TracksCard(tracks: prep.orderedTracks)),
            ('practice', _PracticeCard(items: prep.practice)),
            ('scores', _ScoresCard(scores: prep.scores)),
          ],
        ];
        return ListView(
          controller: _scroll,
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.fromLTRB(20, top + 12, 20, 120),
          children: [
            for (final (i, (key, s)) in sections.indexed)
              Padding(
                key: ValueKey(key),
                padding: EdgeInsets.only(bottom: i == 0 ? 18 : 16),
                child: StaggeredEntrance(index: i, child: s),
              ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.track, required this.progress});

  final PrepTrackRow? track;
  final TrackProgress? progress;

  @override
  Widget build(BuildContext context) {
    final t = track, p = progress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Prep', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          t == null || p == null ? 'Your study plan, focus time and revision' : '${t.name} · ${p.done} of ${p.total} done',
          style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted),
        ),
      ],
    );
  }
}

/// No tracks yet: start the Go roadmap from where you are, or bring your own.
class _StarterCard extends StatelessWidget {
  const _StarterCard();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const t = goBackendTrack;
    return GlassCard(
      tint: KColors.study,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              EmojiArt(trackPicture(t.name, iconKey: t.iconKey), size: 48, backdrop: KColors.study, fallback: trackIcon(t.iconKey)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    sectionLabel(context, 'START HERE'),
                    Text(t.name, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(t.description, style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            InfoChip('${t.modules.length} modules'),
            InfoChip('${t.itemCount} lessons and projects'),
          ]),
          const SizedBox(height: 14),
          Text(
            'Pick the lesson you are on: what came before is ticked off and spread out for revision. '
            'Then copy a ready prompt for your AI tutor for each lesson.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PillButton(
                label: 'Set it up',
                icon: Icons.play_arrow_rounded,
                color: KColors.study,
                filled: true,
                onTap: () => showTrackSetup(context, t),
              ),
              PillButton(
                label: 'Other tracks',
                icon: Icons.apps_rounded,
                color: KColors.study,
                onTap: () => showTrackLibrary(context),
              ),
              PillButton(
                label: 'Import my roadmap',
                icon: Icons.upload_file_rounded,
                color: KColors.study,
                onTap: () => showRoadmapImport(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AllDoneCard extends StatelessWidget {
  const _AllDoneCard();

  @override
  Widget build(BuildContext context) => GlassCard(
        tint: KColors.study,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const IconBubble(icon: Icons.emoji_events_rounded, color: KColors.study, size: 48),
            const SizedBox(height: 10),
            Text('Every track is done', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('Revision keeps it fresh. Add the next track when you are ready.',
                style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted)),
            const SizedBox(height: 14),
            PillButton(
              label: 'Add a track',
              icon: Icons.add_rounded,
              color: KColors.study,
              filled: true,
              onTap: () => showTrackLibrary(context),
            ),
          ],
        ),
      );
}

/// The lesson to study next, its ticks, and the prompt for your tutor.
class _NextUpCard extends StatelessWidget {
  const _NextUpCard({required this.track, required this.lesson});

  final PrepTrackRow track;
  final PrepLessonRow lesson;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final l = lesson;
    final module = prep.moduleById(l.moduleId);
    final upcoming = prep.itemsOf(track.id).skipWhile((x) => x.id != l.id).skip(1).where((x) => x.doneAt == null).take(2);
    return GlassCard(
      tint: KColors.study,
      padding: const EdgeInsets.all(18),
      onTap: () => showLessonSheet(context, l.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: sectionLabel(context, 'UP NEXT · ${track.name.toUpperCase()}', maxLines: 1)),
              const SizedBox(width: 8),
              InfoChip(prep.placeOf(l), color: KColors.study),
            ],
          ),
          const SizedBox(height: 6),
          Text(l.title, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          if (module != null)
            Text(module.title, style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
          if (pendingLabel(l.kind, l.ticks) case final p?) ...[
            const SizedBox(height: 4),
            Text(p[0].toUpperCase() + p.substring(1),
                style: context.text.labelMedium?.copyWith(color: KColors.study, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 12),
          if (l.kind == LessonKind.lesson)
            TickChips(ticks: l.ticks, compact: true, onToggle: (t) => prep.toggleTick(l, t))
          else
            Align(
              alignment: Alignment.centerLeft,
              child: PillButton(
                label: 'Mark done',
                icon: Icons.check_rounded,
                color: KColors.study,
                onTap: () => prep.setDone(l, true),
              ),
            ),
          if (upcoming.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Then: ${upcoming.map((x) => x.title).join(' · ')}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              if (prep.live == null) ...[
                PillButton(
                  label: 'Start focus',
                  icon: Icons.play_arrow_rounded,
                  color: KColors.study,
                  filled: true,
                  onTap: () => openFocus(context, lesson: l),
                ),
                const SizedBox(width: 8),
              ],
              PillButton(
                label: 'Copy prompt',
                icon: Icons.auto_awesome_rounded,
                color: KColors.study,
                onTap: () => copyText(context, prep.promptFor(l), 'Copied · paste it to your AI tutor'),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Roadmap',
                onPressed: () => Navigator.of(context).push(TrackScreen.route(track.id)),
                icon: Icon(Icons.map_rounded, color: k.inkMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Lessons due for revision today, or when the next one comes back.
class _RevisionCard extends StatelessWidget {
  const _RevisionCard({required this.due, required this.next});

  final List<PrepLessonRow> due;
  final PrepLessonRow? next;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    if (due.isEmpty) {
      final n = next!;
      return GlassCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const IconBubble(icon: Icons.replay_rounded, color: KColors.study, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  sectionLabel(context, 'REVISION'),
                  Text('All caught up', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  Text('Next: ${n.title}, ${fmtDay(parseDateKey(n.nextReview!), prep.today)}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final cards = due.fold(0, (n, l) => n + prep.cardsOf(l.id).length);
    return GlassCard(
      tint: KColors.study,
      padding: const EdgeInsets.all(16),
      onTap: () => openRevision(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              sectionLabel(context, 'REVISION DUE'),
              const Spacer(),
              InfoChip('~${fmtMins(prep.revisionMinutes(due))}', icon: Icons.timer_rounded),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${due.length} ${due.length == 1 ? 'lesson' : 'lessons'}${cards > 0 ? ' · $cards cards' : ''}',
            style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final l in due.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  const Icon(Icons.replay_rounded, size: 16, color: KColors.study),
                  const SizedBox(width: 8),
                  Expanded(child: Text(l.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium)),
                  Text(prep.placeOf(l).replaceAll('Module ', 'M').replaceAll(' · Lesson ', '.'),
                      style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
          if (due.length > 3)
            Text('+${due.length - 3} more', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
          const SizedBox(height: 10),
          PillButton(
            label: 'Revise now',
            icon: Icons.play_arrow_rounded,
            color: KColors.study,
            filled: true,
            onTap: () => openRevision(context),
          ),
        ],
      ),
    );
  }
}

/// Your notes, to read in the app: where you left off, or a way in.
class _NotesCard extends StatelessWidget {
  const _NotesCard({required this.track, required this.fallback});

  /// The track with notes to read, if any has them.
  final PrepTrackRow? track;

  /// Where to import notes when none have any.
  final PrepTrackRow fallback;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final t = track;
    if (t == null) {
      return GlassCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const IconBubble(icon: Icons.menu_book_rounded, color: KColors.study, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  sectionLabel(context, 'NOTES'),
                  Text('Read your notes here', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  Text('Import your notes file to read, search and quiz yourself in the app.',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Import notes',
              onPressed: () => showNotesImport(context, fallback.id),
              icon: const Icon(Icons.file_upload_rounded),
            ),
          ],
        ),
      );
    }
    final pages = prep.notePagesOf(t.id);
    final at = AppScope.watch(context).settings.readAt[t.id];
    final resume = pages.where((l) => l.id == at).firstOrNull;
    final cards = pages.fold(0, (n, l) => n + prep.cardsOf(l.id).length);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 14),
      onTap: () => openNotes(context, t.id),
      child: Row(
        children: [
          const IconBubble(icon: Icons.menu_book_rounded, color: KColors.study, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                sectionLabel(context, 'NOTES · ${t.name.toUpperCase()}', maxLines: 1),
                Text(resume == null ? 'Read your notes' : 'Continue: ${resume.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                Text('${pages.length} ${pages.length == 1 ? 'lesson' : 'lessons'}${cards > 0 ? ' · $cards Q&A' : ''}',
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Search notes',
            onPressed: () => openNotes(context, t.id, search: ''),
            icon: Icon(Icons.search_rounded, color: k.ink),
          ),
          Icon(Icons.chevron_right_rounded, color: k.inkMuted),
        ],
      ),
    );
  }
}

/// Problems and exercises logged, this week's count first.
class _PracticeCard extends StatelessWidget {
  const _PracticeCard({required this.items});

  final List<PracticeRow> items;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final today = prep.today;
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final week = prep.practiceSince(monday);
    final recent = items.reversed.take(3).toList();
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              sectionLabel(context, 'PRACTICE'),
              const Spacer(),
              TextButton.icon(
                onPressed: () => showPracticeSheet(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Log'),
              ),
            ],
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Log coding problems and exercises as you solve them; they add up here.',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            )
          else ...[
            Row(
              children: [
                Text('${week.length}', style: numberStyle(context, 28)),
                const SizedBox(width: 8),
                Text('this week', style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                const Spacer(),
                for (final d in Difficulty.values)
                  if (week.where((p) => p.difficulty == d).length case final n when n > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: InfoChip('$n ${d.label.toLowerCase()}', color: _difficultyColor(d)),
                    ),
              ],
            ),
            const SizedBox(height: 6),
            for (final p in recent)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: p.link == null ? null : () => copyText(context, p.link!, 'Link copied'),
                onLongPress: () async {
                  await prep.removePractice(p.id);
                  if (context.mounted) {
                    showKSnack(context, 'Practice removed',
                        icon: Icons.delete_outline_rounded, onAction: () => prep.removePractice(p.id, restore: true));
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Icon(Icons.code_rounded, size: 18, color: p.difficulty == null ? k.inkMuted : _difficultyColor(p.difficulty!)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium)),
                      if (p.link != null) Icon(Icons.link_rounded, size: 16, color: k.inkMuted),
                      const SizedBox(width: 6),
                      Text(agoText(today, parseDateKey(p.day)), style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  static Color _difficultyColor(Difficulty d) => switch (d) {
        Difficulty.easy => KColors.success,
        Difficulty.medium => KColors.protein,
        Difficulty.hard => KColors.danger,
      };
}

/// Assessment and mock interview scores, as a trend.
class _ScoresCard extends StatelessWidget {
  const _ScoresCard({required this.scores});

  final List<PrepScoreRow> scores;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    String pct(PrepScoreRow s) => '${(s.score * 100 / s.maxScore).round()}%';
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              sectionLabel(context, 'SCORES'),
              const Spacer(),
              TextButton.icon(
                onPressed: () => showScoreSheet(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Log'),
              ),
            ],
          ),
          if (scores.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Log module assessments and mock interviews; weak spots come back for revision.',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            )
          else ...[
            if (scores.length > 1)
              TrendLine(
                values: [for (final s in scores.skip(scores.length > 12 ? scores.length - 12 : 0)) s.score * 100 / s.maxScore],
                height: 90,
                color: KColors.study,
              ),
            for (final s in scores.reversed.take(3))
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onLongPress: () async {
                  await prep.removeScore(s.id);
                  if (context.mounted) {
                    showKSnack(context, 'Score removed',
                        icon: Icons.delete_outline_rounded, onAction: () => prep.removeScore(s.id, restore: true));
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
                            Text('${s.kind.label} · ${agoText(prep.today, parseDateKey(s.day))}',
                                style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                          ],
                        ),
                      ),
                      Text(pct(s), style: numberStyle(context, 18)),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// The focus block running now, counting down.
class _LiveFocusCard extends StatelessWidget {
  const _LiveFocusCard({required this.focus, required this.target});

  final FocusRow focus;
  final int target;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final clock = ClockScope.of(context);
    final lesson = prep.lessonById(focus.lessonId);
    return GlassCard(
      tint: KColors.study,
      padding: const EdgeInsets.all(16),
      onTap: () => openFocus(context),
      child: ValueListenableBuilder(
        valueListenable: clock.seconds,
        builder: (context, now, _) {
          final spent = focusSeconds(focus, now);
          final left = focus.plannedMin * 60 - spent;
          return Row(
            children: [
              ProgressRing(
                fraction: spent / (focus.plannedMin * 60),
                size: 64,
                stroke: 6,
                child: Icon(focus.pausedAt != null ? Icons.pause_rounded : Icons.timer_rounded, color: KColors.study),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      if (focus.pausedAt == null) ...[const PulsingDot(color: KColors.study, size: 7), const SizedBox(width: 2)],
                      sectionLabel(context, focus.pausedAt != null ? 'PAUSED' : 'FOCUS · ${focus.mode.label.toUpperCase()}'),
                    ]),
                    Text(lesson?.title ?? 'Study time',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              Text(
                left >= 0 ? fmtCountdown(Duration(seconds: left)) : '+${fmtCountdown(Duration(seconds: -left))}',
                style: numberStyle(context, 22, color: left < 0 ? KColors.study : k.ink),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Today's study against your target, the streak and the last seven days.
class _StudyTodayCard extends StatelessWidget {
  const _StudyTodayCard({required this.target, required this.minutes, required this.streak, required this.live});

  final int target;
  final int minutes;
  final int streak;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final today = prep.today;
    final days = [for (var i = 6; i >= 0; i--) DateTime(today.year, today.month, today.day - i)];
    final week = minutes + days.take(6).fold<int>(0, (n, d) => n + prep.minutesOn(d));
    final reached = target > 0 && minutes >= target;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProgressRing(
                fraction: target == 0 ? 0 : minutes / target,
                size: 86,
                stroke: 8,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$minutes', style: numberStyle(context, 22)),
                    Text('of $target', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    sectionLabel(context, 'TODAY'),
                    Text(
                      reached ? 'Target reached' : minutes == 0 ? 'Not started yet' : '${fmtMins(target - minutes)} to go',
                      style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      if (streak > 0)
                        InfoChip('$streak-day streak', icon: Icons.local_fire_department_rounded, color: KColors.streak),
                      InfoChip('${fmtMins(week)} this week'),
                    ]),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          StudyWeekBars(
            days: days,
            minutes: [for (final d in days) d == today ? minutes : prep.minutesOn(d)],
            target: target,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (!live)
                PillButton(
                  label: 'Start focus',
                  icon: Icons.timer_rounded,
                  color: KColors.study,
                  onTap: () => openFocus(context),
                ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => showLogStudySheet(context),
                icon: const Icon(Icons.more_time_rounded, size: 18),
                label: const Text('Log time'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Every track: active first, then up next, then finished.
class _TracksCard extends StatelessWidget {
  const _TracksCard({required this.tracks});

  final List<PrepTrackRow> tracks;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              sectionLabel(context, 'TRACKS'),
              const Spacer(),
              TextButton.icon(
                onPressed: () => showTrackLibrary(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add'),
              ),
            ],
          ),
          for (final t in tracks) _TrackRow(track: t),
        ],
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({required this.track});

  final PrepTrackRow track;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final prep = PrepScope.of(context);
    final t = track;
    final p = prep.progressOf(t.id);
    final current = prep.currentLesson(t.id);
    final String detail;
    if (p.complete) {
      detail = 'Finished';
    } else if (t.status == TrackStatus.next) {
      detail = 'Up next · ${p.total} items';
    } else {
      detail = [
        if (current != null) 'Module ${prep.moduleNo(current)}',
        'done ~${fmtDay(prep.forecastOf(t.id), prep.today)}',
      ].join(' · ');
    }
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push(TrackScreen.route(t.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            ProgressRing(
              fraction: p.frac,
              size: 46,
              stroke: 5,
              child: Opacity(
                opacity: t.status == TrackStatus.next ? 0.6 : 1,
                child: EmojiArt(trackPicture(t.name, iconKey: t.iconKey), size: 24, fallback: trackIcon(t.iconKey)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                  Text(detail, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
            Text('${p.done}/${p.total}', style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
            Icon(Icons.chevron_right_rounded, color: k.inkMuted),
          ],
        ),
      ),
    );
  }
}
