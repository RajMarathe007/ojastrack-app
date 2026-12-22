import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/interview_types.dart';
import '../../domain/interviews.dart';
import '../prep/prep_widgets.dart' show confirm;
import '../prep/track_screen.dart' show prepRoute;
import 'application_screen.dart';
import 'application_sheet.dart';
import 'interview_cards.dart';
import 'interview_widgets.dart';
import 'interviews_controller.dart';
import 'mock_interview_screen.dart';

/// Every job application, grouped by stage: how the hunt is going, the next
/// interview with a countdown, and a filter by stage. Tap an application to
/// open it; press and hold for quick changes.
class InterviewsScreen extends StatefulWidget {
  const InterviewsScreen({super.key, this.stage});

  /// Opens filtered to this stage.
  final AppStage? stage;

  static Route<void> route({AppStage? stage}) => prepRoute(InterviewsScreen(stage: stage));

  @override
  State<InterviewsScreen> createState() => _InterviewsScreenState();
}

class _InterviewsScreenState extends State<InterviewsScreen> {
  late final InterviewsController _ctrl = InterviewsScope.of(context);
  late final OjasClock _clock = ClockScope.of(context);
  late AppStage? _filter = widget.stage;

  void _add() => showApplicationSheet(context, stage: _filter != null && _filter!.isOpen ? _filter : null);

  /// The list, as widgets with the space under each.
  List<(Widget, double)> _items(DateTime now) {
    final apps = _ctrl.applications;
    final out = <(Widget, double)>[
      (_Header(count: apps.length, onAdd: _add), 16),
    ];
    if (!_ctrl.loaded) return out;
    if (apps.isEmpty) return [...out, (_Empty(onAdd: _add), 12)];
    final counts = _ctrl.counts;
    out.add((_Summary(ctrl: _ctrl, now: now), 12));
    final next = _ctrl.next(now);
    if (next != null) out.add((NextInterviewCard(next: next), 12));
    out.add((
      _Filters(
        counts: counts,
        total: apps.length,
        selected: _filter,
        onSelect: (s) => setState(() => _filter = s),
      ),
      18,
    ));
    var shown = 0;
    for (final s in _filter == null ? stageGroupOrder : [_filter!]) {
      final list = _ctrl.inStage(s);
      if (list.isEmpty) continue;
      out.add((InterviewLabel('${s.label} · ${list.length}'), 0));
      for (final a in list) {
        out.add((_AppCard(key: ValueKey(a.id), app: a, ctrl: _ctrl, now: now), 10));
      }
      out.add((const SizedBox.shrink(), 8));
      shown += list.length;
    }
    if (shown == 0 && _filter != null) {
      out.add((_NoneInStage(stage: _filter!, onShowAll: () => setState(() => _filter = null)), 12));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: Listenable.merge([_ctrl, _clock.minutes]),
          builder: (context, _) {
            final items = _items(_clock.now);
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final (item, gap) = items[i];
                return Padding(
                  padding: EdgeInsets.only(bottom: gap),
                  child: i < 8 ? StaggeredEntrance(index: i, child: item) : item,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.count, required this.onAdd});

  final int count;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Row(
      children: [
        GlassIconButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.maybePop(context)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Interviews',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                count == 0 ? 'No applications yet' : (count == 1 ? '1 application' : '$count applications'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        GlassIconButton(icon: Icons.add_rounded, label: 'Add application', onTap: onAdd),
      ],
    );
  }
}

/// Active applications, interviews this week and offers; the pipeline as a
/// bar; the response rate; and applications gone quiet.
class _Summary extends StatelessWidget {
  const _Summary({required this.ctrl, required this.now});

  final InterviewsController ctrl;
  final DateTime now;

  static const _pipeline = [
    AppStage.applied,
    AppStage.screening,
    AppStage.interviewing,
    AppStage.offer,
    AppStage.accepted,
  ];

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final counts = ctrl.counts;
    final response = ctrl.response;
    final rate = response.rate;
    final stale = ctrl.stale(now);
    final stages = [for (final s in _pipeline) if (counts[s]! > 0) s];
    final offers = ctrl.offerCount;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Stat(value: ctrl.activeCount, label: 'Active', color: KColors.focus)),
              Expanded(
                child: _Stat(value: ctrl.roundsThisWeek(now), label: 'This week', color: KColors.study),
              ),
              Expanded(child: _Stat(value: offers, label: offers == 1 ? 'Offer' : 'Offers', color: KColors.protein)),
            ],
          ),
          if (stages.isNotEmpty) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 10,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, s) in stages.indexed)
                      Expanded(
                        flex: counts[s]!,
                        child: Padding(
                          padding: EdgeInsets.only(left: i == 0 ? 0 : 2),
                          child: ColoredBox(color: stageColor(s)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final s in stages)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: stageColor(s)),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${s.label} ${counts[s]}',
                        style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          if (rate != null) ...[
            const SizedBox(height: 12),
            Text(
              'Response rate ${(rate * 100).round()}% · ${response.heard} of ${response.sent} heard back',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
            ),
          ],
          if (stale.isNotEmpty) ...[
            const SizedBox(height: 8),
            NextStepLine(
              step: NextStep(
                '${stale.length == 1 ? '1 application' : '${stale.length} applications'} quiet for two weeks '
                '· follow up or close',
                StepTone.nudge,
              ),
              maxLines: 2,
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, required this.color});

  final int value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$value', style: numberStyle(context, 30, color: color)),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.labelMedium?.copyWith(color: context.k.inkMuted, fontWeight: FontWeight.w700),
          ),
        ],
      );
}

/// All, then each stage that has applications.
class _Filters extends StatelessWidget {
  const _Filters({required this.counts, required this.total, required this.selected, required this.onSelect});

  final Map<AppStage, int> counts;
  final int total;
  final AppStage? selected;
  final ValueChanged<AppStage?> onSelect;

  @override
  Widget build(BuildContext context) {
    final stages = [
      for (final s in stageGroupOrder)
        if (counts[s]! > 0 || s == selected) s,
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          ChoicePill(label: 'All · $total', color: KColors.study, selected: selected == null, onTap: () => onSelect(null)),
          for (final s in stages) ...[
            const SizedBox(width: 8),
            ChoicePill(
              label: '${s.label} · ${counts[s]}',
              color: stageColor(s),
              selected: selected == s,
              onTap: () => onSelect(selected == s ? null : s),
            ),
          ],
        ],
      ),
    );
  }
}

/// One application in the list.
class _AppCard extends StatelessWidget {
  const _AppCard({super.key, required this.app, required this.ctrl, required this.now});

  final ApplicationRow app;
  final InterviewsController ctrl;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final a = app;
    final rounds = ctrl.roundsOf(a.id).length;
    final details = [
      'Updated ${daysAgo(ctrl.idleDays(a, now))}',
      if (rounds > 0) rounds == 1 ? '1 round' : '$rounds rounds',
    ].join(' · ');
    return Semantics(
      onLongPressHint: 'Change its stage, order or details',
      child: GestureDetector(
        onLongPress: () {
          HapticFeedback.mediumImpact();
          showGlassSheet<void>(
            context,
            tint: stageColor(a.stage),
            builder: (_) => _AppActions(host: context, ctrl: ctrl, app: a),
          );
        },
        child: GlassCard(
          padding: const EdgeInsets.all(14),
          onTap: () => Navigator.of(context).push(ApplicationScreen.route(a.id)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CompanyAvatar(company: a.company, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            a.company,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StagePill(stage: a.stage),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [a.role, ?a.location].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                    const SizedBox(height: 8),
                    NextStepLine(step: ctrl.nextStepOf(a, now), maxLines: 2),
                    const SizedBox(height: 6),
                    Text(
                      details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelSmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quick changes from a long press: the stage, the order, edit and delete.
class _AppActions extends StatelessWidget {
  const _AppActions({required this.host, required this.ctrl, required this.app});

  /// The list's context, which stays after this sheet closes.
  final BuildContext host;
  final InterviewsController ctrl;
  final ApplicationRow app;

  Future<void> _delete(BuildContext context) async {
    Navigator.pop(context);
    if (!await confirm(host, 'Delete this application?', '${app.company}, with its rounds.', 'Delete')) return;
    final at = await ctrl.deleteApplication(app);
    if (!host.mounted) return;
    showKSnack(
      host,
      'Deleted ${app.company}',
      icon: Icons.delete_outline_rounded,
      onAction: () => ctrl.restoreApplication(app.id, at),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final list = ctrl.inStage(app.stage);
    final i = list.indexWhere((x) => x.id == app.id);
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
              CompanyAvatar(company: app.company, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      app.company,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      app.role,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const InterviewLabel('Move to'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in AppStage.values)
                ChoicePill(
                  label: s.label,
                  icon: stageIcon(s),
                  color: stageColor(s),
                  selected: s == app.stage,
                  onTap: () {
                    Navigator.pop(context);
                    if (s == app.stage) return;
                    ctrl.setStage(app, s);
                    showKSnack(host, '${app.company} moved to ${s.label}', icon: stageIcon(s));
                  },
                ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (i > 0)
                TallPill(
                  label: 'Move up',
                  icon: Icons.arrow_upward_rounded,
                  color: KColors.focus,
                  onTap: () {
                    Navigator.pop(context);
                    ctrl.moveApplication(app, -1);
                  },
                ),
              if (i >= 0 && i < list.length - 1)
                TallPill(
                  label: 'Move down',
                  icon: Icons.arrow_downward_rounded,
                  color: KColors.focus,
                  onTap: () {
                    Navigator.pop(context);
                    ctrl.moveApplication(app, 1);
                  },
                ),
              TallPill(
                label: 'Edit',
                icon: Icons.edit_rounded,
                color: KColors.study,
                onTap: () {
                  Navigator.pop(context);
                  showApplicationSheet(host, app: app);
                },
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
}

/// The first visit: what this is for, and a start.
class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const IconBubble(icon: Icons.work_rounded, color: KColors.study, size: 56),
            const SizedBox(height: 12),
            Text(
              'Your job hunt, in one place',
              textAlign: TextAlign.center,
              style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Add each job you apply for and log its rounds as they come. You get a reminder the evening '
              'before each round and an hour before it.',
              textAlign: TextAlign.center,
              style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                TallPill(
                  label: 'Add application',
                  icon: Icons.add_rounded,
                  color: KColors.study,
                  filled: true,
                  onTap: onAdd,
                ),
                TallPill(
                  label: 'Mock interview',
                  icon: Icons.record_voice_over_rounded,
                  color: KColors.study,
                  onTap: () => Navigator.of(context).push(MockInterviewScreen.route()),
                ),
              ],
            ),
          ],
        ),
      );
}

class _NoneInStage extends StatelessWidget {
  const _NoneInStage({required this.stage, required this.onShowAll});

  final AppStage stage;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Text(
              'Nothing in ${stage.label} right now',
              textAlign: TextAlign.center,
              style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            TallPill(label: 'Show all', color: KColors.study, onTap: onShowAll),
          ],
        ),
      );
}
