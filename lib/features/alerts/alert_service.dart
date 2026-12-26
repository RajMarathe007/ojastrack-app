import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../domain/alerts.dart';
import '../../domain/schedule_types.dart';
import '../../domain/settings.dart';
import '../../state/app_state.dart';
import '../masters/masters_controller.dart';
import '../today/data/today_controller.dart';
import 'alert_bridge.dart';
import 'alert_engine.dart';

/// Alerts another feature plans, such as interview rounds: the service plans
/// again when [changes] notifies and adds what [plan] gives.
class AlertSource {
  const AlertSource(this.changes, this.plan, {this.stale});

  final Listenable changes;
  final List<PlannedAlert> Function(DateTime now, KSettings settings) plan;

  /// Whether a snoozed alert from this source has lost its reason, such as
  /// a week reviewed while its reminder was snoozed.
  final bool Function(PlannedAlert alert)? stale;
}

/// Keeps the phone's alerts in line with your plan.
///
/// Plans again shortly after your schedule, logs, timers or settings change
/// and when the app comes back to the front, then touches only the alerts
/// that differ from what the phone already holds.
class AlertService extends ChangeNotifier {
  AlertService({
    required this.app,
    required this.today,
    required this.clock,
    required this.engine,
    this.sources = const [],
    this.debounce = const Duration(milliseconds: 600),
    this.background = false,
    this.masters,
  });

  final AppState app;
  final TodayController today;
  final OjasClock clock;
  final AlertEngine engine;
  final List<AlertSource> sources;
  final Duration debounce;

  /// Your water sizes, for what the water button ("+250 ml") adds (your
  /// one-tap size). Without them it adds the amount you log most.
  final MastersController? masters;

  /// A single pass for a widget or alert button, run while the app may be
  /// closed (see refreshWidgetFrom): it asks for nothing, as there is no
  /// screen to ask from, and leaves the timers' alerts alone, since only
  /// the open app knows its timers.
  final bool background;

  AlertAccess access = AlertAccess.unknown;

  /// Silent mode, Do not disturb and muted alert kinds, read when the app
  /// opens or comes back to the front.
  SoundCheck sound = SoundCheck.unknown;

  /// Everything planned from now on, soonest first.
  List<PlannedAlert> upcoming = const [];

  /// A tapped alert waiting for the app to open the right place.
  final taps = ValueNotifier<AlertTap?>(null);

  bool _started = false;
  bool _disposed = false;

  /// Whether the app is on screen, and how many screens that sound their
  /// own timers (focus, workout) are open.
  bool _inFront = true;
  int _timerScreens = 0;
  bool _asking = false;
  Timer? _timer;
  Future<void>? _running;
  bool _again = false;
  bool _force = false;
  String? _applied;

  /// The sounds the phone's channels were last made with, and whether the
  /// channels for sounds no longer used are all gone.
  String? _tonesApplied;
  bool _tonesTidy = true;
  bool _cleared = false;
  AlertChanges? _listening;
  AppLifecycleListener? _lifecycle;

  bool get ready =>
      app.loaded &&
      app.profile != null &&
      today.loaded &&
      today.water.loaded &&
      today.meals.loaded &&
      today.training.loaded &&
      today.prep.loaded &&
      (masters?.loaded ?? true);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    app.addListener(_changed);
    today.addListener(_changed);
    masters?.addListener(_changed);
    for (final s in sources) {
      s.changes.addListener(_sourceChanged);
    }
    try {
      await engine.init(_onTap);
      final launch = await engine.launchTap();
      if (launch != null) _onTap(launch);
      access = await engine.access();
      sound = await engine.soundCheck();
    } on Object catch (e) {
      debugPrint('Alerts unavailable: $e');
    }
    if (_disposed) return;
    if (engine.supported) {
      try {
        _listening = AlertChanges(_onBackgroundChange);
      } on Object catch (e) {
        debugPrint('Alert buttons will show on the next resume: $e');
      }
      _lifecycle = AppLifecycleListener(
        onResume: _onResume,
        onStateChange: (state) {
          final front = state == AppLifecycleState.resumed;
          if (front == _inFront) return;
          _inFront = front;
          // Leaving the app: timers must be able to ring from now on.
          sync();
        },
      );
    }
    _changed();
  }

  void _onTap(AlertTap tap) {
    if (tap.button == null) taps.value = tap;
  }

  /// An alert button may have written from the background: read again.
  void _reload() => app.db.markTablesUpdated([app.db.occurrences, app.db.waterLogs]);

  void _onBackgroundChange() {
    if (_disposed) return;
    _reload();
    sync(force: true);
  }

  Future<void> _onResume() async {
    if (_disposed) return;
    _listening?.claim();
    _reload();
    await refreshAccess();
    await sync(force: true);
  }

  Future<void> refreshAccess() async {
    try {
      access = await engine.access();
      sound = await engine.soundCheck();
    } on Object {
      return;
    }
    if (!_disposed) notifyListeners();
  }

  /// Opens the phone's settings for alerts (see [AlertEngine.openSettings]).
  Future<void> openSettings({AlertChannel? channel, bool doNotDisturb = false}) =>
      engine.openSettings(channel: channel, doNotDisturb: doNotDisturb);

  /// Asks the phone for permission to notify, or to ring on the minute.
  Future<void> requestAccess({bool exact = false}) async {
    try {
      access = await engine.requestAccess(exact: exact);
    } on Object catch (e) {
      debugPrint('Could not ask for alerts: $e');
    }
    if (_disposed) return;
    notifyListeners();
    await sync(force: true);
  }

  /// A screen that sounds its own timers opened or closed. While one shows
  /// with the app in front, a timer alert would only ring twice.
  void timerScreenShown() {
    _timerScreens++;
    _changed();
  }

  void timerScreenHidden() {
    _timerScreens = math.max(0, _timerScreens - 1);
    _changed();
  }

  void _changed() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(debounce, sync);
  }

  /// Another feature's data changed. That can make a snoozed alert of
  /// its pointless (a week reviewed) without changing the plan, so the
  /// phone's alerts are checked again even when the plan is the same.
  void _sourceChanged() {
    if (_disposed) return;
    _force = true;
    _changed();
  }

  /// Plans again and brings the phone's alerts in line. A call while one
  /// runs leads to one more run afterwards.
  Future<void> sync({bool force = false}) {
    if (force) _force = true;
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _run().whenComplete(() {
      _running = null;
      if (_again && !_disposed) {
        _again = false;
        sync();
      }
    });
  }

  Future<void> _run() async {
    if (_disposed) return;
    if (!ready) {
      if (app.loaded && app.profile == null) await _clearAll();
      return;
    }
    _cleared = false;
    final plan = planAlerts(inputs(clock.now));
    upcoming = plan;
    notifyListeners();
    // The time preview in debug builds only changes what the app shows.
    if (!engine.supported || clock.isPreviewing) return;
    await _applyTones();
    if (!app.settings.alerts.asked && !background) await _askOnce();
    // Outcomes, logs and the master switch count too: they can make a
    // snoozed alert pointless without changing the plan. So do the sounds:
    // a snoozed alert moves to a new one even when nothing planned does.
    final signature = [
      _toneNames(_tones()),
      for (final a in plan) '${a.id} ${a.payload}',
      for (final o in today.occurrences)
        if (o.day.compareTo(today.todayKey) >= 0) '${o.activityId} ${o.day} ${o.status.name}',
      '${today.water.todayMl} ${today.meals.todayProteinG} ${app.settings.alerts.on}',
    ].join('\n');
    if (!_force && signature == _applied) return;
    _force = false;
    try {
      final pending = await engine.pending();
      final wanted = {for (final a in plan) a.id};
      final cutoff = DateTime.now().add(const Duration(seconds: 5));
      for (final p in pending) {
        if (p.id == AlertIds.test || (background && AlertIds.isTimer(p.id))) continue;
        final snoozed = AlertIds.isSnooze(p.id);
        final stale = snoozed ? _snoozeIsStale(p) : !wanted.contains(p.id);
        if (stale) {
          await engine.cancel(p.id);
        } else if (snoozed) {
          // Snoozed before you picked another sound: rings with the new one.
          final a = PlannedAlert.fromPayload(p.id, p.payload)?.tuned(app.settings.alerts);
          if (a != null && a.payload != p.payload && a.at.isAfter(cutoff)) {
            await engine.schedule(a, exact: access.exact);
          }
        }
      }
      final have = {for (final p in pending) p.id: p.payload};
      for (final a in plan) {
        if (have[a.id] != a.payload && a.at.isAfter(cutoff)) await engine.schedule(a, exact: access.exact);
      }
      _applied = signature;
      // The alerts have moved: the channels they were on can go now.
      if (!_tonesTidy) await _applyTones();
    } on Object catch (e, st) {
      _applied = null;
      debugPrint('Could not update alerts: $e\n$st');
    }
  }

  /// Makes the phone's channels ring with the sounds picked in settings,
  /// when they changed. Plans are scheduled on these channels after; old
  /// channels still in use go on a later call.
  Future<void> _applyTones() async {
    final tones = _tones();
    final names = _toneNames(tones);
    final changed = names != _tonesApplied;
    // Same sounds: only old channels still to take away bring it back.
    if (!changed && _tonesTidy) return;
    try {
      _tonesTidy = await engine.useTones(tones);
      _tonesApplied = names;
      if (changed && !background) {
        // A channel made again may come back muted, as it was before.
        sound = await engine.soundCheck();
        if (!_disposed) notifyListeners();
      }
    } on Object catch (e) {
      debugPrint('Could not set alert sounds: $e');
    }
  }

  /// The sound each kind rings with now.
  Map<AlertChannel, AlertTone> _tones() => {
        for (final c in AlertChannel.values) c: ?app.settings.alerts.toneFor(c),
      };

  static String _toneNames(Map<AlertChannel, AlertTone> tones) =>
      [for (final e in tones.entries) '${e.key.name}:${e.value.name}'].join(',');

  /// Plays [tone] once, as [channel]'s alerts would ring, to try it.
  Future<TonePlay> playTone(AlertTone tone, AlertChannel channel) async {
    try {
      return await engine.playTone(tone, channel: channel);
    } on Object catch (e) {
      debugPrint('Could not play the tone: $e');
      return TonePlay.unavailable;
    }
  }

  Future<void> stopTone() async {
    try {
      await engine.stopTone();
    } on Object {
      // Nothing playing.
    }
  }

  /// No profile (everything was erased, or nothing is set up yet): no alert
  /// planned before may still ring. Done once until there is a profile again.
  Future<void> _clearAll() async {
    if (upcoming.isNotEmpty) {
      upcoming = const [];
      notifyListeners();
    }
    if (_cleared || !engine.supported || clock.isPreviewing) return;
    _cleared = true;
    _applied = null;
    try {
      // The ones already showing too: what they say was erased.
      await engine.cancelAll();
    } on Object catch (e) {
      _cleared = false;
      debugPrint('Could not clear alerts: $e');
    }
  }

  /// The first time alerts can run, ask the phone for permission once.
  Future<void> _askOnce() async {
    if (_asking) return;
    _asking = true;
    await app.setAlertPref(AlertPrefs.keyAsked, true);
    try {
      access = await engine.requestAccess();
    } on Object catch (e) {
      debugPrint('Could not ask for alerts: $e');
    }
  }

  /// A snoozed alert whose reason has gone: done, logged or turned off.
  bool _snoozeIsStale(PendingAlert p) {
    final a = PlannedAlert.fromPayload(p.id, p.payload);
    if (a == null) return true;
    if (a.kind == AlertKind.test) return false;
    if (!app.settings.alerts.on) return true;
    final isToday = a.day == today.todayKey;
    return switch (a.kind) {
      AlertKind.activity => today.occurrences
          .any((o) => o.activityId == a.activityId && o.day == a.day && o.status != OccurrenceStatus.pending),
      AlertKind.water => isToday && today.water.todayMl >= _waterTarget(today.day),
      AlertKind.protein => isToday && today.meals.todayProteinG >= (app.targets()?.proteinG ?? 0),
      _ => sources.any((s) => s.stale?.call(a) ?? false),
    };
  }

  /// What the planner looks at, from the app's live state.
  AlertInputs inputs(DateTime now) {
    final p = app.profile!;
    final prep = today.prep;
    final training = today.training;
    final focus = prep.live;
    final next = training.restNext;
    final timersOnScreen = _inFront && _timerScreens > 0;
    return AlertInputs(
      now: now,
      settings: app.settings,
      activities: today.activities,
      occurrences: today.occurrences,
      wakeMin: p.wakeMin,
      sleepMin: p.sleepMin,
      waterTargetOn: _waterTarget,
      waterTodayMl: today.water.todayMl,
      sipMl: today.water.usual,
      oneTapMl: masters?.waterSizes.oneTapMl,
      proteinTargetG: app.targets()?.proteinG ?? 0,
      proteinTodayG: today.meals.todayProteinG,
      revisionsOn: (day) {
        final (lessons, minutes) = prep.revisionLoadBy(dateKey(day));
        return RevisionLoad(lessons, minutes);
      },
      focusEndsAt: timersOnScreen || focus == null || focus.pausedAt != null
          ? null
          : focus.startedAt.add(Duration(seconds: focus.plannedMin * 60 + focus.pausedSec)),
      focusLabel: prep.lessonById(focus?.lessonId)?.title,
      breakEndsAt: timersOnScreen ? null : prep.breakEndsAt,
      restEndsAt: timersOnScreen ? null : training.restEndsAt,
      restNext: next == null ? null : '${next.exercise} · set ${next.setIndex + 1}',
      extra: [for (final s in sources) ...s.plan(now, app.settings)],
    );
  }

  int _waterTarget(DateTime day) {
    final workout = today
        .planOn(day)
        .where((x) => x.activity.category == KCategory.workout)
        .fold(0, (n, x) => n + x.activity.durationMin);
    return app.targets(workoutMinutes: workout)?.waterMl ?? 0;
  }

  /// Shows an alert right away, to check how alerts look and sound.
  /// A test alert on the loud channel (quiet hours don't apply), now or
  /// [after] a moment so you can lock the phone and see how it arrives.
  Future<void> sendTest({Duration after = Duration.zero}) {
    final at = DateTime.now().add(after);
    final test = PlannedAlert(
      id: AlertIds.test,
      key: 'test',
      kind: AlertKind.test,
      at: at,
      title: 'Alerts are on',
      body: 'This is how OjasTrack reminds you, with sound and a buzz. Buttons work without opening the app: try Snooze.',
      channel: AlertChannel.activities,
      buttons: const [AlertButton.snooze],
      snoozeMin: app.settings.alerts.snoozeMin,
    ).tuned(app.settings.alerts);
    return after == Duration.zero ? engine.show(test) : engine.schedule(test, exact: access.exact);
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    app.removeListener(_changed);
    today.removeListener(_changed);
    masters?.removeListener(_changed);
    for (final s in sources) {
      s.changes.removeListener(_sourceChanged);
    }
    _listening?.stop();
    _lifecycle?.dispose();
    taps.dispose();
    super.dispose();
  }
}

class AlertScope extends InheritedNotifier<AlertService> {
  const AlertScope({super.key, required AlertService service, required super.child}) : super(notifier: service);

  /// Read without rebuilding on changes.
  static AlertService of(BuildContext context) => maybeOf(context)!;

  static AlertService? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AlertScope>()?.notifier;

  /// Read and rebuild whenever the plan or access changes.
  static AlertService watch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AlertScope>()!.notifier!;
}
