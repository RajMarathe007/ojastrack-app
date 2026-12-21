/// Small formatting helpers (no intl dependency needed yet).
library;

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Minutes since midnight → "1:05 PM".
String fmtMinutes(int minuteOfDay) {
  final m = minuteOfDay % 1440;
  final h = m ~/ 60;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${(m % 60).toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
}

String fmtTime(DateTime t) => fmtMinutes(t.hour * 60 + t.minute);

String weekdayName(DateTime d) => _weekdays[d.weekday - 1];

/// "Monday, 21 December"
String fmtDate(DateTime d) => '${weekdayName(d)}, ${d.day} ${_months[d.month - 1]}';

/// Live countdown: "1:12:05" or "23:41".
String fmtCountdown(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// "Tue 22 Dec"
String fmtShortDate(DateTime d) =>
    '${weekdayName(d).substring(0, 3)} ${d.day} ${_months[d.month - 1].substring(0, 3)}';

/// "1h 12m", "45m".
String fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

/// Minutes → "1h 30m", "45m".
String fmtMins(int minutes) => fmtDuration(Duration(minutes: minutes));

/// 1250 → "1,250 ml".
String fmtMl(int ml) => '${_group(ml)} ml';

/// 4050 → "4,050".
String fmtInt(int n) => _group(n);

/// 3000 → "3 L", 2500 → "2.5 L".
String fmtLitres(int ml) {
  final l = ml / 1000;
  return '${l == l.roundToDouble() ? l.toStringAsFixed(0) : l.toStringAsFixed(1)} L';
}

String _group(int n) {
  final s = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}
