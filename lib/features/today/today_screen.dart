import 'package:material_ui/material_ui.dart';

import '../../core/time/day_phase.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/motion.dart';
import '../../domain/hydration.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../body/body_cards.dart';
import '../body/body_controller.dart';
import '../health/health_cards.dart';
import '../interviews/interview_cards.dart';
import '../interviews/interviews_controller.dart';
import '../plan/starter_card.dart';
import '../review/review_cards.dart' show ReviewPromptCard, WeekFocusCard;
import '../review/review_controller.dart' show ReviewScope;
import 'data/today_controller.dart';
import 'data/today_models.dart';
import 'widgets/day_score_card.dart';
import 'widgets/fuel_cards.dart';
import 'widgets/now_next_card.dart';
import 'widgets/nudge_carousel.dart';
import 'widgets/sky_dial.dart';
import 'widgets/timeline_card.dart';
import 'widgets/today_header.dart';
import 'widgets/tomorrow_card.dart';

enum _Section {
  header, starter, interview, review, sky, nowNext, weekFocus, score, nudges, weighIn, fuel, health, timeline,
  tomorrow,
}

/// Before anything is planned: offer a starter routine first.
const _emptyLayout = [
  _Section.header, _Section.interview, _Section.starter, _Section.sky, _Section.nudges, _Section.weighIn, _Section.fuel,
  _Section.health,
];

/// The order of the Today screen changes with the sun, so what matters
/// most right now is always at the top.
List<_Section> _layoutFor(DayPhase phase) => switch (phase) {
      DayPhase.dawn => const [
          _Section.header, _Section.interview, _Section.review, _Section.sky, _Section.nowNext,
          _Section.weekFocus, _Section.nudges, _Section.weighIn, _Section.health, _Section.score, _Section.fuel,
          _Section.timeline,
        ],
      DayPhase.day => const [
          _Section.header, _Section.interview, _Section.review, _Section.nowNext, _Section.weekFocus,
          _Section.nudges, _Section.weighIn, _Section.sky, _Section.fuel, _Section.health, _Section.score,
          _Section.timeline,
        ],
      DayPhase.dusk => const [
          _Section.header, _Section.interview, _Section.review, _Section.sky, _Section.score, _Section.nowNext,
          _Section.weekFocus, _Section.nudges, _Section.fuel, _Section.health, _Section.timeline,
        ],
      DayPhase.night => const [
          _Section.header, _Section.interview, _Section.review, _Section.score, _Section.health, _Section.sky,
          _Section.tomorrow, _Section.weekFocus, _Section.nudges, _Section.timeline,
        ],
    };

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final clock = ClockScope.of(context);
    final ctrl = TodayScope.of(context);
    final app = AppScope.watch(context);
    final profile = app.profile;
    if (profile == null) return const SizedBox.shrink();
    // Cards that only show when they have something to say.
    final weighInDue = BodyScope.maybeWatch(context)?.shouldNudge ?? false;
    final healthShows = HealthTodaySection.shows(context);
    final interviews = InterviewsScope.maybeOf(context);
    final reviews = ReviewScope.maybeOf(context);
    bool shows(_Section s, DateTime now) => switch (s) {
          _Section.weighIn => weighInDue,
          _Section.health => healthShows,
          _Section.interview => interviews != null && TodayInterviewCard.showsAt(interviews, now),
          _Section.review => reviews != null && reviews.promptDue(now),
          _Section.weekFocus => reviews != null && reviews.focusFor(now) != null,
          _ => true,
        };
    return ValueListenableBuilder(
      valueListenable: clock.minutes,
      builder: (context, now, _) => ListenableBuilder(
        listenable: Listenable.merge([ctrl, ?interviews, ?reviews]),
        builder: (context, _) {
          final targets = app.targets(workoutMinutes: ctrl.plannedWorkoutMinutes)!;
          final sun = clock.solarDay(now);
          final snap = ctrl.snapshot(
            now,
            waterTargetMl: targets.waterMl,
            proteinTargetG: targets.proteinG,
            trainingBonusMl: targets.trainingBonusMl,
            studyTargetMin: profile.studyTargetMin,
            sky: SkyInfo(
              sunrise: sun.sunrise,
              sunset: sun.sunset,
              goldenHour: goldenHourStart(clock, sun),
            ),
            window: DrinkWindow.fromRhythm(wakeMin: profile.wakeMin, sleepMin: profile.sleepMin),
          );
          final phase = clock.phaseAt(now);
          final sections = [
            for (final s in ctrl.loaded && !ctrl.hasActivities ? _emptyLayout : _layoutFor(phase))
              if (shows(s, now)) s,
          ];
          final tomorrow = [
            for (final p in ctrl.planOn(dayOf(now).add(const Duration(days: 1)))) TodayController.itemOf(p),
          ];
          final top = MediaQuery.paddingOf(context).top;

          Widget build(_Section s) => switch (s) {
                _Section.header => TodayHeader(snap: snap, now: now, phase: phase, userName: profile.name),
                _Section.sky => SkyDialCard(
                    now: now,
                    items: snap.items,
                    wakeMin: profile.wakeMin,
                    sleepMin: profile.sleepMin,
                  ),
                _Section.starter => const StarterRoutineCard(),
                _Section.interview => const TodayInterviewCard(),
                _Section.review => const ReviewPromptCard(),
                _Section.weekFocus => const WeekFocusCard(),
                _Section.nowNext => NowNextCard(snap: snap, tomorrowFirst: tomorrow.firstOrNull),
                _Section.score => DayScoreCard(snap: snap, isReview: phase == DayPhase.night),
                _Section.nudges => NudgeCarousel(nudges: snap.nudges),
                _Section.weighIn => const WeighInNudgeCard(),
                _Section.fuel => FuelRow(snap: snap),
                _Section.health => const HealthTodaySection(),
                _Section.timeline => TimelineCard(snap: snap),
                _Section.tomorrow => TomorrowCard(
                    now: now,
                    items: tomorrow,
                    wakeMin: profile.wakeMin,
                    sleepMin: profile.sleepMin,
                    proteinTargetG: targets.proteinG,
                    waterTargetMl: app
                        .targets(
                          workoutMinutes: tomorrow
                              .where((i) => i.category == KCategory.workout)
                              .fold(0, (sum, i) => sum + i.durationMin),
                        )!
                        .waterMl,
                  ),
              };

          return ListView(
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            padding: EdgeInsets.fromLTRB(20, top + 12, 20, 120),
            children: [
              for (final (i, s) in sections.indexed)
                Padding(
                  key: ValueKey('${phase.name}-${s.name}'),
                  padding: EdgeInsets.only(bottom: s == _Section.header ? 22 : 16),
                  child: StaggeredEntrance(index: i, child: build(s)),
                ),
            ],
          );
        },
      ),
    );
  }
}
