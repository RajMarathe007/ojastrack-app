/// The quotes OjasTrack opens with, and the bag that deals them without
/// repeats.
library;

import 'dart:convert';
import 'dart:math';

/// Where a quote comes from.
enum QuoteKind {
  /// Said or written by someone well known; [Quote.by] names them.
  famous,

  /// India's scriptures, classics and teachers, in plain English; [Quote.by]
  /// names the verse or the person.
  indian,

  /// A short line written for OjasTrack, shown without a name.
  original,
}

/// A line for the opening card.
class Quote {
  /// A famous line and the person who said or wrote it.
  const Quote.famous(this.text, String this.by) : kind = QuoteKind.famous;

  /// A line of Indian wisdom and its source: a verse or a teacher.
  const Quote.indian(this.text, String this.by) : kind = QuoteKind.indian;

  /// A line written for OjasTrack.
  const Quote.original(this.text)
      : by = null,
        kind = QuoteKind.original;

  final String text;

  /// Shown under the quote: the person, or the verse it comes from. Null for
  /// OjasTrack's own lines.
  final String? by;

  final QuoteKind kind;

  /// What the saved bag knows the quote by. It is made from the words, so it
  /// stays the same when quotes are added, removed or moved in an update; a
  /// reworded quote counts as a new one.
  String get key {
    // FNV-1a over the text, 32 bits. The multiply is split in two so the
    // numbers stay exact in the browser preview too.
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (((hash << 24) & 0xffffffff) + hash * 0x193) & 0xffffffff;
    }
    return hash.toRadixString(36);
  }

  @override
  String toString() => by == null ? text : '$text ($by)';
}

/// Deals quotes in a shuffled order: none comes back until every quote has
/// had its turn, and a new round never starts with the one just shown.
///
/// [save] gives its state as a short text, which the next bag reads back
/// ([QuoteBag.new]'s saved), so a round carries on across restarts. Quotes
/// are known by their [Quote.key]: when an update adds quotes they join the
/// round under way, and quotes it removes are forgotten. A state that can't
/// be read starts a fresh round.
class QuoteBag {
  QuoteBag(this.quotes, {String? saved, Random? random})
      : _random = random ?? Random(),
        _keys = [for (final q in quotes) q.key] {
    _restore(saved);
  }

  /// What the bag deals from.
  final List<Quote> quotes;

  final Random _random;
  final List<String> _keys;

  /// The quotes shown in this round, by key.
  final _shown = <String>{};

  /// The quote shown last, by key.
  String? _last;

  /// The next quote, or null when there are none.
  Quote? next() {
    if (quotes.isEmpty) return null;
    var left = [
      for (var i = 0; i < quotes.length; i++)
        if (!_shown.contains(_keys[i])) i,
    ];
    if (left.isEmpty) {
      // Every quote has had its turn: a new round, which doesn't start with
      // the one just shown (unless it is the only one).
      _shown.clear();
      left = [
        for (var i = 0; i < quotes.length; i++)
          if (_keys[i] != _last) i,
      ];
      if (left.isEmpty) left = [for (var i = 0; i < quotes.length; i++) i];
    }
    final i = left[_random.nextInt(left.length)];
    _shown.add(_keys[i]);
    _last = _keys[i];
    return quotes[i];
  }

  /// The bag's state, for the next bag to carry on from.
  String save() => jsonEncode({'shown': [..._shown], 'last': _last});

  void _restore(String? saved) {
    if (saved == null || saved.isEmpty) return;
    final Object? data;
    try {
      data = jsonDecode(saved);
    } on FormatException {
      return;
    }
    if (data is! Map) return;
    final known = _keys.toSet();
    final shown = data['shown'];
    if (shown is List) _shown.addAll(shown.whereType<String>().where(known.contains));
    final last = data['last'];
    if (last is String) _last = last;
  }
}

/// The opening quotes, about a third of each kind. A famous or Indian line
/// is here only where both its words and its source are sure, and each one
/// has a note saying where it comes from. Scripture and classics are in
/// plain, faithful English.
const openingQuotes = <Quote>[
  // ---- Famous, with names ----

  // Tao Te Ching, chapter 64.
  Quote.famous('A journey of a thousand miles begins with a single step.', 'Lao Tzu'),
  // Poor Richard's Almanack, 1737.
  Quote.famous('Well done is better than well said.', 'Benjamin Franklin'),
  // Letter to his son Eduard, 5 February 1930.
  Quote.famous('Life is like riding a bicycle. To keep your balance you must keep moving.', 'Albert Einstein'),
  // "Old Man's Advice to Youth", an interview in LIFE, 2 May 1955.
  Quote.famous(
      'The important thing is not to stop questioning. Curiosity has its own reason for existing.', 'Albert Einstein'),
  // "A Servant to Servants", in North of Boston (1914).
  Quote.famous('The best way out is always through.', 'Robert Frost'),
  // Speech at Harrow School, 29 October 1941.
  Quote.famous('Never give in, never give in, never, never, never, never.', 'Winston Churchill'),
  // Discourses, book 1, chapter 15 (Thomas Wentworth Higginson's translation).
  Quote.famous('No great thing is created suddenly, any more than a bunch of grapes or a fig.', 'Epictetus'),
  // On the Shortness of Life, chapter 1 (C. D. N. Costa's translation).
  Quote.famous('It is not that we have a short time to live, but that we waste a lot of it.', 'Seneca'),
  // Letters to Lucilius, letter 1 (Richard Gummere's translation).
  Quote.famous(
      'Hold every hour in your grasp. Lay hold of today’s task, and you will not need to depend so much upon '
      'tomorrow’s.',
      'Seneca'),
  // Meditations, book 5, section 20 (Gregory Hays's translation).
  Quote.famous(
      'The impediment to action advances action. What stands in the way becomes the way.', 'Marcus Aurelius'),
  // Wilhelm Meister's Journeyman Years, from its maxims.
  Quote.famous(
      'Knowing is not enough; we must apply. Willing is not enough; we must do.', 'Johann Wolfgang von Goethe'),
  // Worstward Ho (1983).
  Quote.famous('Ever tried. Ever failed. No matter. Try again. Fail again. Fail better.', 'Samuel Beckett'),
  // Pudd'nhead Wilson (1894), the calendar at the head of chapter 6.
  Quote.famous(
      'Habit is habit, and not to be flung out of the window by any man, but coaxed downstairs a step at a time.',
      'Mark Twain'),
  // "Of Studies", in his Essays (1625).
  Quote.famous(
      'Some books are to be tasted, others to be swallowed, and some few to be chewed and digested.',
      'Francis Bacon'),
  // Analects, book 2, verse 15 (James Legge's translation).
  Quote.famous('Learning without thought is labour lost; thought without learning is perilous.', 'Confucius'),
  // Macbeth, act 2, scene 2.
  Quote.famous(
      'Sleep that knits up the ravelled sleeve of care, the death of each day’s life, sore labour’s bath, balm of '
      'hurt minds.',
      'William Shakespeare'),
  // Othello, act 1, scene 3 (Iago).
  Quote.famous('Our bodies are our gardens, to the which our wills are gardeners.', 'William Shakespeare'),
  // Troilus and Cressida, act 1, scene 2 (Cressida).
  Quote.famous('Things won are done; joy’s soul lies in the doing.', 'William Shakespeare'),
  // The Gull's Hornbook (1609).
  Quote.famous('Sleep is that golden chain that ties health and our bodies together.', 'Thomas Dekker'),
  // His poem "First Things First", its last line.
  Quote.famous('Thousands have lived without love, not one without water.', 'W. H. Auden'),
  // The Immense Journey (1957), "The Flow of the River".
  Quote.famous('If there is magic on this planet, it is contained in water.', 'Loren Eiseley'),
  // A Room of One's Own (1929), chapter 1.
  Quote.famous('One cannot think well, love well, sleep well, if one has not dined well.', 'Virginia Woolf'),
  // The Physiology of Taste (1825), aphorism 4.
  Quote.famous('Tell me what you eat, and I will tell you what you are.', 'Jean Anthelme Brillat-Savarin'),
  // His notebooks (Edward MacCurdy's translation).
  Quote.famous(
      'Iron rusts from disuse; stagnant water loses its purity and in cold weather becomes frozen; even so does '
      'inaction sap the vigour of the mind.',
      'Leonardo da Vinci'),
  // Her talk "12 truths I learned from life and writing" (2017).
  Quote.famous('Almost everything will work again if you unplug it for a few minutes, including you.', 'Anne Lamott'),
  // The Fellowship of the Ring (1954), Gandalf in "The Shadow of the Past".
  Quote.famous('All we have to decide is what to do with the time that is given us.', 'J. R. R. Tolkien'),
  // You Learn by Living (1960).
  Quote.famous('You must do the thing you think you cannot do.', 'Eleanor Roosevelt'),
  // "Circles", in Essays: First Series (1841).
  Quote.famous('Nothing great was ever achieved without enthusiasm.', 'Ralph Waldo Emerson'),
  // The Citizen of the World (1762).
  Quote.famous('Our greatest glory is not in never falling, but in rising every time we fall.', 'Oliver Goldsmith'),
  // Nicomachean Ethics, book 1, chapter 7 (W. D. Ross's translation).
  Quote.famous('One swallow does not make a summer, nor does one day.', 'Aristotle'),
  // Nicomachean Ethics, book 2, chapter 1 (W. D. Ross's translation).
  Quote.famous('The things we have to learn before we can do them, we learn by doing them.', 'Aristotle'),
  // Black Sea Letters (Epistulae ex Ponto), book 4, letter 10.
  Quote.famous('Dripping water hollows out stone; a ring is worn away by use.', 'Ovid'),
  // War and Peace, book 10, chapter 16, Kutuzov to Prince Andrew (Louise and
  // Aylmer Maude's translation).
  Quote.famous(
      'There is nothing stronger than those two: patience and time, they will do it all.', 'Leo Tolstoy'),
  // The Writing Life (1989), chapter 2.
  Quote.famous('How we spend our days is, of course, how we spend our lives.', 'Annie Dillard'),
  // Atomic Habits (2018), chapter 2.
  Quote.famous('Every action you take is a vote for the type of person you wish to become.', 'James Clear'),
  // Why We Sleep (2017).
  Quote.famous(
      'Sleep is the single most effective thing we can do to reset our brain and body health each day.',
      'Matthew Walker'),
  // Sweet Thursday (1954).
  Quote.famous(
      'It is a common experience that a problem difficult at night is resolved in the morning after the committee '
      'of sleep has worked on it.',
      'John Steinbeck'),

  // ---- Indian wisdom ----

  // Bhagavad Gita 2.14: matra-sparshas tu kaunteya shitoshna-sukha-duhkha-dah.
  Quote.indian(
      'Cold and heat, pleasure and pain, come and go; they do not last. Learn to bear them patiently.',
      'Bhagavad Gita 2.14'),
  // Bhagavad Gita 2.40: nehabhikrama-nasho 'sti pratyavayo na vidyate.
  Quote.indian(
      'On this path no effort is ever lost, and no harm is done. Even a little of it saves you from great fear.',
      'Bhagavad Gita 2.40'),
  // Bhagavad Gita 2.47: karmany evadhikaras te ma phaleshu kadachana.
  Quote.indian(
      'Your right is to the work alone, never to its fruits. Let the fruits not be your motive, nor cling to doing '
      'nothing.',
      'Bhagavad Gita 2.47'),
  // Bhagavad Gita 2.48: yoga-sthah kuru karmani ... samatvam yoga uchyate.
  Quote.indian(
      'Do your work steadily, setting attachment aside, even-minded in success and failure. Evenness of mind is '
      'called yoga.',
      'Bhagavad Gita 2.48'),
  // Bhagavad Gita 2.50: yogah karmasu kaushalam.
  Quote.indian('Yoga is skill in action.', 'Bhagavad Gita 2.50'),
  // Bhagavad Gita 3.8: niyatam kuru karma tvam karma jyayo hy akarmanah.
  Quote.indian(
      'Do the work that is yours to do, for action is better than inaction. Without action you could not even keep '
      'your body going.',
      'Bhagavad Gita 3.8'),
  // Bhagavad Gita 6.5: uddhared atmanatmanam natmanam avasadayet.
  Quote.indian(
      'Lift yourself up by yourself; do not let yourself sink. You alone are your own friend, and you alone your own '
      'enemy.',
      'Bhagavad Gita 6.5'),
  // Bhagavad Gita 6.17: yuktahara-viharasya yukta-cheshtasya karmasu.
  Quote.indian(
      'For one who is moderate in food and recreation, measured in effort, and moderate in sleep and waking, yoga '
      'ends all sorrow.',
      'Bhagavad Gita 6.17'),
  // Bhagavad Gita 6.26: yato yato nishchalati manash chanchalam asthiram.
  Quote.indian(
      'Whenever the restless mind wanders, draw it back and bring it under the control of the self.',
      'Bhagavad Gita 6.26'),
  // Bhagavad Gita 6.35: abhyasena tu kaunteya vairagyena cha grihyate.
  Quote.indian(
      'The mind is restless and hard to hold, no doubt; but it is held by practice and by letting go.',
      'Bhagavad Gita 6.35'),
  // Katha Upanishad 1.2.2: shreyash cha preyash cha manushyam etah.
  Quote.indian(
      'The good and the pleasant both come to you. The wise choose the good over the pleasant.',
      'Katha Upanishad 1.2.2'),
  // Taittiriya Upanishad 1.11: satyam vada, dharmam chara, svadhyayan ma pramadah.
  Quote.indian('Speak the truth. Do what is right. Never neglect your study.', 'Taittiriya Upanishad 1.11'),
  // Taittiriya Upanishad 3.2: annad dhy eva khalv imani bhutani jayante.
  Quote.indian(
      'From food all beings are born; by food they live, and into food they return.', 'Taittiriya Upanishad 3.2'),
  // Brihadaranyaka Upanishad 4.4.5: sa yatha-kamo bhavati tat-kratur bhavati.
  Quote.indian(
      'As your desire is, so is your will; as your will is, so is your deed; and as your deed is, so you become.',
      'Brihadaranyaka Upanishad 4.4.5'),
  // Isha Upanishad 2: kurvann eveha karmani jijivishech chatam samah.
  Quote.indian('Doing your work here, wish to live a hundred years.', 'Isha Upanishad 2'),
  // His rendering of Katha Upanishad 1.3.14 (uttishthata jagrata prapya
  // varan nibodhata), in his lectures.
  Quote.indian('Arise, awake, and stop not till the goal is reached.', 'Swami Vivekananda'),
  // Raja Yoga, chapter 6, "Pratyahara and Dharana".
  Quote.indian(
      'Take up one idea. Make that one idea your life — think of it, dream of it, live on that idea.',
      'Swami Vivekananda'),
  // Yoga Sutras 1.12: abhyasa-vairagyabhyam tan-nirodhah.
  Quote.indian('The mind is stilled by practice and by letting go.', 'Yoga Sutras 1.12'),
  // Yoga Sutras 1.14: sa tu dirgha-kala-nairantarya-satkarasevito dridha-bhumih.
  Quote.indian(
      'Practice becomes firmly grounded when it is kept up for a long time, without a break, and with devotion.',
      'Yoga Sutras 1.14'),
  // Yoga Sutras 2.16: heyam duhkham anagatam.
  Quote.indian('The pain that has not yet come can be avoided.', 'Yoga Sutras 2.16'),
  // Yoga Sutras 2.46: sthira-sukham asanam.
  Quote.indian('A posture should be steady and comfortable.', 'Yoga Sutras 2.46'),
  // Thirukkural 391, chapter 40, Learning.
  Quote.indian('Learn thoroughly what is worth learning, and then live by it.', 'Thirukkural 391'),
  // Thirukkural 396, chapter 40, Learning.
  Quote.indian(
      'Water flows from a well in the sand as deep as you dig; knowledge flows as far as you learn.',
      'Thirukkural 396'),
  // Thirukkural 595, chapter 60, Energy.
  Quote.indian(
      'A water lily’s stem is as long as the water is deep; a person rises as high as their spirit.',
      'Thirukkural 595'),
  // Thirukkural 611, chapter 62, Effort.
  Quote.indian('Never lose heart, thinking a task too hard; effort brings greatness.', 'Thirukkural 611'),
  // Thirukkural 619, chapter 62, Effort.
  Quote.indian('Even when fate does not favour you, effort pays the wages of your labour.', 'Thirukkural 619'),
  // Thirukkural 620, chapter 62, Effort.
  Quote.indian(
      'Those who strive without tiring and without delay will see even fate turned back.', 'Thirukkural 620'),
  // Thirukkural 942, chapter 95, Medicine.
  Quote.indian(
      'The body needs no medicine if you eat only after the last meal has been digested.', 'Thirukkural 942'),
  // Dhammapada 122.
  Quote.indian(
      'Drop by drop the water pot is filled; so the wise, gathering it little by little, fill themselves with good.',
      'Dhammapada 122'),
  // Dhammapada 204: arogya-parama labha, santutthi-paramam dhanam.
  Quote.indian('Health is the greatest gain, contentment the greatest wealth.', 'Dhammapada 204'),
  // Dhammapada 280.
  Quote.indian(
      'Whoever does not rise when it is time to rise, though young and strong, never finds the way to wisdom.',
      'Dhammapada 280'),
  // His doha "Kal kare so aaj kar, aaj kare so ab".
  Quote.indian('What you would do tomorrow, do today; what you would do today, do now.', 'Kabir'),
  // His doha "Dheere dheere re mana, dheere sab kuchh hoye".
  Quote.indian(
      'Slowly, slowly, O mind, everything comes in its own time. The gardener may pour a hundred pots of water, but '
      'fruit comes only in its season.',
      'Kabir'),
  // A verse of the Hitopadesha: udyamena hi sidhyanti karyani na manorathaih.
  Quote.indian(
      'Work is done by effort, not by wishing. Deer do not walk into the mouth of a sleeping lion.', 'Hitopadesha'),
  // Sutrasthana 11.35, the three supports: ahara, svapna, brahmacharya.
  Quote.indian('Food, sleep and self-restraint are the three supports of life.', 'Charaka Samhita'),
  // "The Doctrine of the Sword", Young India, 11 August 1920.
  Quote.indian(
      'Strength does not come from physical capacity. It comes from an indomitable will.', 'Mahatma Gandhi'),
  // Fireflies (1928).
  Quote.indian(
      'Faith is the bird that feels the light and sings when the dawn is still dark.', 'Rabindranath Tagore'),
  // Fruit-Gathering (1916), poem 79.
  Quote.indian(
      'Let me not pray to be sheltered from dangers, but to be fearless in facing them.', 'Rabindranath Tagore'),
  // Fireflies (1928).
  Quote.indian('The butterfly counts not months but moments, and has time enough.', 'Rabindranath Tagore'),
  // A refrain from his talks to students.
  Quote.indian(
      'Dream, dream, dream. Dreams transform into thoughts, and thoughts result in action.', 'A. P. J. Abdul Kalam'),

  // ---- OjasTrack's own ----

  // Showing up, and hard days.
  Quote.original('Small things, done daily, quietly become who you are.'),
  Quote.original('Showing up on a hard day counts twice.'),
  Quote.original('You don’t need a perfect day, just the next small step.'),
  Quote.original('A missed day is a pause, not a verdict. Pick up where you left off.'),
  Quote.original('Streaks are made of ordinary days. Make today one of them.'),
  Quote.original('When motivation is low, let the routine carry you.'),
  Quote.original('Do the smallest version today. It still counts.'),
  Quote.original('Ordinary days, repeated well, add up to a strong year.'),
  Quote.original('The plan is a promise to yourself. Keep one part of it today.'),
  Quote.original('Tired is fine. Do a gentle version and keep the chain going.'),
  Quote.original('Progress hides in the weekly trend, not in a single day.'),
  Quote.original('One glass, one set, one page. Small starts carry the day.'),
  // Water.
  Quote.original('Water first. The rest of the day flows better after it.'),
  Quote.original('Keep a bottle in sight. Half the habit is seeing it.'),
  Quote.original('Sip through the day. Small glasses add up to a full bottle.'),
  Quote.original('A glass of water now is a clearer head this afternoon.'),
  // Food and protein.
  Quote.original('Protein at every meal, and strength builds quietly.'),
  Quote.original('Dal, curd, paneer, eggs: strength is often already on your plate.'),
  Quote.original('Plan the plate, and the day follows.'),
  Quote.original('Eat for the day ahead, not just for this moment’s hunger.'),
  Quote.original('Training asks, food answers. Give your muscles what they need.'),
  // Training.
  Quote.original('Shoes on is half the workout.'),
  Quote.original('A short workout beats the perfect one you skipped.'),
  Quote.original('Strength is built one set at a time.'),
  Quote.original('Rest days are part of the plan, not a break from it.'),
  Quote.original('Move a little today; your body remembers every bit.'),
  Quote.original('Lift with care, rest with purpose, come back stronger.'),
  // Sleep.
  Quote.original('Sleep is training too. Tonight’s rest is tomorrow’s strength.'),
  Quote.original('Tomorrow starts tonight. Put the phone down a little earlier.'),
  Quote.original('A steady bedtime is the quietest kind of progress.'),
  Quote.original('Wake at the same time, and the whole day falls into step.'),
  // Study and focus.
  Quote.original('One focused hour beats a distracted day.'),
  Quote.original('Phone away, timer on, mind here.'),
  Quote.original('Revision is how today’s lesson becomes tomorrow’s knowledge.'),
  Quote.original('Learn a little, then use it. Knowledge stays where it’s used.'),
  Quote.original('Getting stuck is part of learning. Give it ten more minutes.'),
  Quote.original('Close the extra tabs. One thing, fully, for this block.'),
  // Looking back.
  Quote.original('Look back kindly, plan forward clearly.'),
  Quote.original('Be proud of what you did today, and curious about tomorrow.'),
];
