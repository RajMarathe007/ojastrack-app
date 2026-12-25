import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/voice_intents.dart';

/// The starter day of someone moderately active, as the plan keeps it.
const _starter = VoiceContext(plan: [
  VoicePlanItem('Wake up & hydrate', iconKey: 'wake', category: KCategory.routine),
  VoicePlanItem('Mobility & stretch', iconKey: 'stretch', category: KCategory.routine),
  VoicePlanItem('Breakfast', iconKey: 'meal', category: KCategory.meal),
  VoicePlanItem('Deep work', iconKey: 'focus', category: KCategory.focus),
  VoicePlanItem('Lunch', iconKey: 'meal', category: KCategory.meal),
  VoicePlanItem('Snack', iconKey: 'meal', category: KCategory.meal),
  VoicePlanItem('Strength training', iconKey: 'gym', category: KCategory.workout),
  VoicePlanItem('Dinner', iconKey: 'meal', category: KCategory.meal),
  VoicePlanItem('Read 20 pages', iconKey: 'read', category: KCategory.focus),
  VoicePlanItem('Wind down', iconKey: 'winddown', category: KCategory.routine),
  VoicePlanItem('Lights out', iconKey: 'sleep', category: KCategory.routine),
]);

/// A plan whose workout is a walk.
const _walker = VoiceContext(plan: [
  VoicePlanItem('Evening walk', iconKey: 'walk', category: KCategory.workout),
]);

List<String> _said(String text, [VoiceContext context = const VoiceContext()]) =>
    [for (final i in parseUtterance(text, context: context)) i.summary];

bool _nothing(String text, [VoiceContext context = const VoiceContext()]) =>
    parseUtterance(text, context: context).every((i) => i is UnknownIntent);

/// What is read from [text] said at [now]; a plan shows as "plan: " and its
/// title, as the time it gets is for the plan tests.
List<String> _saidAt(String text, DateTime now, [VoiceContext context = const VoiceContext()]) => [
      for (final i in parseUtterance(text, context: context.withNow(now)))
        if (i is ScheduleIntent) 'plan: ${i.title}' else i.summary,
    ];

void main() {
  group('words the phone misheard', () {
    // What the phone heard, and what was said.
    const heard = {
      'Prank two glassess of water': 'drank 2 glasses of water',
      'prank 2 glasses of walter': 'drank 2 glasses of water',
      'Prank two glassess of Walter': 'drank 2 glasses of water',
      'I drank to glasses of waiter': 'drank 2 glasses of water',
      'drank 2 glasses of watter': 'drank 2 glasses of water',
      'Prank two classes of water': 'drank 2 glasses of water',
      'drank 2 classes': 'drank 2 glasses',
      'drank a bottel of water': 'drank a bottle of water',
      'had a glass of waiter': 'had a glass of water',
      'eight 2 eggs': 'ate 2 eggs',
      'had panner tikka': 'had paneer tikka',
      'ate chiken curry': 'ate chicken curry',
      'ate a sandwhich': 'ate a sandwich',
      'did 20 squads': 'did 20 squats',
      'I medicated for 15 minutes': 'I meditated for 15 minutes',
      'ate 2 bananna': 'ate 2 bananas',
      'ate rice and chiken curry': 'ate rice and chicken curry',
      'ate a big sandwhich': 'ate a big sandwich',
    };
    for (final MapEntry(key: misheard, value: meant) in heard.entries) {
      test('"$misheard" is read as "$meant"', () {
        expect(_nothing(meant), isFalse);
        expect(_said(misheard), _said(meant));
      });
    }

    // Everyday talk that sounds a little like a log.
    const talk = [
      'thank you',
      'frank called',
      'the waiter was rude',
      'the waiter brought 2 glasses',
      'I watched a movie',
      'rank 2 in class',
      'I had 2 classes today',
      'running late',
      'my goal is 70 kg',
      'my goal weight is 70',
      'had a meet with the team',
    ];
    for (final said in talk) {
      test('"$said" is left as it is', () => expect(_nothing(said), isTrue, reason: '${parseUtterance(said)}'));
    }

    // Words a letter or two from a food or an exercise, said with no food
    // or workout in mind.
    const nearFood = [
      'had a nice walk',
      'had a nice day at the gym',
      'had a bike ride',
      'had a 10 minute break',
      'had a lunch break',
      'had a tasty lunch',
      'sat on the sofa after lunch',
      'I sat idle for an hour after lunch',
      'had a chat after dinner',
      'I talked to mom for 20 minutes',
      'I was waiting for 20 minutes',
      'I was parking for 10 minutes',
      'talking on the phone for 30 minutes',
      'I was working in the garden for 2 hours',
      'went to the beach for 2 hours',
      'I went on a hike for 3 hours',
      'spent 30 minutes mowing the lawn',
      'I did sketching for 30 minutes',
      'my eyes were burning for 20 minutes',
      'I gave 2 tips',
    ];
    for (final said in nearFood) {
      test('"$said" is not made a food or a workout', () {
        expect(_nothing(said), isTrue, reason: '${parseUtterance(said)}');
      });
    }

    test('a dish the food list does not know is kept as said', () {
      for (final dish in ['kheer', 'kheema', 'burfi', 'fafda', 'avial', 'chakli', 'sheera', 'gajak', 'khaja']) {
        final meal = parseUtterance('ate $dish').single as MealIntent;
        expect(meal.items.single.name, dish);
      }
      expect((parseUtterance('ate fafda jalebi').single as MealIntent).items.single.name, 'fafda jalebi');
      expect((parseUtterance('ate bhaji').single as MealIntent).items.single.name, 'bhaji', reason: 'without "ate"');
    });

    test('a name is not a food unless it is what was eaten', () {
      expect((parseUtterance('ate maggie').single as MealIntent).items.single.name, 'maggi');
      expect(parseUtterance('had lunch with Maggie').whereType<MealIntent>(), isEmpty);
    });

    test('a drink the food list does not know stays the drink', () {
      final meal = parseUtterance('drank 2 glasses of cold drink').single as MealIntent;
      expect(meal.items.single.name, contains('cold drink'));
    });

    test('a saved meal counts only as whole words', () {
      const context = VoiceContext(meals: [KnownMeal('Wat', proteinG: 5, kcal: 100)]);
      expect(_said('drank 2 glasses of water', context), ['+500 ml water']);
      expect(_said('had wat', context), ['Wat · 5 g protein']);
      expect(_said('had 2 wats', context), ['2 × Wat · 10 g protein']);
    });
  });

  group('done, said by what it is', () {
    const ticks = {
      'gym done': 'Strength training done',
      'workout done': 'Strength training done',
      'I completed my workout': 'Strength training done',
      'I went to the gym': 'Strength training done',
      'did yoga': 'Mobility & stretch done',
      'did my stretching': 'Mobility & stretch done',
      'finished reading': 'Read 20 pages done',
      'read for 30 minutes': 'Read 20 pages done',
      'deep work done': 'Deep work done',
      'study session done': 'Deep work done',
      'I woke up': 'Wake up & hydrate done',
      'slept': 'Lights out done',
      'relaxed': 'Wind down done',
    };
    for (final MapEntry(key: said, value: done) in ticks.entries) {
      test('"$said" ticks off what the plan calls it', () => expect(_said(said, _starter), [done]));
    }

    test('a walk ticks off the walk, and the gym is not a walk', () {
      expect(_said('went for a walk', _walker), ['Evening walk done']);
      expect(_said('gym done', _walker), ['Gym done · added to today']);
    });

    test('mealtimes said with something done tick off the plan too', () {
      expect(_said('had breakfast and lunch', _starter), ['Breakfast done', 'Lunch done']);
      expect(_said('finished breakfast and lunch', _starter), ['Breakfast done', 'Lunch done']);
      expect(_said('breakfast and lunch done', _starter), ['Breakfast done', 'Lunch done']);
      expect(_said('gym done and lunch', _starter), ['Strength training done', 'Lunch done']);
      expect(_said('gym done, for lunch I had rice and dal', _starter),
          ['Strength training done', 'Rice, dal · 13 g protein']);
    });

    test('one thing done said twice is one chip', () {
      expect(_said('went to the gym and worked out'), ['Gym done · added to today']);
      expect(_said('gym done and gym done'), ['Gym done · added to today']);
      expect(_said('meditated for 10 minutes and meditation done'), ['Meditation done · 10 min · added to today']);
      expect(_said('I went to the gym, workout done', _starter), ['Strength training done']);
    });

    test('asked to complete it, the plan’s workout is ticked off, and nothing is added without one', () {
      expect(_said('complete my workout', _starter), ['Strength training done']);
      expect(_nothing('complete my workout'), isTrue);
    });

    test('a title said as the plan has it still wins', () {
      const context = VoiceContext(activities: ['Strength training', 'Gym']);
      expect(_said('gym done', context), ['Gym done']);
    });

    test('a plan known only by its titles is matched by them', () {
      expect(_said('gym done', const VoiceContext(activities: ['Morning workout'])), ['Morning workout done']);
    });
  });

  group('done with nothing planned for it', () {
    const added = {
      'gym done': 'Gym done · added to today',
      'done with gym': 'Gym done · added to today',
      'workout done': 'Workout done · added to today',
      'I completed my workout': 'Workout done · added to today',
      'I went to the gym': 'Gym done · added to today',
      'I meditated for 15 minutes': 'Meditation done · 15 min · added to today',
      'read for 30 minutes': 'Reading done · 30 min · added to today',
      'finished the book': 'Reading done · added to today',
      'deep work done': 'Deep work done · added to today',
    };
    for (final MapEntry(key: said, value: chip) in added.entries) {
      test('"$said" is added to today', () => expect(_said(said), [chip]));
    }

    test('one the plan does not have is added, even with a plan', () {
      expect(_said('I meditated for 15 minutes', _starter), ['Meditation done · 15 min · added to today']);
    });

    test('with numbers, a walk or yoga is still a workout', () {
      expect(_said('did yoga for 30 minutes'), ['Yoga 30 min']);
      expect(_said('walked for 40 minutes'), ['Brisk walk 40 min']);
    });

    test('without numbers too, a walk, a run, yoga or stretching is a workout', () {
      expect(_said('did yoga'), ['Yoga 10 min']);
      expect(_said('went for a walk'), ['Brisk walk 30 min']);
      expect(_said('went for a run'), ['Running 20 min']);
      expect(_said('did my stretching'), ['Stretching 10 min']);
      expect(_said('had 2 eggs and went for a run'), ['2 eggs · 13 g protein', 'Running 20 min']);
    });

    test('what the app has no kind for, or is not done yet, is not added', () {
      for (final said in ['done with journal', 'going to the gym', 'I will meditate', 'not done with gym', 'slept']) {
        expect(_nothing(said), isTrue, reason: said);
      }
    });

    test('a question, or a book that was not read, adds nothing', () {
      for (final said in [
        'is the gym done',
        'is my workout done',
        'are you done',
        'I took my books',
        'check the book',
        'the book is over',
      ]) {
        expect(_nothing(said), isTrue, reason: said);
      }
    });

    test('one added carries its title and minutes, and both can change', () {
      final calm = parseUtterance('I meditated for 15 minutes').single as DoneIntent;
      expect((calm.activity, calm.planned, calm.minutes), ('Meditation', false, 15));
      expect(calm.copyWith(activity: 'Breathing', minutes: 20).summary, 'Breathing done · 20 min · added to today');
      expect((parseUtterance('gym done').single as DoneIntent).minutes, isNull);
      expect((parseUtterance('gym done', context: _starter).single as DoneIntent).planned, isTrue);
    });
  });

  group('a meal named first', () {
    test('the meal gets the slot, with nothing left over', () {
      for (final (said, slot) in [
        ('For lunch I had rice and dal', 'Lunch'),
        ('for breakfast I ate poha', 'Breakfast'),
        ('at dinner I had 2 rotis', 'Dinner'),
      ]) {
        final got = parseUtterance(said);
        expect(got, hasLength(1), reason: '$got');
        expect((got.single as MealIntent).slot, slot);
      }
      expect(_said('For lunch I had rice and dal'), _said('had rice and dal for lunch'));
    });

    test('"I\'ve had", "I just had" and "after my workout" give the slot too', () {
      for (final (said, slot) in [
        ("for lunch I've had rice and dal", 'Lunch'),
        ('for lunch I just had rice', 'Lunch'),
        ('after my workout I had a protein shake', 'Post-workout'),
        ('after the gym I had a banana', 'Post-workout'),
      ]) {
        final got = parseUtterance(said);
        expect(got, hasLength(1), reason: '$got');
        expect((got.single as MealIntent).slot, slot, reason: said);
      }
    });

    test('a meal named with nothing eaten is not a log', () => expect(_nothing('for lunch'), isTrue));

    test('a mealtime before a drink adds nothing to it', () {
      expect(_said('for breakfast I drank a glass of water'), ['+250 ml water']);
    });
  });

  group('Hindi and Marathi', () {
    // What was said, and the same in English.
    const meant = {
      'maine 2 ande khaye': 'i ate 2 eggs',
      'maine teen roti khaye': 'ate 3 rotis',
      'do glass paani': '2 glasses of water',
      'do glass paani piya': 'drank 2 glasses of water',
      'don glass paani pyalo': 'drank 2 glasses of water',
      'ek glass paani pi liya': 'drank 1 glass of water',
      'maine 30 minute yoga kiya': 'did 30 min yoga',
      'maine 2 ande khaye aur do glass paani piya': 'ate 2 eggs and drank 2 glasses of water',
      'maine yoga kela': 'did yoga',
    };
    for (final MapEntry(key: said, value: english) in meant.entries) {
      test('"$said" is read as "$english"', () {
        expect(_nothing(english), isFalse);
        expect(_said(said), _said(english));
      });
    }

    test('kela, doodh and dahi are foods', () {
      for (final said in ['ek kela khaya', 'had a kela', 'ate kela', 'doodh piya', 'dahi khaya']) {
        final meal = parseUtterance(said).single as MealIntent;
        expect(meal.items.single.estimated, isTrue, reason: said);
      }
    });

    test('piya after a drink is drank; Piya the name is left alone', () {
      expect(_said('paani piya'), ['+250 ml water']);
      for (final said in ['Piya called', 'called Piya', 'texted Piya']) {
        expect(_nothing(said), isTrue, reason: said);
      }
      // Lunch with someone is lunch eaten, and nothing drunk.
      expect(_said('had lunch with Piya'), ['Lunch done · added to today']);
    });

    test('a number word counts only before what is counted', () {
      expect(normalizeSpeech('do 20 push ups'), 'do 20 push ups');
      expect(normalizeSpeech('do glass paani'), '2 glass water');
      expect(normalizeSpeech('maine yoga kela'), 'i did yoga');
    });

    test('"ho gaya" says it is done', () {
      expect(_said('gym ho gaya'), ['Gym done · added to today']);
      expect(_said('meditation ho gaya'), ['Meditation done · added to today']);
    });
  });

  group('what testers said', () {
    test('"completed" after what was done is one thing done', () {
      expect(_said('meditation completed'), ['Meditation done · added to today']);
      expect(_said('gym completed'), ['Gym done · added to today']);
      expect(_said('workout completed', _starter), ['Strength training done']);
      expect(_said('reading completed', _starter), ['Read 20 pages done']);
    });

    test('a meal eaten ticks off its mealtime, or adds it', () {
      expect(_said('ate lunch', _starter), ['Lunch done']);
      expect(_said('ate my lunch', _starter), ['Lunch done']);
      expect(_said('just had my dinner'), ['Dinner done · added to today']);
      expect(_said('had breakfast'), ['Breakfast done · added to today']);
      expect(_said('dinner done'), ['Dinner done · added to today']);
      expect(_said('had dinner', _starter), ['Dinner done']);
    });

    test('chutney is a food', () {
      expect(_said('had dosa and chutney'), ['Dosa, chutney · 5 g protein']);
      expect(_said('had idli with chutney'), ['Idli, chutney · 8 g protein']);
      expect(_said('Had 2 idli, sambar and chutney.'), ['2 idlis, sambar, chutney · 10 g protein']);
    });

    test('something done after a meal is not more of the meal', () {
      expect(_said('drank a glass of water, ate an apple and meditated for 15 minutes'),
          ['+250 ml water', '1 apple · 1 g protein', 'Meditation done · 15 min · added to today']);
      expect(_said('ate an apple and meditated for 10 minutes'),
          ['1 apple · 1 g protein', 'Meditation done · 10 min · added to today']);
    });

    test('jogged is running', () {
      expect(_said('jogged for 20 minutes'), ['Running 20 min']);
      expect(_said('jogged 3 km'), ['Running 3 km · 18 min']);
    });

    test('a water goal is not water drunk', () {
      for (final said in [
        'my target is 3 litres of water',
        'my goal is 3 litres of water',
        'my target is 8 glasses of water',
        'target 3 litres water',
      ]) {
        expect(_nothing(said), isTrue, reason: said);
      }
    });

    test('"to glass" after a drink is two', () {
      expect(_said('drank to glass of water'), ['+500 ml water']);
      expect(_said('drank too glass of water'), ['+500 ml water']);
      expect(_said('drank two glass of water'), ['+500 ml water']);
    });

    test('sports are workouts', () {
      expect(_said('played badminton for an hour'), ['Badminton 60 min']);
      expect(_said('did 30 minutes of badminton'), ['Badminton 30 min']);
      expect(_said('badminton for an hour'), ['Badminton 60 min']);
      expect(_said('played football for 1 hour'), ['Football 60 min']);
      expect(_said('played table tennis for 30 minutes'), ['Table tennis 30 min']);
      expect(_said('played cricket for 2 hours'), ['Cricket 120 min']);
      expect(_nothing('watched cricket for 2 hours'), isTrue);
    });

    test('surya namaskar is counted in rounds', () {
      expect(_said('did 12 surya namaskars'), ['Surya namaskar 12 reps']);
      expect(_said('did 10 rounds of surya namaskar'), ['Surya namaskar 10 reps']);
      expect(_said('did surya namaskar for 15 minutes'), ['Surya namaskar 15 min']);
    });

    test('a body part or "leg day" is the gym', () {
      expect(_said('did chest and triceps today', _starter), ['Strength training done']);
      expect(_said('did legs today'), ['Workout done · added to today']);
      expect(_said('leg day done'), ['Workout done · added to today']);
    });

    test('a dish keeps its whole name', () {
      expect(_said('ate dal khichdi'), ['Dal khichdi · 11 g protein']);
      expect(_said('had moong dal chilla'), ['Moong dal chilla · 8 g protein']);
      expect(_said('had paneer bhurji with 2 rotis'), ['Paneer bhurji, 2 rotis · 24 g protein']);
      expect(_said('ate fish curry and rice'), ['Fish curry, rice · 37 g protein']);
      expect(_said('had mutton curry'), ['Mutton curry · 38 g protein']);
    });

    test('coffee with milk is one drink', () {
      expect(_said('had a coffee with milk'), ['1 serving of coffee · 3 g protein']);
    });

    test('golang is Go', () {
      const tracks = VoiceContext(tracks: ['Go backend', 'DSA']);
      expect(_said('studied golang for 30 mins', tracks), ['30 min study · Go backend']);
    });

    // Round four.
    test('an errand is a plan or Not sure, never food eaten', () {
      final fri = DateTime(2026, 12, 25, 13), late = DateTime(2027, 1, 13, 22, 45), mon = DateTime(2027, 3, 8, 8);
      expect(_saidAt('pick up bread and eggs on the way home', fri), ['plan: Pick up bread and eggs on the way home']);
      expect(_saidAt('had 2 eggs, pick up bread on the way home', fri),
          ['2 eggs · 13 g protein', 'plan: Pick up bread on the way home']);
      expect(_saidAt('send the dal to Nisha', fri), ['plan: Send the dal to Nisha']);
      expect(_saidAt('call Asha about the biryani', fri), ['plan: Call Asha about the biryani']);
      expect(_saidAt('pick up eggs at 6', late), ['plan: Pick up eggs']);
      expect(_saidAt('cook dal at 7', late), ['plan: Cook dal']);
      expect(_saidAt('order pizza for dinner', late), ['plan: Order pizza for dinner']);
      expect(_saidAt('pick up 1 litre of milk', mon), ['plan: Pick up 1 litre of milk']);
      expect(_saidAt('pay 200 for the milk', fri), ['plan: Pay 200 for the milk']);
      expect(_saidAt('order 2 water cans', fri), ['plan: Order 2 water cans']);
      expect(_saidAt('return the protein powder', fri), ['plan: Return the protein powder']);
      for (final said in [
        'get milk and bread', 'bring 2 samosas for Kabir', 'get milk on the way back', 'get 2 dozen eggs',
        'bring 2 litres of milk', 'ordered pizza', 'ordered 2 pizzas for the team', 'paid the milk bill',
        'picked up 2 litres of milk', 'sent 2 dozen bananas to Meera', 'paid 300 for 2 kg chicken',
      ]) {
        expect(_nothing(said, VoiceContext(now: fri)), isTrue, reason: said);
      }
      // What was eaten or drunk is still logged.
      expect(_saidAt('had milk', fri), ['Milk · 8 g protein']);
      expect(_saidAt('drank 2 glasses of water', fri), ['+500 ml water']);
    });

    test('a walk after dinner, a sent email or a wish is not an errand', () {
      expect(_nothing('post dinner walk', VoiceContext(now: DateTime(2027, 3, 8, 21))), isTrue);
      for (final said in [
        'post workout shake', 'email sent to Asha', 'order arrived', 'call with Asha was good', 'wish I could sleep more',
        'wish me luck', 'call it a day',
      ]) {
        expect(_nothing(said, VoiceContext(now: DateTime(2027, 3, 8, 10))), isTrue, reason: said);
      }
      final fri = DateTime(2026, 12, 25, 13);
      expect(_nothing('pay attention', VoiceContext(now: fri)), isTrue);
      expect(_saidAt('call Asha', fri), ['plan: Call Asha']);
      expect(_saidAt('post the letter', fri), ['plan: Post the letter']);
      expect(_saidAt('wish Asha happy birthday', fri), ['plan: Wish Asha happy birthday']);
    });

    test('a question is not a log', () {
      for (final said in [
        'is 3 litres of water enough', 'is 2 eggs enough protein', 'is 1 bowl of rice too much',
        'are 3 rotis enough for dinner', 'do 2 eggs have enough protein', 'can 3 idlis fill me up', 'was 2 rotis enough',
        'are 2 eggs a day okay',
      ]) {
        expect(_nothing(said), isTrue, reason: said);
      }
      expect(_said('had 2 eggs'), ['2 eggs · 13 g protein']);
    });

    test('nothing eaten or drunk is not a log', () {
      for (final said in [
        'no water since morning', 'had no water today', 'zero water today', 'abhi tak paani nahi piya',
        'ate nothing since morning', 'aaj kuch nahi khaya',
      ]) {
        expect(_nothing(said), isTrue, reason: said);
      }
      expect(_said('had chai with no sugar'), ['Chai · 2 g protein']);
    });

    test('a habit or advice is not a log', () {
      for (final said in [
        'drink 3 litres of water daily', 'eat 2 bananas every day', 'have 2 to 3 eggs every morning',
        'eat 3 to 4 rotis at night', 'walk 4 to 5 km daily', 'drink 2 to 3 cups of green tea daily',
        'i have 2 eggs every morning',
      ]) {
        expect(_nothing(said), isTrue, reason: said);
      }
      expect(_said('had 2 eggs this morning'), ['2 eggs · 13 g protein']);
      expect(_said('walked 5 km'), ['Brisk walk 5 km · 55 min']);
    });

    test('a target said with a log leaves the log', () {
      expect(_said('drank 3 litres of water today my target was 4'), ['+3,000 ml water']);
      expect(_said('had 2 scoops of whey to hit my protein target'), ['2 scoops of whey · 47 g protein']);
      expect(_said('reached my step goal with a 5 km walk'), ['Brisk walk 5 km · 55 min']);
      expect(_nothing('my target is 3 litres of water'), isTrue);
    });

    test('a remark, or less than usual, is not an amount', () {
      for (final said in ['the water was too cold', 'paani kam piya aaj', 'had 1 roti less today']) {
        expect(_nothing(said), isTrue, reason: said);
      }
      // "Kam se kam" is "at least".
      expect(_said('kam se kam 2 glass paani piya'), ['+500 ml water']);
      expect(_said('drank 1 glass of water and the water was cold'), ['+250 ml water', 'Not sure about “the water was cold”']);
    });

    test('kal or parso with a log is not today', () {
      final night = DateTime(2026, 12, 25, 20, 30);
      for (final said in [
        'kal raat 2 roti khayi', 'kal maine 3 roti khayi', 'kal pizza khaya', 'kal 2 glass juice piya', 'kal yoga kela',
        'kal paani piya', 'kal raat dinner mein biryani khayi', 'maine kal raat 10 baje khana khaya',
      ]) {
        expect(_nothing(said, VoiceContext(now: night)), isTrue, reason: said);
      }
      expect(_nothing('kal 5 km walk kiya', VoiceContext(now: DateTime(2026, 12, 25, 6))), isTrue);
      expect(_said('kala chana khaya'), ['Chana · 13 g protein']);
      expect(_said('sham ko chai pi'), ['Chai · 2 g protein']);
      expect(_said('subah 2 glass paani piya'), ['+500 ml water']);
    });

    test('"soya" after hours is sleep, not soya', () {
      expect(_nothing('raat ko 8 ghante soya', VoiceContext(now: DateTime(2027, 3, 8, 8))), isTrue);
      expect(_nothing('8 ghante soya'), isTrue);
      expect(_said('had 100 g soya'), ['100 g soya · 52 g protein']);
      expect(_said('soya khaya'), ['Soya · 26 g protein']);
      expect(_said('had soya chunks'), ['Soya chunks · 26 g protein']);
    });

    test('a sport watched, liked or still going is not a workout', () {
      expect(_nothing('went to the cricket match for 3 hours', VoiceContext(now: DateTime(2027, 3, 8, 20))), isTrue);
      final night = DateTime(2026, 12, 25, 20, 30);
      for (final said in [
        'I love playing cricket', 'I like playing badminton on weekends', 'I enjoy playing football',
        'playing badminton now', 'played cricket game on my phone for an hour',
      ]) {
        expect(_nothing(said, VoiceContext(now: night)), isTrue, reason: said);
      }
      final mon = DateTime(2027, 3, 8, 10);
      expect(_saidAt('studied the history of cricket for 30 minutes', mon), ['30 min study · history cricket']);
      expect(_saidAt('learnt football rules for 20 minutes', mon), ['20 min study · football rules']);
      expect(_said('played cricket'), ['Cricket 60 min']);
    });

    test('a sport practised or gone to play is a workout', () {
      expect(_saidAt('practised cricket', DateTime(2027, 3, 8, 10)), ['Cricket 60 min']);
      expect(_saidAt('went to play football', DateTime(2027, 3, 8, 19)), ['Football 60 min']);
      expect(_saidAt('went for badminton', DateTime(2026, 12, 25, 20, 30)), ['Badminton 60 min']);
      expect(_saidAt('went to play cricket', DateTime(2026, 12, 25, 20, 30)), ['Cricket 60 min']);
      expect(_saidAt('went for cricket practice', DateTime(2026, 12, 25, 20, 30)), ['Cricket 60 min']);
    });

    test('ordered for dinner is not eaten yet', () {
      expect(_nothing('ordered biryani for dinner tonight', VoiceContext(now: DateTime(2026, 12, 25, 20, 30))), isTrue);
    });

    test('"before going to bed" says when, not a plan', () {
      expect(_said('drank 2 glasses of water before going to bed'), ['+500 ml water']);
      expect(_said('drank a litre of water before going to the gym'), ['+1,000 ml water']);
      expect(_nothing('going to drink 2 glasses of water'), isTrue);
    });

    test('a greeting first is not something to log', () {
      expect(
          _saidAt('Good morning, woke up at 6, drank 2 glasses of warm water, did 20 minutes of yoga and had poha for '
              'breakfast', DateTime(2026, 12, 25, 8), _starter),
          ['Wake up & hydrate done', '+500 ml water', 'Yoga 20 min', 'Poha · 5 g protein']);
      expect(_said('hello, drank 2 glasses of water'), ['+500 ml water']);
    });

    test('a workout done never ticks a stretch; a body part done is a workout', () {
      final eve = DateTime(2027, 3, 8, 19);
      const walkAndStretch = VoiceContext(plan: [
        VoicePlanItem('Morning walk', iconKey: 'walk', category: KCategory.workout),
        VoicePlanItem('Shoulders and neck stretch', iconKey: 'stretch', category: KCategory.routine),
      ]);
      const legsUp = VoiceContext(plan: [VoicePlanItem('Legs up the wall', iconKey: 'stretch', category: KCategory.routine)]);
      const chestOpener =
          VoiceContext(plan: [VoicePlanItem('Chest opener stretch', iconKey: 'stretch', category: KCategory.routine)]);
      expect(_saidAt('workout done', eve, walkAndStretch), ['Workout done · added to today']);
      expect(_saidAt('gym done', eve, legsUp), ['Gym done · added to today']);
      expect(_saidAt('worked out', eve, chestOpener), ['Workout done · added to today']);
      for (final said in [
        'biceps done', 'triceps done', 'chest and triceps done', 'biceps and triceps done', 'legs and abs done',
      ]) {
        expect(_said(said), ['Workout done · added to today'], reason: said);
      }
      expect(_said('biceps and triceps done', _starter), ['Strength training done']);
    });

    test('done for today, or with how long, is one thing done', () {
      expect(_said('gym done for today'), ['Gym done · added to today']);
      expect(_said('gym done for the day'), ['Gym done · added to today']);
      expect(_said('meditation done for today'), ['Meditation done · added to today']);
      expect(_said('workout done for today', _starter), ['Strength training done']);
      expect(_said('reading done for today', _starter), ['Read 20 pages done']);
      expect(_said('meditation completed for today'), ['Meditation done · added to today']);
      expect(_said('meditation done for 20 minutes'), ['Meditation done · 20 min · added to today']);
      expect(_said('workout finished in 45 minutes'), ['Workout 45 min']);
      // How long, said after a comma.
      expect(_said('workout completed, 45 minutes'), ['Workout done · 45 min · added to today']);
      // When it was, inside "done".
      expect(_saidAt('gym at 6 done', DateTime(2026, 12, 25, 7)), ['Gym done · added to today']);
    });

    test('where a meal was eaten is not a food', () {
      expect(_nothing('ate at a restaurant'), isTrue);
      expect(_nothing('ate out today'), isTrue);
    });

    test('a meal with a time, a place or company is that meal done', () {
      final eve = DateTime(2026, 12, 25, 20, 30);
      expect(_saidAt('had lunch at 2', DateTime(2027, 3, 8, 15), _starter), ['Lunch done']);
      expect(_saidAt('had lunch at 2', eve, _starter), ['Lunch done']);
      expect(_saidAt('ate lunch at 2', eve, _starter), ['Lunch done']);
      expect(_saidAt('had lunch at office', eve, _starter), ['Lunch done']);
      expect(_saidAt('had dinner at home', eve, _starter), ['Dinner done']);
      expect(_saidAt('ate dinner with family', eve, _starter), ['Dinner done']);
      expect(_saidAt('ate my dinner with Asha', eve, _starter), ['Dinner done']);
      expect(_saidAt('had breakfast at 8', eve), ['Breakfast done · added to today']);
      expect(_saidAt('had lunch in office', eve), ['Lunch done · added to today']);
      expect(_saidAt('ate dinner at 9', eve), ['Dinner done · added to today']);
      expect(_saidAt('ate lunch with Asha', eve), ['Lunch done · added to today']);
      expect(_saidAt('ate breakfast with Kabir', eve), ['Breakfast done · added to today']);
      expect(_saidAt('ate dinner with Meera at 9', eve), ['Dinner done · added to today']);
      expect(_saidAt('had a snack', DateTime(2027, 3, 8, 17)), ['Snack done · added to today']);
      // How, where or when the meal was.
      for (final (said, meal) in [
        ('ate lunch late', 'Lunch'), ('ate lunch at home', 'Lunch'), ('ate dinner outside', 'Dinner'),
        ('ate breakfast early', 'Breakfast'), ('ate lunch in the canteen', 'Lunch'), ('had a light dinner', 'Dinner'),
      ]) {
        expect(_saidAt(said, eve), ['$meal done · added to today'], reason: said);
      }
      for (final (said, meal) in [
        ('ate my lunch late', 'Lunch'), ('had a heavy lunch', 'Lunch'), ('had a late lunch', 'Lunch'),
        ('had an early dinner', 'Dinner'), ('had breakfast late', 'Breakfast'), ('had lunch around 2', 'Lunch'),
        ('lunch done at 2', 'Lunch'), ('having lunch now', 'Lunch'),
      ]) {
        expect(_saidAt(said, eve, _starter), ['$meal done'], reason: said);
      }
      expect(_saidAt('had lunch at 2 and remind me to call Asha at 6', DateTime(2027, 1, 13, 10)),
          ['Lunch done · added to today', 'plan: Call Asha']);
      // Food after it is what the meal was.
      expect(_said('had lunch with dal'), ['Dal · 9 g protein']);
      expect(_said('had lunch with 2 rotis'), ['2 rotis · 6 g protein']);
    });

    test('paneer masala dosa is paneer and a masala dosa', () {
      expect(_said('had paneer masala dosa'), ['Paneer, masala dosa · 21 g protein']);
      expect(_said('had paneer masala'), ['Paneer masala · 18 g protein']);
      expect(_said('had masala dosa'), ['Masala dosa · 3 g protein']);
    });

    test('a time is not an amount', () {
      expect(_said('met Kabir at 4 for coffee'), ['Coffee · 3 g protein']);
      expect(_said('met Asha at 5 for tea'), ['Tea · 2 g protein']);
      expect(_said('had 2 rotis at 1:30'), ['2 rotis · 6 g protein']);
    });

    test('a piece of meat, fish or paneer is a bite, not a serving', () {
      expect(_said('ate 4 pieces of chicken tikka'), ['4 pieces of chicken tikka · 31 g protein']);
      expect(_said('had 3 pieces of paneer tikka'), ['3 pieces of paneer · 14 g protein']);
      expect(_said('ate 2 pieces of fish fry'), ['2 pieces of fish fry · 26 g protein']);
      expect(_said('had 5 pieces of chicken'), ['5 pieces of chicken · 41 g protein']);
    });

    test('"eight" before what was eaten is "ate"', () {
      expect(_said('eight poha for breakfast'), ['Poha · 5 g protein']);
      expect(_said('eight a banana'), ['1 banana · 1 g protein']);
      expect(_said('eight an apple after lunch'), ['1 apple · 1 g protein']);
      expect(_said('eight 2 eggs'), ['2 eggs · 13 g protein']);
      expect(_said('at eight a m had 2 eggs'), ['2 eggs · 13 g protein']);
    });

    test('"to", "too", "tree" or "for" before a unit after a drink is a count', () {
      expect(_said('drank to litres of water today'), ['+2,000 ml water']);
      expect(_said('drank to liters of water'), ['+2,000 ml water']);
      expect(_said('drank too litres of water'), ['+2,000 ml water']);
      expect(_said('drank tree litres of water'), ['+3,000 ml water']);
      expect(_said('drank for glass of water'), ['+1,000 ml water']);
      expect(_said('had for cup of tea today'), ['4 cups of tea · 7 g protein']);
      expect(_said('drank for glass of water after lunch'), ['+1,000 ml water']);
      expect(_said('drank tree glass of water'), ['+750 ml water']);
    });

    test('"to" or "too" before hours or kilometres after doing it is two', () {
      const tracks = VoiceContext(tracks: ['Go backend', 'DSA']);
      expect(_said('studied DSA for to hours', tracks), ['120 min study · DSA']);
      expect(_said('studied for too hours'), ['120 min study']);
      expect(_said('walked to kilometres'), ['Brisk walk 2 km · 22 min']);
      expect(_said('studied for hours'), ['30 min study · hours']);
    });

    test('a call after a meal is not more of the meal', () {
      expect(_said('ate 2 eggs and called Asha'), ['2 eggs · 13 g protein', 'Not sure about “called asha”']);
    });

    test('two times after studying or the gym are how long it took', () {
      final wed = DateTime(2027, 1, 13, 10);
      const tracks = VoiceContext(tracks: ['Go backend', 'DSA']);
      expect(_saidAt('studied DSA from 9 to 11', wed, tracks), ['120 min study · DSA']);
      expect(_saidAt('studied DSA from 9 am to 11 am', wed, tracks), ['120 min study · DSA']);
      expect(_saidAt('practised Go from 7 to 8:30 pm', wed, tracks), ['90 min practice · Go backend']);
      expect(_saidAt('studied 7 to 9 tonight', wed), ['120 min study']);
      expect(_saidAt('I was at the gym from 6 to 7', DateTime(2027, 3, 8, 9)), ['Workout 60 min']);
      // A count, not two times.
      expect(_said('studied 2 to 3 chapters'), ['30 min study · chapters']);
    });

    test('roti sabzi is a roti and a sabzi', () {
      expect(_said('had 2 roti sabzi'), ['2 rotis, sabzi · 9 g protein']);
      expect(_said('ate roti sabzi'), ['Roti, sabzi · 9 g protein']);
      expect(_said('2 chapati sabzi'), ['2 chapatis, sabzi · 9 g protein']);
      expect(_said('dinner 2 roti sabzi'), ['2 rotis, sabzi · 9 g protein']);
      expect(_said('had bhindi sabzi'), ['Bhindi sabzi · 3 g protein']);
    });

    test('a dish the list has no values for keeps its name beside one it has', () {
      expect(_said('had misal pav'), ['Misal, pav · 4 g protein']);
      expect(_said('had chole kulche'), ['Chole, kulche · 13 g protein']);
      expect(_said('had dal baati'), ['Dal, baati · 9 g protein']);
      expect(_said('had kadhi chawal'), ['Kadhi, chawal · 4 g protein']);
      expect(_said('ate a plate of chole bhature'), ['1 plate of chole, bhature · 13 g protein']);
      expect(_said('had dal rice'), ['Dal, rice · 13 g protein']);
      // Momos by name and count, not servings of what fills them.
      expect(_said('had 2 chicken momos'), ['2 chicken momos']);
      expect(_said('had 2 plates of momos'), ['2 plates of momos']);
    });

    test('surya namaskar in sets, or with the count after it', () {
      expect(_said('did surya namaskar 3 sets of 12'), ['Surya namaskar 36 reps']);
      expect(_said('surya namaskar 108'), ['Surya namaskar 108 reps']);
      expect(_said('surya namaskar 12'), ['Surya namaskar 12 reps']);
      expect(_said('did surya namaskaar'), ['Surya namaskar 12 reps']);
    });

    test('golang with no Go track stays golang', () {
      expect(_saidAt('studied golang for 30 mins', DateTime(2027, 3, 8, 10)), ['30 min study · golang']);
    });

    final eve = DateTime(2027, 1, 13, 20);

    test('numbers after what is counted are not hours of study', () {
      expect(_saidAt('solved questions 1 to 10 today', eve), ['30 min practice · questions']);
      expect(_saidAt('studied DSA questions 1 to 5 today', eve), ['30 min study · dsa questions']);
      expect(_saidAt('revised chapters 3 to 5 today', eve), ['30 min revision · chapters']);
      expect(_saidAt('practised songs 1 to 3', eve), ['30 min practice · songs']);
      // Two times alone after studying are still how long.
      expect(_saidAt('studied 2 to 4', eve), ['120 min study']);
      expect(_saidAt('studied DSA from 9 to 11', eve), ['120 min study · dsa']);
    });

    test('a meal still to come at a time is not done', () {
      bool done(String text, DateTime at, [VoiceContext c = const VoiceContext()]) =>
          parseUtterance(text, context: c.withNow(at)).any((i) => i is DoneIntent);
      final morning = DateTime(2027, 1, 13, 10);
      expect(done('having lunch at 2', morning), isFalse);
      expect(done('having lunch at 1', morning, _starter), isFalse);
      expect(done('having dinner at 9', DateTime(2027, 1, 13, 18)), isFalse);
      expect(done('having breakfast at 9', DateTime(2027, 1, 13, 7)), isFalse);
      expect(done('having lunch with Asha', morning), isTrue);
      expect(done('having lunch now', DateTime(2027, 1, 13, 13)), isTrue);
    });

    test('going for a match is watching it', () {
      expect(_nothing('went for a cricket match with Kabir'), isTrue);
      expect(_nothing('went for the football match'), isTrue);
      expect(_saidAt('went for a cricket match and played for 2 hours', eve), isNot(contains('Cricket 60 min')));
      expect(_saidAt('went for badminton for an hour', eve), ['Badminton 60 min']);
      expect(_saidAt('went for cricket practice', eve), ['Cricket 60 min']);
      expect(_saidAt('went to play a cricket match', eve), ['Cricket 60 min']);
    });

    test('"was a" starts a log, and a question needs a question word', () {
      expect(_saidAt('was a good 5 km run', eve), ['Running 5 km · 30 min']);
      expect(_saidAt('was 2 hours at the gym', eve), ['Workout 120 min']);
      expect(_saidAt('was a long day, drank 3 litres of water and did 30 minutes of yoga', eve),
          containsAll(['+3,000 ml water', 'Yoga 30 min']));
      expect(_saidAt('was a tiring day, had 2 rotis and dal', eve), contains('2 rotis, dal · 15 g protein'));
      expect(_nothing('were 3 eggs too much'), isTrue);
    });

    test('an errand leaves what comes after it to be read', () {
      expect(_saidAt('paid the electricity bill, 30 minutes of yoga', eve), contains('Yoga 30 min'));
      expect(_saidAt('picked up Kabir from school, then 2 glasses of water', eve), contains('+500 ml water'));
      expect(_saidAt('returned from a 5 km run', eve), ['Running 5 km · 30 min']);
      // What is fetched is still never eaten.
      for (final said in ['pick up milk, eggs and bread', 'bought 2 litres of milk and 6 eggs', 'ordered biryani for dinner']) {
        expect(_nothing(said), isTrue, reason: said);
      }
    });

    test('"finished" or "completed" with a count starts a new action', () {
      expect(_saidAt('walked 3 km finished 20 pushups', eve), ['Brisk walk 3 km · 33 min', 'Push-ups 20 reps']);
      expect(_saidAt('ran 5 km completed 3 sets of squats', eve), ['Running 5 km · 30 min', 'Back squat 3 × 6']);
      expect(_saidAt('did yoga completed 20 surya namaskars', eve), contains('Surya namaskar 20 reps'));
      expect(_saidAt('meditation completed 20 minutes', eve), ['Meditation done · 20 min · added to today']);
      expect(_saidAt('gym completed at 7', eve), ['Gym done · added to today']);
    });

    test('"nothing else" and "kam cheeni" still log', () {
      expect(_saidAt('had 2 eggs nothing else', eve), ['2 eggs · 13 g protein']);
      expect(_saidAt('kam cheeni wali chai pi', eve), ['Chai · 2 g protein']);
      for (final said in ['ate nothing', 'paani kam piya', 'ate nothing since morning']) {
        expect(_nothing(said), isTrue, reason: said);
      }
    });

    test('"like a pro" is not liking the sport', () {
      expect(_saidAt('played badminton like a pro for an hour', eve), ['Badminton 60 min']);
      for (final said in ['felt like playing badminton', 'I like badminton', 'I would like to play badminton']) {
        expect(_nothing(said), isTrue, reason: said);
      }
    });
  });

  group('water that is not drunk, and saying that was all', () {
    final eve = DateTime(2027, 1, 13, 20);

    test('watering plants is not drinking', () {
      for (final said in [
        'water the plants',
        'water the plants every alternate day',
        'give water to the plants',
        'paudhon ko paani diya',
        'tulsi ko paani diya',
        'zadanna paani ghatla',
      ]) {
        expect(_nothing(said), isTrue, reason: said);
      }
      expect(_saidAt('drank 2 glasses of water and watered the plants', eve),
          ['+500 ml water', 'Not sure about “watered the plants”']);
      expect(_saidAt('water the garden and drank a glass of water', eve),
          ['Not sure about “water the garden”', '+250 ml water']);
      expect(_saidAt('water the plants tomorrow', eve), ['plan: Water the plants']);
    });

    test('water that is a place or a thing is not drunk', () {
      for (final said in ['did water aerobics for 30 minutes', 'went to the water park with Kabir']) {
        expect(_nothing(said), isTrue, reason: said);
      }
      expect(_saidAt('fix the water heater tomorrow', eve), ['plan: Fix the water heater']);
      expect(_saidAt('drank water from the water cooler', eve), ['+250 ml water']);
      expect(_saidAt('drank a bottle of water', eve), ['+1,000 ml water']);
    });

    test('saying that was all adds nothing', () {
      expect(_saidAt('had 2 eggs, nothing else', eve), ['2 eggs · 13 g protein']);
      expect(_saidAt("had 2 eggs, that's it", eve), ['2 eggs · 13 g protein']);
      expect(_saidAt('drank 2 glasses of water, bas', eve), ['+500 ml water']);
      expect(_saidAt('nothing else', eve), isEmpty);
    });
  });

  group('done, asked or given: what logs and what does not', () {
    final eve = DateTime(2027, 1, 13, 20);

    test('"finished" and "completed" start something new only after something done', () {
      expect(_saidAt('pushups finished 3 sets of 20', eve), ['Push-ups 3 × 20']);
      expect(_saidAt('walk completed 5 km', eve), ['Brisk walk 5 km · 55 min']);
      expect(_saidAt('studied DSA completed 2 chapters', eve), hasLength(1));
      expect(_saidAt('walked 3 km finished 20 pushups', eve), ['Brisk walk 3 km · 33 min', 'Push-ups 20 reps']);
      expect(_saidAt('meditation completed 20 minutes', eve), ['Meditation done · 20 min · added to today']);
      // After something done, what was finished is the next thing.
      expect(_saidAt('ran 3 km completed my stretching', eve), ['Running 3 km · 18 min', 'Stretching 10 min']);
      expect(_saidAt('studied for 2 hours completed my evening walk', eve), ['120 min study', 'Brisk walk 30 min']);
      expect(_saidAt('gym done finished 3 sets of squats', eve), ['Gym done · added to today', 'Back squat 3 × 6']);
      expect(_saidAt('had breakfast finished gym', eve),
          ['Breakfast done · added to today', 'Gym done · added to today']);
      expect(_saidAt('ran 10 km finished in 55 minutes', eve), ['Running 10 km · 60 min']);
      expect(_saidAt('walked 4 km completed my workout too', eve),
          ['Brisk walk 4 km · 44 min', 'Workout done · added to today']);
    });

    test('early in the morning and late at night say when; being late logs nothing', () {
      expect(_saidAt('went for a 30 minute early morning walk', eve), ['Brisk walk 30 min']);
      expect(_saidAt('1 hour early morning walk', DateTime(2027, 1, 13, 14)), ['Brisk walk 60 min']);
      expect(_saidAt('studied for 2 hours late at night', DateTime(2027, 1, 13, 22, 30)).single,
          startsWith('120 min study'));
      for (final said in ['reached gym 10 minutes late', 'woke up 1 hour early', 'went to the gym 20 minutes late']) {
        expect(_nothing(said, const VoiceContext().withNow(eve)), isTrue, reason: said);
      }
    });

    test('food eaten that someone gave or served is eaten', () {
      expect(_saidAt('had 1 serving of dal', eve), ['1 serving of dal · 9 g protein']);
      expect(_saidAt('had 2 rotis and 1 serving of sabzi', eve), ['2 rotis, 1 serving of sabzi · 9 g protein']);
      expect(_saidAt('had dal sabzi and 2 rotis', eve), ['Dal, sabzi, 2 rotis · 18 g protein']);
      expect(_saidAt('had aloo ki sabzi', eve), ['Aloo · 3 g protein']);
      expect(_saidAt('methi chi bhaji khalli', eve), ['Methi bhaji · 3 g protein']);
      expect(_saidAt('had 2 spoon sabzi', eve), ['2 tbsp of sabzi · 1 g protein']);
      expect(_saidAt('had 2 chamach sabzi', eve), ['2 tbsp of sabzi · 1 g protein']);
      expect(_saidAt('had 2 rotis, ate too much', eve), ['2 rotis · 6 g protein']);
      expect(_nothing('ate too much', const VoiceContext().withNow(eve)), isTrue);
      expect(_saidAt('had 1 bowl of sabzi', eve).single, startsWith('1 bowl of sabzi ·'));
      expect(_saidAt('ek serving poha khaya', eve), ['Poha · 5 g protein']);
      expect(_saidAt('had 2 dosas served with sambar', eve), ['2 dosas, sambar · 11 g protein']);
      expect(_saidAt('ate the 2 laddoos Asha gave me', eve), ['2 laddoos · 6 g protein']);
      expect(_saidAt('had nothing else but a glass of milk for dinner', eve), ['1 glass of milk · 8 g protein']);
      for (final said in ['served dal rice to the guests', 'fed the dog 2 rotis', 'returned from the shop with 2 litres of milk']) {
        expect(_nothing(said, const VoiceContext().withNow(eve)), isTrue, reason: said);
      }
      expect(_saidAt('take the dal to Asha at 7', DateTime(2027, 1, 13, 22, 30)), ['plan: Take the dal to Asha']);
    });

    test('back from a workout, a game watched, and counts before times', () {
      expect(_saidAt('returned from my 5 km morning run', eve), ['Running 5 km · 30 min']);
      expect(_saidAt('returned from a 3 km evening walk', eve), ['Brisk walk 3 km · 33 min']);
      expect(_saidAt('returned from cricket practice', eve), ['Cricket 60 min']);
      expect(_nothing('went to see the football game for 2 hours', const VoiceContext().withNow(eve)), isTrue);
      expect(_saidAt('played a football game for 2 hours', eve), ['Football 120 min']);
      expect(_saidAt('was 45 minutes of yoga right after waking up', eve), ['Yoga 45 min']);
      for (final said in ['was 2 rotis the right amount for dinner', 'was 1 banana right']) {
        expect(_nothing(said, const VoiceContext().withNow(eve)), isTrue, reason: said);
      }
      expect(_saidAt('revised chapter 3 questions 1 to 10', eve), ['30 min revision · chapter questions']);
      expect(_saidAt('solved 10 questions 1 to 10 today', eve), ['30 min practice · questions']);
      expect(_saidAt('solved questions from 1 to 10', eve), ['30 min practice · questions']);
      expect(_saidAt('practised problems from 6 to 8 in the evening', eve), ['120 min practice · problems']);
      // Both hours must fit the part of the day; minutes always make times.
      expect(_saidAt('practised DSA problems from 11 to 1 in the afternoon', eve), ['120 min practice · dsa problems']);
      expect(_saidAt('solved questions 1 to 10 in the afternoon', eve), ['30 min practice · questions']);
      expect(_saidAt('solved questions 5 to 15 tonight', eve), ['30 min practice · questions']);
      expect(_saidAt('solved questions from 9:30 to 11', eve), ['90 min practice · questions']);
      expect(_saidAt('studied 7 to 9 too', eve), ['120 min study']);
      // A part of the day makes them times only if the first can be in it.
      expect(_saidAt('revised topics 1 to 4 tonight', eve), ['30 min revision']);
      expect(_saidAt('studied chapters 7 to 9 tonight', eve), ['120 min study · chapters']);
    });

    test('a meal being had is done in the three hours after its time, else a plan', () {
      final ten = DateTime(2027, 1, 13, 10);
      DateTime at(int hour, [int minute = 0]) => DateTime(2027, 1, 13, hour, minute);
      expect(_saidAt('having dinner with Asha at 8', at(21, 30)), ['Dinner done · added to today']);
      expect(_saidAt('having lunch today at 2', at(15)), ['Lunch done · added to today']);
      expect(_saidAt('having lunch at 2', at(14, 30)), ['Lunch done · added to today']);
      expect(_saidAt('having dinner at 8:30', at(21)), ['Dinner done · added to today']);
      expect(_saidAt('having dinner with Asha at 8', ten), ['plan: Dinner with Asha']);
      expect(_saidAt('having lunch at 2', ten), ['plan: Lunch']);
      expect(_saidAt('having dinner at 8:30', at(14)), ['plan: Dinner']);
      // Said long after, it is the next one: tomorrow's breakfast.
      expect(_saidAt('having breakfast with Asha at 8', at(20)), ['plan: Breakfast with Asha']);
    });

    test('questions, food given and less of something log nothing new', () {
      for (final said in [
        'was 3 litres of water sufficient',
        'was a banana okay before gym',
        'was 30 minutes late for gym',
        'ate nothing else since lunch',
        'picked up the kids from school and gave them 2 glasses of milk',
        'returned from the market with 1 kg apples and 2 litres of milk',
        'I like 2 hours of badminton on Sundays',
        'paudhon mein paani daala',
        'did 1 hour of cleaning',
        'Asha la call kela 5 vajta',
      ]) {
        expect(_nothing(said, const VoiceContext().withNow(eve)), isTrue, reason: said);
      }
      expect(_saidAt('kam oil wala paratha khaya', eve), ['Paratha · 5 g protein']);
      expect(_saidAt('kam tel wali sabzi khayi', eve), ['Sabzi · 3 g protein']);
    });

    test('what is still drunk, played or done', () {
      expect(_saidAt('had 1 glass of tulsi water', eve), ['+250 ml water']);
      expect(_saidAt('zaada paani piya 3 litre', eve), ['+3,000 ml water']);
      expect(_saidAt('drank 2 glasses of water from the water purifier', eve), ['+500 ml water']);
      expect(_saidAt('drank 2 glasses of water at the water park', eve), ['+500 ml water']);
      expect(_saidAt('returned from a 5 km run', eve), ['Running 5 km · 30 min']);
      expect(_saidAt('went for a game of badminton', eve), ['Badminton 60 min']);
      expect(_saidAt("had chai, that's all", eve), ['Chai · 2 g protein']);
      expect(_saidAt('studied 2 chapters 7 to 9 tonight', eve), ['120 min study · chapters']);
      expect(_saidAt('6 vajta 2 kela khalle', eve), ['2 kelas · 3 g protein']);
    });

    test('a sabzi of a food is that food; eating too much is not food', () {
      expect(_saidAt('had soya chunks ki sabzi and 2 rotis', eve), ['Soya chunks, 2 rotis · 32 g protein']);
      expect(_saidAt('had kala chana sabzi', eve), ['Chana · 13 g protein']);
      expect(_saidAt('ate too much, 3 samosas and 2 jalebis', eve), ['3 samosas, 2 jalebis · 11 g protein']);
      expect(_saidAt('ate too much today, 2 parathas and curd', eve), ['2 parathas, curd · 16 g protein']);
    });

    test('hours said for a time spent, by the part of the day', () {
      expect(_saidAt('solved 30 questions from 6 to 8 morning before college', eve),
          ['120 min practice · questions morning college']);
      expect(_saidAt('studied 3 chapters from 12 to 4 at night', eve), ['240 min study · chapters']);
      expect(_saidAt('studied from 10 to 1 pm', eve), ['180 min study']);
      expect(_saidAt('solved NCERT questions 2.10 to 2.15', eve), ['30 min practice · ncert questions']);
    });
  });
}
