// Every voice example the README, docs/PLAN.md and What's new give, read
// the way they say it is. A change to the reader that breaks one of these
// breaks a promise the app makes.
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/voice_intents.dart';

/// Monday 21 December 2026, 10 in the morning.
final _monday = DateTime(2026, 12, 21, 10);

/// A day with two meals, a workout and a walk planned.
const _day = [
  VoicePlanItem('Breakfast', iconKey: 'meal', category: KCategory.meal),
  VoicePlanItem('Lunch', iconKey: 'meal', category: KCategory.meal),
  VoicePlanItem('Strength training', iconKey: 'gym', category: KCategory.workout),
  VoicePlanItem('Evening walk', iconKey: 'walk', category: KCategory.workout),
];

List<VoiceIntent> _read(String text, {List<VoicePlanItem> plan = _day, DateTime? at}) =>
    parseUtterance(text, context: VoiceContext(plan: plan, now: at ?? _monday));

List<String> _said(String text, {List<VoicePlanItem> plan = _day}) => [for (final i in _read(text, plan: plan)) i.summary];

ScheduleIntent _plan(String text, {DateTime? at}) => _read(text, plan: const [], at: at).single as ScheduleIntent;

void main() {
  test('logs', () {
    const said = {
      'prank two glassess of water': ['+500 ml water'],
      'drank 500 ml water and had 2 eggs': ['+500 ml water', '2 eggs · 13 g protein'],
      'had 2 eggs and a roti': ['2 eggs, 1 roti · 16 g protein'],
      '3 sets of 12 push-ups': ['Push-ups 3 × 12'],
      'do glass paani piya': ['+500 ml water'],
      'ek kela khaya': ['1 kela · 1 g protein'],
      'doodh piya': ['Doodh · 8 g protein'],
      'jogged 3 km': ['Running 3 km · 18 min'],
      '12 surya namaskars': ['Surya namaskar 12 reps'],
      'played badminton for an hour': ['Badminton 60 min'],
      'played cricket for 2 hours': ['Cricket 120 min'],
    };
    said.forEach((text, chips) => expect(_said(text), chips, reason: text));
  });

  test('mealtime first: one lunch', () {
    final lunch = _read('for lunch I had dal and rice').single as MealIntent;
    expect((lunch.slot, lunch.summary), ('Lunch', 'Dal, rice · 13 g protein'));
  });

  test('done, said simply', () {
    const said = {
      'gym done': 'Strength training done',
      'gym ho gaya': 'Strength training done',
      'finished my walk': 'Evening walk done',
      'ate lunch': 'Lunch done',
      'meditation completed': 'Meditation done · added to today',
      'meditated for 15 minutes': 'Meditation done · 15 min · added to today',
    };
    said.forEach((text, chip) => expect(_said(text), [chip], reason: text));
    expect(_said('had dinner', plan: const []), ['Dinner done · added to today']);
  });

  test('talk that logs nothing', () {
    for (final text in [
      'my target is 3 litres of water',
      'watched a cricket match',
      'drink 3 litres of water daily',
      'did I drink water today?',
      'water the plants',
      'kal paani piya',
    ]) {
      expect(_read(text).every((i) => i is UnknownIntent), isTrue, reason: text);
    }
    expect(_said('had 2 eggs, nothing else'), ['2 eggs · 13 g protein']);
    // An errand is a plan, never food eaten.
    expect(_read('pick up milk and eggs').single, isA<ScheduleIntent>());
  });

  test('plans', () {
    const said = {
      'remind me to call mom at 7': 'Call mom · today 7:00 PM',
      'remind me to call mom at 8 pm': 'Call mom · today 8:00 PM',
      'meeting tomorrow at 10 for 30 minutes': 'Meeting · tomorrow 10:00 AM',
      'gym every weekday at 6 am': 'Gym · weekdays 6:00 AM',
      'dentist on Friday at 4, remind me 15 minutes before': 'Dentist · Fri 25 Dec 4:00 PM',
      'every Monday and Thursday call Asha at 5': 'Call Asha · Mon, Thu 5:00 PM',
      'meeting with Kabir tomorrow 3 to 5': 'Meeting with Kabir · tomorrow 3:00 PM',
      'call Asha tomorrow morning 7': 'Call Asha · tomorrow 7:00 AM',
      'remind me kal subah 7 baje to call Asha': 'Call Asha · tomorrow 7:00 AM',
      'remind me to go to bed at 11': 'Go to bed · today 11:00 PM',
      'breakfast tomorrow at 12': 'Breakfast · tomorrow 12:00 PM',
    };
    said.forEach((text, chip) => expect(_plan(text).summary, chip, reason: text));
    expect(_said('visit Asha this Saturday and Sunday', plan: const []), ['Visit Asha · Sat 26 Dec', 'Visit Asha · Sun 27 Dec']);
    expect(_plan('kal subah 6 baje utha do').summary, 'Wake up · tomorrow 6:00 AM');
    expect(_plan('remind me to call mom at 7').alertBefore, 0, reason: 'an alert on time');
    expect(_plan('meeting tomorrow at 10 for 30 minutes').minutes, 30);
    expect(_plan('dentist on Friday at 4, remind me 15 minutes before').alertBefore, 15);
    expect(_plan('meeting with Kabir tomorrow 3 to 5').minutes, 120);
    expect(_plan('work from 9 to 5 tomorrow').minutes, 480, reason: 'eight hours');
    expect(_plan('meeting at 9', at: DateTime(2026, 12, 21, 7)).summary, 'Meeting · today 9:00 AM');
    expect(_plan('wake me at 6', at: DateTime(2026, 12, 21, 22)).summary, 'Wake up · tomorrow 6:00 AM');
    // Just after midnight, tomorrow is the coming day.
    expect(_plan('remind me tomorrow at 7 to call Asha', at: DateTime(2026, 12, 22, 0, 30)).start, DateTime(2026, 12, 22, 7));
  });

  test('said without a time, a plan shows its day and waits for one', () {
    for (final (text, day) in [('call the plumber tomorrow', 'tomorrow'), ('call the plumber', 'today')]) {
      final p = _plan(text);
      expect((p.timeSaid, p.summary), (false, 'Call the plumber · $day'), reason: text);
    }
  });
}
