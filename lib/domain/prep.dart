import 'dart:math' as math;

import '../data/db/database.dart';
import 'prep_types.dart';
import 'schedule_types.dart';

// ---- Revision ----

/// Days until a finished lesson comes back, step by step; the last repeats.
const revisionDays = [1, 3, 7, 21, 45, 90];

int get lastRevisionStep => revisionDays.length - 1;

/// The day a lesson at revision [step] comes back, counted from [from].
String reviewDayAfter(DateTime from, int step) {
  final d = dayOf(from);
  return dateKey(DateTime(d.year, d.month, d.day + revisionDays[step.clamp(0, lastRevisionStep)]));
}

/// The revision step after a review. Mostly "got it" moves on; a few shaky
/// cards repeat the step; a missed card steps back, and many go back to the start.
int nextRevisionStep(int step, {int got = 0, int shaky = 0, int missed = 0}) {
  final total = got + shaky + missed;
  if (total == 0) return math.min(step + 1, lastRevisionStep);
  if (missed * 4 > total) return 0;
  if (missed > 0) return math.max(0, step - 1);
  if (shaky * 2 > total) return step.clamp(0, lastRevisionStep);
  return math.min(step + 1, lastRevisionStep);
}

/// First revision days for lessons you had already finished before tracking
/// them: a couple a day from tomorrow, so they don't all land at once.
List<String> staggeredReviews(DateTime today, int count, {int perDay = 2}) {
  final d = dayOf(today);
  return [for (var i = 0; i < count; i++) dateKey(DateTime(d.year, d.month, d.day + 1 + i ~/ perDay))];
}

// ---- Lessons ----

/// Whether a lesson with these ticks is finished (learned and practised).
bool doneByTicks(int ticks) => Ticks.has(ticks, Ticks.done);

/// What is left for a lesson that has been started: "practice pending".
String? pendingLabel(LessonKind kind, int ticks) {
  if (kind != LessonKind.lesson || ticks == 0 || doneByTicks(ticks)) return null;
  if (!Ticks.has(ticks, Ticks.learned)) return 'learning pending';
  return 'practice pending';
}

/// A guess at what an imported line is, from its words.
LessonKind guessLessonKind(String title) {
  final t = title.toLowerCase();
  if (RegExp(r'linkedin|milestone').hasMatch(t)) return LessonKind.milestone;
  if (RegExp(r'assessment|mock|quiz|\btest\b|exam|revision').hasMatch(t)) return LessonKind.assessment;
  if (RegExp(r'project|build a|build an|implement|capstone').hasMatch(t)) return LessonKind.project;
  return LessonKind.lesson;
}

// ---- Pace ----

/// Lessons finished per week over the last [weeks] weeks (at least a week of
/// history is assumed, so one quick day doesn't look like a sprint).
double pacePerWeek(Iterable<DateTime> doneAts, DateTime now, {int weeks = 4}) {
  final from = now.subtract(Duration(days: weeks * 7));
  final recent = [for (final d in doneAts) if (d.isAfter(from) && !d.isAfter(now)) d];
  if (recent.isEmpty) return 0;
  final first = recent.reduce((a, b) => a.isBefore(b) ? a : b);
  final days = math.max(7, now.difference(first).inDays + 1);
  return recent.length * 7 / days;
}

/// The pace assumed until there is some history: three lessons a week.
const defaultPacePerWeek = 3.0;

/// When [remaining] items are done at [perWeek] a week.
DateTime forecastFinish(int remaining, double perWeek, DateTime today) {
  final d = dayOf(today);
  final days = perWeek <= 0 ? 0 : (remaining / perWeek * 7).ceil();
  return DateTime(d.year, d.month, d.day + days);
}

enum TargetPace { ahead, onTrack, behind, passed }

/// How your pace compares with the pace a target date needs.
({double needPerWeek, TargetPace state}) targetPace(int remaining, double perWeek, DateTime today, DateTime target) {
  final days = dayOf(target).difference(dayOf(today)).inDays;
  if (days <= 0) return (needPerWeek: remaining.toDouble(), state: remaining == 0 ? TargetPace.onTrack : TargetPace.passed);
  final need = remaining / (days / 7);
  final state = perWeek >= need * 1.1
      ? TargetPace.ahead
      : perWeek >= need * 0.9
          ? TargetPace.onTrack
          : TargetPace.behind;
  return (needPerWeek: need, state: state);
}

// ---- Focus time ----

/// Seconds actually spent in a focus block (pauses left out), so far if it is live.
int focusSeconds(FocusRow s, DateTime now) {
  final end = s.endedAt ?? now;
  var paused = s.pausedSec;
  final pausedAt = s.pausedAt;
  if (s.endedAt == null && pausedAt != null) paused += now.difference(pausedAt).inSeconds;
  return math.max(0, end.difference(s.startedAt).inSeconds - paused);
}

/// Days in a row with at least [minMinutes] of study. Today counts once it
/// gets there; until then the streak runs to yesterday.
int studyStreak(Map<String, int> minutesByDay, DateTime today, {int minMinutes = 15}) {
  var d = dayOf(today);
  DateTime before(DateTime x) => DateTime(x.year, x.month, x.day - 1);
  if ((minutesByDay[dateKey(d)] ?? 0) < minMinutes) d = before(d);
  var n = 0;
  while ((minutesByDay[dateKey(d)] ?? 0) >= minMinutes) {
    n++;
    d = before(d);
  }
  return n;
}

/// Study blocks in your plan: the study icon, or a focus activity named like one.
bool isStudyActivity(ActivityRow a) =>
    a.iconKey == 'study' ||
    (a.category == KCategory.focus &&
        RegExp(r'study|learn|prep|revis|course|lesson|leetcode|\bdsa\b|interview').hasMatch(a.title.toLowerCase()));

// ---- Outline, prompts and summaries ----

/// One item of a track in order, with its place ("Module 2, Lesson 4").
class OutlineItem {
  const OutlineItem({
    required this.moduleNo,
    required this.moduleTitle,
    required this.itemNo,
    required this.title,
    required this.kind,
    required this.ticks,
    required this.done,
  });

  final int moduleNo;
  final String moduleTitle;
  final int itemNo;
  final String title;
  final LessonKind kind;
  final int ticks;
  final bool done;

  String get place => kind == LessonKind.lesson ? 'Module $moduleNo, Lesson $itemNo' : 'Module $moduleNo';
}

/// How your AI tutor teaches each lesson (editable per track).
const defaultTeachingStyle = '''Teach it in this structure:
1. Concept: what it is, why it exists and when it is used, from the basics to advanced details.
2. Mental model: what actually happens internally, with a small diagram where it helps.
3. Syntax & examples: small, practical examples, explaining the code and its output.
4. Deep dive: important internal behaviour and how it shows up in real backend work, at the level expected of an experienced developer.
5. Common mistakes: misunderstandings, tricky edge cases and interview traps.
6. Hands-on practice: small exercises that need thinking. Let me attempt them first, don't reveal the solutions yet, then review my code and reasoning.
7. Interview preparation: beginner, intermediate and advanced questions (conceptual, practical and coding). Let me attempt them first.

Finish with a "## 📝 NOTES TO SAVE" section: concise, interview-focused Markdown with the key theory, syntax, comparisons, common mistakes and the interview questions WITH answers, ready to append to my master notes file. No assessment in the lesson notes.''';

String _list(Iterable<String> xs) => xs.join(', ');

/// "Completed / Current / Upcoming" for a track, ready to paste anywhere.
String progressText(String trackName, List<OutlineItem> items, {int upcoming = 4}) {
  final done = items.where((i) => i.done).length;
  final current = items.where((i) => !i.done).firstOrNull;
  final out = StringBuffer('$trackName progress: $done of ${items.length} done'
      '${items.isEmpty ? '' : ' (${(done * 100 / items.length).round()}%)'}\n\nCompleted:\n');
  final modules = <int, List<OutlineItem>>{};
  for (final i in items) {
    (modules[i.moduleNo] ??= []).add(i);
  }
  var any = false;
  for (final m in modules.values) {
    final finished = m.where((i) => i.done).toList();
    if (finished.isEmpty) continue;
    any = true;
    out.writeln(finished.length == m.length
        ? '- Module ${m.first.moduleNo}: ${m.first.moduleTitle} (all ${m.length})'
        : '- Module ${m.first.moduleNo} (${m.first.moduleTitle}): ${_list(finished.map((i) => i.title))}');
  }
  if (!any) out.writeln('- Nothing yet');
  final started = [
    for (final i in items)
      if (pendingLabel(i.kind, i.ticks) case final p?) '${i.title} ($p)',
  ];
  if (started.isNotEmpty) out.write('\nIn progress: ${_list(started)}\n');
  if (current != null) {
    out.write('\nCurrent: ${current.place}: ${current.title}\n');
    final next = items.skipWhile((i) => i != current).skip(1).where((i) => !i.done).take(upcoming);
    if (next.isNotEmpty) out.write('Upcoming: ${_list(next.map((i) => i.title))}\n');
  } else {
    out.write('\nEverything is done.\n');
  }
  return out.toString().trimRight();
}

/// A message that asks your AI tutor to teach the next lesson, with where you are.
String lessonPrompt(String trackName, List<OutlineItem> items, OutlineItem lesson, {String? style}) {
  final what = switch (lesson.kind) {
    LessonKind.lesson => 'Next lesson: ${lesson.place}: ${lesson.title} (${lesson.moduleTitle}).',
    LessonKind.project => 'Next up is a project in Module ${lesson.moduleNo} (${lesson.moduleTitle}): ${lesson.title}. '
        'Help me plan it in small steps that I build myself, then review my code.',
    LessonKind.assessment => 'Next up: ${lesson.title}, for Module ${lesson.moduleNo} (${lesson.moduleTitle}). '
        'Give me a concise revision sheet, important interview questions, coding problems and a mini assessment.',
    LessonKind.milestone => 'Next up: ${lesson.title}. Help me summarise what I learned and draft it honestly, '
        'without claiming expertise in things I have not practised.',
  };
  return [
    "Let's continue my $trackName roadmap. Please don't restart it; check my understanding with questions as we go.",
    what,
    if (lesson.kind == LessonKind.lesson) (style ?? defaultTeachingStyle).trim(),
    'Where I am:\n${progressText(trackName, items)}',
    'At the end, show my progress again: completed, current and upcoming lessons.',
  ].join('\n\n');
}

/// The facts for a post about a finished track.
String journeySummary({
  required String trackName,
  required List<String> modules,
  required int lessons,
  required int minutes,
  required int sessions,
  required DateTime? started,
  required DateTime now,
  required List<(String, String?)> projects,
  required List<String> scores,
}) {
  final weeks = started == null ? 0 : math.max(1, (now.difference(started).inDays / 7).round());
  return [
    'My $trackName journey${weeks > 0 ? ' over $weeks weeks' : ''}',
    '- ${(minutes / 60).round()} hours of focused study in $sessions ${sessions == 1 ? 'session' : 'sessions'}',
    '- $lessons lessons and projects finished',
    if (modules.isNotEmpty) '- Modules: ${_list(modules)}',
    if (projects.isNotEmpty) '- Projects:\n${projects.map((p) => '  - ${p.$1}${p.$2 == null ? '' : ' (${p.$2})'}').join('\n')}',
    if (scores.isNotEmpty) '- Scores: ${_list(scores)}',
    '',
    'Turn these into an honest LinkedIn post: what I learned, what I built, and an invitation for feedback.',
  ].join('\n');
}
