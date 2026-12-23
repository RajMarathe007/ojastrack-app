import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';

import '../../domain/health_stats.dart';
import '../../domain/schedule_types.dart';

/// Whether Health Connect can be read on this phone.
enum HealthAvailability {
  /// Installed and up to date.
  ready,

  /// Health Connect has to be installed or updated from the Play Store first.
  needsInstall,

  /// Not on this phone or platform (older Android, the browser preview).
  unsupported,
}

/// What Health Connect lets OjasTrack read.
@immutable
class HealthAccess {
  const HealthAccess({this.steps = false, this.sleep = false, this.weight = false, this.history = false});

  static const none = HealthAccess();
  static const everything = HealthAccess(steps: true, sleep: true, weight: true, history: true);

  final bool steps;
  final bool sleep;
  final bool weight;

  /// Data from before the last 30 days can be read too.
  final bool history;

  bool get any => steps || sleep || weight;
  bool get all => steps && sleep && weight;

  @override
  bool operator ==(Object other) =>
      other is HealthAccess &&
      other.steps == steps &&
      other.sleep == sleep &&
      other.weight == weight &&
      other.history == history;

  @override
  int get hashCode => Object.hash(steps, sleep, weight, history);
}

/// A weigh-in held by Health Connect, such as one from a smart scale or typed
/// into Samsung Health.
class WeightReading {
  const WeightReading({required this.at, required this.kg, required this.id});

  final DateTime at;
  final double kg;

  /// The Health Connect record id, so each reading is brought in once.
  final String id;
}

/// Where steps, sleep and weight are read from. Read only: nothing is ever
/// written back.
abstract class HealthSource {
  const HealthSource();

  /// Health Connect on Android; sample data in the browser preview of a
  /// debug build; nothing anywhere else.
  static HealthSource forPlatform() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return HealthConnectSource();
    if (kIsWeb && !kReleaseMode) return const DemoHealthSource();
    return const NoHealthSource();
  }

  /// Sample data rather than the owner's own.
  bool get isDemo => false;

  Future<HealthAvailability> availability();

  /// What OjasTrack may read right now.
  Future<HealthAccess> hasAccess();

  /// Asks to read steps, sleep and weight, and then for data older than 30
  /// days, each on a Health Connect screen opened through [guard]. Returns
  /// what was allowed.
  Future<HealthAccess> requestAccess({LaunchGuard guard = noGuard});

  /// Opens Health Connect, on OjasTrack's own page where the phone allows.
  /// False when it couldn't be opened.
  Future<bool> openSettings();

  /// Opens the Play Store to install or update Health Connect.
  Future<void> install();

  /// Total steps from [start] to [end], counted once even when several apps
  /// recorded them; null when unknown.
  Future<int?> steps(DateTime start, DateTime end);

  /// Sleeps that ended between [start] and [end].
  Future<List<SleepSession>> sleep(DateTime start, DateTime end);

  /// Weigh-ins between [start] and [end].
  Future<List<WeightReading>> weights(DateTime start, DateTime end);
}

/// Samsung Health's data through Health Connect (the health plugin).
class HealthConnectSource extends HealthSource {
  HealthConnectSource();

  late final Health _health = Health();
  Future<void>? _configured;

  /// Opens Health Connect (HealthSettingsChannel.kt).
  static const _channel = MethodChannel('com.ojastrack.app/health');

  static const _types = [HealthDataType.STEPS, HealthDataType.SLEEP_SESSION, HealthDataType.WEIGHT];

  /// Time awake inside a sleep, left out of the minutes asleep.
  static const _awake = [HealthDataType.SLEEP_AWAKE, HealthDataType.SLEEP_AWAKE_IN_BED, HealthDataType.SLEEP_OUT_OF_BED];

  /// The plugin is set up once, before its first use.
  Future<void> _ready() async {
    try {
      await (_configured ??= _health.configure());
    } on Object {
      _configured = null;
      rethrow;
    }
  }

  @override
  Future<HealthAvailability> availability() async {
    try {
      await _ready();
      return switch (await _health.getHealthConnectSdkStatus()) {
        HealthConnectSdkStatus.sdkAvailable => HealthAvailability.ready,
        HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired => HealthAvailability.needsInstall,
        _ => HealthAvailability.unsupported,
      };
    } on Object catch (e) {
      debugPrint('Health Connect status unknown: $e');
      return HealthAvailability.unsupported;
    }
  }

  @override
  Future<HealthAccess> hasAccess() async {
    try {
      await _ready();
      Future<bool> has(HealthDataType type) async => await _health.hasPermissions([type]) ?? false;
      return HealthAccess(
        steps: await has(HealthDataType.STEPS),
        sleep: await has(HealthDataType.SLEEP_SESSION),
        weight: await has(HealthDataType.WEIGHT),
        history: await _health.isHealthDataHistoryAuthorized(),
      );
    } on Object catch (e) {
      debugPrint('Health Connect access unknown: $e');
      return HealthAccess.none;
    }
  }

  @override
  Future<HealthAccess> requestAccess({LaunchGuard guard = noGuard}) async {
    try {
      await _ready();
      // Asking again for what is already allowed can leave the request
      // waiting, so only ask when something is missing.
      if (!(await hasAccess()).all) {
        await guard(_health.requestAuthorization(_types, permissions: [for (final _ in _types) HealthDataAccess.READ]));
      }
      final access = await hasAccess();
      if (access.any && !access.history && await _health.isHealthDataHistoryAvailable()) {
        await guard(_health.requestHealthDataHistoryAuthorization());
        return await hasAccess();
      }
      return access;
    } on Object catch (e) {
      debugPrint('Health Connect access not granted: $e');
      return hasAccess();
    }
  }

  @override
  Future<bool> openSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openHealthConnect') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('Health Connect did not open: $e');
      return false;
    }
  }

  @override
  Future<void> install() async {
    try {
      await _health.installHealthConnect();
    } on Object catch (e) {
      debugPrint('Play Store did not open: $e');
    }
  }

  @override
  Future<int?> steps(DateTime start, DateTime end) async {
    await _ready();
    return _health.getTotalStepsInInterval(start, end);
  }

  @override
  Future<List<SleepSession>> sleep(DateTime start, DateTime end) async {
    await _ready();
    final points = await _health.getHealthDataFromTypes(
      types: const [HealthDataType.SLEEP_SESSION, ..._awake],
      startTime: start,
      endTime: end,
    );
    int minutes(HealthDataPoint p) => p.dateTo.difference(p.dateFrom).inMinutes;
    // Each stage carries the id of the sleep it belongs to.
    final awake = <String, int>{};
    for (final p in points) {
      if (p.type != HealthDataType.SLEEP_SESSION) awake[p.uuid] = (awake[p.uuid] ?? 0) + minutes(p);
    }
    return [
      for (final p in points)
        if (p.type == HealthDataType.SLEEP_SESSION && !p.dateTo.isAfter(end))
          SleepSession(
            start: p.dateFrom,
            end: p.dateTo,
            asleepMin: math.max(0, minutes(p) - (awake[p.uuid] ?? 0)),
            id: p.uuid,
          ),
    ];
  }

  @override
  Future<List<WeightReading>> weights(DateTime start, DateTime end) async {
    await _ready();
    final points = await _health.getHealthDataFromTypes(
      types: const [HealthDataType.WEIGHT],
      startTime: start,
      endTime: end,
    );
    return [
      for (final p in points)
        if (p.value case NumericHealthValue(:final numericValue) when numericValue > 0 && numericValue < 400)
          WeightReading(at: p.dateFrom, kg: numericValue.toDouble(), id: p.uuid),
    ];
  }
}

/// Where there is no Health Connect: everything reads as unavailable.
class NoHealthSource extends HealthSource {
  const NoHealthSource();

  @override
  Future<HealthAvailability> availability() async => HealthAvailability.unsupported;

  @override
  Future<HealthAccess> hasAccess() async => HealthAccess.none;

  @override
  Future<HealthAccess> requestAccess({LaunchGuard guard = noGuard}) async => HealthAccess.none;

  @override
  Future<bool> openSettings() async => false;

  @override
  Future<void> install() async {}

  @override
  Future<int?> steps(DateTime start, DateTime end) async => null;

  @override
  Future<List<SleepSession>> sleep(DateTime start, DateTime end) async => const [];

  @override
  Future<List<WeightReading>> weights(DateTime start, DateTime end) async => const [];
}

/// Believable sample data for the browser preview and for pictures of the
/// screens: everyday step counts with quieter Sundays, nights of six and a
/// half to eight hours, and a weigh-in most mornings. The same day always
/// gives the same numbers, and nothing comes from after the time asked about.
class DemoHealthSource extends HealthSource {
  const DemoHealthSource();

  @override
  bool get isDemo => true;

  @override
  Future<HealthAvailability> availability() async => HealthAvailability.ready;

  @override
  Future<HealthAccess> hasAccess() async => HealthAccess.everything;

  @override
  Future<HealthAccess> requestAccess({LaunchGuard guard = noGuard}) async => HealthAccess.everything;

  @override
  Future<bool> openSettings() async => false;

  @override
  Future<void> install() async {}

  static math.Random _random(DateTime day, int salt) =>
      math.Random(day.year * 4000 + day.month * 200 + day.day * 5 + salt);

  /// A whole day's steps.
  static int fullDaySteps(DateTime day) {
    final r = _random(day, 1);
    final base = switch (day.weekday) {
      DateTime.saturday => 10200,
      DateTime.sunday => 6400,
      _ => 8700,
    };
    return (base + (r.nextDouble() - 0.4) * 4200).round().clamp(2600, 15800);
  }

  /// How much of a day's walking is done by [minute] of the day.
  static double _shareBy(int minute) {
    const curve = [(0, 0.0), (390, 0.02), (540, 0.24), (780, 0.46), (1080, 0.76), (1260, 0.96), (1440, 1.0)];
    for (var i = 1; i < curve.length; i++) {
      final (m1, v1) = curve[i];
      if (minute > m1) continue;
      final (m0, v0) = curve[i - 1];
      return v0 + (v1 - v0) * (minute - m0) / (m1 - m0);
    }
    return 1;
  }

  /// Steps on [t]'s day up to [t].
  static int _stepsBy(DateTime t) => (fullDaySteps(dayOf(t)) * _shareBy(t.hour * 60 + t.minute)).round();

  @override
  Future<int?> steps(DateTime start, DateTime end) async {
    var total = 0;
    for (var d = dayOf(start); d.isBefore(end); d = DateTime(d.year, d.month, d.day + 1)) {
      final next = DateTime(d.year, d.month, d.day + 1);
      final upTo = end.isBefore(next) ? _stepsBy(end) : fullDaySteps(d);
      final from = start.isAfter(d) ? _stepsBy(start) : 0;
      total += math.max(0, upTo - from);
    }
    return total;
  }

  /// The night that ended on [day]'s morning.
  static SleepSession nightBefore(DateTime day) {
    final r = _random(day, 2);
    final weekend = day.weekday == DateTime.saturday || day.weekday == DateTime.sunday;
    final bed = (weekend ? 23 * 60 + 35 : 22 * 60 + 55) + ((r.nextDouble() - 0.5) * 70).round();
    final asleep = (weekend ? 468 : 446) + ((r.nextDouble() - 0.5) * 90).round();
    final awake = 9 + (r.nextDouble() * 24).round();
    final start = DateTime(day.year, day.month, day.day - 1).add(Duration(minutes: bed));
    return SleepSession(
      start: start,
      end: start.add(Duration(minutes: asleep + awake)),
      asleepMin: asleep,
      id: 'demo-sleep-${dateKey(day)}',
    );
  }

  @override
  Future<List<SleepSession>> sleep(DateTime start, DateTime end) async => [
        for (var d = dayOf(start); !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1))
          if (nightBefore(d) case final s when !s.end.isAfter(end) && s.end.isAfter(start)) s,
      ];

  /// The morning weigh-in on [day], if there was one.
  static WeightReading? weighInOn(DateTime day) {
    final r = _random(day, 3);
    if (r.nextDouble() > 0.55) return null;
    final n = day.difference(DateTime(2026)).inHours / 24;
    final kg = 72.8 + 0.6 * math.sin(n / 21) + (r.nextDouble() - 0.5) * 0.5;
    return WeightReading(
      at: DateTime(day.year, day.month, day.day, 7, 4 + (r.nextDouble() * 20).round()),
      kg: (kg * 10).round() / 10,
      id: 'demo-weight-${dateKey(day)}',
    );
  }

  @override
  Future<List<WeightReading>> weights(DateTime start, DateTime end) async => [
        for (var d = dayOf(start); !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1))
          if (weighInOn(d) case final w? when !w.at.isBefore(start) && !w.at.isAfter(end)) w,
      ];
}

/// Wraps the trip to one Health Connect screen, so app lock counts it as the
/// app's own screen. Each screen gets its own: one trip each.
typedef LaunchGuard = Future<T> Function<T>(Future<T> launch);

/// A [LaunchGuard] that adds nothing.
Future<T> noGuard<T>(Future<T> launch) => launch;
