import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/prep.dart';
import '../../domain/prep_library.dart';
import '../../domain/prep_types.dart';
import '../../state/app_state.dart';
import '../dev/time_preview_sheet.dart' show devInitialScroll;
import '../train/train_widgets.dart' show InfoChip;
import 'prep_controller.dart';
import 'prep_sheets.dart';
import 'prep_widgets.dart';
import 'track_screen.dart';

/// Study and interview prep: what to learn next, your tracks and how far
/// along they are.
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
        // Sections get their data passed in, so they rebuild when it changes.
        final sections = <Widget>[
          _Header(track: track, progress: track == null ? null : prep.progressOf(track.id)),
          hero,
          if (prep.tracks.isNotEmpty) _TracksCard(tracks: prep.orderedTracks),
        ];
        return ListView(
          controller: _scroll,
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.fromLTRB(20, top + 12, 20, 120),
          children: [
            for (final (i, s) in sections.indexed)
              Padding(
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
              IconBubble(icon: trackIcon(t.iconKey), color: KColors.study, size: 48),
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
              sectionLabel(context, 'UP NEXT · ${track.name.toUpperCase()}'),
              const Spacer(),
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
              PillButton(
                label: 'Copy lesson prompt',
                icon: Icons.auto_awesome_rounded,
                color: KColors.study,
                filled: true,
                onTap: () => copyText(context, prep.promptFor(l), 'Copied · paste it to your AI tutor'),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(TrackScreen.route(track.id)),
                icon: const Icon(Icons.map_rounded, size: 18),
                label: const Text('Roadmap'),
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
              child: Icon(trackIcon(t.iconKey), size: 20, color: t.status == TrackStatus.next ? k.inkMuted : KColors.study),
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
