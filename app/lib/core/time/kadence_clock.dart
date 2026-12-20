import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../domain/settings.dart';
import '../../domain/sun.dart';
import 'day_phase.dart';

/// App-wide clock that also knows where the sun is.
///
/// Widgets listen to [seconds] (countdowns), [minutes] (most of the UI) or
/// [phase] (theme). A preview offset lets debug builds show the app at any
/// time of day.
class KadenceClock {
  KadenceClock() {
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  late final Timer _timer;
  Duration _offset = Duration.zero;
  SkyPlace _place = skyPlaces.first;
  (DateTime, SolarDay)? _sunCache;

  final ValueNotifier<DateTime> seconds = ValueNotifier(DateTime.now());
  final ValueNotifier<DateTime> minutes = ValueNotifier(DateTime.now());
  final ValueNotifier<DayPhase> phase = ValueNotifier(DayPhase.at(DateTime.now()));

  bool get isPreviewing => _offset != Duration.zero;

  DateTime get now => DateTime.now().add(_offset);

  SkyPlace get place => _place;

  void setPlace(SkyPlace place) {
    if (place.name == _place.name) return;
    _place = place;
    _sunCache = null;
    _tick(force: true);
  }

  SolarDay solarDay(DateTime t) {
    final day = DateTime(t.year, t.month, t.day);
    final cached = _sunCache;
    if (cached != null && cached.$1 == day) return cached.$2;
    final sun = Sun.day(day, _place.lat, _place.lon);
    _sunCache = (day, sun);
    return sun;
  }

  double sunElevation(DateTime t) => Sun.elevation(t, _place.lat, _place.lon);

  DayPhase phaseAt(DateTime t) => DayPhase.fromSun(t, solarDay(t), sunElevation(t));

  /// Pretend it is [minuteOfDay] (0–1439) today. Time keeps ticking from there.
  void previewAt(int minuteOfDay) {
    final real = DateTime.now();
    final target = DateTime(real.year, real.month, real.day, minuteOfDay ~/ 60,
        minuteOfDay % 60, real.second);
    _offset = target.difference(real);
    if (_offset == Duration.zero) _offset = const Duration(microseconds: 1);
    _tick(force: true);
  }

  void resetPreview() {
    _offset = Duration.zero;
    _tick(force: true);
  }

  void _tick({bool force = false}) {
    final n = now;
    seconds.value = n;
    final m = minutes.value;
    if (force || n.minute != m.minute || n.hour != m.hour || n.day != m.day) {
      minutes.value = n;
    }
    phase.value = phaseAt(n);
  }

  void dispose() {
    _timer.cancel();
    seconds.dispose();
    minutes.dispose();
    phase.dispose();
  }
}

class ClockScope extends InheritedWidget {
  const ClockScope({super.key, required this.clock, required super.child});

  final KadenceClock clock;

  /// The clock never changes identity, so no dependency is registered.
  static KadenceClock of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ClockScope>()!.clock;

  @override
  bool updateShouldNotify(ClockScope oldWidget) => oldWidget.clock != clock;
}
