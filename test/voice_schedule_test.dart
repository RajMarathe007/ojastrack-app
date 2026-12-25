import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/voice_schedule.dart';

/// Monday 21 December 2026, 10:00.
final monday10 = DateTime(2026, 12, 21, 10);

/// The same Monday late in the evening and early in the morning, for times
/// that roll over.
final monday2230 = DateTime(2026, 12, 21, 22, 30);
final monday6 = DateTime(2026, 12, 21, 6);

/// [hour]:[minute] on [day] December 2026 (or [month] and [year]).
DateTime dec(int day, int hour, [int minute = 0]) => DateTime(2026, 12, day, hour, minute);

SpokenPlan plan(String text, {DateTime? now}) {
  final p = readSpokenPlan(text, now: now ?? monday10);
  expect(p, isNotNull, reason: '"$text" should be read as a plan');
  return p!;
}

const _unset = Object();

void expectPlan(
  String text, {
  String? title,
  DateTime? start,
  Object? minutes = _unset,
  PlanRepeat repeat = const PlanRepeat.once(),
  int alert = 0,
  DateTime? now,
}) {
  final p = plan(text, now: now);
  if (title != null) expect(p.title, title, reason: text);
  if (start != null) expect(p.start, start, reason: text);
  if (minutes != _unset) expect(p.minutes, minutes, reason: text);
  expect(p.repeat, repeat, reason: text);
  expect(p.alertBefore, alert, reason: text);
}

void main() {
  group('cues and titles', () {
    final cases = <(String, String, DateTime)>[
      ('remind me to call mom at 7', 'Call mom', dec(21, 19)),
      ('schedule a call with Asha at 5 pm', 'Call with Asha', dec(21, 17)),
      ('meeting with the team tomorrow at 10 for 30 minutes', 'Meeting with the team', dec(22, 10)),
      ('dentist appointment on Friday at 4', 'Dentist appointment', dec(25, 16)),
      ('pay the electricity bill tomorrow', 'Pay the electricity bill', dec(22, 9)),
      ('remind me at 9 pm to take my medicine', 'Take my medicine', dec(21, 21)),
      ('remind me at 5', 'Reminder', dec(21, 17)),
      ('set a reminder for 5 pm to call Asha', 'Call Asha', dec(21, 17)),
      ('reminder to call Vikram at 6', 'Call Vikram', dec(21, 18)),
      ('I have a dentist appointment at 11', 'Dentist appointment', dec(21, 11)),
      ('there is a party at 8', 'Party', dec(21, 20)),
      ("I'll call Asha at 6", 'Call Asha', dec(21, 18)),
      ('I need to pay the bill tomorrow', 'Pay the bill', dec(22, 9)),
      ('I have to take my medicine at 9 pm', 'Take my medicine', dec(21, 21)),
      ('add a dentist appointment on Friday at 4 to my calendar', 'Dentist appointment', dec(25, 16)),
      ('plan a video call with Meera on Saturday at 5', 'Video call with Meera', dec(26, 17)),
      ('book a table for dinner at 8 tomorrow', 'Book a table for dinner', dec(22, 20)),
      ('dinner with Meera on Saturday at 8', 'Dinner with Meera', dec(26, 20)),
      ("Asha's birthday, remind me tomorrow", "Asha's birthday", dec(22, 9)),
      ('can you remind me to water the plants in the evening', 'Water the plants', dec(21, 19)),
      ("don't forget to call Kabir at 6", 'Call Kabir', dec(21, 18)),
      ('remind me that I need to pay rent on the 3rd', 'Pay rent', DateTime(2027, 1, 3, 9)),
      ('okay so remind me about the dentist on Friday', 'Dentist', dec(25, 9)),
      ('call Nisha at 6', 'Call Nisha', dec(21, 18)),
      ('put gym at 6 tomorrow', 'Gym', dec(22, 18)),
      ('put the bins out at 9 pm', 'Put the bins out', dec(21, 21)),
      ('I have a class at 4', 'Class', dec(21, 16)),
      ('catch up with Kabir at 5', 'Catch up with Kabir', dec(21, 17)),
      ('coffee with Nisha at 4 tomorrow', 'Coffee with Nisha', dec(22, 16)),
      ('haircut on Saturday', 'Haircut', dec(26, 9)),
      ('I should call Asha tomorrow', 'Call Asha', dec(22, 9)),
      ('I must submit the form by Friday', 'Submit the form', dec(25, 9)),
      ('set an alarm for 6 am', 'Alarm', dec(22, 6)),
      ('Pick up Kabir from school at 3:15', 'Pick up Kabir from school', dec(21, 15, 15)),
      ('remind me to call asha at 6 pm sharp', 'Call asha', dec(21, 18)),
      ('Meeting at 3:30 with Asha', 'Meeting with Asha', dec(21, 15, 30)),
    ];
    for (final (text, title, start) in cases) {
      test(text, () => expectPlan(text, title: title, start: start));
    }

    test('a reminder with nothing said about when is in 30 minutes', () {
      final p = plan('remind me');
      expect(p.title, 'Reminder');
      expect(p.start, dec(21, 10, 30));
      expect(p.timeSaid, isFalse);
      expect(p.daySaid, isFalse);
    });

    test('a title keeps the names as heard', () {
      expect(plan('Remind me to call Mom at 7.').title, 'Call Mom');
      expect(plan('REMIND ME TO CALL ASHA AT 6PM').title, 'CALL ASHA');
    });

    test('nothing to do is not a plan', () {
      expect(readSpokenPlan('tomorrow at 5', now: monday10), isNull);
      expect(soundsLikePlan('tomorrow at 5'), isFalse);
      expect(readSpokenPlan('', now: monday10), isNull);
    });
  });

  group('times', () {
    final cases = <(String, DateTime)>[
      ('call Asha at 5:30 pm', dec(21, 17, 30)),
      ('call Asha at 5.30', dec(21, 17, 30)),
      ('call Asha at 17:00', dec(21, 17)),
      ("call Asha at 5 o'clock", dec(21, 17)),
      ('call Asha at half past 6', dec(21, 18, 30)),
      ('call Asha at quarter to 8', dec(21, 19, 45)),
      ('call Asha at noon', dec(21, 12)),
      ('call Asha at midnight', dec(22, 0)),
      ('remind me in the morning to call Asha', dec(22, 9)),
      ('call Asha in the afternoon', dec(21, 15)),
      ('call Asha this evening', dec(21, 19)),
      ('call Asha tonight', dec(21, 21)),
      ('remind me at seven thirty pm to call mom', dec(21, 19, 30)),
      ('call mom at six', dec(21, 18)),
      ('call Asha at 8 in the morning', dec(22, 8)),
      ('call Asha at 7 in the evening', dec(21, 19)),
      ('call Asha at 12', dec(21, 12)),
      ('pay the bill tomorrow at 8', dec(22, 8)),
      ('team meeting today at 9', dec(21, 21)),
      ('call Asha at 7 tonight', dec(21, 19)),
      ('call Asha at night', dec(21, 21)),
      ('Gym tomorrow 6 am', dec(22, 6)),
      ('call Asha at 6 tomorrow morning', dec(22, 6)),
      ('remind me at 10:15 to stretch', dec(21, 10, 15)),
      ('remind me to call Asha at 5 30', dec(21, 17, 30)),
      ('remind me to pay the bill before 5 pm', dec(21, 17)),
      ('remind me around 5', dec(21, 17)),
    ];
    for (final (text, start) in cases) {
      test(text, () => expectPlan(text, start: start));
    }

    test('a bare hour from 7 to 11 is the next time it comes', () {
      expect(plan('call Asha at 9').start, dec(21, 21));
      expect(plan('call Asha at 11').start, dec(21, 11));
      expect(plan('call Asha at 9', now: monday2230).start, dec(22, 9));
      expect(plan('call Asha at 11', now: monday2230).start, dec(21, 23));
      expect(plan('call Asha at 7', now: monday6).start, dec(21, 7));
    });

    test('a time already past today is tomorrow', () {
      expect(plan('call Asha at 5', now: monday2230).start, dec(22, 17));
      expect(plan('call Asha at 9 am').start, dec(22, 9));
      expect(plan('call Asha in the evening', now: monday2230).start, dec(22, 19));
    });

    test('tonight said after its time is in 30 minutes', () {
      expect(plan('remind me tonight to lock the door', now: monday2230).start, dec(21, 23));
    });

    test('time and day said are told apart', () {
      final p = plan('call Asha at 5');
      expect((p.timeSaid, p.daySaid), (true, false));
      final q = plan('pay the bill tomorrow');
      expect((q.timeSaid, q.daySaid), (false, true));
    });
  });

  group('in a while', () {
    final cases = <(String, DateTime)>[
      ('remind me in 10 minutes to check the oven', dec(21, 10, 10)),
      ('remind me in half an hour', dec(21, 10, 30)),
      ('call Asha in an hour', dec(21, 11)),
      ('remind me in 2 hours to stretch', dec(21, 12)),
      ('remind me after 20 minutes', dec(21, 10, 20)),
      ('remind me in a few minutes to call Asha', dec(21, 10, 10)),
      ('remind me in ten minutes', dec(21, 10, 10)),
      ('remind me in twenty five minutes', dec(21, 10, 25)),
      ('remind me in 1 hour 30 minutes', dec(21, 11, 30)),
      ('Remind me to check the oven in 10 min', dec(21, 10, 10)),
    ];
    for (final (text, start) in cases) {
      test(text, () => expectPlan(text, start: start));
    }

    test('seconds are dropped', () {
      expect(plan('remind me in 15 minutes', now: DateTime(2026, 12, 21, 10, 0, 40)).start, dec(21, 10, 15));
    });
  });

  group('days', () {
    final cases = <(String, DateTime)>[
      ('call Asha on Friday', dec(25, 9)),
      ('call Asha next Monday at 5', dec(28, 17)),
      ('call Asha on Monday', dec(28, 9)),
      ('call Asha this Monday at 5 pm', dec(21, 17)),
      ('call Asha this Friday', dec(25, 9)),
      ('call Asha day after tomorrow', dec(23, 9)),
      ('pay rent on 28th', dec(28, 9)),
      ('pay rent on 28 December', dec(28, 9)),
      ('pay rent on December 28 at 11 am', dec(28, 11)),
      ('pay rent on the twenty eighth', dec(28, 9)),
      ('pay rent on the 3rd', DateTime(2027, 1, 3, 9)),
      ('pay rent on 5 December', DateTime(2027, 12, 5, 9)),
      ('call Asha tomorrow evening', dec(22, 19)),
      ('call Asha in 3 days', dec(24, 9)),
      ('Dentist 28th at 4', dec(28, 16)),
      ('remind me on 1st January to renew insurance', DateTime(2027, 1, 1, 9)),
      ('Schedule meeting with team at 2:30 pm on 28th December', dec(28, 14, 30)),
      ('Remind me next week to call the plumber', dec(28, 9)),
      ('remind me on the weekend to clean the fan', dec(26, 9)),
      // "Next" is the first one after today, so on a Monday next Tuesday is tomorrow.
      ('call Asha next Tuesday', dec(22, 9)),
    ];
    for (final (text, start) in cases) {
      test(text, () => expectPlan(text, start: start));
    }
  });

  group('repeats', () {
    final cases = <(String, String, DateTime, PlanRepeat)>[
      ('gym at 6 every weekday', 'Gym', dec(21, 18), const PlanRepeat.weekdays()),
      ('remind me to take my medicine every day at 9 pm', 'Take my medicine', dec(21, 21), const PlanRepeat.everyDay()),
      ('drink water daily at 7 am', 'Drink water', dec(22, 7), const PlanRepeat.everyDay()),
      ('meditate every morning', 'Meditate', dec(22, 9), const PlanRepeat.everyDay()),
      ('read every evening', 'Read', dec(21, 19), const PlanRepeat.everyDay()),
      ('call mom every Sunday at 6', 'Call mom', dec(27, 18), const PlanRepeat.days(64)),
      ('yoga on weekends at 7', 'Yoga', dec(26, 7), const PlanRepeat.weekends()),
      ('gym every Monday and Thursday at 7 am', 'Gym', dec(24, 7), const PlanRepeat.days(1 | 8)),
      ('study on weekdays at 8 pm', 'Study', dec(21, 20), const PlanRepeat.weekdays()),
      ('walk every Saturday and Sunday', 'Walk', dec(26, 9), const PlanRepeat.weekends()),
      ('call Kabir every Monday at 5 pm', 'Call Kabir', dec(21, 17), const PlanRepeat.days(1)),
      ('team standup every weekday at 9:30 am', 'Team standup', dec(22, 9, 30), const PlanRepeat.weekdays()),
      ('go for a walk at 6 every evening', 'Go for a walk', dec(21, 18), const PlanRepeat.everyDay()),
      ('Take my medicine at 9 every night', 'Take my medicine', dec(21, 21), const PlanRepeat.everyDay()),
    ];
    for (final (text, title, start, repeat) in cases) {
      test(text, () => expectPlan(text, title: title, start: start, repeat: repeat));
    }
  });

  group('how long', () {
    final cases = <(String, DateTime, int)>[
      ('yoga class tomorrow at 7 am for an hour', dec(22, 7), 60),
      ('study DSA tomorrow at 6 for 1.5 hours', dec(22, 18), 90),
      ('remind me to nap at 3 for half an hour', dec(21, 15), 30),
      ('meeting with Vikram from 3 to 4 pm tomorrow', dec(22, 15), 60),
      ('team meeting tomorrow from 10 to 10:30', dec(22, 10), 30),
      ('call with Nisha at 6 for 45 minutes', dec(21, 18), 45),
      ('schedule a 30 minute walk tomorrow at 7 am', dec(22, 7), 30),
      ('study tomorrow at 9 am for an hour and a half', dec(22, 9), 90),
    ];
    for (final (text, start, minutes) in cases) {
      test(text, () => expectPlan(text, start: start, minutes: minutes));
    }

    test('no length said leaves it to the app', () {
      expect(plan('remind me to call mom at 7').minutes, isNull);
      expect(plan('dentist on Friday at 4').minutes, isNull);
    });

    test('the title leaves the length out', () {
      expect(plan('schedule a 30 minute walk tomorrow at 7 am').title, 'Walk');
      expect(plan('meeting with Vikram from 3 to 4 pm tomorrow').title, 'Meeting with Vikram');
    });
  });

  group('alerts', () {
    test('on time by default', () {
      expect(plan('call Asha at 6').alertBefore, 0);
    });

    test('minutes before', () {
      expectPlan('remind me 10 minutes before the meeting at 3 pm', title: 'Meeting', start: dec(21, 15), alert: 10);
      expectPlan('dentist on Friday at 4, remind me 15 minutes early', title: 'Dentist', start: dec(25, 16), alert: 15);
      expectPlan('call Asha at 6 and alert me an hour before', title: 'Call Asha', start: dec(21, 18), alert: 60);
      expectPlan('remind me 30 mins before the call with Asha at 4',
          title: 'Call with Asha', start: dec(21, 16), alert: 30);
    });
  });

  group('as the recogniser writes it', () {
    final cases = <(String, String, DateTime)>[
      ('Remind me to call Asha at 7 P.M.', 'Call Asha', dec(21, 19)),
      ('remind me to call Asha at 7 p. m.', 'Call Asha', dec(21, 19)),
      ('remind me to call Asha at 7 p m', 'Call Asha', dec(21, 19)),
      ('Remind me, tomorrow at 9 a.m., to pay the bill.', 'Pay the bill', dec(22, 9)),
      ('I’ll call Asha at 6', 'Call Asha', dec(21, 18)),
      ('Call Meera at 6:30PM.', 'Call Meera', dec(21, 18, 30)),
    ];
    for (final (text, title, start) in cases) {
      test(text, () => expectPlan(text, title: title, start: start));
    }
  });

  group('not plans', () {
    const said = [
      'called Asha at 6',
      'had a meeting at 10',
      'I went to the dentist yesterday',
      'what is my plan tomorrow',
      'when is my meeting',
      'drank water at 7',
      'ate lunch at 2',
      'drank 2 glasses of water',
      'gym done',
      'workout done',
      'I completed my workout',
      'read for 30 minutes',
      'I meditated for 15 minutes',
      'lunch at 2',
      '500 ml water at 7 am',
      'for lunch I had rice and dal',
      'cancel my meeting tomorrow',
      "don't remind me",
      'I need to drink more water',
      'maine 2 ande khaye',
      'do glass paani',
      'Prank two glassess of water',
    ];
    for (final text in said) {
      test(text, () {
        expect(soundsLikePlan(text), isFalse, reason: text);
        expect(readSpokenPlan(text, now: monday10), isNull, reason: text);
      });
    }

    test('plans sound like plans', () {
      expect(soundsLikePlan('remind me to call Asha at 6'), isTrue);
      expect(soundsLikePlan('dentist on Friday'), isTrue);
      expect(soundsLikePlan('remind me'), isTrue);
    });

    test('talk about a day is not a plan', () {
      for (final text in [
        'I have a headache today',
        "I'll be late today",
        'it will rain tomorrow',
        'maybe tomorrow',
        'see you tomorrow',
        'tomorrow is a holiday',
        'same time tomorrow',
        'I want pizza tonight',
      ]) {
        expect(readSpokenPlan(text, now: monday10), isNull, reason: text);
      }
      // Something to go to still is.
      expectPlan('I have a meeting today', title: 'Meeting', start: dec(21, 10, 30));
      expectPlan('I have an exam on Friday', title: 'Exam', start: dec(25, 9));
    });
  });

  group('hours as people mean them', () {
    test('12 with a breakfast or a brunch is noon', () {
      expectPlan('breakfast with Asha at 12', title: 'Breakfast with Asha', start: dec(21, 12));
      expectPlan('brunch with Meera at 12', start: dec(21, 12));
    });

    test('an appointment, a meeting or a class at a bare hour is in the daytime', () {
      expectPlan('dentist appointment at 10', start: dec(22, 10), now: dec(21, 15));
      expectPlan('meeting at 9', start: dec(22, 9), now: dec(21, 12));
      expectPlan('class at 8', start: dec(22, 8), now: dec(21, 14));
    });

    test('a range like 9 to 5 runs through the day', () {
      expectPlan('meeting from 9 to 5', start: dec(22, 9), minutes: 480);
      expectPlan('meeting from 10 to 2', start: dec(22, 10), minutes: 240, now: dec(21, 10, 30));
      expectPlan('meeting from 11 to 1', start: dec(22, 11), minutes: 120, now: dec(21, 12));
    });

    test('sleep is at night, and waking up is in the morning', () {
      expectPlan('remind me to sleep at 11', title: 'Sleep', start: dec(21, 23));
      expectPlan('remind me to go to bed at 11', title: 'Go to bed', start: dec(21, 23));
      expectPlan('go to bed at 10:30', start: dec(21, 22, 30), now: dec(21, 9));
      expectPlan('remind me to wake up at 7', title: 'Wake up', start: dec(22, 7));
    });

    test('next week on a weekday is that day of next week', () {
      expectPlan('dentist next week on Tuesday', title: 'Dentist', start: dec(29, 9));
      expectPlan('dentist next week Tuesday', title: 'Dentist', start: dec(29, 9));
      expectPlan('meeting on Tuesday next week at 10', title: 'Meeting', start: dec(29, 10));
      expectPlan('next week on Friday call Meera', title: 'Call Meera', start: DateTime(2027, 1, 1, 9));
    });

    test('about, around and like before the hour change nothing', () {
      for (final text in [
        'remind me to call Asha at about 6',
        'remind me to call Asha by about 6',
        'remind me to call Asha at like 6',
      ]) {
        expectPlan(text, title: 'Call Asha', start: dec(21, 18));
      }
    });

    test('minutes before a time are the alert, and the time is the plan’s', () {
      expectPlan('remind me 10 minutes before 5', title: 'Reminder', start: dec(21, 17), alert: 10);
      expectPlan('remind me to call Asha 10 minutes before 5', title: 'Call Asha', start: dec(21, 17), alert: 10);
    });

    test('okay, thanks and thank you at the end are not in the title', () {
      expectPlan('remind me to call mom at 7 okay', title: 'Call mom', start: dec(21, 19));
      expectPlan('call mom at 7 thanks', title: 'Call mom', start: dec(21, 19));
      expectPlan('call mom at 7 thank you', title: 'Call mom', start: dec(21, 19));
    });
  });

  group('plan parts', () {
    int at(String text, String word) => text.indexOf(word);

    test('a log, then a plan', () {
      const text = 'drank 2 glasses of water and remind me to call Asha at 6';
      expect(planStarts(text), [at(text, 'remind')]);
      expect(planParts(text), [(at(text, 'remind'), text.length)]);
    });

    test('words that carry on stay in the plan', () {
      expect(planStarts('remind me to buy milk and eggs tomorrow'), [0]);
      expect(planStarts("Asha's birthday, remind me tomorrow"), [0]);
    });

    test('two plans', () {
      const text = 'meeting with Asha at 5 and dentist on Friday';
      expect(planStarts(text), [0, at(text, 'dentist')]);
      expect(planParts(text).first, (0, at(text, ' and')));
    });

    test('a plan, then a log', () {
      const text = 'remind me to call Asha at 6 and drank 2 glasses of water';
      expect(planParts(text), [(0, at(text, ' and'))]);
    });

    test('a plan after a comma', () {
      const text = 'ate 2 eggs, call Kabir tomorrow at 9';
      expect(planStarts(text), [at(text, 'call')]);
    });

    test('an ask inside a log', () {
      const text = 'drank water remind me at 5 to stretch';
      expect(planStarts(text), [at(text, 'remind')]);
      expect(readSpokenPlan(text.substring(at(text, 'remind')), now: monday10)!.title, 'Stretch');
    });

    test('no plan', () {
      expect(planStarts('drank water'), isEmpty);
      expect(planStarts(''), isEmpty);
    });
  });

  group('helpers', () {
    test('repeats', () {
      expect(const PlanRepeat.once().isOnce, isTrue);
      expect(const PlanRepeat.once().kind, RepeatKind.once);
      expect(const PlanRepeat.weekdays().mask, DayMask.weekdays);
      expect(const PlanRepeat.weekends().kind, RepeatKind.days);
      expect(const PlanRepeat.everyDay().phrase, 'every day');
      expect(const PlanRepeat.days(1 | 8).phrase, 'on Mon, Thu');
    });

    test('when, in words', () {
      expect(plan('call Asha at 7').when(monday10), 'today at 7:00 PM');
      expect(plan('call Asha tomorrow').when(monday10), 'tomorrow at 9:00 AM');
      expect(plan('dentist on Friday at 4').when(monday10), 'Fri 25 Dec at 4:00 PM');
      expect(plan('gym at 6 every weekday').when(monday10), 'on weekdays at 6:00 PM');
      expect(plan('remind me to renew the passport on 1 march 2028').when(monday10), 'Wed 1 Mar 2028 at 9:00 AM');
    });

    test('a day a year or more away says its year', () {
      expect(planDate(DateTime(2027, 1, 1), monday10), 'Fri 1 Jan');
      expect(planDate(DateTime(2027, 12, 20), monday10), 'Mon 20 Dec');
      expect(planDate(DateTime(2027, 12, 21), monday10), 'Tue 21 Dec 2027');
      expect(planDate(DateTime(2028, 3, 1), monday10), 'Wed 1 Mar 2028');
    });

    test('start as the plan keeps it', () {
      final p = plan('dentist on Friday at 4');
      expect(p.startMin, 16 * 60);
      expect(p.onceDay, '2026-12-25');
    });

    test('repeats in a few words', () {
      expect(const PlanRepeat.once().short, 'once');
      expect(const PlanRepeat.everyDay().short, 'every day');
      expect(const PlanRepeat.weekdays().short, 'weekdays');
      expect(const PlanRepeat.weekends().short, 'weekends');
      expect(PlanRepeat.days(DayMask.bit(DateTime.monday)).short, 'Mondays');
      expect(const PlanRepeat.days(1 | 8).short, 'Mon, Thu');
    });
  });

  group('with logs around', () {
    int at(String text, String word) => text.indexOf(word);

    test('a bare hour for an alarm or a reminder is the next time it comes', () {
      expectPlan('set an alarm for 6', title: 'Alarm', start: dec(21, 18));
      expectPlan('set an alarm for 6', title: 'Alarm', start: dec(21, 6), now: DateTime(2026, 12, 21, 5));
      expectPlan('set a reminder for 7', title: 'Reminder', start: dec(21, 19));
      expectPlan('wake me up at 6', start: dec(22, 6), now: monday2230);
      expectPlan('wake me up at 6', start: dec(21, 18));
      expectPlan('set an alarm for 6 am', start: dec(22, 6));
    });

    test('something done today, and a weigh-in this morning, are not plans', () {
      const said = [
        'gym done today',
        'meditation done this morning',
        'workout done for today',
        'I read 20 pages today',
        'tonight I read 20 pages',
        'weight 72.4 this morning',
        'my weight today is 72',
      ];
      for (final text in said) {
        expect(readSpokenPlan(text, now: monday10), isNull, reason: text);
      }
    });

    test('"today" alone makes no plan of an activity, as it may be done already', () {
      for (final text in ['gym today', 'lunch today', 'yoga today']) {
        expect(readSpokenPlan(text, now: monday10), isNull, reason: text);
      }
      expectPlan('gym tonight', title: 'Gym', start: dec(21, 21));
      expectPlan('gym today at 6', title: 'Gym', start: dec(21, 18));
      expectPlan('pay the bill today', title: 'Pay the bill', start: dec(21, 10, 30));
    });

    test('the title starts with what to do', () {
      expectPlan('I go to the gym every weekday at 6',
          title: 'Go to the gym', start: dec(21, 18), repeat: const PlanRepeat.weekdays());
    });

    test('a habit, something remembered, or a repeat every few hours is not a plan', () {
      for (final text in [
        'I meditate every day',
        'remember I called mom',
        'Remind me to drink water every 2 hours',
        'remind me to stretch every hour',
      ]) {
        expect(readSpokenPlan(text, now: monday10), isNull, reason: text);
      }
    });

    test('whether it was asked for, and whether it is still to come', () {
      final asked = plan('remind me to call mom at 7');
      expect((asked.asked, asked.ahead), (true, true));
      final tomorrow = plan('call mom tomorrow');
      expect((tomorrow.asked, tomorrow.ahead), (false, true));
      final weekdays = plan('gym at 6 every weekday');
      expect((weekdays.asked, weekdays.ahead), (false, true));
      // "Today" alone may be something done.
      final today = plan('read 20 pages today');
      expect((today.asked, today.ahead), (false, false));
    });

    test('a plan part ends where a log starts, or a plan with a time of its own', () {
      const done = 'remind me to call Asha at 6 and gym done today';
      expect(planParts(done), [(0, at(done, ' and'))]);
      const two = 'remind me to call mom at 7 and gym at 6 pm every weekday';
      expect(planStarts(two), [0, at(two, 'gym')]);
      expect(readSpokenPlan(two.substring(0, at(two, ' and')), now: monday10)!.title, 'Call mom');
      const repeats = 'gym at 6 pm every weekday and yoga on Sunday at 8';
      expect(planStarts(repeats), [0, at(repeats, 'yoga')]);
      expect(planStarts('remind me to buy milk and eggs tomorrow'), [0], reason: 'the day is for the whole plan');
    });

    test('a list of days stays one part', () {
      for (final text in [
        'every Monday and Thursday call Asha at 5',
        'every Monday and Thursday remind me to water the plants',
        'every Monday, Wednesday and Friday yoga at 7 am',
        'on Mondays and Thursdays remind me to water the plants',
      ]) {
        expect(planStarts(text), [0], reason: text);
      }
    });
  });

  group('what testers said', () {
    // Monday 8 March 2027.
    final mar8 = DateTime(2027, 3, 8, 8);
    DateTime mar(int day, int hour, [int minute = 0]) => DateTime(2027, 3, day, hour, minute);
    final monThu = PlanRepeat.days(DayMask.bit(DateTime.monday) | DayMask.bit(DateTime.thursday));

    test('a wake-up or an alarm at a bare hour is the next time it comes', () {
      expectPlan('wake me at 6', title: 'Wake up', start: dec(24, 6), now: DateTime(2026, 12, 23, 22));
      expectPlan('wake me up every day at 6',
          start: mar(9, 6), repeat: const PlanRepeat.everyDay(), now: mar8);
      expectPlan('wake me up tomorrow at 6', start: mar(9, 6), now: mar8);
      expectPlan('wake me up tomorrow at 5:30', start: mar(9, 5, 30), now: mar8);
      expectPlan('set an alarm for tomorrow at 6', title: 'Alarm', start: mar(9, 6), now: mar8);
      expectPlan('alarm at 5:30 tomorrow', title: 'Alarm', start: mar(9, 5, 30), now: mar8);
    });

    test('a list of days is one repeat', () {
      expectPlan('every Monday and Thursday call Asha at 5', title: 'Call Asha', repeat: monThu, now: mar8);
      expectPlan('on Mondays and Thursdays remind me to water the plants',
          title: 'Water the plants', repeat: monThu, now: mar8);
    });

    test('two bare hours are a range', () {
      expectPlan('meeting with Kabir tomorrow 3 to 5',
          title: 'Meeting with Kabir', start: mar(9, 15), minutes: 120, now: mar8);
      expectPlan('class 10 to 11 tomorrow', title: 'Class', start: mar(9, 10), minutes: 60, now: mar8);
      expectPlan('read 10 to 20 pages tomorrow', title: 'Read 10 to 20 pages', start: mar(9, 9), now: mar8);
    });

    test('an hour right after the day needs no "at"', () {
      expectPlan('call Asha tomorrow morning 7', title: 'Call Asha', start: mar(9, 7), now: mar8);
      expectPlan('call Asha tomorrow 5', title: 'Call Asha', start: mar(9, 17), now: mar8);
      expectPlan('meeting tomorrow 11', title: 'Meeting', start: mar(9, 11), now: mar8);
      expectPlan("go for a walk morning 6 o'clock", title: 'Go for a walk', start: mar(9, 6), now: mar8);
    });

    test('Hindi and Marathi words for when', () {
      expectPlan('remind me to call Asha kal at 5', title: 'Call Asha', start: mar(9, 17), now: mar8);
      expectPlan('remind me kal subah 7 baje to call Asha', title: 'Call Asha', start: mar(9, 7), now: mar8);
      expectPlan('remind me to call papa sham ko 6 baje', title: 'Call papa', start: mar(8, 18), now: mar8);
      expectPlan('remind me at 9 raat ko to take medicine', title: 'Take medicine', start: mar(8, 21), now: mar8);
      expectPlan('remind me to call mummy at 7 baje', title: 'Call mummy', start: mar(8, 19), now: mar8);
      expectPlan('remind me to call Asha udya at 5', title: 'Call Asha', start: mar(9, 17), now: mar8);
      expect(readSpokenPlan('kal gym kiya', now: mar8), isNull, reason: 'done, not planned');
    });

    test('an errand is a plan with its time still to pick', () {
      final now = DateTime(2027, 3, 10, 13, 30);
      for (final (text, title) in [
        ('call the plumber', 'Call the plumber'),
        ('I need to buy a gift for Meera', 'Buy a gift for Meera'),
      ]) {
        final p = plan(text, now: now);
        expect((p.title, p.timeSaid, p.onceDay), (title, false, '2027-03-10'), reason: text);
      }
      expect(readSpokenPlan('buy milk and eggs', now: now), isNull);
    });

    test('"tomorrow" said after midnight is the coming day', () {
      final late = DateTime(2027, 3, 8, 0, 30);
      expectPlan('set alarm for 6 tomorrow', start: mar(8, 6), now: late);
      expectPlan('remind me to call Asha tomorrow at 7', start: mar(8, 7), now: late);
    });

    test('a day before is an alert', () {
      expectPlan("remind me a day before Asha's birthday on 12 March",
          title: "Asha's birthday", start: mar(12, 9), alert: 1440, now: mar8);
    });

    test('"every month" is not the title', () {
      expectPlan('pay rent on the 5th of every month', title: 'Pay rent', start: DateTime(2027, 4, 5, 9), now: mar8);
      expectPlan('remind me to pay rent every month on the 5th', title: 'Pay rent', now: mar8);
    });

    // Numbers joined by "to" that count something.
    test('two numbers that count something are not a range of hours', () {
      expectPlan('read pages 10 to 20 tonight',
          title: 'Read pages 10 to 20', start: mar(8, 21), minutes: null, now: mar(8, 15));
      for (final (text, title) in [
        ('revise chapters 3 to 5 tomorrow', 'Revise chapters 3 to 5'),
        ('read 2 to 3 chapters tomorrow', 'Read 2 to 3 chapters'),
        ('solve 5 to 10 problems tomorrow', 'Solve 5 to 10 problems'),
        ('practise 5 to 6 questions tomorrow', 'Practise 5 to 6 questions'),
        ('do 10 to 15 surya namaskars tomorrow', 'Do 10 to 15 surya namaskars'),
        ('1 to 1 coaching session with Kabir tomorrow', '1 to 1 coaching session with Kabir'),
      ]) {
        final p = plan(text, now: mar8);
        expect((p.title, p.timeSaid, p.minutes, p.onceDay), (title, false, null, '2027-03-09'), reason: text);
      }
      expectPlan('do 2 to 3 rounds of surya namaskar every morning',
          title: 'Do 2 to 3 rounds of surya namaskar', start: mar(8, 9), repeat: const PlanRepeat.everyDay(), now: mar8);
      // Before the end, a day or what happens then, two bare hours are a range.
      expectPlan('kal 3 to 5 baje meeting', title: 'Meeting', start: mar(9, 15), minutes: 120, now: mar8);
      expectPlan('party 8 to 1 on Saturday', title: 'Party', start: mar(13, 20), minutes: 300, now: mar8);
    });

    test('sleep from a bare night hour runs to the morning', () {
      final fri = DateTime(2026, 12, 25, 20, 30);
      expectPlan('sleep 10 to 6 every day',
          title: 'Sleep', start: dec(25, 22), minutes: 480, repeat: const PlanRepeat.everyDay(), now: fri);
      expectPlan('sleep from 11 to 6', title: 'Sleep', start: dec(25, 23), minutes: 420, now: dec(25, 21));
      expectPlan('remind me to sleep from 10:30 to 6', title: 'Sleep', start: dec(25, 22, 30), minutes: 450, now: fri);
    });

    test('minutes to the hour', () {
      final wed = DateTime(2027, 1, 13, 10);
      expectPlan('call Asha at 10 to 6', title: 'Call Asha', start: DateTime(2027, 1, 13, 17, 50), now: wed);
      expectPlan('leave at 20 to 9 for the station',
          title: 'Leave for the station', start: DateTime(2027, 1, 13, 20, 40), now: wed);
      // "At 5 to 6" may be a range, and is read as one.
      expectPlan('meeting at 5 to 6', title: 'Meeting', start: DateTime(2027, 1, 13, 17), minutes: 60, now: wed);
    });

    test('a count right after the day is not the hour', () {
      for (final (text, title) in [
        ('tomorrow 10 pushups', '10 pushups'),
        ('tomorrow 5 rounds of surya namaskar', '5 rounds of surya namaskar'),
        ('kal 10 surya namaskar', '10 surya namaskar'),
        ('tomorrow 2 classes', '2 classes'),
      ]) {
        final p = plan(text, now: mar8);
        expect((p.title, p.timeSaid), (title, false), reason: text);
      }
      expectPlan('study for 2 hours 3 chapters tomorrow', title: 'Study 3 chapters', minutes: 120, now: mar8);
      expectPlan('kal 2 ghante padhai karni hai', title: 'Padhai', minutes: 120, now: mar8);
      // The hour alone, or before one thing that happens then, is the time.
      expectPlan('tomorrow 5 meeting with Kabir', title: 'Meeting with Kabir', start: mar(9, 17), now: mar8);
      expectPlan('kal 6 gym jaana hai', title: 'Gym', start: mar(9, 18), now: mar8);
      expectPlan('call Asha tomorrow 5 please', title: 'Call Asha', start: mar(9, 17), now: mar8);
      expectPlan('call Asha tomorrow morning seven thirty', title: 'Call Asha', start: mar(9, 7, 30), now: mar8);
      expectPlan('call Asha tomorrow 7.30', title: 'Call Asha', start: mar(9, 7, 30), now: mar8);
    });

    // Kal with a verb in the past, and names that sound like when-words.
    test('"kal" with a verb in the past is yesterday, and names stay names', () {
      for (final text in [
        'kal 2 ghante padhai ki',
        'kal raat 11 baje soya',
        'parso cricket khela',
        'kal movie dekhi',
        'kal 1 hour badminton khela',
        'kal gym la gelo',
        'kal pohayla gelo',
        'kal Meera se mili',
      ]) {
        expect(readSpokenPlan(text, now: mar8), isNull, reason: text);
      }
      expectPlan('kal Asha ki party hai', title: 'Asha ki party hai', now: mar8);
      expectPlan('parso Meera se milna hai', title: 'Meera se milna hai', now: mar8);
      expectPlan('remind me to call Piya at 6', title: 'Call Piya', start: mar(8, 18), now: mar8);
      expectPlan('call Sham tomorrow', title: 'Call Sham', now: mar8);
      expectPlan('meeting with Subah at 5', title: 'Meeting with Subah', start: mar(8, 17), now: mar8);
      expectPlan('call Kal at 5', title: 'Call Kal', start: mar(8, 17), now: mar8);
      expectPlan('meeting with the parson at 5', title: 'Meeting with the parson', start: mar(8, 17), now: mar8);
      expectPlan('trip to Gaya on Friday at 6', title: 'Trip to Gaya', start: mar(12, 18), now: mar8);
    });

    test('"kal" said after midnight is the coming day, still ahead', () {
      final p = plan('kal 30 minute walk', now: DateTime(2027, 3, 8, 1, 30));
      expect((p.title, p.onceDay, p.minutes, p.ahead), ('Walk', '2027-03-08', 30, true));
    });

    test('a cancel, a "don\'t", a question, something past or a habit is not a plan', () {
      final wed = DateTime(2027, 1, 13, 10);
      for (final text in [
        'cancel the alarm for 6',
        'turn off the alarm for 6 am',
        'cancel the reminder to call Asha tomorrow',
        "don't remind me to call Asha tomorrow",
        "don't set an alarm for 6",
        'did I set an alarm for 6',
        'what time is my alarm tomorrow',
        "the alarm didn't ring at 6",
        'my alarm went off at 5',
        'the meeting was at 3',
        'class ended at 4',
        'my train left at 6',
        'Kabir called at 6',
        'I call my parents every Sunday',
      ]) {
        expect(readSpokenPlan(text, now: wed), isNull, reason: text);
      }
      expectPlan('the meeting is at 3', title: 'Meeting', start: DateTime(2027, 1, 13, 15), now: wed);
      expectPlan('the train leaves at 6 tomorrow', title: 'Train leaves', now: wed);
      expectPlan('get started on the report at 9', title: 'Get started on the report', now: wed);
    });

    // Without "every", days said together are once on each, not a repeat:
    // each the first of its day after the first day said.
    test('days said together repeat with "every", else are once on each', () {
      final wed = DateTime(2027, 1, 13, 10);
      DateTime jan(int day, int hour) => DateTime(2027, 1, day, hour);
      expectPlan('call Asha on Monday and Thursday', title: 'Call Asha', start: jan(18, 9), now: wed);
      expect(plan('call Asha on Monday and Thursday', now: wed).alsoOn, [jan(21, 9)]);
      expectPlan('on Saturday and Sunday yoga at 7', title: 'Yoga', start: jan(16, 7), now: wed);
      expect(plan('on Saturday and Sunday yoga at 7', now: wed).alsoOn, [jan(17, 7)]);
      expectPlan('gym Monday to Friday at 6 am',
          title: 'Gym', start: jan(14, 6), repeat: const PlanRepeat.weekdays(), now: wed);
      expectPlan('gym every day except Sunday at 6 am',
          title: 'Gym', start: jan(14, 6), repeat: PlanRepeat.days(DayMask.everyDay & ~DayMask.bit(DateTime.sunday)), now: wed);
      expectPlan('every Mon and Thu call Asha at 5', title: 'Call Asha', start: jan(14, 17), repeat: monThu, now: wed);
      expectPlan('Monday and Thursday at 5 call Asha', title: 'Call Asha', start: jan(18, 17), now: wed);
      expect(plan('Monday and Thursday at 5 call Asha', now: wed).alsoOn, [jan(21, 17)]);
      expectPlan('Mon Wed Fri at 6 am gym', title: 'Gym', start: jan(18, 6), now: wed);
      expect(plan('Mon Wed Fri at 6 am gym', now: wed).alsoOn, [jan(20, 6), jan(22, 6)]);
      // "Next Monday and Tuesday" are in one week; "tomorrow, Saturday and
      // Sunday" are three days.
      expectPlan('yoga next Monday and Tuesday at 7 am', title: 'Yoga', start: jan(25, 7), now: jan(18, 10));
      expect(plan('yoga next Monday and Tuesday at 7 am', now: jan(18, 10)).alsoOn, [jan(26, 7)]);
      expectPlan('gym tomorrow, Saturday and Sunday at 6 am', title: 'Gym', start: jan(14, 6), now: wed);
      expect(plan('gym tomorrow, Saturday and Sunday at 6 am', now: wed).alsoOn, [jan(16, 6), jan(17, 6)]);
      expect(plan('gym on Saturday and Sun at 8 am', now: wed).alsoOn, [jan(17, 8)]);
      expectPlan('Saturday aur Sunday ko walk', title: 'Walk', start: jan(16, 9), now: wed);
      expect(plan('Saturday aur Sunday ko walk', now: wed).alsoOn, [jan(17, 9)]);
      // "Or": the first day said, once.
      expectPlan('call Asha on Monday or Tuesday', title: 'Call Asha', start: jan(18, 9), now: wed);
      expectPlan('dentist on Friday', title: 'Dentist', start: jan(15, 9), now: wed);
    });

    // A routine said over a range of days repeats on them; an event, or a
    // range said with "this" or "next", is days in a row, once.
    test('a range of days repeats, unless it is days away', () {
      final wed = DateTime(2027, 1, 13, 10);
      DateTime jan(int day, int hour) => DateTime(2027, 1, day, hour);
      for (final said in ['gym from Monday to Friday at 6 am', 'gym every day from Monday to Friday at 6 am']) {
        expectPlan(said, title: 'Gym', start: jan(14, 6), repeat: const PlanRepeat.weekdays(), now: wed);
      }
      expectPlan('Goa trip from Friday to Sunday', title: 'Goa trip', start: jan(15, 9), now: wed);
      expectPlan('shaadi from Friday to Sunday', title: 'Shaadi', start: jan(15, 9), now: wed);
      expectPlan('Monday se Friday tak gym at 6 am',
          title: 'Gym', start: jan(14, 6), repeat: const PlanRepeat.weekdays(), now: wed);
      // A routine said for one week is on each of its days.
      expectPlan('this Monday to Friday gym at 6 am', title: 'Gym', start: jan(18, 6), now: wed);
      expect(plan('this Monday to Friday gym at 6 am', now: wed).alsoOn, [jan(19, 6), jan(20, 6), jan(21, 6), jan(22, 6)]);
      expect(readSpokenPlan('I want to move the dentist from Thursday to Friday', now: wed), isNull);
    });

    // A number before what is counted is a count, not an hour.
    test('a count is not an hour', () {
      final wed = DateTime(2027, 1, 13, 10);
      final p = plan('tomorrow 2 breakfast meetings', now: wed);
      expect(p.title, '2 breakfast meetings');
      expect(p.timeSaid, isFalse);
    });

    // Said in the small hours.
    test('said after midnight, the night and the day just begun', () {
      final sat = DateTime(2027, 1, 16, 0, 30);
      DateTime jan(int day, int hour, [int minute = 0]) => DateTime(2027, 1, day, hour, minute);
      expectPlan('set an alarm for 6:15 on Saturday', title: 'Alarm', start: jan(16, 6, 15), now: sat);
      expectPlan('remind me on Saturday to call the bank', title: 'Call the bank', start: jan(16, 9), now: sat);
      expectPlan('next Saturday call Asha', title: 'Call Asha', start: jan(23, 9), now: sat);
      expectPlan('dentist on Monday at 10', title: 'Dentist', start: jan(18, 10), now: sat);
      final thu = DateTime(2027, 1, 14, 0, 30);
      expectPlan('remind me tonight at 1 to switch off the geyser',
          title: 'Switch off the geyser', start: jan(14, 1), now: thu);
      expectPlan('finish reading the book tonight', title: 'Finish reading the book', start: jan(14, 1), now: thu);
      final late = DateTime(2027, 1, 13, 23, 40);
      expectPlan('remind me at 12:30 to lock the door', title: 'Lock the door', start: jan(14, 0, 30), now: late);
      // Further off, a bare hour is still the daytime one.
      expectPlan('remind me at 4 to call mom', start: mar(9, 16), now: mar(8, 22, 30));
      expectPlan('remind me at 2 to call mom', start: mar(9, 14), now: mar(8, 15));
    });

    test('getting up is in the morning; "alarm" in a title changes nothing', () {
      final wed = DateTime(2027, 1, 13, 10);
      expectPlan('I have to get up at 5 tomorrow', title: 'Get up', start: DateTime(2027, 1, 14, 5), now: wed);
      expectPlan('get up at 6 every day',
          title: 'Get up', start: DateTime(2027, 1, 14, 6), repeat: const PlanRepeat.everyDay(), now: wed);
      expectPlan('I have to be up by 5 tomorrow', start: DateTime(2027, 1, 14, 5), now: wed);
      expectPlan('set an alarm for the dentist tomorrow at 3', title: 'Dentist', start: mar(9, 15), now: mar8);
      expectPlan('remind me to fix the fire alarm tomorrow at 3',
          title: 'Fix the fire alarm', start: mar(9, 15), now: mar8);
      expectPlan('remind me to test the smoke alarm every Sunday at 4',
          start: mar(14, 16), repeat: PlanRepeat.days(DayMask.bit(DateTime.sunday)), now: mar8);
      expectPlan('set an alarm for tomorrow at 12', title: 'Alarm', start: mar(9, 12), now: mar8);
      expectPlan('set an alarm for 20 minutes', title: 'Alarm', start: mar(8, 8, 20), now: mar8);
      expectPlan('kal subah 5 baje alarm lagao', title: 'Alarm', start: mar(9, 5), now: mar8);
    });

    test('"the day before" is an alert, "once a day before" is not', () {
      expectPlan('remind me to take my tablet once a day before breakfast',
          title: 'Take my tablet once a day before breakfast', alert: 0, now: mar8);
      expectPlan('remind me to take medicine twice a day before meals',
          title: 'Take medicine twice a day before meals', alert: 0, now: mar8);
      expectPlan("remind me the day before Meera's birthday on 12 March",
          title: "Meera's birthday", start: mar(12, 9), alert: 1440, now: mar8);
      expect(readSpokenPlan('the day before yesterday I called Asha', now: mar8), isNull);
    });

    // A plan without a clock stays on its day.
    test('a plan with no clock time stays today, late in the day too', () {
      final p = plan('call Asha about the party', now: mar(8, 21));
      expect((p.title, p.timeSaid, p.onceDay), ('Call Asha about the party', false, '2027-03-08'));
      expect(plan('I need to get some sleep', now: mar(8, 22)).onceDay, '2027-03-08');
      expectPlan('go to the market this evening',
          title: 'Go to the market', start: DateTime(2027, 1, 13, 23, 59), now: DateTime(2027, 1, 13, 23, 40));
      // In the last minute of the day it is still to come, so it is kept.
      final now = DateTime(2027, 3, 8, 23, 59, 30);
      final last = plan('pay the electricity bill', now: now);
      expect((last.onceDay, last.start.isAfter(now)), ('2027-03-08', true));
    });

    test('more ways to say when, and titles without them', () {
      final wed = DateTime(2027, 1, 13, 10);
      DateTime day(int month, int d, int hour) => DateTime(2027, month, d, hour);
      expectPlan('call Asha a week from today', title: 'Call Asha', start: day(1, 20, 9), now: wed);
      expectPlan('3 days from today call the bank', title: 'Call the bank', start: day(1, 16, 9), now: wed);
      expectPlan('renew the passport next month', title: 'Renew the passport', start: day(2, 1, 9), now: wed);
      expectPlan('on the first of next month pay the rent', title: 'Pay the rent', start: day(2, 1, 9), now: wed);
      expectPlan('between 3 and 4 tomorrow call the bank',
          title: 'Call the bank', start: day(1, 14, 15), minutes: 60, now: wed);
      expectPlan('fix the leaking tap', title: 'Fix the leaking tap', now: wed);
      expectPlan('Sunday ko 5 baje Asha se milna hai', title: 'Asha se milna hai', start: day(1, 17, 17), now: wed);
      expectPlan('go for a swim every other day at 7 am', title: 'Go for a swim', start: day(1, 14, 7), now: wed);
      expectPlan('remind me every 2 days to water the cactus', title: 'Water the cactus', now: wed);
      expectPlan("Asha's birthday every year on 12 March", title: "Asha's birthday", start: day(3, 12, 9), now: wed);
      expectPlan('roz raat 10 baje dawai',
          title: 'Dawai', start: day(1, 13, 22), repeat: const PlanRepeat.everyDay(), now: wed);
      expectPlan('har roz subah 7 baje yoga',
          title: 'Yoga', start: day(1, 14, 7), repeat: const PlanRepeat.everyDay(), now: wed);
      expectPlan('pay the monthly maintenance tomorrow', title: 'Pay the monthly maintenance', now: wed);
    });

    // An hour right after a day or a part of the day is the time before a
    // task, a meal or an event, not before what is counted.
    test('an hour after a day is the time before a task, a meal or an event', () {
      final wed = DateTime(2027, 1, 13, 10);
      DateTime jan(int day, int hour) => DateTime(2027, 1, day, hour);
      expectPlan('kal subah 6 walk', title: 'Walk', start: jan(14, 6), now: wed);
      expectPlan('tomorrow morning 6 run', title: 'Run', start: jan(14, 6), now: wed);
      expectPlan('tomorrow 7 dinner with Asha', title: 'Dinner with Asha', start: jan(14, 19), now: wed);
      expectPlan('tomorrow 5 pick up Kabir from school', title: 'Pick up Kabir from school', start: jan(14, 17), now: wed);
      expectPlan('tomorrow 5 meet Asha', title: 'Meet Asha', start: jan(14, 17), now: wed);
      expectPlan('tomorrow 10 dentist', title: 'Dentist', start: jan(14, 10), now: wed);
      expectPlan('tomorrow 6 walk with Asha', title: 'Walk with Asha', start: jan(14, 18), now: wed);
      expectPlan('kal 7 dinner', title: 'Dinner', start: jan(14, 19), now: wed);
      expectPlan('tomorrow 7 30 minutes walk', title: 'Walk', start: jan(14, 7), minutes: 30, now: wed);
      expectPlan('tonight 9 dinner with Meera', title: 'Dinner with Meera', start: jan(13, 21), now: wed);
      // What is counted keeps its number, and no time is made up.
      for (final (text, title) in [
        ('tomorrow 10 push ups', '10 push ups'),
        ('kal 10 surya namaskar', '10 surya namaskar'),
        ('tomorrow 5 rounds of surya namaskar', '5 rounds of surya namaskar'),
        ('tomorrow 2 walks', '2 walks'),
      ]) {
        final p = plan(text, now: wed);
        expect((p.title, p.timeSaid), (title, false), reason: text);
      }
      expect(plan('kal 2 ghante padhai karni hai', now: wed).timeSaid, isFalse);
    });

    // Days said together without "every" are once on each; "from" one day
    // to another is once, from the first; "sun" in a sentence is not Sunday.
    test('days said without "every" are once, and "sun" is not a day', () {
      final wed = DateTime(2027, 1, 13, 10);
      DateTime jan(int day, int hour) => DateTime(2027, 1, day, hour);
      expectPlan('visit Asha this Saturday and Sunday', title: 'Visit Asha', start: jan(16, 9), now: wed);
      expect(plan('visit Asha this Saturday and Sunday', now: wed).alsoOn, [jan(17, 9)]);
      expectPlan('exams next Monday and Tuesday', title: 'Exams', start: jan(18, 9), now: wed);
      expect(plan('exams next Monday and Tuesday', now: wed).alsoOn, [jan(19, 9)]);
      expectPlan("Meera's wedding on Saturday and Sunday", title: "Meera's wedding", start: jan(16, 9), now: wed);
      expectPlan('Goa trip from Friday to Sunday', title: 'Goa trip', start: jan(15, 9), now: wed);
      expect(plan('Goa trip from Friday to Sunday', now: wed).alsoOn, isEmpty);
      expect(readSpokenPlan('move the meeting from Monday to Tuesday', now: wed), isNull);
      expect(readSpokenPlan('shift the call from Monday to Friday', now: wed), isNull);
      expectPlan('move the sofa on Sunday', title: 'Move the sofa', start: jan(17, 9), now: wed);
      expectPlan('sit in the sun on Saturday', title: 'Sit in the sun', start: jan(16, 9), now: wed);
      expectPlan('dry the clothes in the sun on Sunday', title: 'Dry the clothes in the sun', start: jan(17, 9), now: wed);
      expect(plan('sit in the sun on Saturday', now: wed).alsoOn, isEmpty);
      expectPlan('gym on sat and sun', title: 'Gym', start: jan(16, 9), now: wed);
      expect(plan('gym on sat and sun', now: wed).alsoOn, [jan(17, 9)]);
      expectPlan('every Saturday and Sunday walk', title: 'Walk', repeat: const PlanRepeat.weekends(), now: wed);
    });

    // "Tonight" at an hour already gone in the small hours is the next
    // night's.
    test('"tonight" at an hour gone in the small hours is the next one', () {
      DateTime jan(int day, int hour, [int minute = 0]) => DateTime(2027, 1, day, hour, minute);
      expectPlan('remind me tonight at 2 to take the clothes in',
          title: 'Take the clothes', start: jan(14, 2), now: jan(13, 3, 30));
      expectPlan('remind me tonight at 12:30 to lock the door', start: jan(14, 0, 30), now: jan(13, 0, 45));
      expectPlan('at 1 tonight remind me to lock the door', start: jan(14, 1), now: jan(13, 2));
      expectPlan('remind me at 2 tonight to check the oven', start: jan(14, 2), now: jan(13, 2, 30));
      expectPlan('tonight at 1 call Asha', title: 'Call Asha', start: jan(14, 1), now: jan(13, 1, 30));
      // Still ahead, it is this night's.
      expectPlan('remind me tonight at 2 to take the clothes in', start: jan(13, 2), now: jan(13, 1, 30));
    });

    // An alarm or a reminder asked for in other words, in English or Hindi.
    test('"I want an alarm", "give me a reminder" and "ka alarm laga do" ask', () {
      final wed = DateTime(2027, 1, 13, 10);
      DateTime jan(int day, int hour) => DateTime(2027, 1, day, hour);
      expectPlan('I want an alarm at 6 tomorrow', title: 'Alarm', start: jan(14, 6), now: wed);
      expectPlan('I need an alarm for 5 am', title: 'Alarm', start: jan(14, 5), now: wed);
      expectPlan('give me a reminder at 7 to take medicine', title: 'Take medicine', start: jan(13, 19), now: wed);
      expectPlan('subah 6 baje ka alarm laga do', title: 'Alarm', start: jan(14, 6), now: wed);
      expectPlan('kal subah 6 baje ka alarm laga do', title: 'Alarm', start: jan(14, 6), now: wed);
      for (final text in ['I want an alarm clock', 'I need a reminder', 'the alarm did not ring at 6', 'I need an alarm']) {
        expect(readSpokenPlan(text, now: wed), isNull, reason: text);
      }
    });

    test('a long list is split quickly', () {
      final text = List.filled(600, 'apple and').join(' ');
      final watch = Stopwatch()..start();
      planParts(text);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    });
  });
}
