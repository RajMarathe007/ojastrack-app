import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../domain/health_stats.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import 'health_repository.dart';
import 'health_source.dart';

/// How connecting went.
enum HealthConnectResult {
  /// Allowed and read: steps, sleep and weight are coming in.
  connected,

  /// Health Connect has to be installed or updated first.
  needsInstall,

  /// There is no Health Connect on this phone.
  unsupported,

  /// Nothing was allowed.
  denied,
}

/// Reads Samsung Health through Health Connect while it's on: when the app
/// starts, when it comes back to the front and when the day turns, at most
/// every [minGap], and whenever you ask. Each read saves a row per day (its
/// steps, and the night that ended that morning) and brings in new
/// weigh-ins. Read only: nothing is written back to Health Connect. Sample
/// data (the browser preview) is kept in memory and never saved.
class HealthService extends ChangeNotifier {
  HealthService({
    required this.app,
    required this.clock,
    HealthSource? source,
    this.minGap = const Duration(minutes: 15),
  }) : source = source ?? HealthSource.forPlatform() {
    _sub = repo.watchDays().listen((rows) {
      this.rows = rows;
      _days = null;
      loaded = true;
      notifyListeners();
    });
    app.addListener(_onApp);
    _onApp();
  }

  final AppState app;
  final OjasClock clock;
  final HealthSource source;

  /// Where what is read is kept: the database, or memory for sample data so
  /// it can never reach a backup or the sync server.
  late final HealthRepository repo = source.isDemo ? HealthRepository.memory() : HealthRepository(app.db);

  /// The shortest time between two reads that nobody asked for.
  final Duration minGap;

  late final StreamSubscription<List<HealthDayRow>> _sub;
  AppLifecycleListener? _lifecycle;

  /// Every day read so far, oldest first.
  List<HealthDayRow> rows = const [];

  /// Whether [rows] has come from the database yet.
  bool loaded = false;

  /// Null until checked.
  HealthAvailability? availability;

  /// What Health Connect allowed when last asked.
  HealthAccess access = HealthAccess.none;

  /// Whether [access] has been asked about yet.
  bool accessChecked = false;

  /// A read is going on.
  bool reading = false;

  /// Why the last read failed, in words for the screen; null when it worked.
  String? error;

  bool _started = false;
  bool _disposed = false;
  bool _firstSync = false;
  DateTime? _day;
  String? _settingsSeen;
  List<HealthDay>? _days;

  /// Set by [connect] and [disconnect] until the saved setting catches up.
  bool? _onNow;
  DateTime? _readNow;

  Future<HealthConnectResult>? _connecting;
  Future<void>? _running;
  Completer<void>? _queued;
  int? _queuedDays;
  bool _queuedForce = false;

  /// Wraps each Health Connect screen opened while connecting, so app lock
  /// counts every trip there as the app's own screen. app.dart sets it.
  LaunchGuard suspend = noGuard;

  /// Whether OjasTrack reads Samsung Health (this phone only).
  bool get on => _onNow ?? app.settings.flag(HealthKeys.on);

  /// When Health Connect was last read.
  DateTime? get lastRead {
    final ms = int.tryParse(app.settings.raw[HealthKeys.lastRead] ?? '');
    final saved = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    final local = _readNow;
    if (saved == null || (local != null && local.isAfter(saved))) return local;
    return saved;
  }

  /// Steps a day to aim for.
  int get stepsGoal => stepsGoalOf(app.settings);

  /// Minutes asleep a night to aim for.
  int get sleepGoalMin =>
      sleepGoalOf(app.settings, bedMin: app.profile?.sleepMin, wakeMin: app.profile?.wakeMin);

  /// Whether the sleep goal follows your sleep and wake-up times.
  bool get sleepGoalFromProfile => sleepGoalFollowsProfile(app.settings);

  /// [metric]'s goal: steps, or minutes asleep.
  int goalOf(HealthMetric metric) => metric == HealthMetric.steps ? stepsGoal : sleepGoalMin;

  /// Whether Today should invite you to connect: off, not put away, and
  /// Health Connect is (or can be) on this phone.
  bool get showInvite =>
      !on &&
      app.loaded &&
      !app.settings.flag(HealthKeys.inviteDismissed) &&
      availability != null &&
      availability != HealthAvailability.unsupported;

  /// Today, by the app's clock.
  DateTime get today => dayOf(clock.now);

  /// Every day read, oldest first.
  List<HealthDay> get days => _days ??= [
        for (final r in rows)
          HealthDay(
            day: parseDateKey(r.day),
            steps: r.steps,
            sleepMin: r.sleepMin,
            sleepStart: r.sleepStart,
            sleepEnd: r.sleepEnd,
          ),
      ];

  /// The day [day] as read, or null.
  HealthDay? dayOn(DateTime day) {
    final key = dateKey(day);
    for (final d in days.reversed) {
      if (dateKey(d.day) == key) return d;
    }
    return null;
  }

  /// Days in a row meeting [metric]'s goal.
  HealthStreak streakOf(HealthMetric metric) => healthStreak(days, metric, goalOf(metric), clock.now);

  /// Starts reading on its own: now (once settings are loaded), when the app
  /// comes back to the front and when the day turns.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    _day = dayOf(clock.now);
    clock.minutes.addListener(_onMinute);
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    await _checkAvailability();
    _maybeFirstSync();
  }

  void _onApp() {
    if (!app.loaded) return;
    final s = app.settings.raw;
    final seen = [
      for (final key in [
        HealthKeys.on,
        HealthKeys.stepsGoal,
        HealthKeys.sleepGoalMin,
        HealthKeys.lastRead,
        HealthKeys.inviteDismissed,
      ])
        s[key],
      app.profile?.sleepMin,
      app.profile?.wakeMin,
    ].join('|');
    final saved = app.settings.flag(HealthKeys.on);
    if (_onNow == saved) _onNow = null;
    if (seen != _settingsSeen) {
      final first = _settingsSeen == null;
      _settingsSeen = seen;
      if (!first) notifyListeners();
    }
    _maybeFirstSync();
  }

  void _maybeFirstSync() {
    if (!_started || _firstSync || !app.loaded) return;
    _firstSync = true;
    if (on) unawaited(refresh().then((_) => sync()));
  }

  void _onMinute() {
    final d = dayOf(clock.minutes.value);
    if (d == _day) return;
    _day = d; // Midnight: today has moved on.
    notifyListeners();
    // Health Connect answers only while OjasTrack is on screen: a read in
    // the background would come back empty yet count as the last read, and
    // hold back the read on coming back.
    final state = WidgetsBinding.instance.lifecycleState;
    if (on && (state == null || state == AppLifecycleState.resumed)) sync();
  }

  Future<void> _onResume() async {
    if (_disposed) return;
    // Access may have changed in Health Connect while the app was away.
    await refresh();
    if (on && !_disposed) await sync();
  }

  /// Looks again at whether Health Connect is there and, while on, what it
  /// allows, without reading anything. Access taken away in Health Connect
  /// shows at once, rather than at the next read up to 15 minutes later.
  Future<void> refresh() async {
    await _checkAvailability();
    if (_disposed || !on || availability != HealthAvailability.ready) return;
    final allowed = await source.hasAccess();
    if (_disposed) return;
    final problem = allowed.any ? (error == accessLost ? null : error) : accessLost;
    final changed = allowed != access || !accessChecked || problem != error;
    access = allowed;
    accessChecked = true;
    error = problem;
    if (changed) notifyListeners();
  }

  /// What [error] says while Health Connect lets OjasTrack read nothing.
  static const accessLost = 'OjasTrack can’t read Health Connect any more. Reconnect to allow it again.';

  Future<void> _checkAvailability() async {
    final a = await source.availability();
    if (_disposed || a == availability) return;
    availability = a;
    notifyListeners();
  }

  /// Turns reading on: checks Health Connect is there, asks to read steps,
  /// sleep and weight (and data older than 30 days), then reads the last
  /// 30 days. A second tap while that runs joins it: Health Connect answers
  /// one request at a time, and a second one would leave the first waiting
  /// for ever.
  Future<HealthConnectResult> connect() => _connecting ??= _connect().whenComplete(() => _connecting = null);

  Future<HealthConnectResult> _connect() async {
    final a = availability = await source.availability();
    if (_disposed) return HealthConnectResult.unsupported;
    notifyListeners();
    if (a == HealthAvailability.unsupported) return HealthConnectResult.unsupported;
    if (a == HealthAvailability.needsInstall) return HealthConnectResult.needsInstall;
    final allowed = access = await source.requestAccess(guard: suspend);
    accessChecked = true;
    if (_disposed) return HealthConnectResult.denied;
    notifyListeners();
    if (!allowed.any) return HealthConnectResult.denied;
    _onNow = true;
    error = null;
    await app.setSetting(HealthKeys.on, true);
    await sync(days: 30, force: true);
    return HealthConnectResult.connected;
  }

  /// Stops reading. What was read stays, and Today doesn't invite you to
  /// connect again. Health Connect keeps OjasTrack's permission until it's
  /// removed there ([openHealthConnect]).
  Future<void> disconnect() async {
    _onNow = false;
    error = null;
    notifyListeners();
    await app.setSetting(HealthKeys.on, false);
    await app.setSetting(HealthKeys.inviteDismissed, true);
  }

  /// Opens Health Connect; false when it couldn't be opened.
  Future<bool> openHealthConnect() => source.openSettings();

  /// Opens the Play Store to install or update Health Connect.
  Future<void> installHealthConnect() => source.install();

  /// Sets the steps goal, kept between 1,000 and 40,000.
  Future<void> setStepsGoal(int steps) => app.setSetting(HealthKeys.stepsGoal, steps.clamp(minStepsGoal, maxStepsGoal));

  /// Sets the sleep goal; null follows your sleep and wake-up times again.
  Future<void> setSleepGoal(int? minutes) =>
      app.setSetting(HealthKeys.sleepGoalMin, minutes == null ? '' : minutes.clamp(minSleepGoalMin, maxSleepGoalMin));

  /// Puts the invitation on Today away for good.
  Future<void> dismissInvite() => app.setSetting(HealthKeys.inviteDismissed, true);

  /// After a backup is restored: what was read since that backup is gone
  /// from this phone, so this reads back to where the restored days end
  /// (at least 30 days), and the next reads start from scratch too.
  Future<void> rereadAfterRestore() async {
    _readNow = null;
    await app.setSetting(HealthKeys.lastRead, '');
    if (_disposed || !on || repo.inMemory) return;
    final newest = await repo.newestDay();
    final since = newest == null ? 0 : (dayOf(clock.now).difference(parseDateKey(newest)).inHours / 24).round();
    await sync(days: math.max(30, since + 2), force: true);
  }

  /// Reads Health Connect and saves the last [days] days (by default since
  /// the last read, at least 3 and at most 30). Without [force] it waits
  /// [minGap] after the last read. A call while a read runs waits for it
  /// and then reads once more.
  Future<void> sync({int? days, bool force = false}) {
    if (_running != null) {
      final first = _queued == null;
      _queuedDays = first ? days : _wider(_queuedDays, days);
      _queuedForce = (!first && _queuedForce) || force;
      return (_queued ??= Completer<void>()).future;
    }
    final run = _running = _read(days, force).whenComplete(() {
      _running = null;
      final queued = _queued;
      if (queued == null) return;
      final d = _queuedDays, f = _queuedForce;
      _queued = null;
      _queuedDays = null;
      _queuedForce = false;
      if (_disposed) {
        queued.complete();
      } else {
        sync(days: d, force: f).whenComplete(queued.complete);
      }
    });
    return run;
  }

  static int? _wider(int? a, int? b) => a == null || b == null ? (a ?? b) : math.max(a, b);

  /// Days to read when nobody said: back to the day of the last read and a
  /// little before it, as Samsung Health can fill in a day late.
  static int _autoDays(DateTime? last, DateTime now) {
    if (last == null) return 30;
    final gap = (dayOf(now).difference(dayOf(last)).inHours / 24).round();
    return (gap + 2).clamp(3, 30);
  }

  Future<void> _read(int? days, bool force) async {
    if (_disposed || !app.loaded || !on) return;
    final now = clock.now;
    // Sample data lives in memory only, so after a restart it's all read again.
    final last = repo.inMemory ? _readNow : lastRead;
    if (!force && last != null) {
      final gap = now.difference(last);
      if (!gap.isNegative && gap < minGap) return;
    }
    reading = true;
    notifyListeners();
    try {
      final a = availability = await source.availability();
      if (a != HealthAvailability.ready) {
        error = a == HealthAvailability.needsInstall
            ? 'Health Connect needs an update before OjasTrack can read it.'
            : 'Health Connect isn’t available on this phone.';
        return;
      }
      final allowed = access = await source.hasAccess();
      accessChecked = true;
      if (!allowed.any) {
        error = accessLost;
        return;
      }
      final span = (days ?? _autoDays(last, now)).clamp(1, 400);
      final today = dayOf(now);
      final first = DateTime(today.year, today.month, today.day - (span - 1));
      final dayList = [for (var i = 0; i < span; i++) DateTime(first.year, first.month, first.day + i)];

      // Steps a local day at a time, so midnight splits them where you live.
      final steps = <String, int?>{};
      if (allowed.steps) {
        for (final d in dayList) {
          final next = DateTime(d.year, d.month, d.day + 1);
          steps[dateKey(d)] = await source.steps(d, next.isAfter(now) ? now : next);
        }
      }
      // A night can start the evening before the first day.
      final nights = allowed.sleep
          ? nightsByDay(await source.sleep(DateTime(first.year, first.month, first.day - 1), now))
          : const <String, SleepSession>{};
      final weights = allowed.weight ? await source.weights(first, now) : const <WeightReading>[];
      // Disconnected while this read ran: what it brought back isn't kept.
      if (_disposed || !on) return;

      await repo.saveDays([
        for (final d in dayList) HealthRead(dateKey(d), steps: steps[dateKey(d)], night: nights[dateKey(d)]),
      ], now);
      await repo.importWeights(weights);
      error = null;
      _readNow = now;
      await app.setSetting(HealthKeys.lastRead, now.millisecondsSinceEpoch);
    } on Object catch (e) {
      debugPrint('Samsung Health not read: $e');
      error = 'Couldn’t read Health Connect just now. Try Read now in a moment.';
    } finally {
      reading = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sub.cancel();
    repo.dispose();
    app.removeListener(_onApp);
    if (_started) clock.minutes.removeListener(_onMinute);
    _lifecycle?.dispose();
    super.dispose();
  }
}

/// Gives screens the Samsung Health service.
class HealthScope extends InheritedNotifier<HealthService> {
  const HealthScope({super.key, required HealthService service, required super.child}) : super(notifier: service);

  /// Read without rebuilding on changes.
  static HealthService of(BuildContext context) => maybeOf(context)!;

  static HealthService? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HealthScope>()?.notifier;

  /// Read and rebuild whenever something read, a goal or the status changes.
  static HealthService watch(BuildContext context) => maybeWatch(context)!;

  /// Like [watch], for widgets that may be shown without the service around.
  static HealthService? maybeWatch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HealthScope>()?.notifier;
}
