// Quick-panel tiles, app shortcuts and the extra widgets: the links they
// open the app with, what the Say it widget suggests, the wait for the app
// to be in front and unlocked, and the sheet that adds them.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/widgets/bits.dart' show PillButton;
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/voice_intents.dart';
import 'package:ojastrack/features/shell/when_open.dart';
import 'package:ojastrack/features/widget/add_widget_sheet.dart';
import 'package:ojastrack/features/widget/widget_snapshot.dart';

import 'revision_screen_test.dart' show settle;
import 'support/capture.dart';
import 'support/lock_rig.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('tiles, shortcuts and widget buttons say what to do as the app opens', () {
    WidgetOpen? open(String link) => WidgetOpen.parse(Uri.parse(link));
    for (final a in QuickAction.values) {
      final o = open('ojastrack://widget/open?do=${a.id}');
      expect(o?.action, a, reason: a.id);
      expect(o?.tab, isNull);
    }
    expect(open('ojastrack://widget/open?do=water-day')?.action, QuickAction.waterDay);
    // Something this version doesn't know just opens the app.
    final unknown = open('ojastrack://widget/open?do=dance');
    expect(unknown, isNotNull);
    expect(unknown?.action, isNull);
    expect(open('ojastrack://widget/open?tab=2&do=meal')?.tab, 2);
    expect(open('ojastrack://widget/open')?.action, isNull);
    expect(open('ojastrack://widget/say'), isNull);
  });

  test('the saved state carries what the Say it widget suggests, and the water widgets redraw after midnight', () {
    final snap = WidgetSnapshot(
      day: '2026-12-21',
      score: 40,
      streakDays: 2,
      waterMl: 1200,
      waterGoalMl: 3000,
      proteinG: 50,
      proteinGoalG: 100,
      proteinOn: true,
      items: const [],
      nextDay: '2026-12-22',
      nextItems: const [],
    );
    final json = jsonDecode(snap.toJson()) as Map<String, Object?>;
    expect(json['hints'], sayHints);
    expect(snap.dayTurn(DateTime(2026, 12, 21, 22, 15)), DateTime(2026, 12, 22, 0, 0, 30));
    expect(kWidgetProviders.toSet().length, 4);
  });

  test('every line the Say it widget suggests is understood as it is, plans with their time', () {
    final monday = DateTime(2026, 12, 21, 10);
    for (final plan in [
      const <VoicePlanItem>[],
      const [VoicePlanItem('Strength training', iconKey: 'gym', category: KCategory.workout)],
    ]) {
      for (final hint in sayHints) {
        final intents = parseUtterance(hint, context: VoiceContext(plan: plan, now: monday));
        expect(intents, isNotEmpty, reason: hint);
        for (final i in intents) {
          expect(i, isNot(isA<UnknownIntent>()), reason: hint);
          if (i is ScheduleIntent) expect(i.timeSaid, isTrue, reason: '$hint has its time');
        }
      }
    }
  });

  group('a quick action waits for the app to be open', () {
    testWidgets('in front and unlocked, it opens after the next frame', (tester) async {
      await tester.pumpWidget(const SizedBox());
      await setLife(AppLifecycleState.resumed);
      final w = WhenOpen();
      addTearDown(w.dispose);
      final opened = <String>[];
      w.run(() => opened.add('say'));
      expect(opened, isEmpty);
      await tester.pump();
      expect(opened, ['say']);
      expect(w.waiting, isFalse);
    });

    testWidgets('while the app is on its way back it waits, and the newest one opens', (tester) async {
      await tester.pumpWidget(const SizedBox());
      await setLife(AppLifecycleState.paused);
      final w = WhenOpen();
      addTearDown(w.dispose);
      final opened = <String>[];
      w.run(() => opened.add('meal'));
      w.run(() => opened.add('say'));
      await tester.pump();
      expect(opened, isEmpty);
      expect(w.waiting, isTrue);
      await setLife(AppLifecycleState.resumed);
      await tester.pump();
      expect(opened, ['say']);
    });

    testWidgets('behind the lock screen it waits until the app is unlocked', (tester) async {
      await tester.pumpWidget(const SizedBox());
      await setLife(AppLifecycleState.resumed);
      late LockRig r;
      await tester.runAsync(() async {
        r = await LockRig.open(pin: '2468');
      });
      expect(r.lock.locked, isTrue);
      final w = WhenOpen()..lock = r.lock;
      final opened = <String>[];
      w.run(() => opened.add('say'));
      await tester.pump();
      expect(opened, isEmpty, reason: 'the microphone must not start behind the lock');
      await tester.runAsync(() => r.lock.unlockWithPin('2468'));
      await tester.pump();
      expect(opened, ['say']);
      w.dispose();
      await tester.runAsync(() async => r.close());
    });
  });

  group('the widgets and tiles sheet', () {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const homeWidget = MethodChannel('home_widget');

    tearDown(() {
      messenger.setMockMethodCallHandler(homeWidget, null);
      messenger.setMockMethodCallHandler(quickChannel, null);
    });

    Future<void> openSheet(WidgetTester tester) async {
      usePhoneSize(tester);
      await tester.pumpWidget(MaterialApp(
        theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(onPressed: () => addHomeWidget(context), child: const Text('Open')),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open'));
      await settle(tester);
      // The sheet's fonts load in real time; their redraw lands here.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await settle(tester);
      expect(find.text('Widgets and tiles'), findsOneWidget);
    }

    /// The Add button on the row that says [about].
    Finder addFor(String about) => find.descendant(
          of: find.ancestor(of: find.text(about), matching: find.byType(Row)).first,
          matching: find.byType(PillButton),
        );

    Future<void> add(WidgetTester tester, String about) async {
      await tester.ensureVisible(addFor(about));
      await tester.tap(addFor(about));
      await settle(tester);
    }

    testWidgets('home-screen widgets: the launcher is asked, or it says how to add one by hand', (tester) async {
      var canPin = true;
      final pinned = <Object?>[];
      messenger.setMockMethodCallHandler(homeWidget, (call) async {
        if (call.method == 'isRequestPinWidgetSupported') return canPin;
        if (call.method == 'requestPinWidget') pinned.add((call.arguments as Map)['qualifiedAndroidName']);
        return null;
      });
      await openSheet(tester);
      for (final name in ['Today', 'Water', 'Say it', 'Quick bar']) {
        expect(find.text(name), findsWidgets);
      }

      await add(tester, 'Today’s water, and a button that adds your usual glass');
      await add(tester, 'Tap and speak: meals, water, workouts, plans and reminders go straight in');
      await add(tester, 'Say it, water, a meal, focus and a reminder, one tap each');
      await add(tester, 'Your Day Score, what’s on now and next, water and protein');
      const byHand = 'Touch and hold your home screen, tap Widgets, then find OjasTrack';
      expect(pinned, [kWaterWidgetProvider, kSayWidgetProvider, kQuickWidgetProvider, kWidgetProvider]);
      expect(find.text(byHand), findsNothing);

      canPin = false;
      await add(tester, 'Today’s water, and a button that adds your usual glass');
      expect(find.text(byHand), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('quick-panel tiles: the phone asks, and the sheet says how it went', (tester) async {
      final asked = <Object?>[];
      final answers = <String>['added', 'already', 'unsupported', 'declined'];
      messenger.setMockMethodCallHandler(quickChannel, (call) async {
        asked.add((call.arguments as Map)['tile']);
        return answers.removeAt(0);
      });
      await openSheet(tester);

      await add(tester, 'Adds your usual glass and shows how far you are, like 1.2 of 3 L');
      expect(find.text('Water is in your quick panel'), findsOneWidget);
      await add(tester, 'Shows what’s on now and ticks it off');
      expect(find.text('Now is already in your quick panel'), findsOneWidget);
      // Android 12 and older can't ask: it says how to add it by hand.
      await add(tester, 'Opens OjasTrack listening');
      expect(
        find.text('Swipe down twice, tap the pencil, then drag Say it from OjasTrack into the panel'),
        findsOneWidget,
      );
      // Said no to: nothing more to say.
      await add(tester, 'Opens OjasTrack listening');
      expect(find.textContaining('Swipe down twice'), findsNothing);
      expect(asked, ['water', 'now', 'say', 'say']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('when the phone fails to ask, it says how to add a tile by hand', (tester) async {
      messenger.setMockMethodCallHandler(quickChannel, (call) async => throw PlatformException(code: 'busy'));
      await openSheet(tester);
      await add(tester, 'Shows what’s on now and ticks it off');
      expect(
        find.text('Swipe down twice, tap the pencil, then drag Now from OjasTrack into the panel'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
