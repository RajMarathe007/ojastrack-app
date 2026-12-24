import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../data/db/database.dart';
import '../../domain/hydration.dart';
import '../../domain/schedule_types.dart';
import '../../domain/water_sizes.dart';
import '../../state/app_state.dart';
import '../alerts/alert_actions.dart';
import '../alerts/alert_bridge.dart';
import '../alerts/alert_engine.dart';
import '../alerts/alert_service.dart';
import '../alerts/alert_sources.dart';
import '../interviews/interviews_controller.dart';
import '../lock/lock_service.dart';
import '../masters/masters_controller.dart';
import '../meals/meal_controller.dart';
import '../prep/prep_controller.dart';
import '../review/review_controller.dart';
import '../today/data/today_controller.dart';
import '../train/training_controller.dart';
import '../water/water_controller.dart';
import 'widget_snapshot.dart';

/// The widget's state from the app's live state, built the way the Today
/// screen builds its snapshot, so both always agree, with [waterTapMl] (your
/// one-tap water size) on the water button. Null before onboarding.
WidgetSnapshot? widgetStateOf(AppState app, TodayController today, DateTime now, {int waterTapMl = oneTapDefaultMl}) {
  final profile = app.profile;
  final targets = app.targets(workoutMinutes: today.plannedWorkoutMinutes);
  if (profile == null || targets == null) return null;
  final snap = today.snapshot(
    now,
    waterTargetMl: targets.waterMl,
    proteinTargetG: targets.proteinG,
    trainingBonusMl: targets.trainingBonusMl,
    studyTargetMin: profile.studyTargetMin,
    window: DrinkWindow.fromRhythm(wakeMin: profile.wakeMin, sleepMin: profile.sleepMin),
  );
  final tomorrow = dayOf(now).add(const Duration(days: 1));
  return WidgetSnapshot.from(
    snap,
    now: now,
    tomorrow: [for (final p in today.planOn(tomorrow)) TodayController.itemOf(p)],
    waterTapMl: waterTapMl,
  );
}

/// Saves [state] for the widget, redraws it, and asks Android to redraw it
/// again when an item starts or ends.
Future<void> saveWidgetState(WidgetSnapshot state, DateTime now) async {
  await HomeWidget.saveWidgetData<String>(kWidgetStateKey, state.toJson());
  await HomeWidget.updateWidget(qualifiedAndroidName: kWidgetProvider);
  await HomeWidget.scheduleWidgetUpdates(state.redrawTimes(now), qualifiedAndroidName: kWidgetProvider);
}

/// Puts the widget back to "Open OjasTrack", as before onboarding, so
/// nothing erased stays on the home screen.
Future<void> clearWidgetState() async {
  await HomeWidget.saveWidgetData<String>(kWidgetStateKey, _empty);
  await HomeWidget.updateWidget(qualifiedAndroidName: kWidgetProvider);
}

const _empty = '{}';

/// Keeps the home-screen widget up to date while the app runs and hands its
/// taps to the app. Android only; elsewhere it does nothing.
class HomeWidgetService {
  HomeWidgetService({required this.app, required this.today, required this.clock, this.masters});

  final AppState app;
  final TodayController today;
  final OjasClock clock;

  /// Your water sizes: the water button adds your one-tap size.
  final MastersController? masters;

  /// The latest tap on the widget that opened the app, for the shell to act on.
  final opens = ValueNotifier<WidgetOpen?>(null);

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Timer? _debounce;
  String? _saved;
  StreamSubscription<WidgetOpen>? _launches;
  bool _started = false;
  bool _disposed = false;

  Future<void> start() async {
    if (!supported || _started) return;
    _started = true;
    try {
      await HomeWidget.registerInteractivityCallback(widgetActionInBackground);
    } on Object catch (e) {
      debugPrint('Widget buttons unavailable: $e');
    }
    if (_disposed) return;
    today.addListener(_changed);
    app.addListener(_changed);
    masters?.addListener(_changed);
    clock.minutes.addListener(_onMinute);
    _launches = HomeWidget.launches(WidgetOpen.parse).listen(
      (open) => opens.value = open,
      onError: (Object e) => debugPrint('Widget launch not understood: $e'),
    );
    _changed();
  }

  /// Water, meals, outcomes and the profile all arrive through these
  /// listeners; a short wait folds a burst of changes into one save.
  void _changed() {
    if (_disposed) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), push);
  }

  /// A new day needs a fresh state even when nothing was logged.
  String? _day;
  void _onMinute() {
    final day = dateKey(clock.now);
    if (day == _day) return;
    _day = day;
    _changed();
  }

  /// Saves the current state for the widget if it changed.
  Future<void> push() async {
    if (_disposed || !app.loaded || !today.loaded || !(masters?.loaded ?? true) || clock.isPreviewing) return;
    final now = clock.now;
    final state = widgetStateOf(app, today, now, waterTapMl: masters?.waterSizes.oneTapMl ?? oneTapDefaultMl);
    if (state == null) {
      // No profile: not set up yet, or everything was just erased.
      if (app.profile != null || _saved == _empty) return;
      try {
        await clearWidgetState();
        _saved = _empty;
      } on Object catch (e) {
        debugPrint('Widget not cleared: $e');
      }
      return;
    }
    final json = state.toJson();
    if (json == _saved) return;
    try {
      await saveWidgetState(state, now);
      _saved = json;
    } on Object catch (e) {
      debugPrint('Widget not updated: $e');
    }
  }

  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _launches?.cancel();
    if (_started) {
      today.removeListener(_changed);
      app.removeListener(_changed);
      masters?.removeListener(_changed);
      clock.minutes.removeListener(_onMinute);
    }
    opens.dispose();
  }
}

/// Gives screens the widget service (the shell listens for widget taps).
class HomeWidgetScope extends InheritedWidget {
  const HomeWidgetScope({super.key, required this.service, required super.child});

  final HomeWidgetService service;

  static HomeWidgetService? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HomeWidgetScope>()?.service;

  @override
  bool updateShouldNotify(HomeWidgetScope oldWidget) => service != oldWidget.service;
}

/// Asks the launcher to add the widget, or explains how to add it by hand.
Future<void> addHomeWidget(BuildContext context) async {
  if (!HomeWidgetService.supported) {
    showKSnack(context, 'The widget is for the phone app', icon: Icons.phone_android_rounded);
    return;
  }
  var asked = false;
  // The launcher's "Add widget" dialog is the app's own screen for app lock.
  final lock = LockScope.maybeOf(context);
  try {
    if (await HomeWidget.isRequestPinWidgetSupported() ?? false) {
      final pin = HomeWidget.requestPinWidget(qualifiedAndroidName: kWidgetProvider);
      await (lock == null ? pin : lock.suspendForLaunch(pin));
      asked = true;
    }
  } on Object catch (e) {
    debugPrint('Pinning the widget failed: $e');
  }
  if (!asked && context.mounted) {
    showKSnack(
      context,
      'Touch and hold your home screen, tap Widgets, then find OjasTrack',
      icon: Icons.widgets_rounded,
    );
  }
}

/// Runs a widget button in the background, without opening the app: logs the
/// water or ticks off the activity, redraws the widget, and tells the app if
/// it's open.
@pragma('vm:entry-point')
Future<void> widgetActionInBackground(Uri? uri) async {
  DartPluginRegistrant.ensureInitialized();
  final action = WidgetAction.parse(uri);
  if (action == null) return;
  final now = DateTime.now();
  final db = OjasDatabase();
  try {
    await runWidgetAction(db, action, now);
  } on Object catch (e, st) {
    debugPrint('Widget button failed: $e\n$st');
    await db.close();
    return;
  }
  tellAppAlertsChanged();
  try {
    await refreshWidgetFrom(db, now, alerts: AlertEngine.forPlatform());
  } on Object catch (e) {
    debugPrint('Widget not redrawn: $e');
  }
}

/// Carries out a widget button against the database, the same way the alert
/// buttons do. Without a profile (not set up yet, or everything erased)
/// the buttons do nothing.
Future<void> runWidgetAction(OjasDatabase db, WidgetAction action, DateTime now) async {
  if (!await hasLiveProfile(db)) return;
  await switch (action) {
    WaterAction(:final ml) => logWaterNow(db, ml, now),
    DoneAction(:final activityId, :final day) => markActivityDone(db, activityId, day),
  };
}

/// Rebuilds the widget's state from the database the way the running app
/// would, with the app's own controllers, then saves it. With [alerts] it
/// also plans the alerts again, as the app does after a change: a button
/// tapped while the app is closed would otherwise leave check-ins and
/// snoozed alerts planned from the old numbers. Owns [db]: it is closed at
/// the end.
Future<void> refreshWidgetFrom(
  OjasDatabase db,
  DateTime now, {
  AlertEngine? alerts,
  Future<void> Function(WidgetSnapshot snapshot, DateTime now) save = saveWidgetState,
  Future<void> Function() clear = clearWidgetState,
  Duration timeout = const Duration(seconds: 12),
}) async {
  final app = AppState(db);
  final clock = OjasClock();
  final water = WaterController(db, clock);
  final meals = MealController(db, clock);
  final training = TrainingController(db, clock);
  final prep = PrepController(db, clock);
  final today = TodayController(db, clock, water, meals, training, prep);
  final interviews = InterviewsController(db, clock);
  final reviews = ReviewController(db, clock);
  // Your water sizes, for the one-tap amount on the widget and the alerts.
  final masters = MastersController(db);
  bool ready() =>
      app.loaded &&
      today.loaded &&
      water.loaded &&
      meals.loaded &&
      training.loaded &&
      prep.loaded &&
      interviews.loaded &&
      reviews.loaded &&
      masters.loaded;
  try {
    await _whenReady([app, today, water, meals, training, prep, interviews, reviews, masters], ready, timeout);
    final profile = app.profile;
    if (profile != null) {
      // As app.dart does: free time ends at bedtime.
      today.dayEndMin = profile.sleepMin < 12 * 60 ? 24 * 60 - 1 : profile.sleepMin;
      today.wakeMin = profile.wakeMin;
    }
    try {
      final state = widgetStateOf(app, today, now, waterTapMl: masters.waterSizes.oneTapMl);
      if (state != null) {
        await save(state, now);
      } else if (profile == null) {
        await clear();
      }
    } finally {
      if (alerts != null) {
        await _planAlerts(app, today, clock, alerts, featureAlertSources(interviews, reviews), masters);
      }
    }
  } finally {
    masters.dispose();
    reviews.dispose();
    interviews.dispose();
    today.dispose();
    prep.dispose();
    training.dispose();
    meals.dispose();
    water.dispose();
    clock.dispose();
    app.dispose();
    // AppState starts closing the database without waiting; finish it so the
    // background job ends with the file closed.
    try {
      await db.close();
    } on Object {
      // Already closed.
    }
  }
}

/// One planning pass without the app (see AlertService.background).
Future<void> _planAlerts(
  AppState app,
  TodayController today,
  OjasClock clock,
  AlertEngine engine,
  List<AlertSource> sources,
  MastersController masters,
) async {
  final alerts = AlertService(
    app: app,
    today: today,
    clock: clock,
    engine: engine,
    sources: sources,
    background: true,
    masters: masters,
  );
  try {
    alerts.access = await engine.access();
    await alerts.sync(force: true);
  } on Object catch (e) {
    debugPrint('Alerts not planned again: $e');
  } finally {
    alerts.dispose();
  }
}

Future<void> _whenReady(List<Listenable> sources, bool Function() ready, Duration timeout) async {
  if (ready()) return;
  final done = Completer<void>();
  void check() {
    if (ready() && !done.isCompleted) done.complete();
  }

  final all = Listenable.merge(sources)..addListener(check);
  try {
    check();
    await done.future.timeout(timeout);
  } finally {
    all.removeListener(check);
  }
}
