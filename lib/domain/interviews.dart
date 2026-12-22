/// Job applications and their interview rounds: counts per stage, the
/// response rate, what comes next, stale applications, a next step for each
/// application and reminders before each round; and the card picking and
/// scoring for mock interviews. Plain Dart, so all of it is easy to test.
library;

import 'dart:math' as math;

import '../core/format.dart';
import '../data/db/database.dart';
import 'interview_types.dart';
import 'prep_types.dart';
import 'progress.dart' show weekStart;
import 'schedule_types.dart' show dateKey;

// ---- Drafts ----

/// Where you found a job: the choices offered when adding one.
const jobSources = ['LinkedIn', 'Naukri', 'Referral', 'Company site', 'Other'];

/// The longest company and role the database takes.
const companyMaxLength = 80, roleMaxLength = 80;

String _cut(String s, int max) => s.length <= max ? s : s.substring(0, max);

String? _opt(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// An application as typed in its sheet, before it is saved.
class ApplicationDraft {
  const ApplicationDraft({
    required this.company,
    required this.role,
    this.stage = AppStage.applied,
    this.appliedDay,
    this.link,
    this.source,
    this.location,
    this.notes,
    this.trackId,
  });

  /// The draft for editing a saved application.
  factory ApplicationDraft.of(ApplicationRow a) => ApplicationDraft(
        company: a.company,
        role: a.role,
        stage: a.stage,
        appliedDay: a.appliedDay,
        link: a.link,
        source: a.source,
        location: a.location,
        notes: a.notes,
        trackId: a.trackId,
      );

  final String company;
  final String role;
  final AppStage stage;

  /// "yyyy-mm-dd" you applied, once you have.
  final String? appliedDay;
  final String? link;
  final String? source;
  final String? location;
  final String? notes;

  /// The Prep track to practise for it.
  final String? trackId;

  /// Company and role are needed; everything else is optional.
  bool get isValid => company.trim().isNotEmpty && role.trim().isNotEmpty;

  /// Trimmed and cut to what the database holds, with empty text as null.
  ApplicationDraft get tidy => ApplicationDraft(
        company: _cut(company.trim(), companyMaxLength),
        role: _cut(role.trim(), roleMaxLength),
        stage: stage,
        appliedDay: _opt(appliedDay),
        link: _opt(link),
        source: _opt(source),
        location: _opt(location),
        notes: _opt(notes),
        trackId: _opt(trackId),
      );
}

/// A round as typed in its sheet, before it is saved.
class RoundDraft {
  const RoundDraft({
    required this.kind,
    this.at,
    this.durationMin = 60,
    this.result = RoundResult.upcoming,
    this.topics,
    this.withWhom,
    this.link,
    this.notes,
  });

  /// The draft for editing a saved round.
  factory RoundDraft.of(RoundRow r) => RoundDraft(
        kind: r.kind,
        at: r.at,
        durationMin: r.durationMin,
        result: r.result,
        topics: r.topics,
        withWhom: r.withWhom,
        link: r.link,
        notes: r.notes,
      );

  final RoundKind kind;

  /// When it is; null until a time is agreed.
  final DateTime? at;
  final int durationMin;
  final RoundResult result;

  /// What it covers, separated by commas or new lines.
  final String? topics;
  final String? withWhom;
  final String? link;
  final String? notes;

  /// Trimmed, the time on the minute and a sensible length, empty text as null.
  RoundDraft get tidy {
    final t = at;
    return RoundDraft(
      kind: kind,
      at: t == null ? null : DateTime(t.year, t.month, t.day, t.hour, t.minute),
      durationMin: durationMin.clamp(5, 600),
      result: result,
      topics: _opt(topics),
      withWhom: _opt(withWhom),
      link: _opt(link),
      notes: _opt(notes),
    );
  }
}

// ---- Names and dates ----

/// "Technical round", "Phone screen", "Online test".
String roundName(RoundKind k) => switch (k) {
      RoundKind.onlineTest => 'Online test',
      RoundKind.phone => 'Phone screen',
      RoundKind.technical => 'Technical round',
      RoundKind.coding => 'Coding round',
      RoundKind.systemDesign => 'System design round',
      RoundKind.managerial => 'Managerial round',
      RoundKind.hr => 'HR round',
      RoundKind.other => 'Interview',
    };

/// [roundName] inside a sentence: "the technical round", "the HR round".
String roundNameInText(RoundKind k) {
  final name = roundName(k);
  return k == RoundKind.hr ? name : name[0].toLowerCase() + name.substring(1);
}

/// Whole calendar days from [from] to [to]; negative when [to] is earlier.
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// "today", "yesterday", "3 days ago", "2 weeks ago", "3 months ago".
String daysAgo(int days) => switch (days) {
      <= 0 => 'today',
      1 => 'yesterday',
      < 14 => '$days days ago',
      < 61 => '${days ~/ 7} weeks ago',
      _ => '${days ~/ 30} months ago',
    };

/// "Today 3:00 PM", "Tomorrow 11:30 AM", "Tue 29 Dec, 3:00 PM".
String roundWhen(DateTime at, DateTime now) {
  final d = daysBetween(now, at);
  final time = fmtTime(at);
  return switch (d) {
    0 => 'Today $time',
    1 => 'Tomorrow $time',
    -1 => 'Yesterday $time',
    _ => '${fmtShortDate(at)}${at.year == now.year ? '' : ' ${at.year}'}, $time',
  };
}

/// Time until [at]: a ticking "in 2:14:05" within a day, then "in 1 day 4h"
/// and "in 3 days".
String countdownText(DateTime at, DateTime now) {
  final left = at.difference(now);
  if (left <= Duration.zero) return 'now';
  if (left < const Duration(hours: 24)) return 'in ${fmtCountdown(left)}';
  if (left < const Duration(hours: 48)) {
    final h = left.inHours - 24;
    return h == 0 ? 'in 1 day' : 'in 1 day ${h}h';
  }
  return 'in ${left.inHours ~/ 24} days';
}

DateTime? _day(String? key) => key == null ? null : DateTime.tryParse(key);

// ---- Stages and counts ----

/// Stage groups.
extension AppStageGroups on AppStage {
  /// Sent and still waiting on a decision: applied to offer.
  bool get isActive => isOpen && this != AppStage.wishlist;

  /// Offers in hand or taken.
  bool get isOffer => this == AppStage.offer || this == AppStage.accepted;
}

/// Applications at each stage; every stage is in the map.
Map<AppStage, int> stageCounts(Iterable<ApplicationRow> apps) {
  final out = {for (final s in AppStage.values) s: 0};
  for (final a in apps) {
    out[a.stage] = out[a.stage]! + 1;
  }
  return out;
}

/// How many applications you sent, and how many of them heard back.
class ResponseStats {
  const ResponseStats(this.heard, this.sent);

  /// Got past applied: a later stage, or at least one round.
  final int heard;

  /// Every application past the wishlist.
  final int sent;

  /// From 0 to 1, or null before anything is sent.
  double? get rate => sent == 0 ? null : heard / sent;
}

/// The response rate: of the applications sent, those that got past applied.
/// A rejection or a withdrawal counts only when there was a round first.
ResponseStats responseStats(Iterable<ApplicationRow> apps, Iterable<RoundRow> rounds) {
  final withRounds = {for (final r in rounds) r.applicationId};
  var sent = 0, heard = 0;
  for (final a in apps) {
    if (a.stage == AppStage.wishlist) continue;
    sent++;
    final past = switch (a.stage) {
      AppStage.screening || AppStage.interviewing || AppStage.offer || AppStage.accepted => true,
      _ => withRounds.contains(a.id),
    };
    if (past) heard++;
  }
  return ResponseStats(heard, sent);
}

// ---- Rounds ----

/// A round with a time, together with its application.
class ScheduledRound {
  const ScheduledRound(this.round, this.app);

  final RoundRow round;
  final ApplicationRow app;

  DateTime get at => round.at!;
  DateTime get end => at.add(Duration(minutes: round.durationMin));

  /// Under way right now.
  bool isLive(DateTime now) => !now.isBefore(at) && now.isBefore(end);
}

/// Rounds still to come or under way, for applications still open, soonest
/// first. Rounds without a time, or already marked, are left out.
List<ScheduledRound> upcomingRounds(Iterable<RoundRow> rounds, Iterable<ApplicationRow> apps, DateTime now) {
  final byId = {for (final a in apps) a.id: a};
  return [
    for (final r in rounds)
      if (r.at != null && r.result == RoundResult.upcoming)
        if (byId[r.applicationId] case final a? when a.stage.isOpen)
          if (r.at!.add(Duration(minutes: r.durationMin)).isAfter(now)) ScheduledRound(r, a),
  ]..sort((x, y) => x.at.compareTo(y.at));
}

/// The next round to go to, if any.
ScheduledRound? nextRound(Iterable<RoundRow> rounds, Iterable<ApplicationRow> apps, DateTime now) =>
    upcomingRounds(rounds, apps, now).firstOrNull;

/// Rounds in the week (Monday to Sunday) that [now] is in, done or to come.
List<RoundRow> roundsInWeek(Iterable<RoundRow> rounds, DateTime now) {
  final start = weekStart(now);
  final end = DateTime(start.year, start.month, start.day + 7);
  return [
    for (final r in rounds)
      if (r.at case final at? when !at.isBefore(start) && at.isBefore(end)) r,
  ];
}

/// The round for the Today card: one under way or still to come today or
/// tomorrow; else one that ended earlier today and still needs a result.
ScheduledRound? roundForToday(Iterable<RoundRow> rounds, Iterable<ApplicationRow> apps, DateTime now) {
  final soon = upcomingRounds(rounds, apps, now).where((s) => daysBetween(now, s.at) <= 1).firstOrNull;
  if (soon != null) return soon;
  final byId = {for (final a in apps) a.id: a};
  final ended = [
    for (final r in rounds)
      if (r.at case final at? when r.result == RoundResult.upcoming && daysBetween(at, now) == 0)
        if (byId[r.applicationId] case final a? when a.stage.isOpen)
          if (!ScheduledRound(r, a).end.isAfter(now)) ScheduledRound(r, a),
  ]..sort((x, y) => y.at.compareTo(x.at));
  return ended.firstOrNull;
}

// ---- Stale applications and next steps ----

/// After this many days with nothing new, an open application counts as stale.
const staleAfterDays = 14;

/// When anything last happened on [a]: it was added or changed, you applied,
/// or one of its rounds was added, changed or took place.
DateTime lastActivity(ApplicationRow a, Iterable<RoundRow> rounds, DateTime now) {
  var last = a.updatedAt.isAfter(a.createdAt) ? a.updatedAt : a.createdAt;
  void see(DateTime? t) {
    if (t != null && t.isAfter(last)) last = t;
  }

  see(_day(a.appliedDay));
  for (final r in rounds) {
    if (r.applicationId != a.id) continue;
    see(r.updatedAt);
    if (r.at case final at? when !at.isAfter(now)) see(at);
  }
  return last;
}

/// Open applications (wishlist to offer) with nothing new for
/// [staleAfterDays] days and no round coming up.
List<ApplicationRow> staleApplications(Iterable<ApplicationRow> apps, Iterable<RoundRow> rounds, DateTime now) {
  final coming = {for (final s in upcomingRounds(rounds, apps, now)) s.app.id};
  return [
    for (final a in apps)
      if (a.stage.isOpen && !coming.contains(a.id) && daysBetween(lastActivity(a, rounds, now), now) >= staleAfterDays)
        a,
  ];
}

/// How a next-step line should read.
enum StepTone {
  /// Nothing to do but wait.
  calm,

  /// A round today or tomorrow.
  soon,

  /// Worth acting on: follow up, set a time, add a result.
  nudge,

  /// Good news.
  good,

  /// Decided.
  closed,
}

/// One line on what to do next for an application.
class NextStep {
  const NextStep(this.text, this.tone);

  final String text;
  final StepTone tone;
}

String _rounds(int n) => n == 1 ? '1 round' : '$n rounds';

/// What to do next for [a], from its stage and rounds: the next round, a
/// round that needs a time or a result, a follow-up after a quiet spell.
NextStep nextStep(ApplicationRow a, Iterable<RoundRow> allRounds, DateTime now) {
  final rounds = [for (final r in allRounds) if (r.applicationId == a.id) r];
  switch (a.stage) {
    case AppStage.accepted:
      return const NextStep('Offer accepted', StepTone.good);
    case AppStage.rejected:
      return NextStep(rounds.isEmpty ? 'Closed' : 'Closed after ${_rounds(rounds.length)}', StepTone.closed);
    case AppStage.withdrawn:
      return const NextStep('Withdrawn', StepTone.closed);
    default:
      break;
  }

  final next = nextRound(rounds, [a], now);
  if (next != null) {
    final name = roundName(next.round.kind);
    if (next.isLive(now)) return NextStep('$name under way', StepTone.soon);
    final d = daysBetween(now, next.at);
    final time = fmtTime(next.at);
    return switch (d) {
      0 => NextStep('$name today at $time', StepTone.soon),
      1 => NextStep('$name tomorrow at $time', StepTone.soon),
      _ => NextStep('$name on ${fmtShortDate(next.at)} at $time', StepTone.calm),
    };
  }
  if (a.stage == AppStage.offer) return const NextStep('Offer in hand · decide and reply', StepTone.good);

  final unset = rounds.where((r) => r.result == RoundResult.upcoming && r.at == null).firstOrNull;
  if (unset != null) return NextStep('Set a time for the ${roundNameInText(unset.kind)}', StepTone.nudge);

  // Rounds that took place or have a result, latest first.
  final past = [
    for (final r in rounds)
      if (r.result != RoundResult.upcoming || (r.at != null && !r.at!.isAfter(now))) r,
  ]..sort((x, y) => (y.at ?? y.createdAt).compareTo(x.at ?? x.createdAt));
  final idle = daysBetween(lastActivity(a, rounds, now), now);
  if (past.firstOrNull case final last?) {
    final name = roundNameInText(last.kind);
    final since = daysBetween(last.at ?? last.updatedAt, now);
    return switch (last.result) {
      RoundResult.upcoming => NextStep('How did the $name go?', StepTone.nudge),
      RoundResult.waiting when since >= 7 => NextStep('No word on the $name for $since days · follow up', StepTone.nudge),
      RoundResult.waiting => NextStep('Waiting to hear about the $name', StepTone.calm),
      RoundResult.passed => NextStep('Passed the $name · ask about the next round', StepTone.calm),
      RoundResult.failed => NextStep('Not through the $name · close it or ask for feedback', StepTone.nudge),
    };
  }

  switch (a.stage) {
    case AppStage.wishlist:
      return idle >= staleAfterDays
          ? NextStep('On your list for $idle days · apply or let it go', StepTone.nudge)
          : const NextStep('Not applied yet', StepTone.calm);
    case AppStage.interviewing:
      return const NextStep('Add the next round once it’s set', StepTone.calm);
    default:
      if (idle >= staleAfterDays) return NextStep('No reply in $idle days · follow up or close it', StepTone.nudge);
      if (idle >= 7) return NextStep('No reply in $idle days · a short follow-up helps', StepTone.nudge);
      if (a.stage == AppStage.screening) return const NextStep('In screening · waiting to hear', StepTone.calm);
      final applied = _day(a.appliedDay);
      return NextStep(
        applied == null ? 'Waiting to hear back' : 'Applied ${daysAgo(daysBetween(applied, now))} · give it a week',
        StepTone.calm,
      );
  }
}

/// The stage a round's result points to, or null when the application stays
/// where it is: not getting through closes it; passing an early round moves
/// it to interviewing, and passing the HR round in interviews to an offer.
AppStage? suggestedStage(AppStage current, RoundKind kind, RoundResult result) {
  if (!current.isOpen) return null;
  return switch (result) {
    RoundResult.failed => AppStage.rejected,
    RoundResult.passed when kind == RoundKind.hr && current == AppStage.interviewing => AppStage.offer,
    RoundResult.passed when current.index < AppStage.interviewing.index => AppStage.interviewing,
    _ => null,
  };
}

// ---- Checklist and reminders ----

/// A round's topics as a list: split at new lines, commas and semicolons,
/// without repeats.
List<String> topicsOf(String? topics) {
  final seen = <String>{};
  return [
    for (final t in (topics ?? '').split(RegExp(r'[\n,;•]')))
      if (t.trim() case final s when s.isNotEmpty && seen.add(s.toLowerCase())) s,
  ];
}

/// What to go over just before a round: its topics, or a few usual checks
/// for its kind when it has none.
List<String> roundChecklist(RoundRow r) {
  final topics = topicsOf(r.topics);
  if (topics.isNotEmpty) return topics.take(8).toList();
  final online = r.link == null ? <String>[] : ['Link, camera and mic work'];
  return switch (r.kind) {
    RoundKind.onlineTest => ['Quiet room and a charged laptop', 'Stable internet', 'Read each question twice'],
    RoundKind.technical || RoundKind.coding => [
        ...online,
        'Talk through your approach first',
        'Test with a small example',
        'Time and space complexity',
      ],
    RoundKind.systemDesign => [
        ...online,
        'Clarify requirements and scale',
        'Sketch the big picture first',
        'Trade-offs and bottlenecks',
      ],
    _ => [...online, 'Your one-minute introduction', 'Why this company', 'Two questions to ask them'],
  };
}

/// When a reminder rings before a round.
enum ReminderTime { eveningBefore, hourBefore }

/// The evening-before reminder rings at this minute of the day (8 PM).
const reminderEveningMin = 20 * 60;

/// The last reminder rings this many minutes before a round.
const reminderLeadMin = 60;

/// A reminder before a round, for the alert planner.
class RoundReminder {
  const RoundReminder({
    required this.key,
    required this.time,
    required this.at,
    required this.title,
    required this.body,
    required this.roundId,
    required this.applicationId,
    required this.day,
  });

  /// Stable name for the alert: "iv:{round id}:eve" or "iv:{round id}:hour",
  /// so planning again moves the alert instead of adding another.
  final String key;
  final ReminderTime time;
  final DateTime at;
  final String title;

  /// Lines separated by "\n"; the first is the summary.
  final String body;
  final String roundId;
  final String applicationId;

  /// The round's day, "yyyy-mm-dd".
  final String day;
}

/// Reminders for every round still to come: the evening before at 8 PM and
/// an hour before, soonest first. Times already past are left out.
List<RoundReminder> roundReminders(Iterable<RoundRow> rounds, Iterable<ApplicationRow> applications, DateTime now) {
  final out = <RoundReminder>[];
  for (final s in upcomingRounds(rounds, applications, now)) {
    final r = s.round, a = s.app, at = s.at;
    final name = roundName(r.kind);
    final topics = topicsOf(r.topics);
    final day = dateKey(at);
    final evening = DateTime(at.year, at.month, at.day - 1, 0, reminderEveningMin);
    if (evening.isAfter(now)) {
      out.add(RoundReminder(
        key: 'iv:${r.id}:eve',
        time: ReminderTime.eveningBefore,
        at: evening,
        title: 'Tomorrow: $name at ${a.company}',
        body: [
          '${fmtTime(at)} · ${a.role}',
          if (topics.isNotEmpty) 'Go over: ${topics.take(4).join(', ')}',
        ].join('\n'),
        roundId: r.id,
        applicationId: a.id,
        day: day,
      ));
    }
    final before = at.subtract(const Duration(minutes: reminderLeadMin));
    if (before.isAfter(now)) {
      out.add(RoundReminder(
        key: 'iv:${r.id}:hour',
        time: ReminderTime.hourBefore,
        at: before,
        title: 'In 1 hour: $name at ${a.company}',
        body: [
          '${fmtTime(at)} – ${fmtTime(s.end)} · ${a.role}',
          if (r.withWhom case final w?) 'With $w',
          if (r.link != null) 'The join link is in the app',
        ].join('\n'),
        roundId: r.id,
        applicationId: a.id,
        day: day,
      ));
    }
  }
  return out..sort((x, y) => x.at.compareTo(y.at));
}

// ---- Mock interviews ----

/// How many questions a mock interview can have.
const mockLengths = [5, 10, 15];

/// About how long one answer takes; the question timer fills over this.
const mockAnswerSec = 120;

int _tier(PrepCardRow c, Set<String> due) {
  final weak = c.lastResult == Recall.missed || c.lastResult == Recall.shaky;
  final isDue = due.contains(c.lessonId);
  if (weak && isDue) return 0;
  if (c.lastResult == Recall.missed) return 1;
  if (c.lastResult == Recall.shaky) return 2;
  if (isDue) return 3;
  if (c.lastResult == null) return 4;
  return 5;
}

/// Lessons take turns: the first card of each lesson, then the second of
/// each, and so on, so one topic doesn't fill the interview.
List<PrepCardRow> _takeTurns(List<PrepCardRow> cards) {
  final byLesson = <String, List<PrepCardRow>>{};
  for (final c in cards) {
    (byLesson[c.lessonId] ??= []).add(c);
  }
  final queues = byLesson.values.toList();
  final out = <PrepCardRow>[];
  for (var i = 0; out.length < cards.length; i++) {
    for (final q in queues) {
      if (i < q.length) out.add(q[i]);
    }
  }
  return out;
}

/// Picks up to [count] cards for a mock interview. Cards from lessons due for
/// revision and cards last missed or shaky come first, then cards never
/// asked, then the rest (longest since asked first). Lessons take turns
/// within each group, and the questions come in a shuffled order, as in a
/// real interview.
List<PrepCardRow> pickMockCards(
  Iterable<PrepCardRow> cards, {
  required int count,
  Set<String> dueLessonIds = const {},
  math.Random? random,
}) {
  final rnd = random ?? math.Random();
  final tiers = List.generate(6, (_) => <PrepCardRow>[]);
  for (final c in cards) {
    tiers[_tier(c, dueLessonIds)].add(c);
  }
  final ordered = <PrepCardRow>[];
  for (final (i, tier) in tiers.indexed) {
    if (i == tiers.length - 1) {
      final never = DateTime.fromMillisecondsSinceEpoch(0);
      tier.sort((a, b) => (a.reviewedAt ?? never).compareTo(b.reviewedAt ?? never));
    } else {
      tier.shuffle(rnd);
    }
    ordered.addAll(_takeTurns(tier));
  }
  return ordered.take(math.max(0, count)).toList()..shuffle(rnd);
}

/// A mock interview's points: one for each "got it" and half for each "shaky".
double mockPoints(Iterable<Recall> results) => results.fold(
      0.0,
      (n, r) => n +
          switch (r) {
            Recall.gotIt => 1.0,
            Recall.shaky => 0.5,
            Recall.missed => 0.0,
          },
    );

/// "7" or "7½".
String fmtPoints(double points) {
  final whole = points.floor();
  return points - whole >= 0.5 ? '$whole½' : '$whole';
}

/// A lesson whose answers went badly in a mock interview.
class WeakLesson {
  const WeakLesson(this.lessonId, this.missed, this.shaky);

  final String lessonId;
  final int missed;
  final int shaky;
}

/// Lessons with missed or shaky answers, worst first. [lessonOfCard] gives
/// each card's lesson.
List<WeakLesson> weakLessons(Map<String, Recall> results, Map<String, String> lessonOfCard) {
  final missed = <String, int>{}, shaky = <String, int>{}, order = <String>[];
  for (final e in results.entries) {
    final lesson = lessonOfCard[e.key];
    if (lesson == null || e.value == Recall.gotIt) continue;
    if (!missed.containsKey(lesson)) {
      order.add(lesson);
      missed[lesson] = 0;
      shaky[lesson] = 0;
    }
    if (e.value == Recall.missed) missed[lesson] = missed[lesson]! + 1;
    if (e.value == Recall.shaky) shaky[lesson] = shaky[lesson]! + 1;
  }
  final out = [for (final l in order) WeakLesson(l, missed[l]!, shaky[l]!)];
  out.sort((a, b) {
    final m = b.missed.compareTo(a.missed);
    return m != 0 ? m : b.shaky.compareTo(a.shaky);
  });
  return out;
}

/// The note saved with a mock interview's score: the track, the answers and
/// what to go over again.
String mockNote(String trackName, Map<Recall, int> counts, List<String> weakTitles) {
  final parts = [
    'Mock interview on $trackName: ${counts[Recall.gotIt] ?? 0} got it, '
        '${counts[Recall.shaky] ?? 0} shaky, ${counts[Recall.missed] ?? 0} missed.',
    if (weakTitles.isNotEmpty) 'Go over: ${weakTitles.take(5).join(', ')}.',
  ];
  return parts.join(' ');
}
