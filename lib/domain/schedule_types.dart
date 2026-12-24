/// Basic scheduling types shared by the database and the UI.
library;

enum KCategory {
  routine('Routine'),
  focus('Focus'),
  meal('Meal'),
  water('Hydration'),
  workout('Workout');

  const KCategory(this.label);
  final String label;
}

/// An activity repeats on certain weekdays, or happens once on one date.
enum RepeatKind { days, once }

/// What happened to one activity on one day. "Pending" means it was moved
/// to a different time on the same day and is not done yet.
enum OccurrenceStatus { pending, done, missed, moved }

/// Weekdays as bits: Mon = 1, Tue = 2, Wed = 4, Thu = 8, Fri = 16, Sat = 32, Sun = 64.
abstract final class DayMask {
  static const everyDay = 127;
  static const weekdays = 31;
  static const weekends = 96;

  static const shortNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const longNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  /// [weekday] uses DateTime's numbering: 1 = Monday … 7 = Sunday.
  static int bit(int weekday) => 1 << (weekday - 1);

  static bool has(int mask, int weekday) => mask & bit(weekday) != 0;

  static int toggle(int mask, int weekday) => mask ^ bit(weekday);

  static List<int> weekdaysIn(int mask) => [for (var d = 1; d <= 7; d++) if (has(mask, d)) d];

  /// "Every day", "Weekdays", "Weekends", "Only Monday", "Mon, Thu".
  static String describe(int mask) {
    if (mask == everyDay) return 'Every day';
    if (mask == weekdays) return 'Weekdays';
    if (mask == weekends) return 'Weekends';
    final days = weekdaysIn(mask);
    if (days.isEmpty) return 'No days';
    if (days.length == 1) return 'Only ${longNames[days.first - 1]}';
    return days.map((d) => shortNames[d - 1]).join(', ');
  }

  /// The days as words in a sentence, such as "Added Gym every day":
  /// "every day", "on weekdays", "on weekends", "on Monday", "on Mon, Thu".
  static String phrase(int mask) {
    if (mask == everyDay) return 'every day';
    if (mask == weekdays) return 'on weekdays';
    if (mask == weekends) return 'on weekends';
    final days = weekdaysIn(mask);
    if (days.isEmpty) return 'on no days';
    if (days.length == 1) return 'on ${longNames[days.first - 1]}';
    return 'on ${days.map((d) => shortNames[d - 1]).join(', ')}';
  }
}

/// Stable day key, independent of time zone: "2026-12-21".
String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseDateKey(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
