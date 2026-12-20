import 'dart:math' as math;

/// Sunrise, sunset and solar noon for one day at one place.
class SolarDay {
  const SolarDay({
    required this.sunrise,
    required this.sunset,
    required this.solarNoon,
    this.isPolar = false,
  });

  final DateTime sunrise;
  final DateTime sunset;
  final DateTime solarNoon;

  /// True when the sun does not rise or set that day (far north/south);
  /// sunrise and sunset then fall back to 6 AM / 6 PM.
  final bool isPolar;

  Duration get daylight => sunset.difference(sunrise);
}

/// Offline solar position (NOAA general solar position equations).
/// Accurate to a minute or two, which is plenty for theming.
abstract final class Sun {
  static double _rad(double d) => d * math.pi / 180;
  static double _deg(double r) => r * 180 / math.pi;

  static ({double eqTime, double decl}) _params(DateTime local) {
    final start = DateTime(local.year);
    final dayOfYear = DateTime(local.year, local.month, local.day).difference(start).inDays + 1;
    final daysInYear = DateTime(local.year + 1).difference(start).inDays;
    final g = 2 * math.pi / daysInYear * (dayOfYear - 1 + (local.hour - 12) / 24);
    final eqTime = 229.18 *
        (0.000075 +
            0.001868 * math.cos(g) -
            0.032077 * math.sin(g) -
            0.014615 * math.cos(2 * g) -
            0.040849 * math.sin(2 * g));
    final decl = 0.006918 -
        0.399912 * math.cos(g) +
        0.070257 * math.sin(g) -
        0.006758 * math.cos(2 * g) +
        0.000907 * math.sin(2 * g) -
        0.002697 * math.cos(3 * g) +
        0.00148 * math.sin(3 * g);
    return (eqTime: eqTime, decl: decl);
  }

  /// Sun elevation above the horizon in degrees (negative below it).
  static double elevation(DateTime local, double lat, double lon, {int? tzOffsetMin}) {
    final p = _params(local);
    final tz = tzOffsetMin ?? local.timeZoneOffset.inMinutes;
    final trueSolarMin =
        local.hour * 60 + local.minute + local.second / 60 + p.eqTime + 4 * lon - tz;
    final hourAngle = _rad(trueSolarMin / 4 - 180);
    final phi = _rad(lat);
    final cosZenith = math.sin(phi) * math.sin(p.decl) +
        math.cos(phi) * math.cos(p.decl) * math.cos(hourAngle);
    return 90 - _deg(math.acos(cosZenith.clamp(-1.0, 1.0)));
  }

  static SolarDay day(DateTime date, double lat, double lon, {int? tzOffsetMin}) {
    final midnight = DateTime(date.year, date.month, date.day);
    final noonLocal = midnight.add(const Duration(hours: 12));
    final p = _params(noonLocal);
    final tz = tzOffsetMin ?? noonLocal.timeZoneOffset.inMinutes;
    final phi = _rad(lat);
    DateTime at(double minutes) => midnight.add(Duration(seconds: (minutes * 60).round()));

    final noonMin = 720 - 4 * lon - p.eqTime + tz;
    final cosHa = math.cos(_rad(90.833)) / (math.cos(phi) * math.cos(p.decl)) -
        math.tan(phi) * math.tan(p.decl);
    if (cosHa > 1 || cosHa < -1) {
      return SolarDay(
        sunrise: at(360),
        sunset: at(1080),
        solarNoon: at(noonMin),
        isPolar: true,
      );
    }
    final ha = _deg(math.acos(cosHa));
    return SolarDay(
      sunrise: at(noonMin - 4 * ha),
      sunset: at(noonMin + 4 * ha),
      solarNoon: at(noonMin),
    );
  }
}
