import 'dart:convert';
import 'dart:math' as math;

import '../core/format.dart';
import '../data/db/database.dart';
import 'alert_tones.dart';
import 'hydration.dart';
import 'interviews.dart' show RoundReminder;
import 'schedule.dart';
import 'schedule_types.dart';
import 'settings.dart';
import 'week_review.dart' show ReviewPrefs, nextReviewReminder, reviewReminderBody, reviewReminderTitle;

export 'alert_tones.dart';

/// What an alert is about. The code goes into the notification payload.
enum AlertKind {
  activity('a'),
  water('w'),
  protein('p'),
  revision('r'),
  review('v'),
  focusEnd('f'),
  breakEnd('b'),
  restEnd('s'),
  interview('i'),
  test('t');

  const AlertKind(this.code);
  final String code;

  static AlertKind? fromCode(String? code) => values.where((k) => k.code == code).firstOrNull;
}

/// How an alert arrives: each kind rings with its own sound. On Android each
/// is a notification channel, so it can also be tuned in the phone's settings.
enum AlertChannel {
  activities('Activities', 'Before your planned activities, and the weekly review', AlertTone.chime),
  water('Water', 'Water check-ins when you fall behind', AlertTone.drop),
  protein('Protein', 'Protein check-ins when you fall behind', AlertTone.marimba),
  study('Study', 'When lessons are due for revision', AlertTone.bell),
  timers('Timers', 'When a focus block, break or rest ends', AlertTone.pulse),
  quiet('Quiet hours', 'Alerts during quiet hours, without sound', null);

  const AlertChannel(this.label, this.description, this.defaultTone);
  final String label;
  final String description;

  /// The sound it rings with until you pick another; null for quiet hours,
  /// which make none.
  final AlertTone? defaultTone;

  /// Whether you pick its sound.
  bool get tunable => defaultTone != null;

  /// How its alerts buzz, in milliseconds (pause, buzz, pause, buzz…):
  /// short for reminders, longer for timers so you notice them mid-set.
  /// Quiet hours don't buzz.
  List<int> get buzz => switch (this) {
        timers => const [0, 450, 220, 450, 220, 450],
        quiet => const [],
        _ => const [0, 280, 160, 280],
      };

  /// How long a buzz lasts.
  int get buzzMs => buzz.fold(0, (a, b) => a + b);

  /// The Android channel id for this kind ringing with [tone]. Android keeps
  /// a channel's sound once the channel exists, so each sound gets its own
  /// channel. Version 3; version 2 had one sound for everything.
  String idFor(AlertTone? tone) => tunable ? 'ojas_${name}_3_${(tone ?? defaultTone!).name}' : 'ojas_${name}_3';

  /// Where an alert of [kind] rings, outside quiet hours.
  static AlertChannel forKind(AlertKind kind) => switch (kind) {
        AlertKind.water => water,
        AlertKind.protein => protein,
        AlertKind.revision => study,
        AlertKind.focusEnd || AlertKind.breakEnd || AlertKind.restEnd => timers,
        // Everything else rings like an activity.
        _ => activities,
      };

  static AlertChannel? byName(String? name) => values.where((c) => c.name == name).firstOrNull;

  /// Channel ids of versions 1 and 2, deleted when the new ones are made.
  static const oldIds = [
    'activities',
    'nudges',
    'timers',
    'quiet',
    'ojas_activities_2',
    'ojas_nudges_2',
    'ojas_timers_2',
    'ojas_quiet_2',
  ];
}

extension AlertTones on AlertPrefs {
  /// The sound [channel] rings with: the one you picked, or its default.
  /// Null for quiet hours.
  AlertTone? toneFor(AlertChannel channel) => channel.tunable ? tones[channel.name] ?? channel.defaultTone : null;
}

/// Buttons on an alert.
enum AlertButton { done, water, snooze }

/// Notification ids. Planned alerts and snoozed copies get stable ids from
/// their key, so planning again replaces rather than duplicates them.
abstract final class AlertIds {
  static const test = 1, focusEnd = 11, breakEnd = 12, restEnd = 13;
  static const _plannedBase = 1000;
  static const _snoozeBase = 1 << 29;

  static int planned(String key) => _plannedBase + _hash(key) % (1 << 28);
  static int snooze(String key) => _snoozeBase + _hash(key) % (1 << 28);
  static bool isSnooze(int id) => id >= _snoozeBase;

  /// The timers' own alerts, whose state lives only in the open app.
  static bool isTimer(int id) => id == focusEnd || id == breakEnd || id == restEnd;

  /// Small multiplier so the numbers stay exact on the web too.
  static int _hash(String s) {
    var h = 7;
    for (final c in utf8.encode(s)) {
      h = (h * 31 + c) & 0x3FFFFFFF;
    }
    return h;
  }
}

/// One alert at one moment.
class PlannedAlert {
  const PlannedAlert({
    required this.id,
    required this.key,
    required this.kind,
    required this.at,
    required this.title,
    required this.body,
    required this.channel,
    this.tone,
    this.buttons = const [],
    this.activityId,
    this.day,
    this.ml,
    this.snoozeMin = 10,
  });

  final int id;

  /// Stable name, e.g. `a:{activity id}:2026-12-22`.
  final String key;
  final AlertKind kind;
  final DateTime at;
  final String title;
  final String body;
  final AlertChannel channel;

  /// The sound picked for its kind; null rings with the kind's default.
  /// Planning fills it in from your settings (see [tuned]).
  final AlertTone? tone;
  final List<AlertButton> buttons;
  final String? activityId;

  /// The "yyyy-mm-dd" the alert belongs to.
  final String? day;

  /// Water the water button logs.
  final int? ml;
  final int snoozeMin;

  /// What it rings with: none in quiet hours.
  AlertTone? get sound => channel.tunable ? tone ?? channel.defaultTone : null;

  /// The Android channel it arrives on.
  String get channelId => channel.idFor(sound);

  String buttonLabel(AlertButton b) => switch (b) {
        AlertButton.done => 'Done',
        AlertButton.water => '+${fmtMl(ml ?? 250)}',
        AlertButton.snooze => 'Snooze $snoozeMin min',
      };

  /// Everything needed to show the alert again (a button press gets only
  /// this back), and to tell whether a scheduled copy is still current.
  String get payload => jsonEncode({
        'k': kind.code,
        'key': key,
        'at': at.millisecondsSinceEpoch,
        't': title,
        'b': body,
        'c': channel.name,
        'tn': ?sound?.name,
        // Copies scheduled on older channels, or with another sound, differ,
        // so they are scheduled again.
        'ch': channelId,
        if (buttons.isNotEmpty) 'x': [for (final b in buttons) b.name],
        'aid': ?activityId,
        'd': ?day,
        'ml': ?ml,
        'sn': snoozeMin,
      });

  static PlannedAlert? fromPayload(int id, String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final m = jsonDecode(payload) as Map<String, dynamic>;
      final kind = AlertKind.fromCode(m['k'] as String?);
      if (kind == null) return null;
      return PlannedAlert(
        id: id,
        key: m['key'] as String,
        kind: kind,
        at: DateTime.fromMillisecondsSinceEpoch(m['at'] as int),
        title: m['t'] as String,
        body: m['b'] as String,
        // Version 2 had one channel for all check-ins.
        channel: AlertChannel.byName(m['c'] as String?) ?? AlertChannel.forKind(kind),
        tone: AlertTone.byName(m['tn'] as String?),
        buttons: [
          for (final b in (m['x'] as List?) ?? const []) ...AlertButton.values.where((x) => x.name == b),
        ],
        activityId: m['aid'] as String?,
        day: m['d'] as String?,
        ml: m['ml'] as int?,
        snoozeMin: (m['sn'] as int?) ?? 10,
      );
    } on Object {
      return null;
    }
  }

  /// The same alert again, [snoozeMin] minutes after [now].
  PlannedAlert snoozed(DateTime now) => _copy(id: AlertIds.snooze(key), at: now.add(Duration(minutes: snoozeMin)));

  /// The same alert, ringing with the sound [prefs] picks for its kind.
  PlannedAlert tuned(AlertPrefs prefs) => _copy(tone: prefs.toneFor(channel));

  PlannedAlert _copy({int? id, DateTime? at, AlertTone? tone}) => PlannedAlert(
        id: id ?? this.id,
        key: key,
        kind: kind,
        at: at ?? this.at,
        title: title,
        body: body,
        channel: channel,
        tone: tone ?? this.tone,
        buttons: buttons,
        activityId: activityId,
        day: day,
        ml: ml,
        snoozeMin: snoozeMin,
      );
}

/// Lessons due for revision on a day, and about how long they take.
class RevisionLoad {
  const RevisionLoad(this.lessons, this.minutes);

  static const none = RevisionLoad(0, 0);

  final int lessons;
  final int minutes;
}

/// Everything the planner looks at.
class AlertInputs {
  const AlertInputs({
    required this.now,
    required this.settings,
    this.activities = const [],
    this.occurrences = const [],
    this.wakeMin = 390,
    this.sleepMin = 1350,
    this.waterTargetOn,
    this.waterTodayMl = 0,
    this.sipMl = 250,
    this.oneTapMl,
    this.proteinTargetG = 0,
    this.proteinTodayG = 0,
    this.revisionsOn,
    this.focusEndsAt,
    this.focusLabel,
    this.breakEndsAt,
    this.restEndsAt,
    this.restNext,
    this.extra = const [],
  });

  final DateTime now;
  final KSettings settings;
  final List<ActivityRow> activities;
  final List<OccurrenceRow> occurrences;
  final int wakeMin;
  final int sleepMin;

  /// The water target on a day (training days need more).
  final int Function(DateTime day)? waterTargetOn;
  final int waterTodayMl;

  /// The glass you usually log.
  final int sipMl;

  /// What the water button ("+250 ml") adds: your one-tap water size. Null
  /// uses [sipMl].
  final int? oneTapMl;

  /// What the water button ("+250 ml") adds.
  int get drinkMl => oneTapMl ?? sipMl;
  final int proteinTargetG;
  final int proteinTodayG;
  final RevisionLoad Function(DateTime day)? revisionsOn;

  /// When the running focus block ends (null when paused or none).
  final DateTime? focusEndsAt;
  final String? focusLabel;
  final DateTime? breakEndsAt;
  final DateTime? restEndsAt;

  /// What comes after the rest, e.g. "Bench press · set 3".
  final String? restNext;

  /// Alerts other features planned (interview rounds, for example).
  final List<PlannedAlert> extra;
}

/// Activity alerts are planned this many days ahead, today included. The
/// app plans again whenever it opens or something changes.
const alertDays = 7;

/// Check-ins need fresh numbers, so they are planned fewer days ahead.
const checkInDays = 3;

/// Stays well under the phone's alarm limit (Samsung allows 500 an app).
const maxAlerts = 150;

/// Every alert that should be waiting on the phone after [AlertInputs.now],
/// soonest first.
List<PlannedAlert> planAlerts(AlertInputs i) {
  final p = i.settings.alerts;
  if (!p.on) return const [];
  final out = <PlannedAlert>[];
  final today = dayOf(i.now);
  for (var d = 0; d < alertDays; d++) {
    final day = DateTime(today.year, today.month, today.day + d);
    final plan = planFor(day, i.activities, i.occurrences);
    if (p.activities) _activityAlerts(i, day, plan, out);
    if (d < checkInDays) {
      if (p.water) _waterAlerts(i, day, plan, d == 0, out);
      if (p.protein) _proteinAlerts(i, day, d == 0, out);
      if (p.revision) _revisionAlert(i, day, out);
    }
  }
  if (p.timers) _timerAlerts(i, out);
  out
    ..addAll(i.extra)
    ..retainWhere((a) => a.at.isAfter(i.now))
    ..sort((a, b) => a.at.compareTo(b.at));
  final seen = <int>{};
  return [
    for (final a in out)
      if (seen.add(a.id)) a.tuned(p),
  ].take(maxAlerts).toList();
}

DateTime _at(DateTime day, int minute) => DateTime(day.year, day.month, day.day, 0, minute);

int _minuteOf(DateTime t) => t.hour * 60 + t.minute;

String _inMinutes(int m) => m < 60 ? '$m min' : fmtMins(m);

int _round50(int ml) => math.max(50, (ml / 50).round() * 50);

void _activityAlerts(AlertInputs i, DateTime day, List<PlannedItem> plan, List<PlannedAlert> out) {
  final s = i.settings;
  final key = dateKey(day);
  for (final item in plan) {
    final status = item.occurrence?.status;
    if (status == OccurrenceStatus.done || status == OccurrenceStatus.missed) continue;
    final a = item.activity;
    final lead = a.alertBefore ?? s.alerts.leadMin;
    if (lead < 0) continue;
    final at = _at(day, item.startMin - lead);
    final water = a.category == KCategory.water;
    final note = a.note?.trim() ?? '';
    final k = 'a:${a.id}:$key';
    out.add(PlannedAlert(
      id: AlertIds.planned(k),
      key: k,
      kind: AlertKind.activity,
      at: at,
      title: a.title,
      body: [
        '${lead == 0 ? 'Starts now' : 'Starts in ${_inMinutes(lead)}'} · '
            '${fmtMinutes(item.startMin)} – ${fmtMinutes(item.endMin)}',
        if (note.isNotEmpty) note,
      ].join('\n'),
      channel: s.isQuiet(_minuteOf(at)) ? AlertChannel.quiet : AlertChannel.activities,
      buttons: [water ? AlertButton.water : AlertButton.done, AlertButton.snooze],
      activityId: a.id,
      day: key,
      ml: water ? i.drinkMl : null,
      snoozeMin: s.alerts.snoozeMin,
    ));
  }
}

/// Check-ins every few minutes through your drinking window, only at the
/// times you'd be a glass or so behind if you drank nothing more. Logging
/// water plans them again, so they move with you.
void _waterAlerts(AlertInputs i, DateTime day, List<PlannedItem> plan, bool isToday, List<PlannedAlert> out) {
  final target = i.waterTargetOn?.call(day) ?? 0;
  if (target <= 0) return;
  final drunk = isToday ? i.waterTodayMl : 0;
  if (drunk >= target) return;
  final s = i.settings;
  final window = DrinkWindow.fromRhythm(wakeMin: i.wakeMin, sleepMin: i.sleepMin);
  final threshold = math.max(150, (i.sipMl * 0.8).round());
  // Planned drinks have their own alert: no check-in right next to one.
  final planned = [
    for (final p in plan)
      if (p.activity.category == KCategory.water && !p.isDone) window.place(p.startMin % 1440),
  ];
  final key = dateKey(day);
  for (var m = window.startMin + s.alerts.waterEveryMin; m <= window.endMin; m += s.alerts.waterEveryMin) {
    final at = _at(day, m);
    if (!at.isAfter(i.now.add(const Duration(minutes: 5)))) continue;
    if (s.isQuiet(m) || planned.any((t) => (t - m).abs() < 45)) continue;
    final expected = expectedBy(m % 1440, target, window);
    final behind = expected - drunk;
    if (behind < threshold) continue;
    final k = 'w:$key:$m';
    out.add(PlannedAlert(
      id: AlertIds.planned(k),
      key: k,
      kind: AlertKind.water,
      at: at,
      title: 'Water check',
      body: isToday
          ? 'About ${fmtMl(_round50(behind))} behind pace · ${fmtLitres(drunk)} of ${fmtLitres(target)} so far'
          : 'Aim for about ${fmtLitres(expected)} by ${fmtMinutes(m)} · ${fmtLitres(target)} today',
      channel: AlertChannel.water,
      buttons: const [AlertButton.water, AlertButton.snooze],
      day: key,
      ml: i.drinkMl,
      snoozeMin: s.alerts.snoozeMin,
    ));
  }
}

/// How far through your eating day [minute] is: from waking up to an hour
/// before bed.
double _eatingProgress(int minute, int wakeMin, int sleepMin) {
  final bed = sleepMin <= wakeMin ? sleepMin + 1440 : sleepMin;
  final end = math.max(wakeMin + 360, bed - 60);
  final t = minute < wakeMin && minute + 1440 <= end ? minute + 1440 : minute;
  return ((t - wakeMin) / (end - wakeMin)).clamp(0.0, 1.0);
}

void _proteinAlerts(AlertInputs i, DateTime day, bool isToday, List<PlannedAlert> out) {
  final target = i.proteinTargetG;
  if (target <= 0) return;
  final eaten = isToday ? i.proteinTodayG : 0;
  if (eaten >= target) return;
  final s = i.settings;
  final key = dateKey(day);
  for (final t in s.alerts.proteinTimes) {
    final expected = (target * _eatingProgress(t, i.wakeMin, i.sleepMin)).round();
    // On track for that time already: no need.
    if (isToday && eaten >= expected * 0.85) continue;
    final k = 'p:$key:$t';
    out.add(PlannedAlert(
      id: AlertIds.planned(k),
      key: k,
      kind: AlertKind.protein,
      at: _at(day, t),
      title: 'Protein check-in',
      body: isToday
          ? '$eaten of $target g so far · ${target - eaten} g to go today'
          : 'Aim for about $expected g by ${fmtMinutes(t)} · $target g today',
      channel: s.isQuiet(t) ? AlertChannel.quiet : AlertChannel.protein,
      buttons: const [AlertButton.snooze],
      day: key,
      snoozeMin: s.alerts.snoozeMin,
    ));
  }
}

void _revisionAlert(AlertInputs i, DateTime day, List<PlannedAlert> out) {
  final load = i.revisionsOn?.call(day) ?? RevisionLoad.none;
  if (load.lessons == 0) return;
  final s = i.settings;
  final t = s.alerts.revisionAtMin;
  final key = dateKey(day);
  final k = 'r:$key';
  out.add(PlannedAlert(
    id: AlertIds.planned(k),
    key: k,
    kind: AlertKind.revision,
    at: _at(day, t),
    title: 'Revision time',
    body: '${load.lessons} ${load.lessons == 1 ? 'lesson' : 'lessons'} due · about ${_inMinutes(math.max(1, load.minutes))}',
    channel: s.isQuiet(t) ? AlertChannel.quiet : AlertChannel.study,
    buttons: const [AlertButton.snooze],
    day: key,
    snoozeMin: s.alerts.snoozeMin,
  ));
}

/// Reminders for interview rounds: the evening before and an hour before.
/// They ring like activity alerts and are off when those are.
List<PlannedAlert> interviewAlerts(Iterable<RoundReminder> reminders, KSettings s, DateTime now) {
  final p = s.alerts;
  if (!p.on || !p.activities) return const [];
  final end = dayOf(now).add(const Duration(days: alertDays));
  return [
    for (final r in reminders)
      if (r.at.isAfter(now) && r.at.isBefore(end))
        PlannedAlert(
          id: AlertIds.planned(r.key),
          key: r.key,
          kind: AlertKind.interview,
          at: r.at,
          title: r.title,
          body: r.body,
          channel: s.isQuiet(_minuteOf(r.at)) ? AlertChannel.quiet : AlertChannel.activities,
          activityId: r.applicationId,
          day: r.day,
          snoozeMin: p.snoozeMin,
        ),
  ];
}

/// The Sunday reminder to review the week, until that week is reviewed.
/// [reviewedWeeks] holds the Mondays ("yyyy-mm-dd") of the weeks reviewed.
/// Its day is the Monday of the week it is for.
List<PlannedAlert> reviewAlerts(Set<String> reviewedWeeks, KSettings s, DateTime now) {
  final prefs = ReviewPrefs.of(s);
  if (!s.alerts.on || !prefs.on) return const [];
  final at = nextReviewReminder(now, reviewedWeeks, atMin: prefs.atMin);
  if (at == null) return const [];
  final week = dateKey(DateTime(at.year, at.month, at.day - 6));
  final key = 'v:$week';
  return [
    PlannedAlert(
      id: AlertIds.planned(key),
      key: key,
      kind: AlertKind.review,
      at: at,
      title: reviewReminderTitle,
      body: reviewReminderBody,
      channel: s.isQuiet(prefs.atMin) ? AlertChannel.quiet : AlertChannel.activities,
      buttons: const [AlertButton.snooze],
      day: week,
      snoozeMin: s.alerts.snoozeMin,
    ),
  ];
}

/// Timers you started always ring, quiet hours or not.
void _timerAlerts(AlertInputs i, List<PlannedAlert> out) {
  PlannedAlert timer(int id, String key, AlertKind kind, DateTime at, String title, String body) =>
      PlannedAlert(id: id, key: key, kind: kind, at: at, title: title, body: body, channel: AlertChannel.timers);
  final focus = i.focusEndsAt, rest = i.restEndsAt, pause = i.breakEndsAt;
  if (focus != null) {
    out.add(timer(AlertIds.focusEnd, 'focus', AlertKind.focusEnd, focus, 'Focus block done',
        '${i.focusLabel ?? 'Focus'} · time for a short break'));
  }
  if (pause != null) {
    out.add(timer(AlertIds.breakEnd, 'break', AlertKind.breakEnd, pause, 'Break is over',
        'Ready for the next focus block?'));
  }
  if (rest != null) {
    out.add(timer(AlertIds.restEnd, 'rest', AlertKind.restEnd, rest, 'Rest is over',
        i.restNext ?? 'Time for your next set'));
  }
}

/// "Today", "Tomorrow" or "Thu 24 Dec" for the day of [at].
String alertDayLabel(DateTime at, DateTime now) {
  final diff = dayOf(at).difference(dayOf(now)).inHours;
  final days = (diff + 12) ~/ 24;
  return switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    _ => fmtShortDate(at),
  };
}
