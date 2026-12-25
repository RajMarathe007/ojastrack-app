import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/food_book.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/domain/voice_intents.dart';

/// A day like the owner's: a plan, study tracks, exercises and saved meals.
const ctx = VoiceContext(
  activities: [
    'Gym',
    'Morning walk',
    'Meditate',
    'Read 20 pages',
    'Journal',
    'Take vitamins',
    'Lunch',
    'Plan tomorrow',
    'Drink water and stretch',
  ],
  tracks: ['Go backend', 'DSA', 'System design', 'Flutter'],
  exercises: ['Bench press', 'Incline dumbbell press', 'Push-ups'],
  meals: [
    KnownMeal('Protein oats', proteinG: 32, kcal: 450),
    KnownMeal('Dal and rice', proteinG: 14, kcal: 380),
  ],
);

List<String> summaries(String text) => [for (final i in parseUtterance(text, context: ctx)) i.summary];

/// One of your foods, as the foods table keeps it.
FoodItemRow _yourFood(String name) => FoodItemRow(
      id: 'own-$name',
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
      name: name,
      liquid: false,
      protein: 4,
      servingG: 150,
      hidden: false,
    );

/// Utterances and what each must come back as, one chip per entry.
const _cases = <String, Map<String, List<String>>>{
  'water': {
    'drank 500 ml water': ['+500 ml water'],
    'drank a glass of water': ['+250 ml water'],
    'drank two glasses': ['+500 ml water'],
    'a bottle of water': ['+1,000 ml water'],
    'drank half a bottle of water': ['+500 ml water'],
    'one and a half litres of water': ['+1,500 ml water'],
    'half a litre of water': ['+500 ml water'],
    'drank a litre and a half of water': ['+1,500 ml water'],
    'two hundred and fifty ml water': ['+250 ml water'],
    'drank 2 litres of water today': ['+2,000 ml water'],
    'drank 750 ml': ['+750 ml water'],
    'water 500': ['+500 ml water'],
    'water two glasses': ['+500 ml water'],
    'log 500 ml water': ['+500 ml water'],
    'drank point five litres of water': ['+500 ml water'],
    'drank .5 litre of water': ['+500 ml water'],
    'drank about 2.50 litres of water': ['+2,500 ml water'],
    'water about 500': ['+500 ml water'],
    // Coconut water, and water with seeds soaked in it, are still water.
    'drank a glass of coconut water': ['+250 ml water'],
    'drank nariyal pani': ['+250 ml water'],
    'drank a glass of chia seed water': ['+250 ml water'],
    // The water sizes by name, as the app has them.
    'drank a small glass of water': ['+150 ml water'],
    'drank a mug of water': ['+300 ml water'],
    'drank 2 small bottles of water': ['+1,000 ml water'],
    'drank a sports bottle': ['+750 ml water'],
    'drank a big glass of water': ['+350 ml water'],
    // An amount in ml or litres is what was drunk, whatever it came in.
    'drank 500 ml of water from my bottle': ['+500 ml water'],
    // With a count of them before it, that much is in each.
    'drank 2 glasses of 250 ml': ['+500 ml water'],
    'drank 2 bottles of 500 ml water': ['+1,000 ml water'],
    'drank 2 sports bottles of 750 ml water': ['+1,500 ml water'],
    'drank half a bottle of 1 litre': ['+500 ml water'],
  },
  'times of day are not amounts': {
    'drank water at 5 pm': ['+250 ml water'],
    'drank water at seven pm': ['+250 ml water'],
    'drank a glass of water at 7:30': ['+250 ml water'],
    'drank a glass of water at 7.30': ['+250 ml water'],
    'drank water at 7': ['+250 ml water'],
    'drank 1.5 litres by 11 am': ['+1,500 ml water'],
    'had 2 rotis at 1:30': ['2 rotis · 6 g protein'],
    'at 7 am had 2 eggs': ['2 eggs · 13 g protein'],
    'bench press at 12.50 kg 3 sets of 8': ['Bench press 3 × 8 · 12.5 kg'],
    // Two times after studying are how long it took.
    'studied dsa from 7 to 8': ['60 min study · DSA'],
  },
  'speech slips': {
    'drank to glasses of water': ['+500 ml water'],
    'Drank too glasses': ['+500 ml water'],
    'drank tree glasses of water': ['+750 ml water'],
    'drank for glasses of water': ['+1,000 ml water'],
    'had doll chawal': ['Dal, chawal · 13 g protein'],
    'ate 4 idlies': ['4 idlis · 8 g protein'],
    'had 3 chapathis': ['3 chapatis · 10 g protein'],
    'had a glass of lassie': ['1 glass of lassi · 8 g protein'],
  },
  'meals': {
    'had 2 eggs and a roti': ['2 eggs, 1 roti · 16 g protein'],
    'had dal chawal and two rotis': ['Dal, chawal, 2 rotis · 19 g protein'],
    'ate poha for breakfast': ['Poha · 5 g protein'],
    'had a bowl of rajma and rice for lunch': ['1 bowl of rajma, rice · 16 g protein'],
    'had 200 grams paneer': ['200 g paneer · 36 g protein'],
    'had three idlis and a cup of sambar': ['3 idlis, 1 cup of sambar · 11 g protein'],
    'had upma': ['Upma · 6 g protein'],
    'had curd rice': ['Curd, rice · 9 g protein'],
    'drank chaas': ['Chaas · 3 g protein'],
    'had masala dosa': ['Masala dosa · 3 g protein'],
    'had a bowl of khichdi': ['1 bowl of khichdi · 11 g protein'],
    'had 2 parathas with curd': ['2 parathas, curd · 16 g protein'],
    'had half a plate of biryani': ['½ plate of biryani · 12 g protein'],
    'had two and a half rotis': ['2½ rotis · 8 g protein'],
    'half a cup of dal': ['½ cup of dal · 5 g protein'],
    'had a hundred and fifty grams of chicken': ['150 g chicken · 41 g protein'],
    'had sixty grams of soya chunks': ['60 g soya chunks · 31 g protein'],
    'had a glass of milk with 2 scoops of whey': ['1 glass of milk, 2 scoops of whey · 55 g protein'],
    'had a bowl of oats with milk and a banana': ['1 bowl of oats, milk, 1 banana · 15 g protein'],
    'had bread and butter': ['Bread, butter · 7 g protein'],
    'had black coffee': ['Black coffee'],
    // Chutney is a food of its own now, with a little protein.
    'ate rice and coconut chutney': ['Rice, coconut chutney · 6 g protein'],
    'add 2 eggs': ['2 eggs · 13 g protein'],
    'ate 6 pani puris': ['6 pani puris'],
    'had 2 samosas': ['2 samosas · 8 g protein'],
    'had 2 aloo samosas': ['2 aloo samosas · 8 g protein'],
    'ate vada pav': ['Vada, pav · 7 g protein'],
    'ate 3 dates': ['3 dates'],
    'had dates': ['Dates'],
    'dates for breakfast': ['Dates'],
    'ate for dates': ['4 dates'],
    '3 dates and 10 almonds': ['3 dates, 10 almonds · 3 g protein'],
    'ate a date': ['1 date'],
    'ate pumpkin seeds': ['Pumpkin seeds · 5 g protein'],
    'had a glass of lauki juice': ['1 glass of lauki juice · 2 g protein'],
    'drank 2 glasses of cold drink': ['2 glasses of cold drink'],
  },
  'saved meals': {
    'had my protein oats': ['Protein oats · 32 g protein'],
    'two servings of protein oats': ['2 × Protein oats · 64 g protein'],
    'had dal and rice': ['Dal and rice · 14 g protein'],
  },
  'workouts': {
    'did 3 sets of 12 push-ups': ['Push-ups 3 × 12'],
    'did three sets of twelve push ups': ['Push-ups 3 × 12'],
    'bench press 3 sets of 8 at 60 kg': ['Bench press 3 × 8 · 60 kg'],
    '3 x 10 squats with 80 kg': ['Back squat 3 × 10 · 80 kg'],
    'deadlift 100 kg 5 reps 3 sets': ['Deadlift 3 × 5 · 100 kg'],
    'did 4 sets of 8 lat pulldown at 50 kg': ['Lat pulldown 4 × 8 · 50 kg'],
    'benched 70 kg for 5 reps': ['Bench press 5 reps · 70 kg'],
    'did 10 pull ups': ['Pull-ups 10 reps'],
    'squats 20': ['Back squat 20 reps'],
    'did 50 burpees': ['Burpees 50 reps'],
    'plank for 60 seconds 3 sets': ['Plank 3 × 1 min'],
    'ran 5 km in 30 minutes': ['Running 5 km · 30 min'],
    'ran five kilometres': ['Running 5 km · 30 min'],
    'ran 3 miles': ['Running 4.8 km · 28 min 48 s'],
    'cycled 20 km': ['Cycling 20 km · 60 min'],
    'swam for half an hour': ['Swimming 30 min'],
    'walked for 40 minutes': ['Brisk walk 40 min'],
    'walked 5000 steps': ['Brisk walk 3.8 km · 41 min 48 s'],
    'did 15 minutes of skipping': ['Jump rope 15 min'],
    'did yoga for 30 minutes': ['Yoga 30 min'],
    'did a 45 minute workout': ['Workout 45 min'],
    'gym for an hour': ['Workout 60 min'],
  },
  'study': {
    'studied channels for 45 minutes': ['45 min study · channels'],
    'studied go backend for an hour': ['60 min study · Go backend'],
    'studied go backend channels for forty five minutes': ['45 min study · Go backend · channels'],
    'revised dsa for 30 minutes': ['30 min revision · DSA'],
    'practised system design for one and a half hours': ['90 min practice · System design'],
    'practiced dsa problems for 40 mins': ['40 min practice · DSA · problems'],
    'I studied DSA for 1 hr 30 min': ['90 min study · DSA'],
    'studied for 2 hours': ['120 min study'],
    'studied dsa': ['30 min study · DSA'],
    'read about goroutines for 20 minutes': ['20 min study · goroutines'],
  },
  'weight': {
    'weight 72.4': ['Weight 72.4 kg'],
    'weighed 72.4 kg this morning': ['Weight 72.4 kg'],
    'my weight is seventy two point four': ['Weight 72.4 kg'],
    'weight seventy one point eight': ['Weight 71.8 kg'],
    'i weigh 73 kilos': ['Weight 73 kg'],
    'weighed in at 72 kg': ['Weight 72 kg'],
    'my weight is 160 pounds': ['Weight 72.6 kg'],
    'I am 72 kg': ['Weight 72 kg'],
  },
  'done': {
    'done with gym': ['Gym done'],
    'gym done': ['Gym done'],
    'gym session done': ['Gym done'],
    "I'm done with my workout": ['Gym done'],
    'went to the gym': ['Gym done'],
    'done with meditation': ['Meditate done'],
    'meditated for 10 minutes': ['Meditate done'],
    'finished my morning walk': ['Morning walk done'],
    'walked': ['Morning walk done'],
    'journal done': ['Journal done'],
    'finished reading': ['Read 20 pages done'],
    'mark vitamins as done': ['Take vitamins done'],
    'took my vitamins': ['Take vitamins done'],
    'had lunch': ['Lunch done'],
    'plan tomorrow done': ['Plan tomorrow done'],
    'drink water and stretch done': ['Drink water and stretch done'],
    'done with gym and meditation': ['Gym done', 'Meditate done'],
  },
  'several in one sentence': {
    'drank a glass of water and ate 2 bananas': ['+250 ml water', '2 bananas · 3 g protein'],
    'drank a glass of water then did 20 push ups': ['+250 ml water', 'Push-ups 20 reps'],
    'drank 3 glasses of water and 1 cup of chai': ['+750 ml water', '1 cup of chai · 2 g protein'],
    'Drank 2 glasses of water. Ate 2 rotis with dal!': ['+500 ml water', '2 rotis, dal · 15 g protein'],
    'studied for 45 mins and then had lunch': ['45 min study', 'Lunch done'],
    'had 2 eggs and a roti then studied dsa for an hour': ['2 eggs, 1 roti · 16 g protein', '60 min study · DSA'],
    'weight 72.4, drank a litre of water and done with gym': ['Weight 72.4 kg', '+1,000 ml water', 'Gym done'],
    'studied flutter for half an hour, then revised dsa for 20 minutes': [
      '30 min study · Flutter',
      '20 min revision · DSA',
    ],
    'did 3 sets of 10 bench press at 60 kilos and 3 sets of 12 incline dumbbell press': [
      'Bench press 3 × 10 · 60 kg',
      'Incline dumbbell press 3 × 12',
    ],
    'did 20 squats then 15 lunges': ['Back squat 20 reps', 'Lunges 15 reps'],
    'did 3 sets of squats, 80 kg': ['Back squat 3 × 6 · 80 kg'],
    'bench press 3 sets of 8 and 60 kg': ['Bench press 3 × 8 · 60 kg'],
    'did 3 sets of squats then weight 72.4': ['Back squat 3 × 6', 'Weight 72.4 kg'],
    'drank a glass of water and i need to study more': ['+250 ml water', 'Not sure about “i need to study more”'],
  },
};

/// Things said near the phone that must not log anything.
const _nothing = [
  'the weather is nice',
  'call mom tomorrow',
  'hello',
  'thank you',
  'cancel',
  "what's the weather like",
  'remind me to call mom',
  'set an alarm for 6',
  "i'm feeling tired",
  'i want to lose weight',
  'my goal weight is 70',
  'i lost 2 kg',
  'how much water did i drink',
  'i need to drink more water',
  "i didn't drink water",
  'not done with gym',
  'running late',
  'i ran out of milk',
  "i'm walking to the store",
  'buy milk and eggs',
  'i forgot to drink water',
  'remember to drink water',
  'trying to drink more water',
  'had pani puri',
  'drank 10 litres of water',
  // Dates that aren't eaten.
  'set the dates',
  'save the dates',
  'update dates',
  'set the trip dates',
  'went out for dates',
  'i have two dates this week',
  'had a date with her',
];

void main() {
  for (final MapEntry(key: group_, value: cases) in _cases.entries) {
    group(group_, () {
      for (final MapEntry(key: said, value: want) in cases.entries) {
        test(said, () => expect(summaries(said), want));
      }
    });
  }

  group('nothing to log', () {
    for (final said in _nothing) {
      test(said, () {
        final got = parseUtterance(said, context: ctx);
        expect(got, isNotEmpty);
        expect(got.every((i) => i is UnknownIntent), isTrue, reason: '$got');
      });
    }

    test('empty or filler-only speech gives nothing at all', () {
      expect(parseUtterance(''), isEmpty);
      expect(parseUtterance('   '), isEmpty);
      expect(parseUtterance('um uh okay'), isEmpty);
    });
  });

  group('with the time known', () {
    // As the app reads speech: plans can be read too (Monday 21 December
    // 2026, 10:00), and every log above must stay the same.
    final timed = ctx.withNow(DateTime(2026, 12, 21, 10));
    for (final MapEntry(key: group_, value: cases) in _cases.entries) {
      for (final MapEntry(key: said, value: want) in cases.entries) {
        test('$group_: $said', () => expect([for (final i in parseUtterance(said, context: timed)) i.summary], want));
      }
    }

    // These ask for something later: now they are plans, and still nothing is logged.
    const plans = {'call mom tomorrow', 'remind me to call mom', 'set an alarm for 6', 'remember to drink water'};
    for (final said in _nothing) {
      test('nothing to log: $said', () {
        final got = parseUtterance(said, context: timed);
        if (plans.contains(said)) {
          expect(got.single, isA<ScheduleIntent>());
        } else {
          expect(got, isNotEmpty);
          expect(got.every((i) => i is UnknownIntent), isTrue, reason: '$got');
        }
      });
    }
  });

  group('what the intents carry', () {
    test('water carries ml, and the named amounts are the usual ones', () {
      expect(glassMl, 250);
      expect(bottleMl, 1000);
      final w = parseUtterance('drank a bottle of water').single as WaterIntent;
      expect(w.ml, bottleMl);
      expect(w.withMl(300).summary, '+300 ml water');
    });

    test('water without an amount is the amount you usually log', () {
      const mine = VoiceContext(usualWaterMl: 300);
      expect((parseUtterance('drank water', context: mine).single as WaterIntent).ml, 300);
      expect((parseUtterance('drank water').single as WaterIntent).ml, glassMl);
    });

    test('a meal carries its foods, grams, protein and calories', () {
      final m = parseUtterance('had 2 eggs and a roti').single as MealIntent;
      expect(m.items.map((i) => i.food!.name), ['egg', 'roti']);
      expect(m.items.map((i) => i.grams), [100, 40]);
      expect(m.items.first.amount, 2);
      expect(m.proteinG, 16);
      expect(m.kcal, 249); // 2 eggs 143 + one 40 g roti 106
      expect(m.description, '2 eggs, 1 roti');
      expect(m.slot, isNull);
    });

    test('a meal remembers the slot you named', () {
      expect((parseUtterance('ate poha for breakfast').single as MealIntent).slot, 'Breakfast');
      expect((parseUtterance('had rajma chawal for lunch').single as MealIntent).slot, 'Lunch');
      expect((parseUtterance('had 2 rotis and dal for dinner').single as MealIntent).slot, 'Dinner');
      expect((parseUtterance('had a banana as a snack').single as MealIntent).slot, 'Snack');
    });

    test('changing an amount works the numbers out again', () {
      final m = parseUtterance('had 2 eggs').single as MealIntent;
      final three = m.items.single.withAmount(3);
      expect(three.label, '3 eggs');
      expect(three.grams, 150);
      expect(three.proteinG, closeTo(18.9, 0.01));
    });

    test('food the list does not know is kept, without an estimate', () {
      final m = parseUtterance('ate 2 gulab jamuns').single as MealIntent;
      final item = m.items.single;
      expect(item.food, isNull);
      expect(item.estimated, isFalse);
      expect(item.label, '2 gulab jamuns');
      expect(item.withProtein(4).proteinG, 4);
    });

    test('a dish named after a food is the dish', () {
      final samosas = (parseUtterance('had 2 aloo samosas').single as MealIntent).items;
      expect(samosas.map((i) => (i.food?.name, i.amount)), [('samosa', 2)]);
      final juice = (parseUtterance('had a glass of lauki juice').single as MealIntent).items.single;
      expect((juice.food?.name, juice.kcal), ('vegetable juice', 50));
      for (final said in ['drank a glass of karele ka juice', 'had cucumber juice']) {
        final items = (parseUtterance(said).single as MealIntent).items;
        expect(items.map((i) => i.food?.name), ['vegetable juice'], reason: said);
      }
      final vadaPav = (parseUtterance('ate vada pav').single as MealIntent).items;
      expect(vadaPav.map((i) => i.food?.name), ['potato vada', 'pav']);
    });

    test('dates and the like are food only when you are eating them', () {
      List<String> meals(String said) => [
            for (final i in parseUtterance(said, context: ctx))
              if (i is MealIntent) i.summary,
          ];
      expect(meals('had oats, then set the dates'), ['Oats · 5 g protein']);
      expect(meals('ate oats and set the dates'), ['Oats · 5 g protein']);
      expect(meals('ate oats and dates'), ['Oats, dates · 6 g protein']);
    });

    test('one of a food the list names in the plural is said in the singular', () {
      MealItem only(String said) => (parseUtterance(said).single as MealIntent).items.single;
      expect(only('had dates').withAmount(1).label, '1 date');
      expect(only('had dates').withAmount(2).label, '2 dates');
      expect(only('had strawberries').withAmount(1).label, '1 strawberry');
      expect(only('had almonds').withAmount(1).label, '1 almond');
      expect(only('ate pumpkin seeds').label, 'pumpkin seeds');
    });

    test('your foods with "with" or "plus" in their names stay whole', () {
      final foods = FoodBook.of([_yourFood('Curd with sugar'), _yourFood('Oats plus whey')]);
      final context = VoiceContext(foods: foods);
      final m = parseUtterance('ate curd with sugar', context: context).single as MealIntent;
      expect(m.items.map((i) => i.food?.name), ['Curd with sugar']);
      final two = parseUtterance('had oats plus whey with a banana', context: context).single as MealIntent;
      expect(two.items.map((i) => i.food?.name), ['Oats plus whey', 'banana']);
    });

    test('a name with nothing left to match is left out', () {
      const exercises = VoiceContext(exercises: ['सूर्य नमस्कार']);
      expect((parseUtterance('weighed 72 kg', context: exercises).single as WeightIntent).kg, 72);
      expect((parseUtterance('ran 5 km', context: exercises).single as WorkoutIntent).exercise, 'Running');
      expect((parseUtterance('did 20 push-ups', context: exercises).single as WorkoutIntent).exercise, 'Push-ups');

      const meals = VoiceContext(meals: [KnownMeal('दाल चावल', proteinG: 12)]);
      expect((parseUtterance('drank 2 glasses of water', context: meals).single as WaterIntent).ml, 500);
      final eggs = parseUtterance('ate 2 eggs', context: meals).single as MealIntent;
      expect(eggs.items.map((i) => i.food?.name), ['egg']);

      const tracks = VoiceContext(tracks: ['गणित']);
      expect(parseUtterance('ran for 30 minutes', context: tracks).single, isA<WorkoutIntent>());
      final study = parseUtterance('studied for 30 minutes', context: tracks).single as StudyIntent;
      expect((study.track, study.minutes), (null, 30));
    });

    test('a workout carries the exercise, sets, reps, weight, distance and time', () {
      final lift = parseUtterance('bench press 3 sets of 8 at 60 kg', context: ctx).single as WorkoutIntent;
      expect((lift.exercise, lift.kind, lift.sets, lift.reps, lift.kg), ('Bench press', ExerciseKind.weighted, 3, 8, 60));
      final run = parseUtterance('ran 5 km in 30 minutes').single as WorkoutIntent;
      expect((run.exercise, run.kind, run.km, run.minutes), ('Running', ExerciseKind.timed, 5, 30));
      final push = parseUtterance('did 20 push ups').single as WorkoutIntent;
      expect((push.kind, push.sets, push.reps, push.kg), (ExerciseKind.bodyweight, 1, 20, null));
    });

    test('your own exercise names win over the library', () {
      const mine = VoiceContext(exercises: ['Kettlebell goblet squat']);
      final w = parseUtterance('kettlebell goblet squat 3 sets of 10 with 16 kg', context: mine).single as WorkoutIntent;
      expect(w.exercise, 'Kettlebell goblet squat');
    });

    test('study carries the track, the topic, the minutes and the mode', () {
      final s = parseUtterance('revised go backend channels for 25 minutes', context: ctx).single as StudyIntent;
      expect((s.track, s.topic, s.minutes, s.mode), ('Go backend', 'channels', 25, FocusMode.revise));
      final dsa = parseUtterance('practised dsa for an hour', context: ctx).single as StudyIntent;
      expect((dsa.track, dsa.mode), ('DSA', FocusMode.practise));
      expect(dsa.copyWith(minutes: 45).summary, '45 min practice · DSA');
    });

    test('a weigh-in carries kg', () {
      expect((parseUtterance('weight 72.4').single as WeightIntent).kg, 72.4);
      expect(parseUtterance('weight 7').single, isA<UnknownIntent>());
    });

    test('done carries the title as it is in your plan', () {
      expect((parseUtterance('done with meditation', context: ctx).single as DoneIntent).activity, 'Meditate');
      // With nothing planned, a kind of activity the app knows is added to
      // today. Anything else is not understood.
      final gym = parseUtterance('done with gym').single as DoneIntent;
      expect((gym.activity, gym.planned), ('Gym', false));
      expect(parseUtterance('done with journal').single, isA<UnknownIntent>());
    });
  });

  group('tidying speech', () {
    test('numbers said as words become digits', () {
      expect(normalizeSpeech('seventy two point four'), '72.4');
      expect(normalizeSpeech('a hundred and fifty grams'), '150 g');
      expect(normalizeSpeech('one and a half litres'), '1.5 litre');
      expect(normalizeSpeech('two thousand five hundred ml'), '2500 ml');
    });

    test('slips and spellings are fixed', () {
      expect(normalizeSpeech('Drank to glasses'), 'drank 2 glasses');
      expect(normalizeSpeech('chapathi and doll'), 'chapati and dal');
    });

    test('amounts are written the way the chips show them', () {
      expect(fmtAmount(0.5), '½');
      expect(fmtAmount(1.5), '1½');
      expect(fmtAmount(2), '2');
      expect(fmtAmount(2.4), '2.4');
      expect(pluralOf('idli'), 'idlis');
      expect(pluralOf('sandwich'), 'sandwiches');
      expect(pluralOf('potato'), 'potatoes');
      expect(pluralOf('sweet potato'), 'sweet potatoes');
      expect(pluralOf('momo'), 'momos');
      expect(pluralOf('burrito'), 'burritos');
    });
  });
}
