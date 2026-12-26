import 'package:material_ui/material_ui.dart';

import 'core/art/ojas_mark.dart';
import 'core/theme/theme.dart';
import 'core/time/ojas_clock.dart';
import 'core/widgets/phone_preview_frame.dart';
import 'data/db/database.dart';
import 'data/photo_store.dart';
import 'features/alerts/alert_engine.dart';
import 'features/alerts/alert_service.dart';
import 'features/alerts/alert_sources.dart';
import 'features/backup/backup_service.dart';
import 'features/body/body_controller.dart';
import 'features/interviews/interviews_controller.dart';
import 'features/dev/time_preview_sheet.dart';
import 'features/health/health_service.dart';
import 'features/lock/lock_gate.dart';
import 'features/lock/lock_service.dart';
import 'features/masters/masters_controller.dart';
import 'features/meals/meal_controller.dart';
import 'features/prep/focus_screen.dart' show openFocus;
import 'features/prep/prep_controller.dart';
import 'features/prep/revision_screen.dart' show openRevision;
import 'features/profile/onboarding_screen.dart';
import 'features/quotes/quote_gate.dart';
import 'features/review/review_controller.dart';
import 'features/shell/home_shell.dart';
import 'features/sync/sync_service.dart';
import 'features/today/data/today_controller.dart';
import 'features/train/session_screen.dart' show openWorkout;
import 'features/train/training_controller.dart';
import 'features/water/water_controller.dart';
import 'features/widget/home_widget_service.dart';
import 'features/widget/widget_snapshot.dart' show WidgetOpen;
import 'state/app_state.dart';

class OjasApp extends StatefulWidget {
  const OjasApp({super.key, this.database, this.alertEngine, this.quotes = true});

  /// Injected in tests; the real app opens the on-device database.
  final OjasDatabase? database;

  /// Injected in tests; the real app uses Android notifications.
  final AlertEngine? alertEngine;

  /// Whether a quote greets you as the app opens (QuoteGate). Tests that
  /// open the whole app can turn it off.
  final bool quotes;

  @override
  State<OjasApp> createState() => _OjasAppState();
}

class _OjasAppState extends State<OjasApp> {
  final _clock = OjasClock();
  late final _app = AppState(widget.database ?? OjasDatabase());
  late final _water = WaterController(_app.db, _clock);
  late final _meals = MealController(_app.db, _clock);
  // Targets and new workouts know your exercises from Masters.
  late final _training = TrainingController(_app.db, _clock)..exerciseBook = (() => _masters.exerciseBook);
  late final _prep = PrepController(_app.db, _clock);
  late final _interviews = InterviewsController(_app.db, _clock);
  late final _reviews = ReviewController(_app.db, _clock);
  late final _masters = MastersController(_app.db);
  late final _today = TodayController(_app.db, _clock, _water, _meals, _training, _prep)
    ..openWorkout = ((context, activityId) => openWorkout(context, activityId: activityId))
    ..openFocus = ((context) => openFocus(context))
    ..openRevision = ((context) => openRevision(context));
  late final _alerts = AlertService(
    app: _app,
    today: _today,
    clock: _clock,
    engine: widget.alertEngine ?? AlertEngine.forPlatform(),
    sources: featureAlertSources(_interviews, _reviews),
    masters: _masters,
  );
  late final _widget = HomeWidgetService(app: _app, today: _today, clock: _clock, masters: _masters);
  late final _body = BodyController(_app, _clock);
  late final _sync = SyncService(db: _app.db);
  late final _health = HealthService(app: _app, clock: _clock)..suspend = _lock.suspendWhile;
  late final _lock = LockService(app: _app, clock: _clock);
  late final _backup = BackupService(_app.db, _clock, folder: appBackupFolder())
    // No sync run writes into a restore while it happens, and afterwards
    // the restored data is the copy that sync keeps, instead of being undone.
    ..holdSync = _sync.pausedFor
    ..afterRestore = () async {
      await _sync.resetAfterRestore();
      // What Samsung Health had since the backup is read again.
      _health.rereadAfterRestore().ignore();
    }
    // The share sheet is the app's own screen: going there doesn't lock it.
    ..suspend = _lock.suspendWhile;
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    // First, so the lock hears the back button before the navigator does.
    _lock.start();
    _app.addListener(() {
      // Living Sky follows the saved city; free slots end at bedtime.
      _clock.setPlace(_app.settings.place);
      final sleep = _app.profile?.sleepMin ?? 22 * 60;
      _today.dayEndMin = sleep < 12 * 60 ? 24 * 60 - 1 : sleep;
      _today.wakeMin = _app.profile?.wakeMin ?? 390;
    });
    applyDevUrlParams(_app, _clock, _navigator, _today, prep: _prep, interviews: _interviews, reviews: _reviews);
    _alerts.start();
    _widget.start();
    _sync.start();
    _backup.start();
    _health.start();
    // Photos removed a few days ago (past their undo) give their space
    // back, and so does the database file when much of it is free.
    PhotoStore(_app.db).purgeRemoved().catchError((Object _) => 0).then((_) => _app.db.giveSpaceBack());
  }

  @override
  void dispose() {
    _health.dispose();
    _backup.dispose();
    _widget.dispose();
    _alerts.dispose();
    _masters.dispose();
    _reviews.dispose();
    _sync.dispose();
    _body.dispose();
    _clock.dispose();
    _today.dispose();
    _interviews.dispose();
    _prep.dispose();
    _training.dispose();
    _meals.dispose();
    _water.dispose();
    _lock.dispose();
    _app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The theme follows the sun (or the chosen pack) and blends between looks.
    final app = ListenableBuilder(
      listenable: _app,
      builder: (context, _) => ValueListenableBuilder(
        valueListenable: _clock.phase,
        builder: (context, phase, _) => MaterialApp(
          navigatorKey: _navigator,
          title: 'OjasTrack',
          debugShowCheckedModeBanner: false,
          theme: ojasTheme(_app.settings.pack, phase),
          themeAnimationDuration: const Duration(milliseconds: 1200),
          themeAnimationCurve: Curves.easeInOut,
          builder: (context, child) => PhonePreviewFrame(child: LockGate(child: child!)),
          // Under the lock gate, so the quote always comes after the lock,
          // and after the screen a tapped alert or the widget opens.
          home: QuoteGate(
            enabled: widget.quotes,
            taps: [_alerts.taps, _widget.opens],
            // A tile or shortcut that opens the app to say something or log
            // a meal gets straight to it.
            quiet: (tap) => tap is WidgetOpen && tap.action != null,
            child: const _Root(),
          ),
        ),
      ),
    );
    return ClockScope(
      clock: _clock,
      child: AppScope(
        state: _app,
        child: WaterScope(
          controller: _water,
          child: MealScope(
            controller: _meals,
            child: TrainingScope(
              controller: _training,
              child: PrepScope(
                controller: _prep,
                child: InterviewsScope(
                  controller: _interviews,
                  child: TodayScope(
                  controller: _today,
                  child: BodyScope(
                    controller: _body,
                    child: SyncScope(
                      service: _sync,
                      child: AlertScope(
                        service: _alerts,
                        child: HomeWidgetScope(
                          service: _widget,
                          child: BackupScope(
                            service: _backup,
                            child: HealthScope(service: _health, child: LockScope(service: _lock, child: ReviewScope(controller: _reviews, child: MastersScope(controller: _masters, child: app)))),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Splash while the database opens, then onboarding or the app.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.watch(context);
    final Widget child = !app.loaded
        ? const _Splash()
        : app.needsOnboarding
        ? const OnboardingScreen()
        : const HomeShell();
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 700),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(begin: 1.04, end: 1.0).animate(anim),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(child.runtimeType), child: child),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  // Android's start-up screen (values-v31/styles.xml, launch_background.xml)
  // in the same colour, with the mark the same size and place, so the app
  // takes over from it without a jump.
  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: OjasMarkPainter.splashNight,
    body: Center(child: OjasMark(size: OjasMark.splashSize, tile: false)),
  );
}
