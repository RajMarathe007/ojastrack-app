import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/quotes.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/lock/authenticator.dart';
import 'package:ojastrack/features/quotes/quote_card.dart';
import 'package:ojastrack/features/quotes/quote_gate.dart';
import 'package:ojastrack/features/shell/home_shell.dart' show backToTabs;
import 'package:ojastrack/features/shell/whats_new.dart';
import 'package:ojastrack/state/app_state.dart';

import 'revision_screen_test.dart' show until, waitFor;
import 'support/capture.dart';
import 'support/lock_rig.dart';

/// A short catalog, one quote of each kind.
const three = <Quote>[
  Quote.original('Water first, then the day.'),
  Quote.famous('Well done is better than well said.', 'Benjamin Franklin'),
  Quote.indian('Yoga is skill in action.', 'Bhagavad Gita 2.50'),
];

/// Far too long for the screen at twice the text size.
const tooLong = Quote.famous(
  'Take care of the body and the mind will follow; take care of the mind and the day will follow; '
      'take care of the day and the weeks will look after themselves, one glass of water, one meal, '
      'one walk and one early night at a time, until the habit carries you further than any plan.',
  'A very long test quote',
);

/// Stands in for the app's first screen (app.dart's _Root): onboarding
/// until there is a profile, then home.
class FirstScreen extends StatelessWidget {
  const FirstScreen({super.key});

  @override
  Widget build(BuildContext context) => AppScope.watch(context).needsOnboarding
      ? const Scaffold(body: Center(child: Text('Onboarding')))
      : const HomeStandIn();
}

/// Stands in for the home shell, which shows the news after the opening
/// quote the same way.
class HomeStandIn extends StatefulWidget {
  const HomeStandIn({super.key});

  @override
  State<HomeStandIn> createState() => _HomeStandInState();
}

class _HomeStandInState extends State<HomeStandIn> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await QuoteGate.settled(context);
      if (mounted) maybeShowWhatsNew(context);
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: Text('Home')));
}

/// Stands in for the home shell taking a tapped alert or a tap on the
/// widget (HomeShell._onAlertTap): after its first frame, or as the tap
/// comes in, it goes back to the tabs and opens the screen the tap names.
class TapHome extends StatefulWidget {
  const TapHome({super.key, required this.taps});

  final ValueNotifier<String?> taps;

  @override
  State<TapHome> createState() => _TapHomeState();
}

class _TapHomeState extends State<TapHome> {
  @override
  void initState() {
    super.initState();
    widget.taps.addListener(_onTap);
    if (widget.taps.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => _onTap());
  }

  @override
  void dispose() {
    widget.taps.removeListener(_onTap);
    super.dispose();
  }

  void _onTap() {
    final tap = widget.taps.value;
    if (tap == null || !mounted) return;
    widget.taps.value = null;
    if (!backToTabs(context)) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: Center(child: Text(tap)))));
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: Text('Home')));
}

/// A profile set up long ago, so the news isn't skipped as too fresh.
Future<void> addProfile(AppState app) async {
  await app.createProfile(ProfilesCompanion.insert(
    name: 'Test',
    weightKg: 70,
    goal: Goal.maintain,
    activityLevel: ActivityLevel.moderate,
    createdAt: Value(DateTime(2025, 1, 1)),
  ));
  await until(app, () => app.profile != null);
}

/// The app's settings and lock on a phone-sized screen, as at a cold start.
/// Without [onboarded] there is no profile yet. With [news] the news seen
/// is an older version's, so this version's is due; otherwise it was seen.
Future<LockRig> openRig(WidgetTester tester, {String? pin, bool onboarded = true, bool news = false}) async {
  usePhoneSize(tester);
  late LockRig r;
  final seen = news ? '1.0.0' : kWhatsNewVersion;
  await tester.runAsync(() async {
    r = await LockRig.open(pin: pin, can: AuthAbility.none);
    if (onboarded) await addProfile(r.app);
    await r.app.setSetting(kWhatsNewKey, seen);
    await until(r.app, () => r.app.settings.raw[kWhatsNewKey] == seen);
  });
  await setLife(AppLifecycleState.resumed);
  return r;
}

/// The first screen with the quote gate around it, as app.dart puts it,
/// and the first frames, after which a quote that is due has come in.
Future<void> pumpGate(WidgetTester tester, LockRig r, {List<Quote> quotes = three, int seed = 1}) async {
  await tester.pumpWidget(r.wrap(QuoteGate(quotes: quotes, random: Random(seed), child: const FirstScreen())));
  await tester.pump();
  await tester.pump();
}

Future<void> closeRig(WidgetTester tester, LockRig r) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
  await tester.runAsync(() async => r.close());
  await setLife(AppLifecycleState.resumed);
}

final card = find.byType(QuoteScreen);

/// The quote on screen, or null. One already fading out doesn't count.
Quote? cardShown(WidgetTester tester) {
  if (card.evaluate().isEmpty) return null;
  final screen = tester.widget<QuoteScreen>(card);
  return screen.animation.status == AnimationStatus.reverse ? null : screen.quote;
}

/// Pumps frames until a card is coming in: one that comes again after a
/// card was taken away needs a few, while the old one goes.
Future<void> cardComes(WidgetTester tester) async {
  for (var i = 0; i < 8 && cardShown(tester) == null; i++) {
    await tester.pump();
  }
}

/// Frames land just past the end of a fade, as on the phone; an animation
/// counts as over only from the first frame after its last moment.
const pastEnd = Duration(milliseconds: 20);

/// Lets the card that came in fade in, and gives its quote.
Future<Quote> cardIn(WidgetTester tester) async {
  await tester.pump(quoteFadeIn + pastEnd);
  final quote = cardShown(tester);
  expect(quote, isNotNull, reason: 'a quote shows');
  expect(find.text(quote!.text), findsOneWidget);
  return quote;
}

/// Lets a card that is leaving fade out, until it is gone.
Future<void> cardFades(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(quoteFadeOut + pastEnd);
  await tester.pump();
  await tester.pump();
  expect(card, findsNothing);
}

/// Lets the card stay its time and fade out by itself; the card came in
/// [since] ago (by default, just as [cardIn] returned).
Future<void> cardGoes(WidgetTester tester, Quote quote, {Duration? since}) async {
  since ??= quoteFadeIn + pastEnd;
  await tester.pump(quoteFadeIn + quoteHold(quote) - since - const Duration(milliseconds: 100));
  expect(cardShown(tester), same(quote), reason: 'still up just before its time');
  await tester.pump(const Duration(milliseconds: 100));
  expect(cardShown(tester), isNull, reason: 'on its way out once its time is up');
  await cardFades(tester);
}

/// Leaves the app for [d] and comes back, as Android reports it.
Future<void> away(WidgetTester tester, LockRig r, Duration d) async {
  await setLife(AppLifecycleState.paused);
  r.clock.advance(d);
  await setLife(AppLifecycleState.resumed);
  await tester.pump();
  await tester.pump();
}

/// Whether the bag saved on this phone has [quote] as the one shown last.
bool savedLast(LockRig r, Quote quote) {
  final saved = r.app.settings.raw[quoteBagKey];
  return saved != null && (jsonDecode(saved) as Map)['last'] == quote.key;
}

/// The quotes the bag saved on this phone counts as shown, by key.
List<Object?> savedShown(LockRig r) {
  final saved = r.app.settings.raw[quoteBagKey];
  return saved == null ? const [] : (jsonDecode(saved) as Map)['shown'] as List<Object?>;
}

/// Gives a write that may have started the time to land, so a test can
/// tell that none did (see waitFor).
Future<void> writesLand(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

/// The gate around [TapHome], with [taps] as the alert's taps, and its
/// first frames. [quiet] says which taps come to get something done.
Future<void> pumpTapGate(
  WidgetTester tester,
  LockRig r,
  ValueNotifier<String?> taps, {
  bool Function(Object tap)? quiet,
}) async {
  await tester.pumpWidget(
    r.wrap(QuoteGate(
      quotes: three,
      random: Random(1),
      taps: [taps],
      quiet: quiet ?? (_) => false,
      child: TapHome(taps: taps),
    )),
  );
  await tester.pump();
  await tester.pump();
}

/// The words of [line] on screen that a line break cuts in two. A word is
/// what a line can't break inside: the letters between spaces with the
/// punctuation they carry, up to and including a hyphen or dash.
List<String> brokenWords(WidgetTester tester, String line) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(line));
  return [
    for (final word in RegExp('[^\\s\\-‐–—]+[\\-‐–—]?').allMatches(line))
      if (paragraph
              .getBoxesForSelection(TextSelection(baseOffset: word.start, extentOffset: word.end))
              .map((box) => box.top)
              .toSet()
              .length >
          1)
        word[0]!,
  ];
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('a quote greets you at the start and goes by itself after a few seconds', (tester) async {
    final r = await openRig(tester);
    await pumpGate(tester, r);
    final quote = await cardIn(tester);
    if (quote.by != null) expect(find.text('— ${quote.by}'), findsOneWidget);
    // The app is underneath, waiting (out of sight while the card covers it).
    expect(find.text('Home', skipOffstage: false), findsOneWidget);
    await cardGoes(tester, quote);
    expect(find.text('Home').hitTestable(), findsOneWidget);

    // The phone remembers it was shown; nothing else comes.
    await waitFor(tester, () => savedLast(r, quote));
    await tester.pump(const Duration(seconds: 10));
    expect(card, findsNothing);
    await closeRig(tester, r);
  });

  testWidgets('a tap anywhere skips the quote, and so does Back', (tester) async {
    final r = await openRig(tester);
    await pumpGate(tester, r);
    await cardIn(tester);
    // Below the card, on the sky.
    await tester.tapAt(Offset(phoneSize.width / 2, phoneSize.height - 40));
    await cardFades(tester);
    // Its timer finds nothing left to close.
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Home').hitTestable(), findsOneWidget);

    await away(tester, r, QuoteGate.awayFor);
    await cardIn(tester);
    await tester.binding.handlePopRoute();
    await cardFades(tester);
    // Back closed the quote, not the app's screen under it.
    expect(find.text('Home').hitTestable(), findsOneWidget);
    await waitFor(tester, () => r.app.settings.raw[quoteBagKey] != null);
    await closeRig(tester, r);
  });

  testWidgets('no quote during onboarding, nor right after it', (tester) async {
    final r = await openRig(tester, onboarded: false);
    await pumpGate(tester, r);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Onboarding'), findsOneWidget);
    expect(card, findsNothing);

    // Set up: straight to the app, still without a quote.
    await tester.runAsync(() => addProfile(r.app));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Home'), findsOneWidget);
    expect(card, findsNothing);

    // The next time it opens, one greets you.
    await away(tester, r, QuoteGate.awayFor);
    final quote = await cardIn(tester);
    await cardGoes(tester, quote);
    await waitFor(tester, () => savedLast(r, quote));
    await closeRig(tester, r);
  });

  testWidgets('back after ten minutes away it greets you again, not after a short trip', (tester) async {
    final r = await openRig(tester);
    await pumpGate(tester, r);
    final first = await cardIn(tester);
    await cardGoes(tester, first);

    await away(tester, r, const Duration(minutes: 2));
    await tester.pump(quoteFadeIn);
    expect(card, findsNothing);
    await away(tester, r, QuoteGate.awayFor - const Duration(seconds: 1));
    await tester.pump(quoteFadeIn);
    expect(card, findsNothing);

    await away(tester, r, QuoteGate.awayFor);
    final second = await cardIn(tester);
    expect(second, isNot(same(first)));
    await cardGoes(tester, second);
    await waitFor(tester, () => savedLast(r, second));
    await closeRig(tester, r);
  });

  testWidgets('an app started out of sight keeps its quote until it shows', (tester) async {
    final r = await openRig(tester);
    // Android can start the app, and draw its first frame, before it shows.
    await setLife(AppLifecycleState.hidden);
    await tester.pumpWidget(r.wrap(QuoteGate(quotes: three, random: Random(1), child: const FirstScreen())));
    tester.binding.scheduleWarmUpFrame();
    await tester.pump(const Duration(seconds: 1));
    expect(card, findsNothing);

    await setLife(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    final quote = await cardIn(tester);
    await cardGoes(tester, quote);
    await waitFor(tester, () => savedLast(r, quote));
    await closeRig(tester, r);
  });

  testWidgets('a quote still up when you leave goes with the app', (tester) async {
    final r = await openRig(tester);
    await pumpGate(tester, r);
    final quote = await cardIn(tester);
    await away(tester, r, const Duration(minutes: 1));
    expect(card, findsNothing);
    expect(find.text('Home').hitTestable(), findsOneWidget);
    await waitFor(tester, () => savedLast(r, quote));
    await closeRig(tester, r);
  });

  testWidgets('a quote skipped while it fades in is not used up, and comes next time', (tester) async {
    final r = await openRig(tester);
    await pumpGate(tester, r);
    await tester.pump(quoteFadeIn ~/ 3);
    final skipped = cardShown(tester)!;
    await tester.binding.handlePopRoute();
    await cardFades(tester);
    // It doesn't come back at once, and it doesn't count as shown.
    await tester.pump(const Duration(seconds: 10));
    expect(card, findsNothing);
    await writesLand(tester);
    expect(r.app.settings.raw[quoteBagKey], isNull);

    await away(tester, r, QuoteGate.awayFor);
    final next = await cardIn(tester);
    expect(next, same(skipped));
    await cardGoes(tester, next);
    await waitFor(tester, () => savedLast(r, next));
    expect(savedShown(r), [next.key]);
    await closeRig(tester, r);
  });

  testWidgets('a quote the app took away while it faded in comes back, even after a short trip', (tester) async {
    final r = await openRig(tester);
    await pumpGate(tester, r);
    await tester.pump(quoteFadeIn ~/ 3);
    final first = cardShown(tester)!;
    await setLife(AppLifecycleState.paused);
    await tester.pump();
    expect(card, findsNothing);
    await writesLand(tester);
    expect(r.app.settings.raw[quoteBagKey], isNull, reason: 'never seen, so not used up');

    // Back a minute later: the quote that never showed comes now.
    r.clock.advance(const Duration(minutes: 1));
    await setLife(AppLifecycleState.resumed);
    await cardComes(tester);
    final again = await cardIn(tester);
    expect(again, same(first));
    await cardGoes(tester, again);
    await waitFor(tester, () => savedLast(r, again));
    expect(savedShown(r), [again.key]);
    // Seen now: a short trip brings no other.
    await away(tester, r, const Duration(minutes: 1));
    await tester.pump(quoteFadeIn);
    expect(card, findsNothing);
    await closeRig(tester, r);
  });

  testWidgets('a tapped alert opens its screen first, and the quote comes above it', (tester) async {
    final r = await openRig(tester);
    // The app starts from the alert, which waits for the shell.
    final taps = ValueNotifier<String?>('Water');
    addTearDown(taps.dispose);
    await pumpTapGate(tester, r, taps);
    expect(taps.value, isNull, reason: 'the shell took the tap');
    await cardComes(tester);
    final quote = await cardIn(tester);
    // The alert's screen is open under the card.
    expect(find.text('Water', skipOffstage: false), findsOneWidget);
    expect(find.text('Water').hitTestable(), findsNothing);
    await cardGoes(tester, quote);
    expect(find.text('Water').hitTestable(), findsOneWidget);
    await waitFor(tester, () => savedLast(r, quote));
    expect(savedShown(r), [quote.key]);
    await closeRig(tester, r);
  });

  group('a tap that comes to get something done (a tile that opens the app listening)', () {
    bool sayIt(Object tap) => tap == 'Say it';

    testWidgets('gets straight to it at the start, with no quote', (tester) async {
      final r = await openRig(tester);
      final taps = ValueNotifier<String?>('Say it');
      addTearDown(taps.dispose);
      await pumpTapGate(tester, r, taps, quiet: sayIt);
      expect(taps.value, isNull, reason: 'the shell took the tap');
      await tester.pump(const Duration(seconds: 10));
      expect(card, findsNothing);
      expect(find.text('Say it').hitTestable(), findsOneWidget);
      await writesLand(tester);
      expect(savedShown(r), isEmpty, reason: 'no quote used up');

      // An ordinary return after time away greets you again.
      await away(tester, r, QuoteGate.awayFor);
      await cardComes(tester);
      final quote = await cardIn(tester);
      await cardGoes(tester, quote);
      await closeRig(tester, r);
    });

    testWidgets('and on a return after time away, whether it comes before the app is back or after', (tester) async {
      final r = await openRig(tester);
      final taps = ValueNotifier<String?>(null);
      addTearDown(taps.dispose);
      await pumpTapGate(tester, r, taps, quiet: sayIt);
      final first = await cardIn(tester);
      await cardGoes(tester, first);

      // The tile's tap reaches the app before it is back on screen.
      await setLife(AppLifecycleState.paused);
      r.clock.advance(QuoteGate.awayFor);
      taps.value = 'Say it';
      await setLife(AppLifecycleState.resumed);
      // The screen it opened finishes coming in once the app is back.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 10));
      expect(card, findsNothing);
      expect(find.text('Say it').hitTestable(), findsOneWidget);

      // Back first, then the tap: a card that started to come in goes, and
      // its quote waits for another time.
      await setLife(AppLifecycleState.paused);
      r.clock.advance(QuoteGate.awayFor);
      await setLife(AppLifecycleState.resumed);
      await tester.pump();
      await cardComes(tester);
      final cut = cardShown(tester)!;
      taps.value = 'Say it';
      await tester.pump();
      await tester.pump(quoteFadeOut);
      await tester.pump(const Duration(seconds: 10));
      expect(card, findsNothing);
      expect(find.text('Say it').hitTestable(), findsOneWidget);

      await away(tester, r, QuoteGate.awayFor);
      await cardComes(tester);
      final again = await cardIn(tester);
      expect(again, same(cut));
      await cardGoes(tester, again);
      await closeRig(tester, r);
    });
  });

  testWidgets('a tap while the quote fades in opens its screen, and the quote comes again above it', (tester) async {
    final r = await openRig(tester);
    final taps = ValueNotifier<String?>(null);
    addTearDown(taps.dispose);
    await pumpTapGate(tester, r, taps);
    await tester.pump(quoteFadeIn ~/ 3);
    final first = cardShown(tester)!;

    // The shell closes the card to open the alert's screen ...
    taps.value = 'Water';
    await tester.pump();
    expect(cardShown(tester), isNull);
    await tester.pump(quoteFadeOut);
    expect(find.text('Water'), findsOneWidget);
    // ... and once the card has gone, it comes again, with the same quote.
    await cardComes(tester);
    final again = await cardIn(tester);
    expect(again, same(first));
    expect(find.text('Water').hitTestable(), findsNothing);
    await cardGoes(tester, again);
    expect(find.text('Water').hitTestable(), findsOneWidget);
    await waitFor(tester, () => savedLast(r, again));
    expect(savedShown(r), [again.key]);

    // A tap once a quote has fully come in closes it, and that quote counts:
    // no other comes.
    await away(tester, r, QuoteGate.awayFor);
    final seen = await cardIn(tester);
    taps.value = 'Protein';
    await cardFades(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(card, findsNothing);
    expect(find.text('Protein').hitTestable(), findsOneWidget);
    await waitFor(tester, () => savedLast(r, seen));
    await closeRig(tester, r);
  });

  test('every quote stays long enough to read at an easy pace, and none for long', () {
    for (final quote in openingQuotes) {
      final words = quote.text.split(' ').where((w) => w != '—').length;
      // 240 words a minute, from the moment the card is in.
      expect(quoteHold(quote), greaterThanOrEqualTo(Duration(milliseconds: 250 * words)), reason: quote.text);
      expect(quoteHold(quote), greaterThanOrEqualTo(const Duration(seconds: 3)), reason: quote.text);
      expect(quoteHold(quote), lessThanOrEqualTo(const Duration(seconds: 8)), reason: quote.text);
    }
    expect(quoteHold(const Quote.original('Shoes on is half the workout.')), const Duration(seconds: 3));
  });

  testWidgets('with the app lock on, the quote comes only once the app is open', (tester) async {
    final r = await openRig(tester, pin: '2580');
    await pumpGate(tester, r);
    await tester.pump(const Duration(seconds: 5));
    expect(r.lock.locked, isTrue);
    expect(find.text('OjasTrack is locked'), findsOneWidget);
    expect(card, findsNothing);

    await tester.runAsync(() => r.lock.unlockWithPin('2580'));
    expect(r.lock.locked, isFalse);
    await tester.pump();
    await tester.pump();
    final first = await cardIn(tester);
    await cardGoes(tester, first);

    // Back after a while: the lock first again, then the quote.
    await away(tester, r, QuoteGate.awayFor);
    expect(r.lock.locked, isTrue);
    await tester.pump(const Duration(seconds: 5));
    expect(card, findsNothing);
    await tester.runAsync(() => r.lock.unlockWithPin('2580'));
    await tester.pump();
    await tester.pump();
    final second = await cardIn(tester);
    expect(second, isNot(same(first)));
    await cardGoes(tester, second);
    await waitFor(tester, () => savedLast(r, second));
    await closeRig(tester, r);
  });

  testWidgets("What's new waits for the quote", (tester) async {
    final r = await openRig(tester, news: true);
    await pumpGate(tester, r);
    final quote = await cardIn(tester);
    // Held back while the quote is up, however long the database takes.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("What's new"), findsNothing);
    expect(r.app.settings.raw[kWhatsNewKey], '1.0.0');
    await cardGoes(tester, quote, since: quoteFadeIn + pastEnd + const Duration(seconds: 1));
    await waitFor(tester, () => find.text("What's new").evaluate().isNotEmpty);
    expect(card, findsNothing);
    await waitFor(tester, () => r.app.settings.raw[kWhatsNewKey] == kWhatsNewVersion);
    await waitFor(tester, () => savedLast(r, quote));
    await closeRig(tester, r);
  });

  testWidgets('with animations off it comes and goes without fading', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final r = await openRig(tester);
    await pumpGate(tester, r);
    final quote = cardShown(tester)!;
    // All there from the first frame.
    final fades = tester.widgetList<FadeTransition>(
      find.ancestor(of: find.byType(QuoteCard), matching: find.byType(FadeTransition)),
    );
    expect(fades, isNotEmpty);
    for (final fade in fades) {
      expect(fade.opacity.value, 1);
    }
    await tester.pump(quoteHold(quote) - const Duration(milliseconds: 100));
    expect(cardShown(tester), same(quote));
    // And gone the moment its time is up.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(card, findsNothing);
    await waitFor(tester, () => savedLast(r, quote));
    await closeRig(tester, r);
  });

  testWidgets('a screen reader reads the quote and its source, and it waits for the tap', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final r = await openRig(tester);
    final quote = three[1];
    await pumpGate(tester, r, quotes: [quote]);
    await cardIn(tester);
    final node = find.semantics.byLabel('${quote.text}\n${quote.by}');
    expect(node.evaluate(), hasLength(1));
    expect(node.evaluate().single, isSemantics(label: '${quote.text}\n${quote.by}', hasTapAction: true, onTapHint: 'continue'));

    // Read at its own pace: still there long after its time.
    await tester.pump(const Duration(seconds: 20));
    expect(cardShown(tester), same(quote));
    tester.semantics.tap(node);
    await cardFades(tester);
    await waitFor(tester, () => savedLast(r, quote));
    await closeRig(tester, r);
    semantics.dispose();
  });

  testWidgets('every quote fits a phone at twice the text size, with no word broken across lines', (tester) async {
    final r = await openRig(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(r.wrap(QuoteScreen(quote: openingQuotes.first, stay: true)));
    await tester.runAsync(GoogleFonts.pendingFonts);
    for (final quote in openingQuotes) {
      await tester.pumpWidget(r.wrap(QuoteScreen(key: ValueKey(quote.key), quote: quote, stay: true)));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: quote.text);
      for (final line in [quote.text, if (quote.by != null) '— ${quote.by}']) {
        final box = tester.getRect(find.text(line));
        expect(box.left >= 0 && box.right <= phoneSize.width, isTrue, reason: line);
        expect(brokenWords(tester, line), isEmpty, reason: line);
      }
    }
    await closeRig(tester, r);
  });

  testWidgets('a word too wide for a line at a large text size makes the quote smaller, not broken', (tester) async {
    final r = await openRig(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(r.wrap(const QuoteScreen(quote: Quote.original('Understanding grows slowly.'), stay: true)));
    await tester.runAsync(GoogleFonts.pendingFonts);
    for (final (text, smaller) in [('Understanding grows slowly.', true), ('Yoga is skill in action.', false)]) {
      await tester.pumpWidget(r.wrap(QuoteScreen(key: ValueKey(text), quote: Quote.original(text), stay: true)));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: text);
      expect(brokenWords(tester, text), isEmpty, reason: text);
      final shown = tester.widget<Text>(find.text(text));
      final size = shown.style!.fontSize!;
      final drawn = shown.textScaler!.scale(size);
      if (smaller) {
        // As large as the long word allows: under twice the size, over once.
        expect(drawn, lessThan(2 * size), reason: text);
        expect(drawn, greaterThan(size), reason: text);
      } else {
        expect(drawn, 2 * size, reason: text);
      }
    }
    await closeRig(tester, r);
  });

  testWidgets('a quote too long for the screen can be scrolled, and waits for the tap', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final r = await openRig(tester);
    await pumpGate(tester, r, quotes: const [tooLong]);
    await tester.runAsync(GoogleFonts.pendingFonts);
    await cardIn(tester);
    expect(tester.takeException(), isNull);
    final by = find.text('— ${tooLong.by}');
    expect(tester.getRect(by).top, greaterThan(phoneSize.height), reason: 'the name is below the screen');

    await tester.pump(quoteHold(tooLong) + const Duration(seconds: 2));
    expect(cardShown(tester), same(tooLong));
    await tester.dragUntilVisible(by, find.byType(SingleChildScrollView), const Offset(0, -300));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(by).bottom, lessThan(phoneSize.height));
    expect(cardShown(tester), same(tooLong));

    await tester.tap(by);
    await cardFades(tester);
    await waitFor(tester, () => savedLast(r, tooLong));
    await closeRig(tester, r);
  });

  testWidgets('the round carries on after a restart', (tester) async {
    final r = await openRig(tester);
    final seen = <Quote>[];
    for (var start = 0; start < 3; start++) {
      // Each start the same way, with the same dice: only what the phone
      // remembers keeps the quote from coming back.
      await pumpGate(tester, r);
      final quote = await cardIn(tester);
      seen.add(quote);
      await cardGoes(tester, quote);
      await waitFor(tester, () => savedLast(r, quote));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    }
    expect(seen.toSet(), hasLength(3));
    await closeRig(tester, r);
  });
}
