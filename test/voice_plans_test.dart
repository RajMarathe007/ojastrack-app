import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/voice_intents.dart';

/// When everything here is said: Monday 21 December 2026, 10:00.
final _now = DateTime(2026, 12, 21, 10);

/// The chips for [text], said at [at] (10:00 unless given).
List<String> _said(String text, [DateTime? at]) =>
    [for (final i in parseUtterance(text, context: VoiceContext(now: at ?? _now))) i.summary];

/// The one plan in [text].
ScheduleIntent _plan(String text) => parseUtterance(text, context: VoiceContext(now: _now)).single as ScheduleIntent;

/// Call mom tonight at 7, as said at 10:00.
final _call = ScheduleIntent(title: 'Call mom', start: DateTime(2026, 12, 21, 19), saidAt: _now);

void main() {
  group('plans said', () {
    const cases = {
      'schedule a call with Asha at 5 pm': ['Call with Asha · today 5:00 PM'],
      'remind me to call mom at 7': ['Call mom · today 7:00 PM'],
      'Remind me to call mom at 7 pm': ['Call mom · today 7:00 PM'],
      'meeting tomorrow at 10 for 30 minutes': ['Meeting · tomorrow 10:00 AM'],
      'gym at 6 pm every weekday': ['Gym · weekdays 6:00 PM'],
      'gym every day at 6 am': ['Gym · every day 6:00 AM'],
      'yoga class every Monday and Thursday at 7 am': ['Yoga class · Mon, Thu 7:00 AM'],
      'remind me to take medicine at 9 pm': ['Take medicine · today 9:00 PM'],
      'dentist appointment on Friday at 4': ['Dentist appointment · Fri 25 Dec 4:00 PM'],
      // A day but no time: only the day, until a time is picked.
      'call Meera on Sunday': ['Call Meera · Sun 27 Dec'],
      'call mom tomorrow': ['Call mom · tomorrow'],
      'remind me to pay the electricity bill tomorrow': ['Pay the electricity bill · tomorrow'],
      "don't forget to pay the rent on the 1st": ['Pay the rent · Fri 1 Jan'],
      'meet Nisha for coffee at 5': ['Meet Nisha for coffee · today 5:00 PM'],
      'call Kabir in 2 hours': ['Call Kabir · today 12:00 PM'],
      'remind me in 10 minutes': ['Reminder · today 10:10 AM'],
      // A bare hour for an alarm is the next time it comes: 6 in the morning
      // has passed at 10.
      'set an alarm for 6': ['Alarm · today 6:00 PM'],
      'set a reminder for 7': ['Reminder · today 7:00 PM'],
      // Nothing said about when: today, with the time still to pick.
      'remind me to call mom': ['Call mom · today'],
      'remind me to call Piya at 6': ['Call Piya · today 6:00 PM'],
      // A year or more away, the year is said too.
      'remind me to renew the passport on 1 march 2028': ['Renew the passport · Wed 1 Mar 2028'],
    };
    for (final MapEntry(key: said, value: want) in cases.entries) {
      test(said, () => expect(_said(said), want));
    }
  });

  group('plans and logs in one go, in the order said', () {
    const cases = {
      'drank 2 glasses of water and remind me to call Asha at 6': ['+500 ml water', 'Call Asha · today 6:00 PM'],
      'remind me to call Asha at 6 and drank 2 glasses of water': ['Call Asha · today 6:00 PM', '+500 ml water'],
      'had 2 eggs and a roti, then remind me to call Vikram tomorrow at 9': [
        '2 eggs, 1 roti · 16 g protein',
        'Call Vikram · tomorrow 9:00 AM',
      ],
      'remind me to call mom at 7 and gym done today': ['Call mom · today 7:00 PM', 'Gym done · added to today'],
      'drank 2 glasses of water, remind me to call mom at 7 and gym at 6 pm every weekday': [
        '+500 ml water',
        'Call mom · today 7:00 PM',
        'Gym · weekdays 6:00 PM',
      ],
      'gym at 6 pm every weekday and yoga on Sunday at 8': ['Gym · weekdays 6:00 PM', 'Yoga · Sun 27 Dec 8:00 AM'],
    };
    for (final MapEntry(key: said, value: want) in cases.entries) {
      test(said, () => expect(_said(said), want));
    }

    test('said late in the evening, times still to come are tomorrow', () {
      final late = DateTime(2026, 12, 21, 21, 30);
      expect(_said('wake me up at 6', late), ['Wake me up · tomorrow 6:00 AM']);
      expect(_said('remind me to call mom at 7', late), ['Call mom · tomorrow 7:00 AM']);
      expect(_said('drank water and remind me to call Asha at 6', late),
          ['+250 ml water', 'Call Asha · tomorrow 6:00 PM']);
    });
  });

  group('logs, questions and talk are read as before', () {
    // Times in logs, things done today, the past tense, questions, a cancel,
    // misheard words and Hindi: knowing the time changes none of them.
    const said = [
      'drank water at 7',
      'water at 7',
      'drank a glass of water at 7:30',
      'drank 1.5 litres by 11 am',
      'drank 2 litres of water today',
      'ate lunch at 2 pm',
      'I had lunch at 2',
      'lunch at 2',
      'had 2 rotis at 1:30',
      'at 7 am had 2 eggs',
      'had dinner at 9 tonight',
      'studied dsa from 7 to 8',
      'studied for 2 hours this evening',
      'walked 5 km this evening',
      'did yoga today',
      'gym today',
      'lunch today',
      'I read 20 pages today',
      'read 20 pages today',
      'gym done today',
      'I meditated for 15 minutes',
      'weight 72.4 this morning',
      'weighed 72.4 kg this morning',
      'woke up at 6',
      'I scheduled a meeting tomorrow at 10',
      'how much water did I drink today',
      "what's on my plan tomorrow",
      'cancel my meeting tomorrow',
      'i need to drink more water',
      'buy milk and eggs',
      'the weather is nice',
      'Prank two glassess of water',
      'For lunch I had rice and dal',
      'maine 2 ande khaye',
    ];
    for (final s in said) {
      test(s, () {
        final timed = parseUtterance(s, context: VoiceContext(now: _now));
        expect(timed.whereType<ScheduleIntent>(), isEmpty);
        expect([for (final i in timed) i.summary], [for (final i in parseUtterance(s)) i.summary]);
      });
    }

    test('a time already gone today is not a plan, unless asked for', () {
      expect(parseUtterance('call mom at 9 am today', context: VoiceContext(now: _now)).whereType<ScheduleIntent>(),
          isEmpty);
      // Asked for, it is kept; the sheet says the time has passed.
      expect(_said('remind me to call mom at 9 am today'), ['Call mom · today 9:00 AM']);
    });

    test('a plan said in Hindi logs nothing that was not said', () {
      final got = parseUtterance('maine 2 glass paani piya aur mujhe 6 baje Asha ko call karna hai',
          context: VoiceContext(now: _now));
      expect([for (final i in got) if (i is! UnknownIntent) i.summary], ['+500 ml water']);
    });

    test('a call is never calf raises', () {
      final late = VoiceContext(now: DateTime(2026, 12, 21, 21, 30));
      expect(parseUtterance('tonight at 9 call Vikram', context: late).whereType<WorkoutIntent>(), isEmpty);
      expect(parseUtterance('call Kabir in 2 hours').whereType<WorkoutIntent>(), isEmpty);
    });

    test('a reminder every few hours, which the plan can’t repeat, is not made and logs nothing', () {
      final got = parseUtterance('remind me to drink water every 2 hours', context: VoiceContext(now: _now));
      expect(got.single, isA<UnknownIntent>());
    });

    test('without the time, nothing is read as a plan', () {
      expect(parseUtterance('remind me to call mom at 7').single, isA<UnknownIntent>());
      expect(parseUtterance('remind me to call mom at 7', context: VoiceContext.empty.withNow(null)).single,
          isA<UnknownIntent>());
    });
  });

  group('what a plan carries', () {
    test('its title, start, length, repeat, alert, and whether a time was said', () {
      final meeting = _plan('meeting tomorrow at 10 for 30 minutes');
      expect((meeting.title, meeting.start, meeting.minutes, meeting.repeat, meeting.alertBefore, meeting.timeSaid),
          ('Meeting', DateTime(2026, 12, 22, 10), 30, const PlanRepeat.once(), 0, true));
      expect((meeting.startMin, meeting.onceDay, meeting.saidAt), (10 * 60, '2026-12-22', _now));

      final gym = _plan('gym at 6 pm every weekday');
      expect((gym.start, gym.minutes, gym.repeat.kind, gym.repeat.mask),
          (DateTime(2026, 12, 21, 18), null, RepeatKind.days, DayMask.weekdays));

      final team = _plan('team meeting at 3 tomorrow, remind me 10 minutes before');
      expect((team.title, team.start, team.alertBefore), ('Team meeting', DateTime(2026, 12, 22, 15), 10));

      final bill = _plan('remind me to pay the bill');
      expect((bill.title, bill.timeSaid), ('Pay the bill', false));
    });

    test('the summary says when, seen from when it was said', () {
      expect(_call.summary, 'Call mom · today 7:00 PM');
      expect(_call.onDay(DateTime(2026, 12, 22)).summary, 'Call mom · tomorrow 7:00 PM');
      expect(_call.onDay(DateTime(2026, 12, 25)).summary, 'Call mom · Fri 25 Dec 7:00 PM');
      expect(_call.repeating(const PlanRepeat.everyDay(), _now).summary, 'Call mom · every day 7:00 PM');
      expect(_call.repeating(const PlanRepeat.weekdays(), _now).summary, 'Call mom · weekdays 7:00 PM');
      expect(_call.repeating(const PlanRepeat.weekends(), _now).summary, 'Call mom · weekends 7:00 PM');
      final sundays = PlanRepeat.days(DayMask.bit(DateTime.sunday));
      expect(_call.repeating(sundays, _now).summary, 'Call mom · Sundays 7:00 PM');
    });

    test('said without a time, it shows only its day, until a time is picked', () {
      final bill = _plan('remind me to pay the electricity bill tomorrow');
      expect((bill.timeSaid, bill.summary), (false, 'Pay the electricity bill · tomorrow'));
      expect(bill.passedAt(DateTime(2026, 12, 23)), isFalse, reason: 'with no time it can\'t be missed');
      expect(bill.repeating(const PlanRepeat.weekdays(), _now).summary, 'Pay the electricity bill · weekdays');
      final timed = bill.atMinute(18 * 60, _now);
      expect((timed.timeSaid, timed.summary), (true, 'Pay the electricity bill · tomorrow 6:00 PM'));
      expect(bill.copyWith(timeSaid: true).timeSaid, isTrue);
    });

    test('said late in the evening without a time, it stays on its day until one is picked', () {
      final late = DateTime(2026, 12, 21, 23, 40);
      ScheduleIntent at(String text) => parseUtterance(text, context: VoiceContext(now: late)).single as ScheduleIntent;
      for (final said in ['remind me to call mom', 'remind me to call mom today', 'call the plumber']) {
        final p = at(said);
        expect((p.timeSaid, p.when), (false, 'today'), reason: said);
        expect(p.atMinute(23 * 60 + 50, late).start, DateTime(2026, 12, 21, 23, 50), reason: '$said, at 11:50 PM');
        expect(p.atMinute(7 * 60, late).start, DateTime(2026, 12, 22, 7), reason: '$said, at 7 AM: tomorrow');
      }
      final tomorrow = at('remind me to call mom tomorrow');
      expect(tomorrow.when, 'tomorrow');
      expect(tomorrow.atMinute(23 * 60 + 50, late).start, DateTime(2026, 12, 22, 23, 50));
    });

    test('a new time keeps the day, and one already gone today means tomorrow', () {
      expect(_call.atMinute(20 * 60 + 30, _now).start, DateTime(2026, 12, 21, 20, 30));
      expect(_call.atMinute(9 * 60, _now).start, DateTime(2026, 12, 22, 9));
      expect(_call.onDay(DateTime(2026, 12, 25)).atMinute(9 * 60, _now).start, DateTime(2026, 12, 25, 9));
      final weekdays = _call.repeating(const PlanRepeat.weekdays(), _now);
      expect(weekdays.atMinute(8 * 60, _now).start, DateTime(2026, 12, 22, 8), reason: 'the next weekday at 8');
    });

    test('a repeat starts the first time it comes; made once again, it stays on that day', () {
      final weekends = _call.repeating(const PlanRepeat.weekends(), _now);
      expect(weekends.start, DateTime(2026, 12, 26, 19));
      final once = weekends.repeating(const PlanRepeat.once(), _now);
      expect((once.start, once.repeat.isOnce), (DateTime(2026, 12, 26, 19), true));
    });

    test('only a one-off whose time has gone has passed', () {
      final morning = _call.atMinute(9 * 60, _now).onDay(DateTime(2026, 12, 21));
      expect(morning.passedAt(_now), isTrue);
      expect(_call.passedAt(_now), isFalse);
      expect(morning.repeating(const PlanRepeat.everyDay(), _now).passedAt(_now), isFalse);
    });

    test('copyWith changes only what it is given', () {
      final p = _call.copyWith(title: 'Call Asha', minutes: 20, alertBefore: -1);
      expect((p.title, p.start, p.minutes, p.alertBefore, p.saidAt, p.timeSaid),
          ('Call Asha', _call.start, 20, -1, _now, true));
    });

    test('the time joins the names from your day', () {
      const names = VoiceContext(activities: ['Gym'], tracks: ['DSA'], usualWaterMl: 300);
      final timed = names.withNow(_now);
      expect([...timed.activities, ...timed.tracks], ['Gym', 'DSA']);
      expect((timed.usualWaterMl, timed.now), (300, _now));
    });
  });

  group('what testers said', () {
    // Monday 8 March 2027, and Friday 25 December 2026.
    DateTime mar(int day, int hour, [int minute = 0, int second = 0]) => DateTime(2027, 3, day, hour, minute, second);
    DateTime dec(int day, int hour, [int minute = 0]) => DateTime(2026, 12, day, hour, minute);
    List<Type> kinds(String text, DateTime at) =>
        [for (final i in parseUtterance(text, context: VoiceContext(now: at))) i.runtimeType];
    Iterable<ScheduleIntent> plans(String text, DateTime at) =>
        parseUtterance(text, context: VoiceContext(now: at)).whereType<ScheduleIntent>();

    test('a count after the day or the part of the day is a log, not the hour', () {
      expect(kinds('today 10 pushups', mar(8, 21)), [WorkoutIntent]);
      expect(kinds('today 1 banana', mar(8, 10)), [MealIntent]);
      expect(kinds('today 2 parathas', mar(8, 8)), [MealIntent]);
      expect(kinds('every day 10 pushups', mar(8, 8)), [WorkoutIntent]);
      expect(kinds('tonight 2 dosas', dec(25, 21)), [MealIntent]);
      expect(kinds('tonight 2 parathas and dal', dec(25, 21)), [MealIntent]);
      expect(kinds('tonight 2 samosas with chai', dec(25, 18)), [MealIntent]);
      expect(kinds('morning 30 minutes walk', mar(8, 7, 30)), [WorkoutIntent]);
      expect(kinds('evening 45 minutes run', mar(8, 18, 30)), [WorkoutIntent]);
      expect(plans('night 8 hours sleep', mar(8, 8)), isEmpty);
    });

    // Two numbers before what is eaten are a count.
    test('a count joined by "to" makes no plan of hours', () {
      for (final text in ['eat 4 to 5 almonds daily', 'eat 2 to 3 dates daily']) {
        expect(plans(text, dec(25, 20, 30)), isEmpty, reason: text);
      }
    });

    test('"kal" or "parso" with a verb in the past makes no plan', () {
      for (final text in [
        'parso cricket khela',
        'kal cricket khela',
        'kal movie dekhi',
        'kal raat late soya',
        'kal 1 hour badminton khela',
        'parso 2 ghante padhai ki',
        'kal raat 11 baje soya',
        'kal gym la gelo',
        'kal 2 poli khalli',
        'kal pohayla gelo',
      ]) {
        expect(plans(text, dec(25, 20, 30)), isEmpty, reason: text);
      }
      // Said after midnight, "kal" is the coming day, still to come.
      expect(kinds('kal 30 minute walk', mar(8, 1, 30)), [ScheduleIntent]);
    });

    test('a cancel, a "don\'t", a question or something past makes no plan', () {
      for (final text in [
        'cancel the alarm for 6',
        'delete my reminder for 5 pm',
        'snooze the alarm for 10 minutes',
        "don't remind me to call Asha tomorrow",
        'no need to set an alarm for tomorrow',
        'is there a reminder for 5',
        'when is my alarm',
        'woke up before the alarm at 6',
        'thanks for the reminder',
        'dinner with Asha was at 8',
        'the movie got over at 11',
        'the plumber came at 11',
      ]) {
        expect(plans(text, DateTime(2027, 1, 13, 10)), isEmpty, reason: text);
      }
    });

    test('a day said before a second plan belongs to it', () {
      expect(_said('dentist on Friday and Saturday party at 8', mar(8, 10)),
          ['Dentist · Fri 12 Mar', 'Party · Sat 13 Mar 8:00 PM']);
      expect(_said('Monday meeting at 10 and Tuesday gym at 6', mar(8, 10)),
          ['Meeting · Mon 15 Mar 10:00 AM', 'Gym · tomorrow 6:00 PM']);
    });

    // A second bare hour is not lost in the title.
    test('a second bare hour shows as not understood', () {
      expect(kinds('remind me to drink water at 10 and at 4', DateTime(2027, 1, 13, 10)), [ScheduleIntent, UnknownIntent]);
      expect(_said('remind me to drink water at 10 and at 4', DateTime(2027, 1, 13, 10)).first,
          'Drink water · today 10:00 PM');
    });

    test('a plan with no clock time stays today, even late', () {
      expect(_said('call Asha about the party', mar(8, 21)), ['Call Asha about the party · today']);
      expect(_said('go to the market this evening', DateTime(2027, 1, 13, 23, 40)), ['Go to the market · today 11:59 PM']);
      expect(_said('pay the electricity bill', mar(8, 23, 59, 30)), ['Pay the electricity bill · today']);
      expect(_said('call the electrician', DateTime(2027, 1, 13, 23, 59)), ['Call the electrician · today']);
    });

    // Days said together without "every" are a plan on each, once; nothing
    // repeats.
    test('days said without "every" are a plan on each, once', () {
      final wed = DateTime(2027, 1, 13, 10);
      expect(_said('visit Asha this Saturday and Sunday', wed), ['Visit Asha · Sat 16 Jan', 'Visit Asha · Sun 17 Jan']);
      expect(_said("Meera's wedding on Saturday and Sunday", wed),
          ["Meera's wedding · Sat 16 Jan", "Meera's wedding · Sun 17 Jan"]);
      expect(_said('on Saturday and Sunday yoga at 7', wed), ['Yoga · Sat 16 Jan 7:00 AM', 'Yoga · Sun 17 Jan 7:00 AM']);
      expect(_said('Goa trip from Friday to Sunday', wed), ['Goa trip · Fri 15 Jan']);
      expect(_said('sit in the sun on Saturday', wed), ['Sit in the sun · Sat 16 Jan']);
      expect(kinds('move the meeting from Monday to Tuesday', wed), [UnknownIntent]);
      for (final text in ['exams next Monday and Tuesday', 'Kabir is in Pune on Saturday and Sunday', 'gym on sat and sun']) {
        expect(plans(text, wed).every((p) => p.repeat.isOnce), isTrue, reason: text);
      }
    });

    test('an hour after a day before a task is its time, and never gone', () {
      final wed = DateTime(2027, 1, 13, 10);
      expect(_said('kal subah 6 walk', wed), ['Walk · tomorrow 6:00 AM']);
      expect(_said('tomorrow 7 dinner with Asha', wed), ['Dinner with Asha · tomorrow 7:00 PM']);
      expect(_said('tonight at 1 call Asha', DateTime(2027, 1, 13, 1, 30)), ['Call Asha · tomorrow 1:00 AM']);
      expect(kinds('today 10 pushups', mar(8, 21)), [WorkoutIntent]);
      expect(kinds('tonight 2 dosas', dec(25, 21)), [MealIntent]);
    });

    test('a task with words of the past in it is still a plan', () {
      final wed = DateTime(2027, 1, 13, 10);
      expect(_said('call back the missed call from Kabir at 6', wed),
          ['Call back the missed call from Kabir · today 6:00 PM']);
      expect(_said('take the missed dose at 8', wed), ['Take the missed dose · today 8:00 PM']);
      expect(_said('I need to call back the missed call at 6', wed), ['Call back the missed call · today 6:00 PM']);
      expect(_said('check what is left in the fridge tomorrow', wed), ['Check what is left in the fridge · tomorrow']);
      // News of something done still makes no plan.
      for (final text in [
        'the meeting was at 3',
        'call with Asha was at 5',
        'walk ended at 7',
        'class ended at 4',
        'my flight landed at 6',
        "the alarm didn't ring at 6",
        'call kiya tha kal',
        'call with Asha started at 5',
        'walk with Nisha ended at 7',
        'call back Kabir he called at 6',
        'finish the homework I started at 7',
        'kal subah 6 baje walk pe gaya tha',
        'walk karke aaya subah 6 baje',
        'call Asha ko kiya 5 baje',
      ]) {
        expect(kinds(text, wed), [UnknownIntent], reason: text);
      }
    });

    test('soya chunks, "utha do" and "lene hai" are plans', () {
      final wed = DateTime(2027, 1, 13, 10);
      expect(_said('buy soya chunks tomorrow at 6', wed), ['Buy soya chunks · tomorrow 6:00 PM']);
      expect(_said('order soya milk tomorrow', wed), ['Order soya milk · tomorrow']);
      expect(_said('kal subah 6 baje utha do', wed), ['Wake up · tomorrow 6:00 AM']);
      expect(_said('mujhe kal 5 baje utha do', wed), ['Wake up · tomorrow 5:00 AM']);
      expect(_said('kal doodh lene hai', wed), ['Doodh lene · tomorrow']);
      expect(_said('order a raspberry pi', wed), ['Order a raspberry pi · today']);
      // Slept or done, said in Hindi, is still not a plan.
      expect(kinds('kal raat 11 baje soya', wed), [UnknownIntent]);
      expect(kinds('kal gym kiya', wed), [UnknownIntent]);
    });

    test('getting up to speed is not waking up', () {
      final wed = DateTime(2027, 1, 13, 10);
      expect(_said('get up to speed on the project tomorrow at 3', wed),
          ['Get up to speed on the project · tomorrow 3:00 PM']);
      expect(_said('I have to get up at 5 tomorrow', wed), ['Get up · tomorrow 5:00 AM']);
    });

    test('days said together, a range of days and a count', () {
      final wed = DateTime(2027, 1, 13, 10);
      final mon = DateTime(2027, 1, 18, 10);
      expect(_said('yoga next Monday and Tuesday at 7 am', mon), ['Yoga · Mon 25 Jan 7:00 AM', 'Yoga · Tue 26 Jan 7:00 AM']);
      expect(_said('gym tomorrow, Saturday and Sunday at 6 am', wed),
          ['Gym · tomorrow 6:00 AM', 'Gym · Sat 16 Jan 6:00 AM', 'Gym · Sun 17 Jan 6:00 AM']);
      expect(_said('Saturday aur Sunday ko walk', wed), ['Walk · Sat 16 Jan', 'Walk · Sun 17 Jan']);
      expect(_said('gym on Saturday and Sun at 8 am', wed), ['Gym · Sat 16 Jan 8:00 AM', 'Gym · Sun 17 Jan 8:00 AM']);
      expect(_said('sit in the sun on Saturday', wed), ['Sit in the sun · Sat 16 Jan']);
      expect(_said('gym from Monday to Friday at 6 am', wed), ['Gym · weekdays 6:00 AM']);
      expect(_said('gym every day from Monday to Friday at 6 am', wed), ['Gym · weekdays 6:00 AM']);
      expect(_said('Goa trip from Friday to Sunday', wed), ['Goa trip · Fri 15 Jan']);
      expect(kinds('I want to move the dentist from Thursday to Friday', wed), [UnknownIntent]);
      expect(_said('tomorrow 2 breakfast meetings', wed), ['2 breakfast meetings · tomorrow']);
      for (final said in ['today 3 study sessions', 'today 4 15 minute walks']) {
        expect(kinds(said, wed), isNot(contains(ScheduleIntent)), reason: said);
      }
    });

    test('an alarm asked for in other words, and a meal being had', () {
      final wed = DateTime(2027, 1, 13, 10);
      final night = DateTime(2027, 1, 13, 22, 30);
      expect(_said('I want to set an alarm at 6', wed), ['Alarm · today 6:00 PM']);
      expect(_said('I need an alarm at 5 for my flight', night), ['My flight · tomorrow 5:00 AM']);
      expect(_said('mujhe 6 baje utha do', night), ['Wake up · tomorrow 6:00 AM']);
      expect(_said('mala 6 vajta uthav', night), ['Wake up · tomorrow 6:00 AM']);
      expect(_said('having lunch with Meera tomorrow at 1', wed), ['Lunch with Meera · tomorrow 1:00 PM']);
      expect(_said('having dinner with Asha at 8', wed), ['Dinner with Asha · today 8:00 PM']);
      expect(_said('remind me I am having lunch with Meera at 1', wed), ['Lunch with Meera · today 1:00 PM']);
      expect(_said('having dinner with Asha at 8', DateTime(2027, 1, 13, 21, 30)), ['Dinner done · added to today']);
      for (final said in ['kal subah 6 baje utha do ghante padhai ki', 'walk karun aalo 6 vajta']) {
        expect(kinds(said, wed), [UnknownIntent], reason: said);
      }
    });

    test('a reminder at an hour keeps what it is for; a meal had at a time is a plan', () {
      final wed8 = DateTime(2027, 1, 13, 8), wed14 = DateTime(2027, 1, 13, 14);
      expect(_said('set a reminder at 2 for lunch with Meera', wed14), ['Lunch with Meera · tomorrow 2:00 PM']);
      expect(_said('set a reminder at 5 tomorrow to call Asha', wed8), ['Call Asha · tomorrow 5:00 PM']);
      expect(_said('having dinner at 8', wed14), ['Dinner · today 8:00 PM']);
      expect(_said("I'm having lunch at 1", wed8), ['Lunch · today 1:00 PM']);
      expect(_said('we are having dinner at 9', wed14), ['Dinner · today 9:00 PM']);
      expect(_said('having breakfast with Asha at 8', DateTime(2027, 1, 13, 20)), ['Breakfast with Asha · tomorrow 8:00 AM']);
      expect(_said('take the dal to Asha at 7', DateTime(2027, 1, 13, 22, 30)), ['Take the dal to Asha · tomorrow 7:00 AM']);
      // A meal is not in the small hours, even asked for late at night.
      final night = DateTime(2027, 1, 13, 22, 30);
      expect(_said('remind me I am having lunch with Meera at 1', night), ['Lunch with Meera · tomorrow 1:00 PM']);
      expect(_said('remind me to call Asha at 1', night), ['Call Asha · tomorrow 1:00 AM']);
      // Nor is something done in the day, or a meal said in Hindi, unless the
      // meal is only what it is for.
      expect(_said('remind me at 12 to soak the rajma for lunch', DateTime(2027, 1, 13, 23, 15)),
          ['Soak the rajma for lunch · tomorrow 12:00 AM']);
      expect(_said('set a reminder for 1 for lunch with Meera', wed14), ['Lunch with Meera · tomorrow 1:00 PM']);
      expect(_said('set a reminder for 2 for the dentist', DateTime(2027, 1, 13, 15)), ['Dentist · tomorrow 2:00 PM']);
      expect(_said('remind me about the dentist at 12', night), ['Dentist · tomorrow 12:00 PM']);
      expect(_said('remind me Nani ko khana dena hai 1 baje', night), ['Nani ko khana dena hai · tomorrow 1:00 PM']);
    });

    test('an hour coming soon is that one, unless it is only in the day', () {
      DateTime at(int hour, [int minute = 0]) => DateTime(2027, 1, 13, hour, minute);
      // In the evening: tuition, the doctor and studying are that evening.
      expect(_said('remind me to pick up Kabir from tuition at 7', at(18)), ['Pick up Kabir from tuition · today 7:00 PM']);
      expect(_said('remind me to take Nani to the doctor at 7', at(18)), ['Take Nani to the doctor · today 7:00 PM']);
      expect(_said('remind me to study for the exam at 10', at(21)), ['Study for the exam · today 10:00 PM']);
      expect(_said('remind me at 10 for the exam revision', at(21)), ['Exam revision · today 10:00 PM']);
      // The bank, going to the office and an exam are the next morning.
      expect(_said('remind me to go to the bank at 9', at(20)), ['Go to the bank · tomorrow 9:00 AM']);
      expect(_said('remind me to leave for office at 9', at(19)), ['Leave for office · tomorrow 9:00 AM']);
      expect(_said("remind me about Kabir's maths exam at 9", at(20)), ["Kabir's maths exam · tomorrow 9:00 AM"]);
      // Late at night, a meal or something done in the day is not in the small
      // hours, and an alarm for 6 for school is a wake-up.
      expect(_said('set an alarm for 11 for the meeting', at(22, 30)), ['Meeting · tomorrow 11:00 AM']);
      expect(_said('remind me about the dentist at 10', at(21)), ['Dentist · tomorrow 10:00 AM']);
      expect(_said('set a reminder at 1 to have lunch', at(22, 30)), ['Have lunch · tomorrow 1:00 PM']);
      expect(_said('remind me at 12 to iron the uniform for school', at(22, 30)),
          ['Iron the uniform for school · tomorrow 12:00 AM']);
      expect(_said('set an alarm for 6 for school', at(22, 30)), ['School · tomorrow 6:00 AM']);
      expect(_said('set an alarm for 6 for school every weekday', at(8)), ['School · weekdays 6:00 AM']);
      // Early in the morning, the tiffin at 6 is in half an hour.
      expect(_said('remind me to pack the tiffin at 6', at(5, 30)), ['Pack the tiffin · today 6:00 AM']);
      // Asked in Hindi, and going to bed.
      expect(kinds('12 baje yaad dila dena rajma bhigona hai', at(22, 30)), [ScheduleIntent]);
      expect(_said('every Monday to Friday be in bed by 11', at(8)), ['Be in bed · weekdays 11:00 PM']);
      expect(_said('get into bed at 10:30', at(8)), ['Get into bed · today 10:30 PM']);
    });

    test('a chore asked for over days is a plan; moving a plan is not', () {
      final wed8 = DateTime(2027, 1, 13, 8);
      expect(_said('remind me to move the car Monday to Friday at 8', wed8), ['Move the car · weekdays 8:00 AM']);
      expect(_said('remind me to shift the plants to the balcony from Monday to Friday at 7', wed8),
          ['Shift the plants to the balcony · weekdays 7:00 AM']);
      expect(_said('yoga to move my body Monday to Friday at 7', wed8), ['Yoga to move my body · weekdays 7:00 AM']);
      expect(_said('Monday te Friday la Kabir chi tuition aahe 5 vajta', wed8), ['Kabir chi tuition aahe · weekdays 5:00 PM']);
      expect(_said('Nani ki dressing Monday se Friday change karni hai 10 baje', wed8), hasLength(5));
      for (final said in [
        'remind me to move the meeting from Monday to Tuesday',
        'remind me to move the dentist from Thursday to Friday',
        'dentist Thursday se Friday change kar do',
        'meeting Monday se Tuesday change kar do',
        'Kabir chi tuition Monday varun Tuesday change kara',
      ]) {
        expect(kinds(said, wed8), [UnknownIntent], reason: said);
      }
    });

    test('time off said in other words is one plan; a routine in a holiday is on each day', () {
      final wed8 = DateTime(2027, 1, 13, 8);
      for (final (said, chip) in [
        ('Kabir is on leave from school from Monday to Wednesday', 'Kabir is on leave from school · Mon 18 Jan'),
        ('taking a break from gym from Monday to Wednesday', 'Taking a break from gym · Mon 18 Jan'),
        ('tuition is off from Monday to Wednesday', 'Tuition is off · Mon 18 Jan'),
        ('Monday se Friday tak Diwali ki chhuttiyan hain', 'Diwali ki chhuttiyan hain · Mon 18 Jan'),
        ('Monday te Wednesday shala band rahil', 'Shala band rahil · Mon 18 Jan'),
        ('Saturday te Sunday la sutti aahe', 'Sutti aahe · Sat 16 Jan'),
        ('Nani yahan hai Friday se Sunday tak', 'Nani yahan hai · Fri 15 Jan'),
        ('Asha is staying with us from Friday to Sunday, she arrives at 7 pm',
            'Asha is staying with us she arrives · Fri 15 Jan 7:00 PM'),
      ]) {
        expect(_said(said, wed8), [chip], reason: said);
      }
      expect(_said('holiday homework from Monday to Friday at 10', wed8), hasLength(5));
      expect(_said('Kabir will have lunch with us from Monday to Friday', wed8), hasLength(5));
      expect(_said('lunch break from Monday to Friday at 1', wed8), hasLength(5));
      for (final (said, chip) in [
        ('lunch break at 1 Monday to Friday', 'Lunch break · weekdays 1:00 PM'),
        ('leave Kabir at school at 8 from Monday to Friday', 'Leave Kabir at school · weekdays 8:00 AM'),
        ('every Monday to Friday the maid is coming at 7', 'Maid is coming · weekdays 7:00 AM'),
        ('shut the main gate at 10 pm Monday to Friday', 'Shut the main gate · weekdays 10:00 PM'),
        ('walk for some time after dinner Monday to Friday', 'Walk for some time after dinner · weekdays'),
        ('har hafte Monday se Friday tak 7 baje dawai leni hai', 'Dawai leni hai · weekdays 7:00 AM'),
      ]) {
        expect(_said(said, wed8), [chip], reason: said);
      }
    });

    test('time off, a stay or a task any day of a range is one plan; a visit at a time is on each day', () {
      final wed8 = DateTime(2027, 1, 13, 8);
      for (final (said, chip) in [
        ('leave from Monday to Wednesday', 'Leave · Mon 18 Jan'),
        ('leave hai Monday se Wednesday tak', 'Leave hai · Mon 18 Jan'),
        ('Kabir is in Pune from Friday to Sunday', 'Kabir is in Pune · Fri 15 Jan'),
        ('out of station from Monday to Wednesday', 'Out of station · Mon 18 Jan'),
        ('Monday se Friday tak chhutti hai', 'Chhutti hai · Mon 18 Jan'),
        ('Nani aa rahi hai Friday se Sunday tak', 'Nani aa rahi hai · Fri 15 Jan'),
        ('Nani is here Monday to Friday', 'Nani is here · Mon 18 Jan'),
        ('Nani is coming Friday to Sunday', 'Nani · Fri 15 Jan'),
        ('Goa trip with college friends from Friday to Sunday', 'Goa trip with college friends · Fri 15 Jan'),
        ("Kabir's school is closed from Monday to Wednesday", "Kabir's school is closed · Mon 18 Jan"),
        ('pay the electricity bill any day from Monday to Friday', 'Pay the electricity bill · Mon 18 Jan'),
        ('remind me to pay the school fees any day from Monday to Friday', 'Pay the school fees · Mon 18 Jan'),
      ]) {
        expect(_said(said, wed8), [chip], reason: said);
      }
      expect(_said("Nani's physio is coming at 10 from Monday to Friday", wed8), hasLength(5));
      expect(_said('there is a workshop from Monday to Wednesday at 10 am', wed8), hasLength(3));
      expect(_said('mock tests from coming Monday to Friday at 10 am', wed8), hasLength(5));
      expect(_said('Nani ki dressing change karni hai Monday se Friday tak 10 baje', wed8), hasLength(5));
      expect(_said('remind me to leave for school at 7 from Monday to Friday', wed8), ['Leave for school · weekdays 7:00 AM']);
    });

    test('ranges: a routine repeats, an event is once, a move is no plan', () {
      final wed = DateTime(2027, 1, 13, 10), wed8 = DateTime(2027, 1, 13, 8);
      // What lasts from the first day to the last is one plan, on the first.
      expect(_said('shaadi from Friday to Sunday', wed), ['Shaadi · Fri 15 Jan']);
      expect(_said('Nani is here from Friday to Sunday', wed), ['Nani is here · Fri 15 Jan']);
      expect(_said('on leave from Monday to Wednesday', wed), ['Leave · Mon 18 Jan']);
      // Anything else said once for days in a row is on each of them.
      expect(_said('workshop from Monday to Wednesday at 10 am', wed8), [
        for (final d in ['Mon 18', 'Tue 19', 'Wed 20']) 'Workshop · $d Jan 10:00 AM',
      ]);
      expect(_said('mock tests from Monday to Friday at 10 am', wed8), hasLength(5));
      expect(_said('revise for the test from Monday to Friday at 5 pm', wed8).last, 'Revise for the test · Fri 22 Jan 5:00 PM');
      expect(_said('night shift from Monday to Friday at 10 pm', wed8), ['Night shift · weekdays 10:00 PM']);
      expect(_said('leave for school at 7 from Monday to Friday', wed8), ['Leave for school · weekdays 7:00 AM']);
      expect(_said('Monday se Friday tak gym 6 baje', wed8), ['Gym · weekdays 6:00 PM']);
      // A routine said for one week, or with an event, is on each day of it.
      expect(_said('gym from Monday to Friday next week at 6 am', wed), [
        for (final d in ['Mon 18', 'Tue 19', 'Wed 20', 'Thu 21', 'Fri 22']) 'Gym · $d Jan 6:00 AM',
      ]);
      expect(_said('study for my exams from Monday to Friday at 6 am', wed8), hasLength(5));
      for (final said in [
        'the yoga class has been moved from Tuesday to Thursday',
        'dentist appointment shifted from Thursday to Friday',
        'move the dentist Thursday to Friday',
        'dentist ko Thursday se Friday pe shift karna hai',
        'meeting Monday se Tuesday pe postpone kar do',
        'dentist ko Thursday se Friday pe shift karwana hai',
        'dentist Thursday se Friday pe kar do',
        'meeting Monday varun Tuesday la shift kara',
        'can we shift the class from Monday to Tuesday',
        'Asha wants to move the party from Friday to Saturday',
      ]) {
        expect(kinds(said, wed8), [UnknownIntent], reason: said);
      }
    });

    test('days with a day word, Hindi joins and "sun" that is not Sunday', () {
      final wed = DateTime(2027, 1, 13, 10), wed8 = DateTime(2027, 1, 13, 8);
      expect(_said('gym tomorrow and Saturday at 6 am', wed8), ['Gym · tomorrow 6:00 AM', 'Gym · Sat 16 Jan 6:00 AM']);
      expect(_said('gym kal aur Saturday ko 6 baje', wed8), ['Gym · tomorrow 6:00 PM', 'Gym · Sat 16 Jan 6:00 PM']);
      expect(_said('call Asha today and Friday at 7 pm', wed8), ['Call Asha · today 7:00 PM', 'Call Asha · Fri 15 Jan 7:00 PM']);
      expect(_said('Saturday ko aur Sunday ko gym jaana hai 6 baje', wed8),
          ['Gym · Sat 16 Jan 6:00 PM', 'Gym · Sun 17 Jan 6:00 PM']);
      expect(_said('Saturday sun salutations at 6 am', wed), ['Sun salutations · Sat 16 Jan 6:00 AM']);
      expect(_said('tomorrow 9 attend classes', wed8), ['Attend classes · tomorrow 9:00 AM']);
      expect(_said('tomorrow 8 read chapters 4 and 5', wed8), ['Read chapters 4 and 5 · tomorrow 8:00 AM']);
    });

    test('waking asked for in Hindi and Marathi, and what is not', () {
      final night = DateTime(2027, 1, 13, 22, 30), wed8 = DateTime(2027, 1, 13, 8);
      expect(_said('mujhe kal 5 baje utha dena gym jana hai', wed8), ['Wake up · tomorrow 5:00 AM']);
      for (final said in [
        'mujhe 5 baje utha dena please',
        'mujhe 6 baje utha do na',
        '6 baje utha dena mujhe',
        'mala 6 vajta uthava',
        'utha do kal subah 6 baje',
      ]) {
        expect(kinds(said, night), [ScheduleIntent], reason: said);
        expect(_said(said, night).single, startsWith('Wake up · tomorrow'), reason: said);
      }
      // "Utha, do glass paani piya": woke, and drank two glasses.
      expect(_said('aaj 6 baje utha do glass paani piya', DateTime(2027, 1, 13, 14)), ['+500 ml water']);
      expect(kinds('kal subah 6 baje utha do roti khayi', wed8), [UnknownIntent]);
    });

    test('a past word after "is" names a thing only after "what" or "that"', () {
      final wed = DateTime(2027, 1, 13, 10), wed14 = DateTime(2027, 1, 13, 14);
      for (final said in ['walk is missed today', 'call is missed at 5']) {
        expect(kinds(said, wed14), [UnknownIntent], reason: said);
      }
      expect(kinds('study is started at 4', wed14), isNot(contains(ScheduleIntent)));
      expect(_said("check what's left in the fridge tomorrow", wed), ["Check what's left in the fridge · tomorrow"]);
      expect(_said('pick up the clothes that are left at the laundry tomorrow', wed),
          ['Pick up the clothes that are left at the laundry · tomorrow']);
    });
  });
}
