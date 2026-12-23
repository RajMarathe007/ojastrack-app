import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/domain/quotes.dart';
import 'package:ojastrack/domain/settings.dart';

/// Five short lines to deal from.
const five = [
  Quote.original('One.'),
  Quote.original('Two.'),
  Quote.original('Three.'),
  Quote.original('Four.'),
  Quote.original('Five.'),
];

/// Draws [n] quotes' texts from [bag].
List<String> draw(QuoteBag bag, int n) => [for (var i = 0; i < n; i++) bag.next()!.text];

void main() {
  group('the quotes', () {
    test('are about a hundred, a third of each kind', () {
      expect(openingQuotes.length, inInclusiveRange(100, 120));
      for (final kind in QuoteKind.values) {
        final share = openingQuotes.where((q) => q.kind == kind).length / openingQuotes.length;
        expect(share, inInclusiveRange(0.28, 0.40), reason: kind.name);
      }
    });

    test('are all different, with words and a tidy name', () {
      String plain(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
      final texts = <String>{};
      final keys = <String>{};
      for (final q in openingQuotes) {
        expect(q.text.trim(), q.text, reason: q.text);
        expect(q.text.length, greaterThan(10), reason: q.text);
        expect(q.text, matches(RegExp(r'[.!?]$')), reason: 'ends a sentence: ${q.text}');
        // Typographic apostrophes, as the app writes them.
        expect(q.text.contains("'"), isFalse, reason: q.text);
        expect(texts.add(plain(q.text)), isTrue, reason: 'twice: ${q.text}');
        expect(keys.add(q.key), isTrue, reason: 'same key: ${q.text}');
        switch (q.kind) {
          case QuoteKind.famous || QuoteKind.indian:
            expect(q.by, isNotNull, reason: q.text);
            expect(q.by!.trim(), q.by, reason: q.text);
            expect(q.by!.length, greaterThan(2), reason: q.text);
          case QuoteKind.original:
            expect(q.by, isNull, reason: q.text);
            expect(q.text.length, lessThanOrEqualTo(90), reason: 'short: ${q.text}');
        }
      }
    });

    test('stay away from job hunts, employers, interviews and companies', () {
      final words = RegExp(
        r'\b(jobs?|interview\w*|employ\w*|compan\w*|hir(e|ed|ing)|recruit\w*|career\w*|resume|salary|offer letter)\b',
        caseSensitive: false,
      );
      for (final q in openingQuotes) {
        expect(words.hasMatch('${q.text} ${q.by ?? ''}'), isFalse, reason: q.text);
      }
    });

    test('a key is made from the words alone, the same in every version', () {
      // FNV-1a of the text in base 36: a change here would start every
      // phone's round again.
      expect(const Quote.original('Shoes on is half the workout.').key, '15hcmip');
      expect(const Quote.famous('Same words.', 'Someone').key, const Quote.original('Same words.').key);
      expect(const Quote.original('Same words.').key, isNot(const Quote.original('Same words!').key));
    });
  });

  group('the bag', () {
    test('shows every quote once in a round', () {
      for (var seed = 0; seed < 20; seed++) {
        final bag = QuoteBag(openingQuotes, random: Random(seed));
        expect(draw(bag, openingQuotes.length).toSet().length, openingQuotes.length, reason: 'seed $seed');
      }
    });

    test('a new round never starts with the quote just shown', () {
      for (var seed = 0; seed < 20; seed++) {
        final bag = QuoteBag(five.take(3).toList(), random: Random(seed));
        final seen = draw(bag, 300);
        for (var i = 1; i < seen.length; i++) {
          expect(seen[i], isNot(seen[i - 1]), reason: 'seed $seed, draw $i');
        }
        // Rounds of three, each with all three.
        for (var r = 0; r < 100; r++) {
          expect(seen.sublist(r * 3, r * 3 + 3).toSet().length, 3, reason: 'seed $seed, round $r');
        }
      }
    });

    test('carries on after a restart', () {
      for (var seed = 0; seed < 20; seed++) {
        final first = QuoteBag(five, random: Random(seed));
        final before = draw(first, 2);
        // The app opens again with a bag read back from the setting.
        final again = QuoteBag(five, saved: first.save(), random: Random(seed + 100));
        final after = draw(again, 3);
        expect({...before, ...after}.length, 5, reason: 'seed $seed');
        // And the next round doesn't start with the last one shown.
        final third = QuoteBag(five, saved: again.save(), random: Random(seed + 200));
        expect(third.next()!.text, isNot(after.last), reason: 'seed $seed');
      }
    });

    test('quotes added in an update join the round under way', () {
      const more = [...five, Quote.original('Six.'), Quote.original('Seven.')];
      for (var seed = 0; seed < 20; seed++) {
        final old = QuoteBag(five, random: Random(seed));
        final shown = draw(old, 3);
        final bag = QuoteBag(more, saved: old.save(), random: Random(seed));
        final rest = draw(bag, 4);
        expect(rest.toSet(), {...more.map((q) => q.text)}.difference(shown.toSet()), reason: 'seed $seed');
      }
    });

    test('quotes removed in an update are forgotten', () {
      for (var seed = 0; seed < 20; seed++) {
        final old = QuoteBag(five, random: Random(seed));
        final shown = draw(old, 3);
        final unseen = five.map((q) => q.text).where((t) => !shown.contains(t)).toList();
        // One shown quote and one not yet shown are gone.
        final fewer = five.where((q) => q.text != shown[0] && q.text != unseen[0]).toList();
        final bag = QuoteBag(fewer, saved: old.save(), random: Random(seed));
        // The one left unseen comes first, then a new round of all three.
        expect(bag.next()!.text, unseen[1], reason: 'seed $seed');
        final round = draw(bag, 3);
        expect(round.first, isNot(unseen[1]), reason: 'seed $seed');
        expect(round.toSet(), {...fewer.map((q) => q.text)}, reason: 'seed $seed');
      }
    });

    test('a state it cannot read starts a fresh round', () {
      for (final saved in ['', 'not json', '[1, 2]', '{"shown": 5}', '{"shown": [1, null, "zz"], "last": 3}']) {
        final bag = QuoteBag(five, saved: saved, random: Random(1));
        expect(draw(bag, 5).toSet().length, 5, reason: saved);
      }
    });

    test('no quotes give none, and a single quote always comes back', () {
      expect(QuoteBag(const []).next(), isNull);
      final one = QuoteBag(five.take(1).toList(), random: Random(1));
      expect(draw(one, 4), ['One.', 'One.', 'One.', 'One.']);
    });

    test('its state stays on this phone: never synced or backed up', () {
      expect(isDeviceOnlySetting(quoteBagKey), isTrue);
    });
  });
}
