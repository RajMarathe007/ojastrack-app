/// Understands a plan or a reminder said out loud (or typed): "remind me to
/// call mom at 7", "meeting with the team tomorrow at 10 for 30 minutes",
/// "gym at 6 every weekday".
///
/// It finds when (a day, a time of day, a repeat), how long, how early to
/// alert, and what is left over becomes the title. It is plain Dart, so
/// every rule can be tested without a phone. The words are read as heard,
/// capitals and all, so a name in the title keeps its capital ("Call with
/// Asha").
///
/// The rules for when:
/// - A bare hour with no am or pm: 1 to 6 is in the afternoon, 12 is noon,
///   and 7 to 11 is the next time it comes (today if still ahead, else this
///   evening's, else tomorrow morning's). On another day, or in a repeat, 7
///   to 11 is in the morning. A part of the day said ("at 7 in the
///   evening") or a title such as "Dinner", "Breakfast" or "Go to bed"
///   says otherwise. Things done in the day ("dentist", "meeting", "class")
///   at 7 to 11 are in the morning unless "today" is said; waking up at 7 to
///   11 is in the morning. 12 is noon even with "Breakfast".
/// - "From 9 to 5": a range of bare hours that ends on a smaller one starts
///   in the morning and ends in the afternoon.
/// - A time already past today with no day said is tomorrow.
/// - "On Monday" and "next Monday" are the first Monday after today; "this
///   Monday" is today when today is Monday; "next week on Tuesday" is the
///   Tuesday of next week; "a week from today" is a week after today.
/// - "On the 3rd" is this month if still ahead, else next month; "on 28
///   December" is this year if still ahead, else next year; "next month"
///   is its 1st.
/// - A day with no time is 9:00, or the part of the day said: morning 9:00,
///   afternoon 15:00, evening 19:00, night 21:00 ("tonight").
/// - Today with no clock time, once that time has passed ("tonight" said at
///   22:30): in 30 minutes, or at 11:59 PM when that would be tomorrow.
/// - Nothing said about when: the same, as the Remind me sheet offers.
/// - Midnight is the end of the day said.
/// - A bare hour for an alarm, a wake-up or a reminder ("an alarm for 6",
///   "wake me up at 6", "get up at 5") is the next time it comes, morning or
///   evening; on another day or in a repeat ("wake me up every day at 6") it
///   is in the morning, and 12 is noon. "Alarm" in a title ("fix the fire
///   alarm") changes nothing. A reminder at a bare hour that comes within
///   two and a half hours, at night too, is that one ("remind me at 12:30",
///   said at 11:40 PM).
/// - "3 to 5" with no am or pm is a range of bare hours only before the end,
///   a word about when or a meeting ("3 to 5 tomorrow"): "pages 10 to 20"
///   and "2 to 3 chapters" count things. "At 10 to 6" is 5:50.
/// - An hour right after a day or a part of the day needs no "at" when
///   nothing follows it, or a task, a meal or an event does ("tomorrow 5",
///   "tomorrow 5 meeting", "kal subah 6 walk", "tomorrow 7 dinner with
///   Asha"); before something counted it is a count: "today 10 pushups" and
///   "tonight 2 dosas" are logs.
/// - "Tomorrow" said before 4 in the morning is the coming day, "tonight" the
///   night that is running (an hour of it already gone is the next night's),
///   and "on Saturday" the Saturday just begun (not "next Saturday").
/// - "Kal" and "udya" are tomorrow, "subah", "sham ko" and "raat ko" parts
///   of the day, "roz" every day, and "7 baje" is 7 o'clock. "Kal" said with
///   a verb in the past ("kal cricket khela") is yesterday: no plan.
/// - A question, a cancel, a "don't", something told in the past ("the
///   meeting was at 3") or a habit ("I call my parents every Sunday") makes
///   no plan.
/// - Days said with "every" ("every Monday and Thursday", "every day except
///   Sunday"), or a range alone ("Monday to Friday"), are one repeat on
///   those days. Without, days said together ("on Saturday and Sunday",
///   "this Saturday and Sunday") are a plan on each, once, and "from Friday
///   to Sunday" is once, from Friday. Moving a plan ("move the meeting from
///   Monday to Tuesday") makes none.
/// - "A day before" or "the day before" is an alert a day early; "once a day
///   before breakfast" is not.
/// - An errand ("call the plumber") is a plan with no time said, to pick one.
library;

import '../core/format.dart';
import 'schedule_types.dart';

// ---- What was said ----

/// Once, or on the weekdays of a [DayMask].
class PlanRepeat {
  /// Happens once, on the start's day.
  const PlanRepeat.once() : mask = 0;

  /// On the weekdays in [mask] (see [DayMask]); 0 means once.
  const PlanRepeat.days(this.mask);

  /// Every day of the week.
  const PlanRepeat.everyDay() : mask = DayMask.everyDay;

  /// Monday to Friday.
  const PlanRepeat.weekdays() : mask = DayMask.weekdays;

  /// Saturday and Sunday.
  const PlanRepeat.weekends() : mask = DayMask.weekends;

  /// Weekday bits, Monday = 1 … Sunday = 64; 0 means once.
  final int mask;

  /// Whether it happens only once.
  bool get isOnce => mask == 0;

  /// How the plan keeps it.
  RepeatKind get kind => isOnce ? RepeatKind.once : RepeatKind.days;

  /// "once", "every day", "on weekdays", "on Monday", "on Mon, Thu".
  String get phrase => isOnce ? 'once' : DayMask.phrase(mask);

  /// In as few words as a chip has room for: "once", "every day",
  /// "weekdays", "weekends", "Mondays", "Mon, Thu".
  String get short {
    if (isOnce) return 'once';
    if (mask == DayMask.everyDay) return 'every day';
    if (mask == DayMask.weekdays) return 'weekdays';
    if (mask == DayMask.weekends) return 'weekends';
    final days = DayMask.weekdaysIn(mask);
    if (days.length == 1) return '${DayMask.longNames[days.single - 1]}s';
    return days.map((d) => DayMask.shortNames[d - 1]).join(', ');
  }

  @override
  bool operator ==(Object other) => other is PlanRepeat && other.mask == mask;

  @override
  int get hashCode => mask.hashCode;

  @override
  String toString() => 'PlanRepeat($phrase)';
}

/// What was said about something to do later.
class SpokenPlan {
  const SpokenPlan({
    required this.title,
    required this.start,
    this.minutes,
    this.repeat = const PlanRepeat.once(),
    this.alertBefore = 0,
    this.timeSaid = false,
    this.daySaid = false,
    this.asked = false,
    this.ahead = false,
    this.alsoOn = const [],
  });

  /// What to do, tidied: "Call mom", "Meeting with the team", or "Reminder"
  /// when only a reminder was asked for.
  final String title;

  /// When it starts, to the minute; for a repeat, the first time it comes.
  final DateTime start;

  /// How long it lasts, when that was said; null lets the app pick.
  final int? minutes;

  /// Once, or the weekdays it repeats on.
  final PlanRepeat repeat;

  /// Minutes before the start to alert; 0 alerts on time.
  final int alertBefore;

  /// Whether a time of day was said: a clock time, noon, midnight, "in 10
  /// minutes" or a part of the day ("in the evening").
  final bool timeSaid;

  /// Whether a day was said: today, tomorrow, Friday, the 28th. The days of
  /// a repeat don't count.
  final bool daySaid;

  /// Whether it was asked for in so many words: "remind me", "schedule",
  /// "set a reminder", "don't forget".
  final bool asked;

  /// Whether what was said puts it ahead of the time it was said: a time or
  /// a part of the day still to come today, another day, a repeat or "in 10
  /// minutes". "Today" alone, a time already past, or nothing said about
  /// when, does not: "read 20 pages today" may be something done.
  final bool ahead;

  /// The starts of the same plan on the other days said with it, once each:
  /// "on Saturday and Sunday" is a plan on Saturday and one on Sunday. Only
  /// "every" makes days a repeat.
  final List<DateTime> alsoOn;

  /// Minutes since midnight, as the plan keeps a start.
  int get startMin => start.hour * 60 + start.minute;

  /// The start's day, as the plan keeps a one-off: "2026-12-21".
  String get onceDay => dateKey(start);

  /// When, in words, seen from [now]: "today at 7:00 PM", "tomorrow at 9:00
  /// AM", "Fri 25 Dec at 4:00 PM", "every day at 6:00 PM".
  String when(DateTime now) {
    final time = fmtTime(start);
    if (!repeat.isOnce) return '${repeat.phrase} at $time';
    final days = (dayOf(start).difference(dayOf(now)).inHours / 24).round();
    final day = switch (days) {
      0 => 'today',
      1 => 'tomorrow',
      _ => planDate(start, now),
    };
    return '$day at $time';
  }

  @override
  String toString() => 'SpokenPlan($title, $start, ${minutes ?? '-'} min, ${repeat.phrase}, alert $alertBefore)';
}

/// [day] in a few words, seen from [from]: "Fri 25 Dec", with the year when
/// it is a year or more away ("Wed 1 Mar 2028").
String planDate(DateTime day, DateTime from) {
  final text = fmtShortDate(day);
  final days = (dayOf(day).difference(dayOf(from)).inHours / 24).round();
  return days >= 365 ? '$text ${day.year}' : text;
}

/// Whether [text] asks to plan or be reminded of something, rather than
/// logs what was done: "remind me to call Asha at 6" and "dentist on
/// Friday" do; "called Asha at 6", "drank water at 7" and "when is my
/// meeting" don't. A clock time alone is not enough for words that aren't
/// a task ("lunch at 2" may be a meal you had), nor is "today" alone ("gym
/// today" may be done already).
bool soundsLikePlan(String text) => _Reading(text).isPlan;

/// Reads [text] (the words as heard or typed) as something to do later,
/// with its times worked out from [now]. Null when it is not a plan, or
/// says nothing to do.
SpokenPlan? readSpokenPlan(String text, {required DateTime now}) {
  final r = _Reading(text);
  if (!r.isPlan) return null;
  return r.heard.resolve(r.title ?? r.asked!, now, asked: r.why == _Why.ask);
}

/// Where plan parts start in [text], as character offsets, so "drank 2
/// glasses of water and remind me to call Asha at 6" can be split into
/// what to log and what to plan. Each part runs to the next start; see
/// [planParts] for where each one ends.
List<int> planStarts(String text) => [for (final (start, _) in planParts(text)) start];

/// The plan parts in [text], as (start, end) character offsets. A part
/// ends where the next one starts (a clause with a task of its own, or a
/// time of its own once the part has a when: "call mom at 7 and gym at 6
/// every weekday"), or where words about something done begin again ("…,
/// and ate 2 eggs"). Words that only carry on ("remind me to buy milk and
/// eggs tomorrow") stay in the part.
List<(int, int)> planParts(String text) {
  final words = _words(text);
  final clauses = <(int, int)>[];
  var from = 0;
  bool day(int i) => i >= 0 && i < words.length && _dayNameRe.hasMatch(words[i].low);
  bool stopBefore(int i) => _stopRe.hasMatch(text.substring(words[i - 1].end, words[i].start));
  bool task(int a, int b) => _Reading(text.substring(words[a].start, words[b].end)).title != null;
  // "Every Monday, Wednesday and Friday": a list of days stays one clause,
  // unless each side has a task of its own ("dentist on Friday and
  // Saturday party at 8").
  bool list(int last, int next) {
    if (!day(last) || !day(next)) return false;
    var k = next;
    while (k + 1 < words.length && !_joiners.contains(words[k + 1].low) && !stopBefore(k + 1)) {
      k++;
    }
    return !(task(from, last) && task(next, k));
  }

  // "Between 3 and 4" is one time.
  bool between(int i) {
    if (i + 1 >= words.length || !_digitsRe.hasMatch(words[i + 1].low)) return false;
    var k = i - 1;
    if (k >= 0 && const {'am', 'pm', 'oclock'}.contains(words[k].low)) k--;
    return k >= 1 && _digitsRe.hasMatch(words[k].low) && words[k - 1].low == 'between';
  }

  for (var i = 0; i < words.length; i++) {
    if (_joiners.contains(words[i].low) && !list(i - 1, i + 1) && !(words[i].low == 'and' && between(i))) {
      if (i > from) clauses.add((from, i));
      from = i + 1;
    } else if (i > from && stopBefore(i) && !list(i - 1, i)) {
      clauses.add((from, i));
      from = i;
    }
  }
  if (from < words.length) clauses.add((from, words.length));

  _Reading read(int a, int b) => _Reading(text.substring(words[a].start, words[b - 1].end));
  final readings = [for (final (a, b) in clauses) read(a, b)];
  final parts = <(int, int)>[];
  int? open;
  var end = 0;
  void close() {
    if (open != null) parts.add((open!, end));
    open = null;
  }

  for (var c = 0; c < clauses.length; c++) {
    final (a, b) = clauses[c];
    final r = readings[c];
    if (r.isLog) {
      close();
      // "drank water remind me at 5": the ask starts a part of its own.
      if (r.askAt case final k?) {
        open = words[a].start + k;
        end = words[b - 1].end;
      }
      continue;
    }
    if (open != null) {
      // A clause with its own task starts the next part; so does one with a
      // time or repeat of its own once the part has its when ("call mom at
      // 7 and gym at 6 every weekday"). Others carry on.
      final h = r.heard;
      _When sofar() => _Reading(text.substring(open!, end)).heard;
      final ownWhen = (h.timeSaid || h.mask != null) && sofar().said;
      if (r.isPlan && r.title != null && (r.why != _Why.when || ownWhen)) {
        close();
        open = words[a].start;
      } else if ((h.clock?.bare ?? false) &&
          !h.daySaid &&
          h.mask == null &&
          !h.weekly &&
          r.onlyWhen &&
          sofar().clock != null) {
        // A second bare hour alone ("remind me to drink water at 10 and at
        // 4") can't join the first plan: it is left to be read on its own,
        // and shows as not understood. With am or pm it stays in the title.
        close();
        continue;
      }
      end = words[b - 1].end;
      continue;
    }
    // The clauses after it that may finish it: "Asha's birthday, remind me
    // tomorrow". A few are enough, and keep long speech quick.
    var z = c;
    while (z + 1 < clauses.length && z < c + 3 && !readings[z + 1].isLog) {
      z++;
    }
    // A plan by itself, or with the clauses after it ("Asha's birthday,
    // remind me tomorrow").
    if (r.isPlan || read(a, clauses[z].$2).isPlan) {
      open = words[a].start;
      end = words[b - 1].end;
    } else if (r.askAt case final k?) {
      open = words[a].start + k;
      end = words[b - 1].end;
    }
  }
  close();
  return parts;
}

/// Words that join clauses: "drank water and remind me…".
const _joiners = {'and', 'then', 'also', 'plus', 'but', 'so'};
final _stopRe = RegExp(r'[,.;!?\n]');

// ---- Words ----

/// One word as heard, and the form the rules read: lower case, numbers as
/// digits, "p.m." as "pm", "o'clock" as "oclock".
class _Word {
  const _Word(this.raw, this.low, this.start, this.end);

  final String raw;
  final String low;

  /// Where it is in the text.
  final int start;
  final int end;
}

/// Words, numbers ("5:30", "1.5", "28th"), "a.m." and a dash between
/// numbers ("3-4 pm"), which reads as "to".
final _wordRe = RegExp(
  r'(?<!\p{L})[ap]\.\s?m\.?(?![\p{L}\p{N}])'
  r'|(?<=\d\s?)[-–](?=\s?\d)'
  r'|\d+(?:st|nd|rd|th)(?![\p{L}\p{N}])'
  r'|\d+(?:[:.]\d+)?'
  r"|[\p{L}\p{N}]+(?:['’‘-][\p{L}\p{N}]+)*"
  r'|&',
  unicode: true,
  caseSensitive: false,
);

const _ones = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10,
  'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16, 'seventeen': 17,
  'eighteen': 18, 'nineteen': 19,
};
const _tens = {
  'twenty': 20, 'thirty': 30, 'forty': 40, 'fourty': 40, 'fifty': 50, 'sixty': 60, 'seventy': 70, 'eighty': 80,
  'ninety': 90,
};
const _nths = {
  'first': 1, 'second': 2, 'third': 3, 'fourth': 4, 'fifth': 5, 'sixth': 6, 'seventh': 7, 'eighth': 8, 'ninth': 9,
  'tenth': 10, 'eleventh': 11, 'twelfth': 12, 'thirteenth': 13, 'fourteenth': 14, 'fifteenth': 15, 'sixteenth': 16,
  'seventeenth': 17, 'eighteenth': 18, 'nineteenth': 19, 'twentieth': 20, 'thirtieth': 30,
};

final _digitsRe = RegExp(r'^\d+(?:[:.]\d+)?$');
final _monthRe = RegExp('^(?:$_monthW)\$');

String _lowOf(String raw) {
  final w = raw.toLowerCase().replaceAll(RegExp('[’‘]'), "'");
  if (w.startsWith(RegExp(r'[ap]\.'))) return '${w[0]}m';
  return switch (w) {
    '-' || '–' => 'to',
    '&' => 'and',
    "o'clock" || 'baje' || 'bajey' || 'vajta' => 'oclock',
    _ => w,
  };
}

/// The words of [text], with numbers said in words as digits: "seven
/// thirty pm" is "7 30 pm", "the twenty eighth" is "the 28th".
List<_Word> _words(String text) {
  final found = [for (final m in _wordRe.allMatches(text)) _Word(m[0]!, _lowOf(m[0]!), m.start, m.end)];
  final out = <_Word>[];
  for (var i = 0; i < found.length; i++) {
    final w = found[i];
    final prev = out.isEmpty ? null : out.last.low;
    final next = i + 1 < found.length ? found[i + 1].low : null;
    final after = i + 2 < found.length ? found[i + 2].low : null;
    _Word upTo(int j, String low) => _Word(text.substring(w.start, found[j].end), low, w.start, found[j].end);
    bool dated(String? before, String? behind) =>
        before == 'the' || before == 'on' || behind == 'of' || (behind != null && _monthRe.hasMatch(behind));
    final ten = _tens[w.low];
    final one = _ones[w.low];
    final nth = _nths[w.low];
    if ((w.low == 'p' || w.low == 'a') && next == 'm' && prev != null && _digitsRe.hasMatch(prev)) {
      out.add(upTo(++i, '${w.low}m'));
    } else if (w.low == 'o' && next == 'clock') {
      out.add(upTo(++i, 'oclock'));
    } else if (ten != null && (_ones[next] ?? 10) < 10) {
      out.add(upTo(++i, '${ten + _ones[next]!}'));
    } else if (ten != null && (_nths[next] ?? 10) < 10 && dated(prev, after)) {
      out.add(upTo(++i, '${ten + _nths[next]!}th'));
    } else if (nth != null && dated(prev, next)) {
      out.add(_Word(w.raw, '${nth}th', w.start, w.end));
    } else if (ten != null || one != null) {
      out.add(_Word(w.raw, '${ten ?? one}', w.start, w.end));
    } else if (out.isNotEmpty &&
        _namesToo.contains(w.low) &&
        w.raw.startsWith(RegExp('[A-Z]')) &&
        !RegExp(r'[.!?]\s*$').hasMatch(text.substring(0, w.start))) {
      // "Call Sham tomorrow", "trip to Gaya": a name, not a word for when.
      out.add(_Word(w.raw, '${w.low}~', w.start, w.end));
    } else {
      out.add(w);
    }
  }
  return out;
}

/// Words for when (or for something done) that are names too, when heard
/// with a capital after the first word: "Sham", "Subah", "Kal", "Gaya".
const _namesToo = {'sham', 'subah', 'subha', 'kal', 'gaya', 'mila', 'mili', 'piya', 'parson'};

int _wordCount(String s) => s.trim().isEmpty ? 0 : s.trim().split(' ').length;

// ---- Patterns ----
//
// The rules read the words joined by single spaces, so each pattern starts
// and ends on a whole word.

const _b = '(?<![^ ])';
const _e = '(?![^ ])';
const _minW = '(?:minutes?|mins?)';
/// Hours, and in Hindi "2 ghante", which is a length and never 2 o'clock.
const _hourW = '(?:hours?|hrs?|ghante|ghanta|ghanton)';

/// An amount of time: "10 minutes", "half an hour", "1.5 hours", "an hour
/// and a half", "2 hours 30 minutes", "a few minutes".
const _span = '(?:half (?:an? )?hour|an? half hour|(?:an? |1 )?quarter (?:of )?(?:an? )?hour|an? few $_minW|'
    'an? couple (?:of )?(?:$_minW|$_hourW)|'
    '(?:\\d+(?:\\.\\d+)?|an?)(?: and an? half)? $_hourW(?: and an? half)?(?: (?:and )?\\d+ $_minW)?|'
    '(?:\\d+|an?) $_minW)';

/// Minutes in an amount of time [_span] found.
int _spanMin(String p) {
  final andHalf = p.contains(' and a half') || p.contains(' and an half');
  if (p.contains('half') && !andHalf) return 30;
  if (p.contains('quarter')) return 15;
  if (p.contains('few')) return 10;
  final lead = RegExp(r'^\d+(?:\.\d+)?').firstMatch(p);
  var n = p.contains('couple') ? 2.0 : lead == null ? 1.0 : double.parse(lead[0]!);
  if (andHalf) n += 0.5;
  if (!RegExp('\\b$_hourW\\b').hasMatch(p)) return n.round();
  final extra = RegExp('(\\d+) $_minW\$').firstMatch(p);
  return (n * 60).round() + (extra == null ? 0 : int.parse(extra[1]!));
}

/// How early to alert: "10 minutes before", "a day before", "the day before
/// Asha's birthday". Not "once a day before breakfast", which says how
/// often, nor "the day before yesterday".
final _alertRe = RegExp('$_b(?:(?:and|with) )?($_span|(?<!(?:once|twice|thrice|times) )(?:an?|\\d+) (?:days?|weeks?)|'
    'the day(?= before(?! yesterday))) (?:before(?:hand)?|early|earlier|ahead|in advance|prior)'
    '(?: (?:it starts|it|that|the start))?$_e');

/// Minutes in how early to alert: an amount of time ([_span]), days or weeks.
int _leadMin(String p) {
  if (p == 'the day') return 1440;
  final days = RegExp(r'^(an?|\d+) (days?|weeks?)$').firstMatch(p);
  if (days == null) return _spanMin(p);
  return (int.tryParse(days[1]!) ?? 1) * (days[2]!.startsWith('week') ? 7 : 1) * 1440;
}

/// An alert and the time together: "10 minutes before 5" alerts at 4:50
/// for something at 5.
final _alertClockRe = RegExp('$_b(?<!(?:at|by) )($_span) before ($_clockText)$_e');
final _inRe = RegExp('$_b(?:(?:in|after|within) (?:the next |about |around |another )?($_span)(?: from now| time)?|'
    '($_span) from now|(?<=(?:alarm|alarms|reminder|reminders) )for ($_span))$_e');
final _forRe = RegExp('$_b(?:for|lasting) (?:about |around |roughly |nearly |almost )?($_span)(?: long)?$_e');
/// A length said alone: "a 30 minute walk". "Every 2 hours" is not a length, and is left in the title.
final _bareSpanRe = RegExp('$_b(?<!every )(?:an? )?($_span)(?: long)?$_e');

/// A clock time as said: "5", "5:30", "7 30 pm", "17:00", "5 oclock", "noon".
const _clockText = r'(?:\d{1,2}(?:[:.]\d{2}| \d{2})?(?: (?:am|pm|oclock))?|noon|midday|midnight)';

/// A word said before a time that changes nothing: "at about 6", "by like 6".
const _filler = '(?:(?:about|around|like|roughly|approximately|approx|maybe|say) )';
const _at = '(?:(?:at|by|around|about|before|till|until|for|on|from) $_filler?)';
/// The third form is two bare hours, "3 to 5": not after a word that counts
/// ("pages 10 to 20"), and only before the end, a word about when or a
/// meeting ("3 to 5 tomorrow", "10 to 11 class"), never before what is
/// counted ("2 to 3 chapters", "4 to 5 almonds").
final _rangeRe = RegExp('$_b(?:(?:from|between) ($_clockText) (?:to|till|until|and|through) ($_clockText)|'
    '(?:(?:at|by) )?($_clockText) (?:to|till|until) (\\d{1,2}(?:[:.]\\d{2})? (?:am|pm))|'
    '(?<!(?:$_countWords) )(\\d{1,2}(?::\\d{2})?) (?:to|till|until) (\\d{1,2}(?::\\d{2})?)(?! (?:am|pm)$_e)'
    '(?: oclock)?(?=\$| (?:$_rangeNext)$_e))$_e');

/// Words that count what comes after them: "pages 10 to 20", "chapters 3 to 5".
const _countWords = 'pages?|chapters?|episodes?|questions?|problems?|sums?|exercises?|topics?|songs?|videos?|'
    'rounds?|sets?|reps?|units?|modules?|levels?|slides?|verses?|poems?|tables?|sections?|parts?|numbers?';

/// What may follow two bare hours that are a range: words about when, a
/// joining word, or the thing that happens then.
const _rangeNext = '§|tomorrow|tomorow|tommorow|tommorrow|tmrw|today|tonight|kal|aaj|parso|udya|every|each|daily|on|at|'
    'in|this|next|with|for|and|then|or|sharp|please|ok|okay|morning|afternoon|evening|night|subah|sham|shaam|raat|'
    'dopahar|sakali|sandhyakali|weekdays?|weekends?|$_dayAny|meeting|class|call|session|lecture|lesson|tuition|'
    'coaching|appointment|slot|exam|test|practice|workshop|webinar';

/// "At 10 to 6" is 5:50: minutes to the hour, when the minutes can't be the
/// start of a range ("at 5 to 6" is one).
final _minutesToRe = RegExp('$_b(?:at|by) (5|10|15|20|25) to (\\d{1,2})(?: (am|pm|oclock))?$_e');

/// An hour said right after a day or a part of the day, without "at":
/// "tomorrow 5", "tomorrow morning 7", "tomorrow 7 30". Only when nothing
/// counted follows it ([_Reading._alone]): "today 10 pushups" is a count.
/// "Tomorrow 7 30 minutes walk" is at 7, for 30 minutes.
final _afterWhenRe =
    RegExp('(?<=§ )(\\d{1,2}(?:[:.]\\d{2}| \\d{2}(?! (?:$_minW|$_hourW)$_e))?)(?: sharp)?$_e');

/// A word that says how long: "30 minutes", "2 hours".
final _spanUnitRe = RegExp('^(?:$_minW|$_hourW)\$');

/// Words that may follow an hour said without "at", as it is still the time:
/// "remind me tomorrow 5 please", "call Asha tomorrow 5 sharp".
const _hourNext = {'and', 'then', 'also', 'but', 'so', 'plus', 'please', 'ok', 'okay', 'thanks', 'thank', 'sharp'};

/// One thing that happens at a time, said right after a bare hour: "tomorrow
/// 5 meeting", "kal 6 gym", "tomorrow 7 dinner with Asha", "tomorrow 10
/// dentist". Only the singular: "2 classes" counts them. A task's verb
/// ([_todo]) is the time too: "kal subah 6 walk", "tomorrow 5 pick up Kabir".
const _hourThing = {'meeting', 'class', 'call', 'session', 'lecture', 'lesson', 'tuition', 'coaching',
  'appointment', 'exam', 'test', 'practice', 'workshop', 'webinar', 'gym', 'yoga', 'party', 'match',
  'movie', 'flight', 'train', 'bus', 'breakfast', 'brunch', 'lunch', 'dinner', 'supper', 'dentist', 'doctor',
  'checkup', 'haircut', 'meetup', 'pickup', 'puja', 'pooja', 'wedding', 'function', 'concert'};
final _pastToRe = RegExp('$_b$_at?(?:(half|quarter|\\d{1,2}(?: $_minW)?) (?:past|after)|'
    '(quarter|\\d{1,2} $_minW) (?:to|till|before)) (\\d{1,2})(?: (am|pm|oclock))?$_e');
final _clockRe = RegExp('$_b$_at?(\\d{1,2}(?:[:.]\\d{2}| \\d{2})? (?:am|pm|oclock)|\\d{1,2}:\\d{2}|'
    '(?:12 )?(?:noon|midday|midnight))(?: sharp)?$_e');

/// A number that counts something rather than tells the time: "by 2 people".
const _notCount = '(?! (?:minutes?|mins?|hours?|hrs?|ghante|ghanta|days?|weeks?|months?|years?|times|people|persons|'
    'friends|kg|km|'
    'ml|litres?|liters?|glass(?:es)?|cups?|bottles?|tablets?|pills?|pages|steps|reps?|sets?|percent)$_e)';
final _bareRe = RegExp(
    '$_b(?:at|by|around|till|until|before) $_filler?(\\d{1,2}(?:\\.\\d{2}| \\d{2})?)(?: sharp)?$_e$_notCount');

/// A time without am or pm for an alarm or a reminder: "an alarm for 6",
/// "a reminder for 6:30", "an alarm at 5 for my flight", "wake me up at 6".
/// Not "a reminder at 2 for lunch": lunch says when 2 is. With am or pm it
/// is an ordinary clock time.
final _alarmForRe = RegExp('(?:(?<=(?:alarm|alarms) )(?:for|at)|(?<=(?:reminder|reminders|alert) )for|'
    '(?<=wake (?:me |us )?(?:up )?)at) '
    '(\\d{1,2}(?:[:.]\\d{2}| \\d{2})?)(?! (?:am|pm|oclock)$_e)(?: sharp)?$_e$_notCount');

/// A title that says only waking up: "wake", "wake me", and in Hindi and
/// Marathi "mujhe utha do", "mala uthav".
final _wakeTitleRe = RegExp(
    r'^(?:wake(?: (?:me|us))?|(?:mujhe |muje |hame |hamein |humein |mala |amhala )?'
    r'(?:(?:utha|jaga) (?:do|dena|dijiye|dijiyega)|uthava|uthav|uthva|uthvaa))$',
    caseSensitive: false);

/// Waking asked for in Hindi or Marathi, perhaps with more after it: "mujhe
/// utha dena gym jana hai", "utha do na", "6 baje utha dena mujhe".
final _wakeAskRe = RegExp(
    r'^(?:mujhe |muje |hame |hamein |humein |mala |amhala )?'
    r'(?:(?:utha|jaga) (?:do|dena|dijiye|dijiyega)|uthava|uthav|uthva|uthvaa)(?: |$)',
    caseSensitive: false);

/// "Kal" (Hindi) and "udya" (Marathi) are tomorrow, as a plan is ahead;
/// "parso" is the day after.
final _dayWordRe = RegExp('$_b(?:(?:by|for|on|until|till) )?((?:the )?day after tomorrow|tomorrow|tomorow|tommorow|'
    'tommorrow|tmrw|today|tonight|kal|udya|udyaa|aaj|parso|(?<!(?:the|a) )parson)$_e');
final _soonDaysRe = RegExp('$_b(?:in (\\d+|an?) (days?|weeks?)(?: time)?|(\\d+|an?) (days?|weeks?) from (?:now|today)|'
    '(?:the )?(next week|this weekend|this coming weekend|on the weekend|at the weekend|over the weekend|'
    'next weekend))$_e');

/// "A week from today", taken before "today" is: a week after the day said.
final _fromTodayRe = RegExp('$_b(\\d+|an?) (days?|weeks?) from (now|today|tomorrow)$_e');
const _dayFull = 'monday|tuesday|wednesday|thursday|friday|saturday|sunday';
const _dayAny = '(?:$_dayFull|mon|tues?|weds?|thu|thur|thurs|fri|sat|sun)s?';
const _daysPlural = 'mondays|tuesdays|wednesdays|thursdays|fridays|saturdays|sundays';
final _dayNameRe = RegExp('^(?:$_dayFull|$_daysPlural|mon|tue|tues|wed|weds|thu|thur|thurs|fri|sat|sun)\$');
final _weekdayRe = RegExp(
    '$_b(?:(?:on|by|for|until|till) )?(?:(this|next|coming|this coming|upcoming) )?($_dayFull)(?: ko)?(?: or (?:$_dayFull))?$_e');
final _weekdayShortRe = RegExp('$_b(?:on|this|next) (mon|tues?|weds?|thu|thur|thurs|fri|sat|sun)$_e');
const _monthW = 'january|february|march|april|may|june|july|august|september|october|november|december|'
    'jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec';
final _dateRe = RegExp('$_b(?:(?:on|by|for|until|till) )?(?:the )?(?:(\\d{1,2})(?:st|nd|rd|th)? (?:of )?($_monthW)|'
    '($_monthW) (?:the )?(\\d{1,2})(?:st|nd|rd|th)?)(?: (\\d{4}))?$_e');
final _monthDayRe = RegExp('$_b(?:on (?:the )?(\\d{1,2})(?:st|nd|rd|th)?|(?:(?:by|for|until|till) )?the (\\d{1,2})'
    '(?:st|nd|rd|th)|(\\d{1,2})(?:st|nd|rd|th))$_e');

final _dailyRe = RegExp('$_b(?:every ?day|daily|each day|every single day|(?:every|each) (morning|afternoon|evening|night)|'
    'roz|har roz|rozana|roj|dar roj)$_e');

/// "Every day except Sunday".
final _exceptRe = RegExp('$_b(?:every ?day|daily|each day) (?:except|but not|other than|apart from) (?:on )?'
    '($_dayAny(?: (?:and |or )?$_dayAny)*)$_e');

/// "Monday to Friday", "Mon to Sat", "Monday se Friday tak": the days from
/// one to the other. With "this" or "next", or "from" and anything but a
/// routine, it is days in a row, once: "a trip from Friday to Sunday".
final _dayRangeRe = RegExp('$_b(?:(every|each|har|dar|from|on|this|next|coming) )?($_dayAny) '
    '(?:to|till|until|through|thru|se|te|pasun|varun) ($_dayAny)(?: (?:tak|paryant|paryanta))?$_e');

/// Two days or more without "every": "on Saturday and Sunday", "this
/// Saturday and Sunday", "Mon Wed Fri", "Saturday ko aur Sunday ko"; once on
/// each day. A short name joins a full one only with "and" ("Saturday and
/// Sun", "sat and Sunday"), so "Saturday sun salutations" and "sit in the
/// sun on Saturday" are one day.
const _dayShort = '(?:mon|tues?|weds?|thu|thur|thurs|fri|sat|sun)s?';
const _listJoin = '(?:and|aur|ani|&)';
final _dayListRe = RegExp('$_b(?:on )?(?:(this|next|coming|this coming|upcoming) )?'
    '((?:$_dayFull)s?(?: (?:ko|la))?(?: (?:$_listJoin )?(?:on )?(?:$_dayFull)s?(?: (?:ko|la))?| $_listJoin (?:on )?$_dayShort)+|'
    '$_dayShort(?: (?:(?:$_listJoin )?(?:on )?$_dayShort|$_listJoin (?:on )?(?:$_dayFull)s?(?: (?:ko|la))?))+)$_e');

/// A weekday said after today or tomorrow: "gym tomorrow and Saturday",
/// "gym kal aur Saturday ko".
final _andWeekdayRe = RegExp('$_b$_listJoin (?:on )?($_dayFull)(?: (?:ko|la))?$_e');

/// Moving a plan from one day to another is not a plan: "move the meeting
/// from Monday to Tuesday", "the class has been moved from Tuesday to
/// Thursday".
const _moveWords = {'move', 'shift', 'prepone', 'postpone', 'change'};
const _movedWords = {
  'moved', 'shifted', 'postponed', 'preponed', 'changed', 'rescheduled', 'reschedule', 'moving', 'shifting',
  'postponing', 'rescheduling',
};

/// Hindi and Marathi words for doing, said after a word for moving: "dentist
/// ko Thursday se Friday pe shift karna hai".
const _doWords = {
  'kar', 'karna', 'karni', 'karo', 'karde', 'kardo', 'kardena', 'karenge', 'karunga', 'karungi', 'kiya', 'kiye',
  'karte', 'karne', 'karwana', 'karwani', 'karwa', 'karwao', 'karwado', 'karwadena', 'karva', 'karvaycha',
  'karayla', 'kartoy', 'kartey', 'kartay', 'karnar', 'ho', 'hua', 'hui', 'hoga', 'hogi', 'karaycha', 'karaychi',
  'kara', 'karu', 'karuya', 'kela', 'keli', 'zala', 'jhala', 'zali', 'jhali',
};

/// Asking to move a plan: "can we shift the class from Monday to Tuesday".
final _askMoveRe = RegExp(r"^(?:(?:can|could|shall|should|will|would) (?:we|you|i|u) |let'?s |lets |let us |please |pls )+");

/// Moving said before what is moved, anywhere in what was said: "Asha
/// wants to move the party from Friday to Saturday".
/// Not a chore asked for ("remind me to move the car from Monday to
/// Friday at 8") or moving the body ("yoga to move my body").
const _moveVerbs = {'move', 'shift', 'postpone', 'prepone', 'reschedule', 'push'};
const _moveObjects = {'the', 'my', 'our', 'his', 'her', 'their', 'your', 'it', 'a', 'an'};
const _bodyWords = {
  'body', 'legs', 'leg', 'arms', 'arm', 'hands', 'hand', 'feet', 'foot', 'knees', 'knee', 'ankles', 'ankle',
  'neck', 'joints', 'joint', 'muscles', 'muscle', 'shoulders', 'shoulder', 'hips', 'hip', 'back', 'spine',
  'fingers', 'toes', 'wrists', 'wrist',
};

/// What "change" said before a word for doing changes when it moves a plan:
/// "Thursday se Friday change kar do", "meeting ka time change karna hai";
/// not "dressing change karni hai", where the change is the task.
final _changeWhatRe = RegExp('^(?:$_dayAny|date|dates|time|timing|timings|din|tarikh|tareekh|vel|vaar|day)\$');

/// What is changed when the change is the task, even with days said before
/// "change": "Nani ki dressing Monday se Friday change karni hai".
final _changeTaskRe = RegExp('$_b(?:dressing|bandage|bandages|bedsheet|bedsheets|sheets|diaper|diapers|nappy|'
    'nappies|catheter|oil|filter|bulb|battery|batteries|tyre|tyres|tire|tires|password|clothes|kapde|uniform|'
    'linen)$_e');

/// What is moved when it is a plan, not a chore: "remind me to move the
/// meeting from Monday to Tuesday" moves the meeting, while "remind me to
/// move the car from Monday to Friday at 8" is a chore on each day.
final _movedPlanRe = RegExp('^(?:$_dayWords|party|call|trip|visit|plan|plans|event|booking|flight|lunch|dinner|'
    'breakfast|session|reminder|alarm)\$');

/// Hindi and Marathi words for putting a plan somewhere: "Tuesday ko rakh do".
const _keepWords = {
  'rakh', 'rakho', 'rakhna', 'rakhni', 'rakhenge', 'rakhde', 'rakhdo', 'thev', 'theva', 'thevu', 'thevaycha',
  'thevaychi', 'thevla', 'thevli',
};

/// From one day onto another: "dentist Thursday se Friday pe kar do",
/// "meeting Monday se Tuesday ko kar do", "meeting Monday varun Tuesday la".
/// Not a range with "ko" or "la" said after its last day, as Marathi and
/// Hindi often do: "Monday te Friday la Kabir chi tuition aahe".
final _moveOntoRe = RegExp('$_b(?:(?:se|te|pasun) (?:$_dayAny) (?:pe|par|(?:ko|la|var|vr) '
    '(?:${{..._doWords, ..._moveWords, ..._moveVerbs, ..._keepWords}.join('|')}))|'
    'varun (?:$_dayAny) (?:pe|par|ko|la|var|vr))$_e');
final _weekdaysRe =
    RegExp('$_b(?:(?:every|each|on|on the) )?(?:weekdays?|week days?|working days?|work days?|workdays?)$_e');
final _weekendsRe = RegExp('$_b(?:(?:every|each) weekend|(?:on |every )?weekends)$_e');
final _everyDaysRe = RegExp('$_b(?:(?:every|each)(?: week on)? ($_dayAny(?: (?:and |or )?$_dayAny)*)|'
    '(?:on )?((?:$_daysPlural)(?: (?:and |or )?(?:on )?$_dayAny)*))$_e');
final _weeklyRe = RegExp('$_b(?:weekly|every week|once a week|har hafte|har hafta|har week|dar aathavdyala|'
    'dar athavdyala)(?: on ($_dayAny(?: (?:and )?$_dayAny)*))?$_e');

/// A part of the day. Alone ("morning walk") it is part of a name, so it
/// counts only after a day ("tomorrow morning") or with "in the", "this"…
/// Alone it counts before an hour too ("morning 6 o'clock"), and the Hindi
/// and Marathi words always ("subah", "sham ko", "raat ko").
final _partRe = RegExp('$_b(?:(?:(?:early|late) )?(?:in the|during the|this|at|by|in) '
    '(morning|afternoon|evening|night)s?|(?<=§ )(morning|afternoon|evening|night)|(tonight)|'
    '(morning|afternoon|evening|night)(?= (?:§|\\d{1,2}(?::\\d{2})?)$_e)|'
    '(subah|subha|sakali|dopahar|dupari|shaam|sham|sandhyakali|raat|ratri)(?: ko)?)$_e');

/// "Every month", "every year", "every other day": repeats the plan can't
/// keep, so their words are not the title. "The monthly maintenance" names
/// the bill.
final _monthlyRe = RegExp('$_b(?:of )?(?:every|each) (?:month|year|other day|alternate day|\\d+ days)$_e|'
    '$_b(?<!(?:the|my|our|a|your) )(?:monthly|yearly|annually)$_e|${_b}every alternate day$_e');

/// "Next month": the 1st of it, unless a day is said ("on the 5th of next month").
final _nextMonthRe = RegExp('$_b(?:(?:of|in|by) )?(?:the )?next month$_e');
final _firstThingRe = RegExp('${_b}first thing(?: in the morning)?$_e');

/// "Add it to my calendar."
final _toPlanRe = RegExp('$_b(?:to|in|on|into|onto) (?:my|the|our) (?:plan|planner|calendar|schedule|reminders|day|'
    'diary|agenda|to do list|todo list|to-do list|list)$_e');

/// Words before what is said that say nothing: "okay so", "can you please".
const _lead = '(?:(?:ok|okay|hey|hi|so|and|then|also|um+|uh+|please|kindly|now|alright|right|well|oh) )*'
    "(?:(?:can|could|would|will) you (?:please )?|i want you to |i need you to |i'd like you to )?(?:please )?";
final _leadRe = RegExp(_lead);

/// Asking for a reminder or a plan; these words are not part of the title,
/// except "book" ("book a cab").
const _askCore = '(?:remind (?:me|us)|(?:set|create|make|add|put|keep|schedule) (?:up )?(?:an? |the |my )?'
    "(?:reminder|alarm|alert)s?|reminders?|alarms?|(?:alert|notify|ping|nudge|buzz) (?:me|us)|(?:don't|dont|do not) "
    '(?:let me )?forget|remember|schedule(?: (?:me|us|in))?|'
    '(?:plan|arrange|organi[sz]e|set up|setup)(?= (?:an?|the|my|our|some) )|book(?= ))';
const _askTail = '(?: (?:to|about|of|that|for|on|at|in))*';
final _askRe = RegExp('$_askCore$_askTail$_e');

/// A reminder asked for later in what was said: "Asha's birthday, remind me
/// tomorrow", "12 baje yaad dila dena rajma bhigona hai".
final _askLaterRe = RegExp("$_b(?:remind (?:me|us)|(?:set|create|make|add|put) (?:up )?(?:an? |the |my )?"
    "(?:reminder|alarm|alert)|reminder|alarm|(?:alert|notify|ping|nudge|buzz) (?:me|us)|(?:don't|dont|do not) "
    '(?:let me )?forget|(?:mujhe |hame |hamein |humein )?yaad dilaa?(?:o|na|iye|yein)?(?: (?:dena|de|do|dijiye|'
    'dijie|diyo|dijiyega))?|(?:mala |amhala )?(?:aathvan|athvan|aathavan|athavan) (?:karun )?(?:de|dya|dyaa))$_askTail$_e');

/// What may come before "alarm" or "reminder" said alone, as an ask: nothing,
/// or "an" ("an alarm for 6").
final _bareAskRe = RegExp('^$_lead(?:an? )?\$');

/// Asking for one in other words, with a time said: "I want an alarm at 6
/// tomorrow", "I want to set an alarm at 6", "give me a reminder at 7 to
/// take medicine". Not "I want an alarm clock".
final _wantAskRe =
    RegExp("^$_lead(?:(?:i|we) (?:want|need|would like)(?: to)?|i'd like(?: to)?|(?:give|get) (?:me|us)) (?:an? )?\$");

/// Asking in Hindi at the end: "kal subah 5 baje alarm lagao", "6 baje ka
/// alarm laga do"; or saying it is to be done: "kal padhai karni hai", "kal
/// kele lene hain" ("Kele lene").
final _hindiAskRe = RegExp('$_b(?:(?:(?:ka|ki|ke) )?(?:(?:alarm|reminder) )?(?:laga do|laga dena|lagao|lagana|set karo|'
    'set kar do|yaad dilao|yaad dila dena|yaad dilana)|(?:karna|karni|karne|jaana|jana) hai|'
    '(?<=$_b(?:lene|dene|jaane|milne|padhne|uthne|nikalne) )(?:hai|hain|he))\$');

/// Saying what you will do: "I need to", "I'll", "we have to".
final _intendRe = RegExp('(?:(?:i|we) (?:will|shall|need to|have to|must|should|want to|wanna|gotta|got to|have got to|'
    'am going to|are going to|am gonna|plan to|am planning to|would like to|will have to|will need to)|'
    "(?:i|we)'(?:ll|ve got to|m going to|re going to|m gonna|d like to|m planning to|d better)|"
    "need to|have to|must|got to|gotta|going to|gonna|let's|lets|it's time to|its time to|time to)$_e");

/// Saying something is coming up: "I have a call", "there is a party".
final _haveRe = RegExp("(?:(?:i|we) (?:have|have got|got|will have)|(?:i|we)'(?:ve|ve got|ll have)|"
    "there(?:'s| is| will be|'ll be| are))(?= (?:an?|my|the|our|some|\\d+) )$_e");

/// Putting something in the plan: "add gym at 6", "block 2 hours for DSA".
final _addRe = RegExp('(?:add|put|pencil in|block(?: out)?)(?= )$_e');

/// Words after "put" that make it part of the task: "put the bins out".
const _particles = {'out', 'away', 'back', 'on', 'off', 'up', 'down', 'in', 'aside', 'together'};

/// Things that happen at a time, alone or with up to two words before them
/// ("dentist appointment", "video call"), and meals with someone.
const _events = 'calls?|phone calls?|video calls?|meetings?|meet|meetup|appointments?|appt|sessions?|class|classes|'
    'lessons?|lectures?|tuition|coaching|events?|party|parties|function|catch up|catch-up|catchup|doctor|dentist|'
    'haircut|salon|pickup|pick-up|drop off|flight|train|bus|movie|film|match|game|concert|show|birthday|anniversary|'
    'wedding|exam|test|deadline|visit|checkup|check-up|check up|consultation|therapy|physio|practice|rehearsal|'
    'standup|stand-up|sync|webinar|workshop|seminar|vet|massage|trip|puja|pooja|reunion|ceremony|recital|playdate';
/// What goes before the meal in the title of a meal one is having:
/// "having", "I'm having", "are having my".
final _havingTitleRe = RegExp(
    r"^(?:(?:i|we) ?(?:am|are|'m|'re) |(?:am|are) )?having (?:my |the |a |an |our )?"
    r'(?=(?:breakfast|brunch|lunch|dinner|supper|snacks?)(?: |$))',
    caseSensitive: false);

/// A meal one is having at a time: "having dinner at 8", "I'm having lunch
/// at 1".
final _havingMealRe = RegExp("(?:(?:i |we )?(?:am|are) |i'm |im |we're )?having (?:my |the |a |an |our )?"
    '(?:breakfast|brunch|lunch|dinner|supper|snacks?)$_e');
final _eventRe = RegExp('(?:(?:an?|the|my|our|this|that) )?(?:[^ ]+ ){0,2}(?:$_events|'
    '(?:breakfast|brunch|lunch|dinner|supper|coffee|tea|chai|drinks) with)$_e');

/// Verbs that start a task: "call mom at 7", "pay the bill tomorrow".
/// Eating and drinking are left out, so "drink water at 7" stays a log.
const _todo = {
  'call', 'phone', 'ring', 'text', 'message', 'email', 'mail', 'whatsapp', 'ping', 'pay', 'take', 'buy', 'get',
  'pick', 'collect', 'drop', 'send', 'submit', 'book', 'renew', 'recharge', 'charge', 'check', 'clean', 'wash',
  'cook', 'visit', 'meet', 'see', 'go', 'leave', 'start', 'finish', 'study', 'read', 'watch', 'practice', 'practise',
  'revise', 'prepare', 'prep', 'write', 'post', 'print', 'order', 'return', 'feed', 'walk', 'run', 'do', 'wake',
  'sleep', 'meditate', 'stretch', 'pray', 'attend', 'join', 'remind', 'fill', 'iron', 'fix', 'repair', 'change',
  'apply', 'file', 'sign', 'review', 'update', 'shop', 'pack', 'bring', 'learn', 'teach', 'work', 'exercise', 'train',
  'swim', 'cycle', 'jog', 'dance', 'play', 'empty', 'refill', 'wish', 'thank', 'follow', 'catch', 'board', 'reach',
};

/// Errands, which are plans with no time said: "call the plumber". Not
/// "buy", as "buy milk and eggs" is often a list said to oneself.
const _errands = {
  'call', 'phone', 'ring', 'text', 'message', 'email', 'whatsapp', 'pay', 'renew', 'recharge', 'submit', 'return',
  'fix', 'repair', 'visit', 'wish', 'thank', 'post', 'courier', 'send', 'order', 'collect', 'pick', 'cook',
};

/// More errands after "I need to", "I have to": "I need to buy a gift".
const _intendedErrands = {'buy', 'get', 'bring', 'pack', 'apply', 'clean', 'book', 'cancel', 'mail', 'print'};

/// What "post" before it means "after": "post dinner walk", "post workout
/// shake".
const _postWhat = {
  'breakfast', 'lunch', 'dinner', 'meal', 'meals', 'workout', 'gym', 'run', 'walk', 'training', 'yoga', 'exercise',
  'match', 'game', 'class', 'office', 'work',
};

/// Words right after an errand's verb that say it happened: "email sent to
/// Asha", "order arrived".
const _errandDone = {
  'sent', 'arrived', 'came', 'delivered', 'received', 'done', 'placed', 'confirmed', 'cancelled', 'canceled',
  'shipped', 'dispatched', 'reached', 'went', 'got', 'was', 'is', 'has', 'had', 'failed', 'bounced', 'ended',
  'finished', 'completed', 'over',
};

/// A question is not a plan: "when is my meeting", "what is my plan tomorrow".
final _questionRe = RegExp("$_lead(?:how|what|what's|whats|when|when's|where|why|which|who|whose|is there|are there|"
    'is it|is my|are my|do i|did i|does|have i|can i|should i|shall i|am i|tell me|show me|list|read out)$_e');

/// Taking a plan away is not making one.
final _cancelRe = RegExp("$_lead(?:(?:don't|dont|do not|never|no need to|stop) (?:remind|schedule|plan|add|book|set)|"
    'cancel|delete|remove|reschedule|postpone|snooze|turn off|switch off|undo|skip|no reminders?)$_e');

/// Words that start something already done: "called Asha", "I went". A
/// verb that is the same done or to do counts after "I" or "we": "I read
/// 20 pages" is done, "read 20 pages tonight" is a plan.
final _pastRe = RegExp("(?:(?:i|we|you|they|he|she)(?: have| had|'ve|'d)? )?(?:(?:just|already|also|finally|then|"
    'have|has) )*(?:[a-z]{3,}ed|did|didnt|didn\'t|went|took|ate|drank|had|ran|swam|met|spoke|saw|made|paid|sent|'
    'bought|came|left|slept|woke|wrote|was|were|rode|drove|flew|caught|brought|gave|told|sat|won|lost|began|kept|'
    'forgot|heard|felt|found|thought|spent|done|finished)$_e|'
    '(?:i|we|they|he|she) (?:(?:just|already|also|finally) )*(?:read|put|set|cut|hit|let|quit|shut)$_e');
/// Words of something done, anywhere: "I went to the dentist yesterday".
final _pastWordRe = RegExp('$_b(?:yesterday|ago|last night|last (?:week|month|year|$_dayFull)|earlier today)$_e');

/// Hindi and Marathi words of something done count too, so "kal" with them
/// is yesterday: "kal gym kiya", "kal paani piya", "kal gym la gelo". "Ki"
/// and "pi" only at the end, as "Asha ki party" is Asha's party; "soya"
/// before chunks or milk is the food, not slept.
final _pastHindiRe = RegExp('$_b(?:kiya|kiye|kiyi|khaya|khaye|khayi|khai|piya|piye|piyi|'
    'soya(?! (?:chunks?|milk|beans?|sauce|paneer|nuggets?|granules?|badi|bari|atta|flour|keema|tofu|chaap|oil|curd|'
    'dahi)$_e)|soye|soyi|liya|gaya|gayi|'
    'gaye|gai|khela|kheli|khele|dekha|dekhi|dekhe|padha|padhi|padhe|mila|mili|utha|uthi|uthe|tha|thi|hua|hui|aaya|aayi|'
    'aaye|aalo|aali|kela|keli|kele|gelo|geli|gela|gele|khalla|khalli|khalle|pyalo|pyali|pyayla|zala|zali|jhala|jhali|baghitla|'
    'baghitli|baghitle|khelalo|khelali|khella|uthlo|uthli|bhetlo|bhetli|hoto|hoti|zoplo|zopli)$_e|$_b(?:ki|(?<!raspberry )pi)\$');

/// Words that say it is still to come, which win over [_pastHindiRe]:
/// "kal padhai karni hai", "kal subah 6 baje utha dena", "utha do", "kal
/// kele lene hain". "Utha do" only at the end or before "na", a day or a
/// time, as "utha, do glass paani piya" is woke and drank two glasses.
final _futureRe = RegExp('$_b(?:karna|karni|karne|jaana|jana|jaani|milna|milni|lena|leni|dena|deni|hoga|hogi|honge|'
    'karunga|karungi|karenge|jaunga|jaungi|jayenge|lagao|lagana|dilao|dilana|uthana|karaycha|karaychi|karaychay|'
    'jaycha|jaaycha|janar|jaanar|karnar|bhetaycha|uthaycha|'
    'utha do(?=\$| (?:na|please|plz|pls|yaar|ji|mujhe|hame|hamein|humein|kal|aaj|parso|subah|sakali|raat)$_e| \\d)|'
    'utha dijiye|utha dijiyega|'
    '(?:lene|dene|jaane|milne|padhne|uthne|nikalne) (?:hai|hain|he))$_e');

/// Telling what happened: "the meeting was at 3", "class ended at 4", "my
/// flight landed at 6", "the alarm didn't ring".
final _toldPastRe = RegExp("$_b(?:was|were|ended|(?<!(?:get|getting) )started|landed|left|went off|got over|came|"
    "called|rang|didn't|didnt|did not|began|arrived|departed|happened|missed)$_e");

/// What still tells news when said after a task: "call with Asha was at 5",
/// "the walk didn't happen".
final _toldNewsRe = RegExp("$_b(?:was|were|didn't|didnt|did not)$_e");

/// Words before a word of the past that make it name a thing: "the missed
/// call", "what is left".
const _namingBefore = {
  'the', 'a', 'an', 'my', 'your', 'his', 'her', 'our', 'their', 'any', 'all', 'those', 'these', 'this', 'is', 'are',
  'what', 'whats', 'anything', 'nothing', 'something', 'everything',
};

/// Words before "is" or "are" that make the word of the past after them
/// name a thing: "what is left", "the clothes that are left".
const _namingIs = {'what', 'whats', 'that', 'which', 'anything', 'nothing', 'something', 'everything', 'all'};

/// What lasts days in a row, said with a range of days: "a trip from Friday
/// to Sunday", "on leave from Monday to Wednesday".
final _spanEventRe = RegExp('$_b(?:trips?|vacation|holidays?|leave|tour|travel|travelling|traveling|visit|visiting|stay|'
    'staying|conference|camp|bootcamp|retreat|trek|festival|fest|wedding|shaadi|marriage|sangeet|mehendi|mehndi|'
    'reception|exams?|tournament|championship|hackathon|workshop|seminar|course|away|out of town)$_e');

/// Being away, which lasts from the first day of a range to the last, so
/// it is one plan, on the first day, even with a routine word in it: "a trip
/// from Friday to Sunday", "Goa trip with college friends from Friday to
/// Sunday", "leave from Monday to Wednesday", "Monday se Friday tak chhutti
/// hai", "taking a break from gym", "school is off". Not a word for time off
/// that names a routine ("holiday homework", "sangeet practice", "travel to
/// college", "Diwali ki chhutti mein tuition"), or a task ("shut the gate at
/// 10"). Anything else said once for days in a row is on each of them: "a
/// workshop from Monday to Wednesday at 10".
final _awayRe = RegExp('$_b(?:(?:trips?|vacation|holidays?|leave|tour|travel|travelling|traveling|trek|trekking|'
    'camping|retreat|staycation|pilgrimage|yatra|honeymoon|festival|fest|wedding|shaadi|marriage|sangeet|mehendi|'
    'mehndi|reception|hackathon|away|out of town|out of station|chhutti|chutti|chhuti|sutti|chhuttiyan|chhuttiyaan|'
    'chuttiyan|chhutiyan|chhuttiya|chuttiya|suttya|bandh|'
    'band (?:hai|hain|rahega|rahegi|rahenge|aahe|asel|hoga|hogi|honge|rahil|rahtil|asnar))'
    '(?! (?:(?!(?:with|for|from|hai|hain|aahe|is|are|and|then|also|but)$_e)[^ ]+ ){0,3}(?:$_routineWords)$_e)|'
    '(?:closed|shut)(?! (?:the|down|off|my|our|all|it|them|after|before|at|by)$_e| from \\d)|'
    '(?<!(?:lunch|tea|coffee|chai|snack|short|water|study|bathroom|smoke|tiffin) )break from|on (?:a )?break|days? off|off days?|(?:is|are|will be) off|off (?:hai|hain|rahega|rahegi|aahe|asel)|'
    '(?<=(?:gym|school|office|tuition|tuitions|class|classes|college|coaching|yoga) )off)$_e');

/// Being somewhere or with someone, which lasts the whole range too, but
/// only without a routine word, and without a time: "Nani is here from
/// Friday to Sunday", "Kabir is in Pune from Friday to Sunday". With a time
/// it is on each day: "Nani's physio is coming at 10 from Monday to Friday".
/// Not a meal or something done with someone ("Kabir will have lunch with
/// us"), or being in bed.
final _stayRe = RegExp('$_b(?:here|there(?! (?:is|are|was|were|will|would)$_e)|'
    '(?<=(?:is|are|am|be|was|were) )coming|coming(?! (?:$_dayAny|week|weekend|month)$_e)|visit|visits|visiting|stay|'
    'stays|staying|guests?|sleepover|hospital|admitted|'
    '(?<!(?:lunch|dinner|breakfast|eat|eats|eating|cook|cooks|cooking|come|comes|go|goes|play|plays|walk|walks|'
    'have|has|having) )with (?:us|me|them)|at (?:our|my) (?:place|home)|'
    '(?:is|are|am|will be|would be|be) in(?! bed$_e)|aa (?:rahi|raha|rahe)|aayegi|aayega|aayenge|rahegi|rahega|'
    'rahenge|yenar|yetoy|yetey|rahnar|rahnaar|yahan|idhar|ithe|ikde|saath (?:hai|hain|rahegi|rahega|rahenge)|'
    'sobat (?:aahe|asel|rahil))$_e');

/// A stay overnight, whose time is when it starts, so it is one plan even
/// with a time: "Asha is staying with us from Friday to Sunday, she arrives
/// at 7 pm".
final _overnightRe = RegExp('$_b(?:(?:staying|stays?) with|sleepover)$_e');

/// "Leave" before where to or when is going out, not time off: "leave for
/// school at 7 from Monday to Friday", "remind me to leave home at 8"; and
/// before someone, a drop-off: "leave Kabir at school at 8". Not "on leave
/// from school" or "sick leave".
final _departRe = RegExp('$_b(?<!(?<![^ ])(?:on|sick|take|taken|took|taking|casual|medical|maternity|paternity|'
    'annual|a|paid|unpaid|earned|privilege) )(?:leave|leaving)(?= (?:(?:for|home|early|by|at|around|before|after|'
    'the|office|school|college|work|from (?:home|office|school|college|work|the))$_e|'
    '(?!(?:$_dayAny|from|on|till|until|this|next|today|tomorrow|tonight|kal|aaj|hai|hain|aahe|for)$_e)[^ ]+ '
    '(?:at|with)$_e))');

/// A task to do on one of the days, which is one plan: "pay the bill any
/// day from Monday to Friday".
/// Not how long ("walk for some time", "spend some time with Nani") or a
/// window in each day ("sometime in the evening", "anytime between 6 and 8").
final _windowRe = RegExp('$_b(?:any ?day|any time|anytime|(?<!(?:for|spend|spends|spending|spent) )some ?time|'
    'whenever(?: possible)?|kabhi bhi|kisi bhi din|kadhi pan|kadhihi)'
    '(?! (?:in the|during|between \\d|after \\d|before \\d|around \\d)$_e)$_e');

/// A range said in Hindi or Marathi, which is "from" one day "to" another:
/// "Monday se Friday tak".
final _fromSaidRe = RegExp(' (?:se|te|pasun|varun) ');

/// An alarm's hour said in Hindi or Marathi, the next time it comes, as for
/// "an alarm for 6": "kal school hai 6 baje ka alarm laga do".
final _hourAlarmRe = RegExp('$_b\\d{1,2}(?:[:.]\\d{2})? (?:baje|vajta|vajata|vaajta)(?: (?:ka|ki|ke|cha|chi|che|chya))? '
    'alarm$_e');

/// Meals, in English, Hindi and Marathi.
const _mealWords = 'breakfast|brunch|lunch|dinner|supper|khana|khaana|jevan|jewan|nashta|naashta|tiffin';
final _mealAnyRe = RegExp('\\b(?:$_mealWords)\\b');

/// Things done early in the morning: a reminder or an alarm for one at 4 to
/// 6 is in the morning ("set a reminder for 6 for school").
final _morningThingRe = RegExp(r'(?:school|college|tiffin|breakfast|nashta|naashta|exams?)\b');

/// A meal or something done in the day said as what something is for, which
/// is not when it is: "soak the rajma for lunch", "iron the uniform for
/// school", "lunch ke liye".
final _forDayRe = RegExp('\\bfor (?:\\S+ ){0,2}?(?:$_mealWords|$_dayWords)\\b|'
    '\\b(?:$_mealWords) (?:ke liye|sathi|saathi)\\b');

/// A place or an appointment a title ends on: "Pick up Kabir from school".
final _dayEndRe = RegExp('\\b(?:$_dayWords)\$');

/// Places and things only in the day: an hour said for one in the evening
/// is the next morning's ("go to the bank at 9", "Kabir's exam at 10", said
/// at 8 PM), while a doctor, tuition, a meeting or studying for an exam can
/// be that evening ("take Nani to the doctor at 7", said at 6 PM).
final _dayOnlyRe = RegExp(r'^(?:bank|school|college)$|^bank\b|\bbank$|^(?:(?!for )\S+ ){0,2}exams?$|'
    r'\b(?:to|reach|(?:leave|leaving|start|head|set off) for) (?:the )?(?:bank|office|school|college)$');

/// Whether [title] begins with a meal or something done in the day: "Lunch
/// with Meera", "Dentist". Its hour is not in the small hours.
bool _dayThingFirst(String title) {
  final t = title.toLowerCase();
  return _mealAnyRe.matchAsPrefix(t) != null || _daytimeHint.matchAsPrefix(t) != null;
}

/// Whether [title] is a meal or something done in the day, which is not in
/// the small hours: one at its start ("Lunch with Meera", "Dentist"), a meal
/// in it ("Give Nani her lunch") or a place or an appointment it ends on
/// ("Pick up Kabir from school"). Not what it is only for ("Soak the rajma
/// for lunch"), a word that names a thing ("Iron Kabir's school uniform") or
/// studying, done late at night too ("Exam revision").
bool _dayThing(String title) {
  final t = title.toLowerCase().replaceAll(_forDayRe, ' ').trim();
  return _mealAnyRe.hasMatch(t) ||
      (!_studyRe.hasMatch(t) && (_daytimeHint.matchAsPrefix(t) != null || _dayEndRe.hasMatch(t)));
}

final _studyRe = RegExp(r'\b(?:revision|revise|revising|study|studying|homework|prep|preparation)\b');

/// What is done day after day, so a range of days said with it repeats:
/// "gym from Monday to Friday at 6", "classes from Monday to Friday".
const _routineWords = 'gym|workouts?|work out|exercise|yoga|walk|walking|run|running|jog|jogging|swim|swimming|'
    'cycling|cycle|meditation|meditate|pranayam|pranayama|stretching|cardio|zumba|study|studies|studying|padhai|'
    'class|classes|tuition|tuitions|coaching|lectures?|lessons?|practice|practise|training|riyaz|office|school|'
    'college|shift|revision|homework|reading';
final _routineRe = RegExp('$_b(?:$_routineWords)$_e');

/// A range of days said for one week: "gym from Monday to Friday next week".
final _oneWeekRe = RegExp('$_b(?:this|next|coming) week$_e');

/// Sittings counted, said after what they are of: "2 breakfast meetings",
/// "3 study sessions", "4 15 minute walks". Not what a verb is done to:
/// "attend classes", "read chapters".
final _countNounRe = RegExp(r'^(?:sessions|meetings|appointments|lessons|classes|lectures|calls|rounds|laps|sets|'
    r'breaks|walks|runs|matches|games|exams|tests|slots|shifts)$');

/// Activities a number before can count sittings of: "3 study sessions".
const _activities = {
  'study', 'walk', 'run', 'jog', 'swim', 'cycle', 'practice', 'practise', 'meditate', 'stretch', 'exercise', 'train',
  'dance', 'play', 'work', 'revise', 'revision', 'coding', 'reading',
};
final _doneRe = RegExp('(?:^(?:done|finished|completed)(?: with)?$_e| (?:done|finished|completed)\$)');

/// Amounts that belong to a log: "500 ml", "2 glasses", "3 sets".
final _logRe = RegExp('$_b\\d+(?:\\.\\d+)? (?:ml|litres?|liters?|l|glass(?:es)?|cups?|bottles?|mugs?|g|grams?|gms?|'
    'kg|kgs|kilos?|km|kms|steps|reps?|sets?|servings?|bowls?|plates?|pieces?|scoops?|slices?|eggs?|rotis?|'
    'chapatis?|idlis?|calories|kcal)$_e');

/// Words dropped from the front and the back of a title: "I go to the gym
/// every weekday" is "Go to the gym".
final _frontRe = RegExp('(?:to|a|an|the|about|that|of|for|on|at|by|and|then|so|also|me|us|i|we|ko|la)$_e');
const _backWords = {
  'to', 'and', 'then', 'for', 'on', 'at', 'by', 'in', 'from', 'the', 'a', 'an', 'of', 'also', 'so', 'or', 'me', 'us',
  'until', 'till', 'before', 'around', 'about', 'is', 'are', 'was', 'were', 'okay', 'ok', 'thanks', 'please',
};

/// A title of only these words says nothing.
const _emptyWords = {'it', 'this', 'that', 'something', 'stuff', 'things', 'me'};
final _letterRe = RegExp(r'\p{L}', unicode: true);
final _digitRe = RegExp(r'\d');

final _eveningHint = RegExp(r'\b(?:dinner|supper|party|movie|film|drinks|concert|night)\b', caseSensitive: false);
final _morningHint = RegExp(r'\b(?:breakfast|brunch)\b', caseSensitive: false);

/// Going to sleep is at night: "go to bed at 11" and "be in bed by 11" are
/// 11 PM. "Make the bed" is not.
final _nightHint =
    RegExp(r'\b(?:sleep|go to bed|to bed|be in bed|get in bed|get into bed|bedtime|lights out)\b|^bed\b', caseSensitive: false);

/// Waking up at 7 to 11 is in the morning; earlier may be the end of a nap.
/// A bare hour to wake up is the next time it comes, as for an alarm. "Get
/// up to speed", "be up to date" and "get up to 50 pushups" are not waking.
final _wakeHint = RegExp(r'\b(?:wake|wake up|(?:get|be) up(?! to (?:speed|date|\d)))\b', caseSensitive: false);

/// Things done in the day: at 7 to 11 they are in the morning.
const _dayWords = 'dentist|doctor|clinic|hospital|appointments?|appt|meetings?|class|classes|lectures?|lessons?|'
    'school|college|office|bank|checkup|check-up|check up|tuition|coaching|workshop|seminar|exams?';
final _daytimeHint = RegExp('\\b(?:$_dayWords)\\b', caseSensitive: false);

/// Talk, not a plan, without a reminder asked for: "it will rain
/// tomorrow", "maybe tomorrow", "see you tomorrow", "tomorrow is a
/// holiday", "same time tomorrow", "I want pizza tonight". Read on the
/// title in lower case.
final _talkRe = RegExp(r"^(?:(?:it|it's|its|this|that|he|she|they|there|weather|is|are|was|were|will|maybe|perhaps|"
    r'probably|ok|okay|yes|no|sure|fine|thanks|thank you|see you|bye|good morning|good night|good evening|'
    r'same time|want|wanna|feel|feeling|hope)\b|be (?:late|back|home|there|fine|ok|okay|ready|free|busy|away|out)\b)');

/// Saying what you do anyway: "I meditate every day". With no time said,
/// it is not a plan.
final _habitRe = RegExp('^(?:i|we) ');

/// A repeat every few hours or minutes, which the plan can't keep: "drink
/// water every 2 hours" is not a plan for once.
final _everyFewRe = RegExp('$_b(?:every|each) (?:\\d+ |few |couple of )?(?:$_hourW|$_minW)$_e|${_b}hourly$_e');

/// What a plan needs to be "I have a…": something that happens at a time
/// ("I have a class"), a meal, or a time said. "I have a headache today"
/// is not one.
final _mealRe = RegExp(r'\b(?:breakfast|brunch|lunch|dinner|supper)\b');

// ---- Reading ----

/// Why the words are a plan.
enum _Why { ask, intend, have, add, marker, event, todo, when }

/// A text taken apart: what it says about when (taken out of the words as
/// it is found), whether it asks for a plan, and the title left over.
class _Reading {
  _Reading(this.text) : words = _words(text) {
    used = List.filled(words.length, false);
    _findWhen();
    _decide();
  }

  /// The words as heard.
  final String text;
  final List<_Word> words;

  /// Words already read as part of when, how long or how early.
  late final List<bool> used;
  final heard = _When();

  /// "To my calendar" was said.
  var _marked = false;

  /// Why it is a plan; null when it isn't.
  _Why? why;

  /// The tidied title, when words are left for one.
  String? title;

  /// "Reminder" or "Alarm", when one was asked for.
  String? asked;

  bool get isPlan => why != null && (title != null || asked != null);

  /// Whether it starts like something done: "drank water", "gym done". The
  /// words about when are looked past too: "today I drank water", "gym done
  /// today".
  bool get isLog {
    for (final idx in [_all, _unused]) {
      final s = _low(_drop(idx, _leadRe));
      if (_pastRe.matchAsPrefix(s) != null || _doneRe.hasMatch(s)) return true;
    }
    return false;
  }

  /// Where a reminder is asked for within the words, as an offset in the
  /// text: the "remind me" in "drank water remind me at 5". Not in a
  /// question or a cancel ("did I set an alarm for 6", "don't remind me").
  int? get askAt {
    final s = _low(_all);
    if (_questionRe.matchAsPrefix(s) != null || _cancelRe.matchAsPrefix(s) != null) return null;
    final m = _askLaterRe.allMatches(s).where((m) => _askOk(s, m)).firstOrNull;
    return m == null ? null : words[_wordCount(s.substring(0, m.start))].start;
  }

  /// Whether [m], found in [s], asks for a reminder: "alarm" or "reminder"
  /// alone only first ("an alarm for 6"), after "I want" or "give me" with
  /// a time said, or before a Hindi ask ("6 baje ka alarm laga do"); not
  /// "the alarm didn't ring", "cancel the alarm" or "thanks for the
  /// reminder".
  bool _askOk(String s, RegExpMatch m) {
    if (!(m[0]!.startsWith('alarm') || m[0]!.startsWith('reminder'))) return true;
    final before = s.substring(0, m.start);
    return _bareAskRe.hasMatch(before) ||
        (heard.timeSaid && _wantAskRe.hasMatch(before)) ||
        _hindiAskRe.matchAsPrefix(s.substring(m.start)) != null;
  }

  /// Whether nothing is left but when: "10 pm", "and at 4".
  bool get onlyWhen => _tidy(_drop(_unused, _leadRe)) == null;

  /// The word a match of [_take] ends on.
  int _lastWord(RegExpMatch m) => _wordCount(m.input.substring(0, m.end)) - 1;

  /// Whether the hour that ends on word [i], said without "at", is the time:
  /// nothing counted follows it ("call Asha tomorrow 5", "remind me tomorrow
  /// 5 to call Asha"), or one thing that happens at a time does ("tomorrow 5
  /// meeting with Kabir"), or a task's verb ("kal subah 6 walk"), or how
  /// long ("tomorrow 7 30 minutes walk"); not "today 10 pushups" or "night 8
  /// hours sleep".
  bool _alone(int i) {
    if (i + 1 >= words.length || used[i + 1]) return true;
    if (_stopRe.hasMatch(text.substring(words[i].end, words[i + 1].start))) return true;
    final next = words[i + 1].low;
    final after = i + 2 < words.length ? words[i + 2].low : '';
    // "Tomorrow 2 breakfast meetings", "today 3 study sessions" and "today 4
    // 15 minute walks" count them; "tomorrow 9 attend classes" is at 9.
    final counted = _countNounRe.hasMatch(after) && (_hourThing.contains(next) || _activities.contains(next));
    return _hourNext.contains(next) ||
        (_hourThing.contains(next) && !counted) ||
        (_todo.contains(next) && !counted) ||
        (next == 'to' && _todo.contains(after)) ||
        (RegExp(r'^\d+$').hasMatch(next) &&
            _spanUnitRe.hasMatch(after) &&
            !(i + 3 < words.length && _countNounRe.hasMatch(words[i + 3].low)));
  }

  /// Whether word [j] is taken already, or starts a bare hour that is the
  /// time ([_alone]): "morning 7", "morning 7 30".
  bool _timeAt(int j) {
    if (j >= words.length) return false;
    if (used[j]) return true;
    if (!(_clockOf(words[j].low)?.bare ?? false)) return false;
    final two = j + 1 < words.length && !used[j + 1] && RegExp(r'^\d{2}$').hasMatch(words[j + 1].low);
    return (two && (_clockOf('${words[j].low} ${words[j + 1].low}') != null) && _alone(j + 1)) || _alone(j);
  }

  List<int> get _all => [for (var i = 0; i < words.length; i++) i];

  /// The words not read as when, how long or how early.
  List<int> get _unused => [for (var i = 0; i < words.length; i++) if (!used[i]) i];

  String _low(List<int> idx) => [for (final i in idx) words[i].low].join(' ');

  /// [idx] without the words [re] matches at its front.
  List<int> _drop(List<int> idx, RegExp re) {
    final m = re.matchAsPrefix(_low(idx));
    return m == null ? idx : idx.sublist(_wordCount(m[0]!));
  }

  /// Takes the first match of [re] among the words not taken yet that [ok]
  /// accepts. Taken words show as "§", so later patterns can't run across
  /// them but can see where they were.
  RegExpMatch? _take(RegExp re, [bool Function(RegExpMatch m)? ok]) {
    final pos = <int>[];
    final b = StringBuffer();
    for (var i = 0; i < words.length; i++) {
      if (i > 0) b.write(' ');
      pos.add(b.length);
      b.write(used[i] ? '§' : words[i].low);
    }
    for (final m in re.allMatches(b.toString())) {
      if (ok != null && !ok(m)) continue;
      for (var i = 0; i < words.length; i++) {
        if (pos[i] >= m.start && pos[i] < m.end) used[i] = true;
      }
      return m;
    }
    return null;
  }

  void _findWhen() {
    final h = heard;
    _marked = _take(_toPlanRe) != null;
    if (_take(_alertClockRe, (m) => _clockOf(m[2]!) != null) case final m?) {
      final lead = _spanMin(m[1]!);
      h.alert = lead > 1440 ? 1440 : lead;
      h.clock = _clockOf(m[2]!);
    } else if (_take(_alertRe) case final m?) {
      final lead = _leadMin(m[1]!);
      h.alert = lead > 1440 ? 1440 : lead;
    }
    if (_take(_inRe) case final m?) h.relMin = _spanMin(m[1] ?? m[2] ?? m[3]!);
    if (_take(_forRe) case final m?) h.length = _spanMin(m[1]!);
    if (_take(_minutesToRe, _minutesTo) case final m?) {
      h.clock = _minutesToClock(m);
    } else if (_take(_rangeRe, _isRange) case final m?) {
      var from = _clockOf(m[1] ?? m[3] ?? m[5]!)!;
      var to = _clockOf(m[2] ?? m[4] ?? m[6]!)!;
      if (from.bare && !to.bare) {
        // "From 3 to 4 pm": the start is the closest one before the end.
        final end = to.h * 60 + to.m;
        final am = (from.h % 12) * 60 + from.m, pm = am + 720;
        final s = pm < end ? pm : am < end ? am : pm;
        from = _Clock(s ~/ 60, s % 60);
      } else if (from.bare && to.bare && to.h % 12 < from.h % 12) {
        // "From 9 to 5" ends on a smaller hour: the morning to the afternoon
        // (or the night to the morning, for sleep; see [_When.resolve]).
        from = _Clock(from.h % 12, from.m);
        to = _Clock(to.h % 12 + 12, to.m);
        h.turned = true;
      }
      h.clock = from;
      h.until = to;
    }

    if (_take(_exceptRe) case final m?) {
      h.mask = DayMask.everyDay & ~_maskOf(m[1]!);
    } else if (_take(_dayRangeRe) case final m?) {
      final a = _weekdayOf(m[2]!)!, b = _weekdayOf(m[3]!)!;
      h.dayToDay = true;
      // "Every day from Monday to Friday", "gym from Monday to Friday at 6"
      // and "Monday to Friday gym" repeat on those days. Said "from" one day
      // "to" another, anything but a routine is days in a row, once; so is a
      // range said with "this", "next", a week or an event. Once, it is on
      // each of its days ("a workshop from Monday to Wednesday at 10", "gym
      // from Monday to Friday next week"), but what lasts from the first day
      // to the last is one plan on the first: "a trip from Friday to Sunday",
      // "shaadi from Friday to Sunday".
      // "Every Monday to Friday", "har Monday se Friday", "har hafte".
      var every = const {'every', 'each', 'har', 'dar'}.contains(m[1]);
      if (_take(_dailyRe) case final d?) {
        every = true;
        if (d[1] case final p?) h.part = _Part.of(p);
      } else if (_take(_weeklyRe) != null) {
        every = true;
      }
      final low = _low(_all);
      final said = low.replaceAll(_departRe, '');
      final routine = _routineRe.hasMatch(said);
      final away = _awayRe.hasMatch(said);
      final stay = !routine && _stayRe.hasMatch(said);
      final overnight = stay && _overnightRe.hasMatch(said);
      final window = _take(_windowRe) != null;
      final from = m[1] == 'from' || _fromSaidRe.hasMatch(m[0]!);
      final once = !every &&
          (const {'this', 'next', 'coming'}.contains(m[1]) ||
              _oneWeekRe.hasMatch(low) ||
              _spanEventRe.hasMatch(said) ||
              away ||
              stay ||
              window ||
              (from && !routine));
      if (once) {
        h.weekday = a;
        h.thisWeek = m[1] == 'this';
        h.nextNamed = m[1] == 'next';
        if (!away && !window && !overnight) {
          h.alsoDays = [for (var k = 1; k <= (b - a + 7) % 7; k++) (a + k - 1) % 7 + 1];
          h.oneUntimed = stay;
        }
      } else {
        h.mask = _maskFromTo(a, b);
      }
    } else if (_take(_dailyRe) case final m?) {
      h.mask = DayMask.everyDay;
      if (m[1] case final p?) h.part = _Part.of(p);
    } else if (_take(_weekdaysRe) != null) {
      h.mask = DayMask.weekdays;
    } else if (_take(_weekendsRe) != null) {
      h.mask = DayMask.weekends;
    } else if (_take(_everyDaysRe) case final m?) {
      h.mask = _maskOf(m[1] ?? m[2]!);
    } else if (_take(_weeklyRe) case final m?) {
      if (m[1] case final days?) {
        h.mask = _maskOf(days);
      } else {
        h.weekly = true;
      }
    } else if (_take(_dayListRe) case final m?) {
      // "On Saturday and Sunday", "this Saturday and Sunday": once on each
      // day said; only "every" makes them a repeat.
      final days = <int>[];
      for (final w in m[2]!.split(' ')) {
        if (_weekdayOf(w) case final d? when !days.contains(d)) days.add(d);
      }
      h.weekday = days.first;
      h.alsoDays = days.sublist(1);
      h.thisWeek = m[1] == 'this';
      h.nextNamed = m[1] == 'next';
    }

    if (h.clock == null) {
      if (_take(_alarmForRe, (m) => _clockOf(m[1]!)?.bare ?? false) case final m?) {
        h.clock = _clockOf(m[1]!);
        h.nextComing = true;
      } else if (_take(_pastToRe, (m) => _pastTo(m) != null) case final m?) {
        h.clock = _pastTo(m);
      } else if (_take(_clockRe, (m) => _clockOf(m[1]!) != null) case final m?) {
        h.clock = _clockOf(m[1]!);
      } else if (_take(_bareRe, (m) => _clockOf(m[1]!) != null) case final m?) {
        h.clock = _clockOf(m[1]!);
      }
    }
    if (h.clock case final c? when c.bare && _hourAlarmRe.hasMatch(_low(_all))) h.nextComing = true;

    if (_take(_fromTodayRe) case final m?) {
      // "A week from today", "3 days from tomorrow".
      final n = int.tryParse(m[1]!) ?? 1;
      h.addDays = (m[2]!.startsWith('week') ? n * 7 : n) + (m[3] == 'tomorrow' ? 1 : 0);
      h.dayWord = true;
    } else if (_take(_dayWordRe) case final m?) {
      final w = m[1]!;
      h.addDays = switch (w) {
        'today' || 'tonight' || 'aaj' => 0,
        'parso' || 'parson' => 2,
        _ => w.contains('after') ? 2 : 1,
      };
      h.dayWord = h.addDays! > 0;
      if (w == 'tonight') h.part = _Part.night;
      // "Gym tomorrow and Saturday": that weekday too, once.
      if (h.weekday == null) {
        if (_take(_andWeekdayRe) case final d?) h.weekday = _weekdayOf(d[1]!);
      }
    } else if (_take(_soonDaysRe) case final m?) {
      if (m[5] case final w?) {
        if (w == 'next week') {
          h.nextWeek = true;
          // "Next week on Tuesday": that day of next week.
          if (_take(_weekdayRe) case final d?) {
            h.weekday = _weekdayOf(d[2]!);
          } else if (_take(_weekdayShortRe) case final d?) {
            h.weekday = _weekdayOf(d[1]!);
          }
        } else {
          h.weekend = true;
          h.nextWeekend = w == 'next weekend';
        }
      } else {
        final n = int.tryParse(m[1] ?? m[3]!) ?? 1;
        h.addDays = (m[2] ?? m[4]!).startsWith('week') ? n * 7 : n;
      }
    } else if (_take(_dateRe, (m) => _dayNum(m[1] ?? m[4]) != null) case final m?) {
      h.monthDay = _dayNum(m[1] ?? m[4]);
      h.month = _monthOf(m[2] ?? m[3]!);
      h.year = m[5] == null ? null : int.parse(m[5]!);
    } else if (_take(_monthDayRe, (m) => _dayNum(m[1] ?? m[2] ?? m[3]) != null) case final m?) {
      h.monthDay = _dayNum(m[1] ?? m[2] ?? m[3]);
    } else if (_take(_weekdayRe) case final m?) {
      h.weekday = _weekdayOf(m[2]!);
      h.thisWeek = m[1] == 'this';
      h.nextNamed = m[1] == 'next';
    } else if (_take(_weekdayShortRe) case final m?) {
      h.weekday = _weekdayOf(m[1]!);
      h.thisWeek = m[0]!.startsWith('this');
      h.nextNamed = m[0]!.startsWith('next');
    }
    if (h.addDays == null && h.weekday == null && h.month == null && _take(_nextMonthRe) != null) {
      // "Next month" is its 1st, or the day said in it.
      h.nextMonth = true;
      h.monthDay ??= 1;
    }

    if (_take(_firstThingRe) != null) {
      h.part ??= _Part.morning;
    } else if (_take(_partRe, (m) => m[4] == null || _timeAt(_lastWord(m) + 1)) case final m?) {
      // A part of the day alone counts before an hour only when the hour is
      // the time: "morning 6 o'clock", not "morning 30 minutes walk".
      final w = m[1] ?? m[2] ?? m[3] ?? m[4] ?? m[5]!;
      h.part ??= _Part.of(w);
      if (w == 'tonight' || m[0]!.contains('this ')) h.addDays ??= 0;
    }

    if (h.clock == null) {
      if (_take(_afterWhenRe, (m) => (_clockOf(m[1]!)?.bare ?? false) && _alone(_lastWord(m))) case final m?) {
        h.clock = _clockOf(m[1]!);
      }
    }
    // A monthly repeat can't be kept; its words are not the title.
    _take(_monthlyRe);

    if (h.length == null) {
      if (_take(_bareSpanRe) case final m?) h.length = _spanMin(m[1]!);
    }
    // A stay said without a time is one plan: "Nani is here from Friday to
    // Sunday".
    if (h.oneUntimed && h.clock == null && h.relMin == null && h.part == null) h.alsoDays = const [];
  }

  void _decide() {
    final full = _low(_all);
    if (full.isEmpty || _questionRe.matchAsPrefix(full) != null || _cancelRe.matchAsPrefix(full) != null) return;
    // A repeat every few hours can't be kept, and is not a plan for once.
    if (_everyFewRe.hasMatch(full)) return;
    var rest = _drop(_unused, _leadRe);
    final s = _low(rest);
    // "Move the meeting from Monday to Tuesday", "I want to move the dentist
    // from Thursday to Friday": changing a plan is not making one.
    if (heard.dayToDay) {
      final intend = _intendRe.matchAsPrefix(s);
      var r = intend == null ? rest : rest.sublist(_wordCount(intend[0]!));
      // "Can we shift the class…", "let's move it…".
      if (_askMoveRe.matchAsPrefix(_low(r)) case final ask?) r = r.sublist(_wordCount(ask[0]!));
      if (r.isNotEmpty && _moveWords.contains(words[r.first].low)) return;
      if (rest.any((i) => _movedWords.contains(words[i].low))) return;
      final asking = _askRe.matchAsPrefix(s) != null;
      for (var i = 0; i + 1 < words.length; i++) {
        final w = words[i].low, next = words[i + 1].low;
        // "Shift karna hai", "postpone kar do", "Thursday se Friday change
        // kar do", but not "dressing change karni hai", where the change is
        // the task.
        final moving = w == 'change'
            ? i > 0 && _changeWhatRe.hasMatch(words[i - 1].low) && !_changeTaskRe.hasMatch(_low(_all))
            : _moveWords.contains(w) || w == 'reschedule';
        if (moving && _doWords.contains(next)) return;
        // "Asha wants to move the party from Friday to Saturday", "remind me
        // to move the meeting from Monday to Tuesday".
        final what = i + 2 < words.length ? words[i + 2].low : '';
        if ((!asking || _movedPlanRe.hasMatch(what)) &&
            _moveVerbs.contains(w) &&
            _moveObjects.contains(next) &&
            !_bodyWords.contains(what)) {
          return;
        }
      }
      // "Dentist Thursday se Friday pe kar do": from one day onto another.
      if (_moveOntoRe.hasMatch(_low(_all))) return;
    }
    _Why? why;
    if (_askRe.matchAsPrefix(s) case final m?) {
      why = _Why.ask;
      asked = m[0]!.contains('alarm') ? 'Alarm' : 'Reminder';
      if (!m[0]!.startsWith('book')) rest = rest.sublist(_wordCount(m[0]!));
      // "Remember I called mom" says what was done.
      final after = _low(rest);
      if (_habitRe.hasMatch(after) && _pastRe.matchAsPrefix(after) != null) return;
    } else if (_pastRe.matchAsPrefix(s) != null ||
        _pastWordRe.hasMatch(full) ||
        (_pastHindiRe.hasMatch(full) && !_futureRe.hasMatch(full)) ||
        (_toldPastRe.hasMatch(full) && !_bidden(rest))) {
      // Something done: "kal paani piya", "the meeting was at 3".
      return;
    } else if (_askLaterRe.allMatches(s).where((m) => _askOk(s, m)).firstOrNull case final m?) {
      why = _Why.ask;
      asked = m[0]!.contains('alarm') ? 'Alarm' : 'Reminder';
      final from = _wordCount(s.substring(0, m.start));
      // "I want an alarm at 6": the words asking are not the title.
      final keep = _wantAskRe.hasMatch(s.substring(0, m.start)) ? 0 : from;
      rest = [...rest.sublist(0, keep), ...rest.sublist(from + _wordCount(m[0]!))];
    } else {
      // Without an ask, it takes a day, a time or a repeat, or an errand
      // ("call the plumber", "I need to buy a gift"), whose time is asked
      // for next; and no amounts or "done" that make it a log ("gym done
      // today"). An errand's amounts are what to get ("pick up 1 litre of
      // milk"), not a log.
      if (!(heard.said || _marked || _errand(rest)) ||
          (_logRe.hasMatch(full) && !_errand(rest)) ||
          _doneRe.hasMatch(full) ||
          _doneRe.hasMatch(s)) {
        return;
      }
      if (_intendRe.matchAsPrefix(s) case final m?) {
        why = _Why.intend;
        rest = rest.sublist(_wordCount(m[0]!));
      } else if (_haveRe.matchAsPrefix(s) case final m?) {
        why = _Why.have;
        rest = rest.sublist(_wordCount(m[0]!));
      } else if (_addRe.matchAsPrefix(s) case final m?) {
        why = _Why.add;
        final after = rest.sublist(_wordCount(m[0]!));
        final keep = m[0] == 'put' && after.isNotEmpty && _particles.contains(words[after.last].low);
        if (!keep) rest = after;
      } else if (_marked) {
        why = _Why.marker;
      } else if (heard.timeSaid && (_wakeTitleRe.hasMatch(s) || _wakeAskRe.hasMatch(s))) {
        // "Mujhe 6 baje utha do": wake me at 6.
        why = _Why.todo;
      } else if (heard.timeSaid && _havingMealRe.matchAsPrefix(s) != null) {
        // "Having dinner at 8": the dinner, at 8.
        why = _Why.event;
      } else if (_eventRe.matchAsPrefix(s) != null) {
        why = _Why.event;
      } else if (rest.isNotEmpty && _todo.contains(words[rest.first].low)) {
        why = _Why.todo;
      } else if ((heard.daySaid || heard.mask != null || heard.relMin != null || heard.weekly) &&
          !heard.todayAlone &&
          (!_digitRe.hasMatch(s) || heard.dayAhead)) {
        // Nothing else says it is a plan, so a number left over is more
        // likely an amount ("weight 72.4 this morning"), unless the day is
        // still to come ("tomorrow 10 push ups"); "today" alone may be
        // something done ("gym today").
        why = _Why.when;
      } else {
        return;
      }
    }
    final title = _tidy(rest);
    if (title != null && _talk(why, title.toLowerCase(), s)) return;
    this.why = why;
    this.title = title;
  }

  /// Whether [idx] starts with an errand, perhaps after "I need to": a task
  /// that is a plan even with no time said, as nobody logs it. Not "post
  /// dinner walk" (after dinner), nor what says it happened ("email sent to
  /// Asha", "order arrived", "call with Asha was good"), nor "wish me luck",
  /// "wish I could", "call it a day" or "pay attention".
  bool _errand(List<int> idx) {
    var r = idx;
    final intend = _intendRe.matchAsPrefix(_low(r));
    if (intend != null) r = r.sublist(_wordCount(intend[0]!));
    if (r.isEmpty) return false;
    final w = words[r.first].low;
    if (!(_errands.contains(w) || (intend != null && _intendedErrands.contains(w)))) return false;
    final next = r.length > 1 ? words[r[1]].low : '';
    if (w == 'post' && _postWhat.contains(next)) return false;
    if (_errandDone.contains(next)) return false;
    if ((w == 'wish' && (next == 'me' || next == 'i')) || (w == 'call' && next == 'it') || (w == 'pay' && next == 'attention')) {
      return false;
    }
    return !r.any((i) => words[i].low == 'was' || words[i].low == 'were');
  }

  /// Whether [idx] is told to be done, perhaps after "I need to", with each
  /// English word of the past in it naming a thing rather than telling what
  /// happened: "call back the missed call", "take the missed dose", "check
  /// what is left in the fridge". Not "call with Asha started at 5", "walk
  /// ended at 7" or "call back Kabir he called at 6", nor what says "was" or
  /// "didn't".
  bool _bidden(List<int> idx) {
    var r = idx;
    final intend = _intendRe.matchAsPrefix(_low(r));
    if (intend != null) r = r.sublist(_wordCount(intend[0]!));
    if (r.length < 2 || !_todo.contains(words[r.first].low)) return false;
    final s = _low(r);
    if (_toldNewsRe.hasMatch(s)) return false;
    for (final m in _toldPastRe.allMatches(s)) {
      final before = s.substring(0, m.start).trimRight().replaceAll("'", '').split(' ');
      final w = before.last;
      if (!_namingBefore.contains(w)) return false;
      // "What is left", "the clothes that are left"; not "walk is missed".
      if ((w == 'is' || w == 'are') && (before.length < 2 || !_namingIs.contains(before[before.length - 2]))) {
        return false;
      }
    }
    return true;
  }

  /// Whether [title], read as a plan for [why] from the words [s], is talk
  /// rather than a plan: "It will rain", "See you", "I meditate every day",
  /// "I have a headache today". A reminder asked for, or something put in
  /// the plan, is always a plan.
  bool _talk(_Why? why, String title, String s) {
    if (why == _Why.ask || why == _Why.add || why == _Why.marker) return false;
    if (_talkRe.hasMatch(title)) return true;
    final h = heard;
    if (why == _Why.have) {
      return _eventRe.matchAsPrefix(title) == null && !_mealRe.hasMatch(title) && !h.timeSaid;
    }
    if (!_habitRe.hasMatch(s) || h.clock != null || h.relMin != null) return false;
    // "I call my parents every Sunday" says what is done anyway.
    return why == _Why.when || ((why == _Why.event || why == _Why.todo) && (h.mask != null || h.weekly));
  }

  /// The words left as a title: "a call with Asha" → "Call with Asha".
  String? _tidy(List<int> idx) {
    var r = [for (final i in idx) if (words[i].low != 'please') i];
    // "Alarm lagao", "reminder set karo": the Hindi ask is not the title.
    if (_hindiAskRe.firstMatch(_low(r)) case final m?) r = r.sublist(0, r.length - _wordCount(m[0]!));
    for (var changed = true; changed && r.isNotEmpty;) {
      changed = false;
      for (final re in [_frontRe, _intendRe]) {
        final m = re.matchAsPrefix(_low(r));
        if (m != null && m[0]!.isNotEmpty) {
          r = r.sublist(_wordCount(m[0]!));
          changed = true;
          if (r.isEmpty) break;
        }
      }
    }
    while (r.isNotEmpty) {
      final last = words[r.last].low;
      if (_backWords.contains(last)) {
        r = r.sublist(0, r.length - 1);
      } else if (last == 'you' && r.length > 1 && words[r[r.length - 2]].low == 'thank') {
        r = r.sublist(0, r.length - 2);
      } else {
        break;
      }
    }
    if (r.every((i) => _emptyWords.contains(words[i].low)) || !r.any((i) => _letterRe.hasMatch(words[i].raw))) {
      return null;
    }
    final t = [for (final i in r) words[i].raw].join(' ');
    if (_wakeTitleRe.hasMatch(t) || _wakeAskRe.hasMatch(t)) return 'Wake up';
    // "Having dinner with Asha", "we are having lunch": the meal.
    if (_havingTitleRe.firstMatch(t) case final m?) {
      final meal = t.substring(m.end);
      return meal[0].toUpperCase() + meal.substring(1);
    }
    return t[0].toUpperCase() + t.substring(1);
  }
}

// ---- When ----

/// A part of the day, with the time it stands for when no time is said.
enum _Part {
  morning(9 * 60),
  afternoon(15 * 60),
  evening(19 * 60),
  night(21 * 60);

  const _Part(this.min);

  final int min;

  static _Part of(String word) => switch (word) {
        'tonight' || 'raat' || 'ratri' => night,
        'subah' || 'subha' || 'sakali' => morning,
        'dopahar' || 'dupari' => afternoon,
        'shaam' || 'sham' || 'sandhyakali' => evening,
        _ => values.firstWhere((p) => word.startsWith(p.name)),
      };

  /// [h] o'clock (1–12) in this part of the day, and whether that falls
  /// after midnight ("1 at night"). 12 in the morning is noon ("brunch at
  /// 12"); only 12 at night is midnight.
  (int, bool) hour(int h) => switch (this) {
        _Part.morning => (h, false),
        _Part.afternoon || _Part.evening => (h < 12 ? h + 12 : h, false),
        _Part.night => h == 12 ? (0, true) : h <= 4 ? (h, true) : (h < 12 ? h + 12 : h, false),
      };
}

/// A time of day as said.
class _Clock {
  const _Clock(this.h, this.m, {this.bare = false, this.nextDay = false});

  /// The hour: 0–23, or 1–12 when [bare].
  final int h;
  final int m;

  /// Said without am or pm: "at 7", "7 o'clock".
  final bool bare;

  /// Midnight: the end of the day said.
  final bool nextDay;
}

/// "5", "5:30", "7 30 pm", "17:00", "5 oclock", "12 noon", "midnight".
_Clock? _clockOf(String said) {
  final s = said.replaceFirst(RegExp(r'^12 (?=noon|midday|midnight)'), '');
  if (s == 'noon' || s == 'midday') return const _Clock(12, 0);
  if (s == 'midnight') return const _Clock(0, 0, nextDay: true);
  final m = RegExp(r'^(\d{1,2})(?:[:.](\d{2})| (\d{2}))?(?: (am|pm|oclock))?$').firstMatch(s);
  if (m == null) return null;
  final h = int.parse(m[1]!), min = int.parse(m[2] ?? m[3] ?? '0');
  if (h > 23 || min > 59) return null;
  final mer = m[4];
  if ((mer == 'am' || mer == 'pm') && h >= 1 && h <= 12) return _Clock(h % 12 + (mer == 'pm' ? 12 : 0), min);
  // A 24-hour time: "17:00", "07:30", "0:15".
  if (h == 0 || h > 12 || m[1]!.startsWith('0')) return _Clock(h, min);
  return _Clock(h, min, bare: true);
}

/// "Half past 6", "quarter to 8", "10 past 5".
_Clock? _pastTo(RegExpMatch m) {
  final hour = int.parse(m[3]!);
  if (hour < 1 || hour > 12) return null;
  final said = m[1] ?? m[2]!;
  final n = said == 'half' ? 30 : said == 'quarter' ? 15 : int.parse(said.split(' ').first);
  if (n < 1 || n > 59) return null;
  final past = m[1] != null;
  final h = past ? hour : (hour == 1 ? 12 : hour - 1);
  final min = past ? n : 60 - n;
  return _clockOf('$h:${min.toString().padLeft(2, '0')}${m[4] == null ? '' : ' ${m[4]}'}');
}

/// Whether [m], a match of [_rangeRe], is a range of times. Two bare
/// numbers ("3 to 5") are hours only from 1 to 12 and not the same ("1 to
/// 1 coaching"), unless minutes are said ("10:30 to 11").
bool _isRange(RegExpMatch m) {
  final a = _clockOf(m[1] ?? m[3] ?? m[5]!), b = _clockOf(m[2] ?? m[4] ?? m[6]!);
  if (a == null || b == null) return false;
  if (m[5] == null) return true;
  if (a.h == b.h && a.m == b.m) return false;
  return m[5]!.contains(':') || m[6]!.contains(':') || (a.bare && b.bare);
}

/// Whether "at 10 to 6" ([_minutesToRe]) is minutes to the hour: the
/// minutes are more than 12 or not less than the hour, so they can't start
/// a range.
bool _minutesTo(RegExpMatch m) {
  final n = int.parse(m[1]!), h = int.parse(m[2]!);
  return h >= 1 && h <= 12 && (n > 12 || n >= h);
}

/// "At 10 to 6": 5:50.
_Clock? _minutesToClock(RegExpMatch m) {
  final n = int.parse(m[1]!), hour = int.parse(m[2]!);
  final h = hour == 1 ? 12 : hour - 1;
  return _clockOf('$h:${(60 - n).toString().padLeft(2, '0')}${m[3] == null ? '' : ' ${m[3]}'}');
}

/// The days from [a] to [b] (1 = Monday … 7 = Sunday), round the week:
/// "Monday to Friday" is the weekdays.
int _maskFromTo(int a, int b) {
  var mask = 0;
  for (var d = a;; d = d % 7 + 1) {
    mask |= DayMask.bit(d);
    if (d == b) break;
  }
  return mask;
}

int? _dayNum(String? s) {
  final n = s == null ? null : int.tryParse(s);
  return n != null && n >= 1 && n <= 31 ? n : null;
}

const _monthNames = [
  'january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', 'november',
  'december',
];

int _monthOf(String w) => _monthNames.indexWhere((n) => n.startsWith(w.substring(0, 3))) + 1;

int? _weekdayOf(String w) {
  const starts = ['mo', 'tu', 'we', 'th', 'fr', 'sa', 'su'];
  for (var i = 0; i < 7; i++) {
    if (w.startsWith(starts[i])) return i + 1;
  }
  return null;
}

/// "monday and thursday", "sat sun" → their [DayMask] bits.
int _maskOf(String days) {
  var mask = 0;
  for (final w in days.split(' ')) {
    if (_weekdayOf(w) case final d?) mask |= DayMask.bit(d);
  }
  return mask;
}

/// What was said about when, how long and how early, before it is worked
/// out against a time.
class _When {
  int alert = 0;
  int? relMin;
  int? length;
  _Clock? clock;

  /// The end of "from 3 to 4".
  _Clock? until;
  int? addDays;
  int? weekday;
  bool thisWeek = false;
  bool nextWeek = false;
  bool weekend = false;
  int? monthDay;
  int? month;
  int? year;
  _Part? part;
  int? mask;
  bool weekly = false;

  /// A bare hour said for an alarm or a reminder: the next time it comes.
  bool nextComing = false;


  /// A stay over a range of days, which is one plan unless a time is said.
  bool oneUntimed = false;

  /// The day was said as a word ahead of today: "tomorrow", "kal".
  bool dayWord = false;

  /// A range of bare hours that ends on a smaller one: "from 9 to 5".
  bool turned = false;

  /// "Next weekend": the one after this weekend.
  bool nextWeekend = false;

  /// "Next Saturday": never this Saturday, even in its small hours.
  bool nextNamed = false;

  /// "Next month": [monthDay] is in the month after this one.
  bool nextMonth = false;

  /// The other days said with [weekday], once each: "on Saturday and Sunday".
  List<int> alsoDays = const [];

  /// Days said "from Monday to Tuesday" or "Monday to Tuesday".
  bool dayToDay = false;

  bool get daySaid => addDays != null || weekday != null || monthDay != null || nextWeek || weekend;

  /// A day after today was said: "tomorrow", "on Friday", "on the 5th".
  bool get dayAhead => (addDays ?? 0) > 0 || weekday != null || monthDay != null || nextWeek || weekend;
  bool get timeSaid => relMin != null || clock != null || part != null;
  bool get said => daySaid || timeSaid || mask != null || weekly;

  /// "Today" and nothing more about when.
  bool get todayAlone => addDays == 0 && !timeSaid && mask == null && !weekly && weekday == null && monthDay == null;

  /// The day said, seen from [today]. Said in the small hours ([early]),
  /// "tomorrow" is the day after this night, which has already begun.
  DateTime? _day(DateTime today, {bool early = false}) {
    DateTime plus(int n) => DateTime(today.year, today.month, today.day + n);
    if (addDays case final n?) return plus(early && dayWord ? n - 1 : n);
    // In the small hours the night still belongs to the day before: "on
    // Saturday", said at 12:30 AM on Saturday, is this Saturday, and "next
    // week", said then on a Monday, is this week.
    final weekBegun = early && today.weekday == DateTime.monday ? 7 : 0;
    // "Next week on Tuesday": Monday of next week, then on to the day.
    if (weekday case final w? when nextWeek) return plus(8 - today.weekday + w - 1 - weekBegun);
    if (weekday case final w?) {
      final n = (w - today.weekday) % 7;
      return plus(n == 0 && !thisWeek && (!early || nextNamed) ? 7 : n);
    }
    if (nextWeek) return plus(8 - today.weekday - weekBegun);
    if (weekend) {
      final saturday = today.weekday >= DateTime.saturday ? today : plus(DateTime.saturday - today.weekday);
      if (!nextWeekend) return saturday;
      return today.weekday == DateTime.sunday ? plus(6) : DateTime(saturday.year, saturday.month, saturday.day + 7);
    }
    final d = monthDay;
    if (d == null) return null;
    if (nextMonth) {
      final c = DateTime(today.year, today.month + 1, d);
      return c.day == d ? c : null;
    }
    final mo = month;
    if (mo == null) {
      for (var i = 0; i < 13; i++) {
        final c = DateTime(today.year, today.month + i, d);
        if (c.day == d && !c.isBefore(today)) return c;
      }
      return null;
    }
    final first = year ?? today.year;
    for (var y = first; y <= (year ?? first + 8); y++) {
      final c = DateTime(y, mo, d);
      if (c.month == mo && (year != null || !c.isBefore(today))) return c;
    }
    return null;
  }

  /// Minutes from [from] (minutes since midnight) to [u], the end of a range.
  static int? _length(int from, _Clock? u) {
    if (u == null) return null;
    var end = u.bare ? (u.h % 12) * 60 + u.m : u.h * 60 + u.m;
    while (end <= from) {
      end += u.bare ? 720 : 1440;
    }
    return end - from <= 1440 ? end - from : null;
  }

  /// The plan called [title], its times worked out from [now]; [asked] says
  /// it was asked for in so many words.
  SpokenPlan resolve(String title, DateTime now, {bool asked = false}) {
    final today = dayOf(now);
    final early = now.hour < 4;
    DateTime on(DateTime d, int min, [int days = 0]) => DateTime(d.year, d.month, d.day + days, min ~/ 60, min % 60);
    DateTime soon(int min) {
      final t = now.add(Duration(minutes: min));
      return DateTime(t.year, t.month, t.day, t.hour, t.minute);
    }

    // With no time said (or only "tonight", once it has passed), the start
    // is only a placeholder until one is picked, so it stays on its day,
    // even said late in the evening, and is still ahead in its last minute.
    DateTime placeholder() {
      final s = soon(30);
      if (dayOf(s) == today) return s;
      final last = on(today, 23 * 60 + 59);
      return last.isAfter(now) ? last : last.add(const Duration(seconds: 59));
    }

    // A title can say the part of the day: "Dinner with Asha at 8", "Go to
    // bed at 11".
    final hint = part ??
        (_eveningHint.hasMatch(title)
            ? _Part.evening
            : _morningHint.hasMatch(title)
                ? _Part.morning
                : _nightHint.hasMatch(title)
                    ? _Part.night
                    : null);
    final day = _day(today, early: early);
    var c = clock;
    var end = until;
    // "Sleep from 11 to 6", "a party from 8 to 1": a range that ends on a
    // smaller hour runs from the night to the next morning.
    if (turned && c != null && end != null && (hint == _Part.night || hint == _Part.evening)) {
      c = _Clock(c.h % 12 + 12, c.m);
      end = _Clock(end.h % 12, end.m);
    }
    int? min;
    var later = 0;
    // Morning or evening, whichever comes next.
    var either = false;
    if (c == null) {
      min = hint?.min;
    } else if (!c.bare) {
      min = c.h * 60 + c.m;
      if (c.nextDay) later = 1;
    } else if (hint != null) {
      final (h, afterMidnight) = hint.hour(c.h);
      min = h * 60 + c.m;
      // "Tonight at 1", said at 12:30 AM, is in the night that is on; said
      // at 1:30 AM, that hour has gone, so it is the next night's.
      if (afterMidnight) {
        later = early && (addDays ?? 0) == 0 && weekday == null && monthDay == null && on(today, min).isAfter(now)
            ? 0
            : 1;
      }
    } else if (c.h >= 7 && c.h <= 11 && _wakeHint.hasMatch(title)) {
      // Waking up at 7 to 11 is in the morning.
      min = c.h * 60 + c.m;
    } else if ((nextComing &&
            (!_dayThingFirst(title) ||
                (c.h >= 4 && c.h <= 6 && _morningThingRe.matchAsPrefix(title.toLowerCase()) != null))) ||
        title == 'Alarm' ||
        _wakeHint.hasMatch(title)) {
      // An alarm or a wake-up ("get up at 5 tomorrow") is the next time its
      // hour comes; on another day or in a repeat, 12 is noon. A reminder or
      // an alarm for something in the day ("an alarm for the dentist at 3",
      // "a reminder for 1 for lunch") is not, but one at 4 to 6 for school,
      // college, tiffin or an exam is a wake-up ("an alarm for 6 for school").
      final noon = c.h == 12 && ((day != null && day != today) || mask != null);
      min = (noon ? 12 : c.h % 12) * 60 + c.m;
      either = true;
    } else {
      // 1 to 6 is in the afternoon, 12 is noon, 7 to 11 the next time it
      // comes. Something done in the day ("dentist at 10") is in the
      // morning then, unless "today" was said.
      min = (c.h <= 6 ? c.h + 12 : c.h) * 60 + c.m;
      either = c.h >= 7 && c.h <= 11 && (addDays == 0 || !_daytimeHint.hasMatch(title));
      // A reminder asked for at an hour coming within two and a half hours
      // is that one: "remind me at 12:30", said at 11:40 PM; "pick up Kabir
      // from tuition at 7", said at 6 PM. Not a meal or something done in
      // the day from 10 at night to 5 in the morning ("lunch with Meera at
      // 1", "the dentist at 12", "an alarm for 11 for the meeting"), unless
      // the meal is only what it is for ("remind me at 12 to soak the rajma
      // for lunch"), nor in the evening if it is only in the day: "go to the
      // bank at 9", said at 8 PM, is the next morning.
      if (asked && day == null && mask == null && !weekly) {
        final at = (c.h % 12) * 60 + c.m;
        final first = [on(today, at), on(today, at + 720), on(today, at, 1)].firstWhere((s) => s.isAfter(now));
        final night = first.hour >= 22 || first.hour < 5;
        if (first.difference(now).inMinutes <= 150 &&
            !(night && _dayThing(title)) &&
            !((night || first.hour >= 17) && _dayOnlyRe.hasMatch(title.toLowerCase().trim()))) {
          min = at;
          either = true;
        }
      }
    }

    final m = mask;
    final DateTime start;
    // Whether what was said puts it ahead of now (see [SpokenPlan.ahead]).
    var ahead = false;
    if (relMin case final r?) {
      start = soon(r);
      ahead = true;
    } else if (m != null) {
      final at = min ?? 9 * 60;
      final from = day ?? today;
      start = [for (var i = 0; i < 8; i++) on(from, at, i)]
          .firstWhere((s) => DayMask.has(m, s.weekday) && s.isAfter(now), orElse: () => on(from, at));
    } else if (day != null) {
      var at = min ?? 9 * 60;
      if (either && day == today && !on(today, at).isAfter(now)) at += 720;
      final s = on(day, at, later);
      // "Tonight" with no time, said after midnight, is the night that is on.
      final tonight = early && part == _Part.night && addDays == 0 && c == null;
      start = tonight || (day == today && c == null && !s.isAfter(now)) ? placeholder() : s;
      // "Tomorrow" said is ahead, even in the small hours when it is today.
      ahead = s.isAfter(now) && (day != today || min != null || dayWord);
    } else if (min case final at?) {
      if (either) {
        start = [on(today, at), on(today, at + 720)].firstWhere((s) => s.isAfter(now), orElse: () => on(today, at, 1));
        ahead = dayOf(start) == today;
      } else if (c == null && part == null) {
        // Only the title says when ("call Asha about the party"): with no
        // time said, it stays today.
        final s = on(today, at);
        start = s.isAfter(now) ? s : placeholder();
        ahead = s.isAfter(now);
      } else {
        final s = on(today, at, later);
        start = s.isAfter(now) ? s : on(today, at, later + 1);
        ahead = s.isAfter(now);
      }
    } else {
      start = placeholder();
    }

    // The other days said with the first, once each, at the same time: each
    // the first of its weekday after the first day, so "next Monday and
    // Tuesday" are in one week. A weekday said beside "tomorrow" is one of
    // them: "tomorrow, Saturday and Sunday", "tomorrow and Saturday".
    final alsoOn = <DateTime>[];
    if (day != null && m == null && relMin == null && (alsoDays.isNotEmpty || (addDays != null && weekday != null))) {
      final shift = dayOf(start).difference(day).inHours ~/ 24;
      final first = day.weekday;
      for (final w in {if (addDays != null && weekday != null) weekday!, ...alsoDays}) {
        if (w == first) continue;
        alsoOn.add(DateTime(day.year, day.month, day.day + (w - first + 7) % 7 + shift, start.hour, start.minute));
      }
    }

    final repeatMask = m ?? (weekly ? DayMask.bit(start.weekday) : null);
    return SpokenPlan(
      title: title,
      start: start,
      minutes: _length(start.hour * 60 + start.minute, end) ?? length,
      repeat: repeatMask == null ? const PlanRepeat.once() : PlanRepeat.days(repeatMask),
      alertBefore: alert,
      timeSaid: timeSaid,
      daySaid: day != null,
      asked: asked,
      ahead: ahead || repeatMask != null,
      alsoOn: alsoOn,
    );
  }
}
