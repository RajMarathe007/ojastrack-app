import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/domain/schedule.dart' show PlannedItem;
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/voice_intents.dart' show planDate;
import 'package:ojastrack/features/shell/home_shell.dart' show backToTabs;
import 'package:ojastrack/features/voice/speech_input.dart';

import 'alert_service_test.dart' show Rig;
import 'quote_gate_test.dart' show writesLand;
import 'revision_screen_test.dart' show settle, waitFor;
import 'support/capture.dart';
import 'support/voice_scene.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  Future<Rig> scene(WidgetTester tester) async {
    usePhoneSize(tester);
    final r = await openRig(tester);
    await tester.pumpWidget(voiceApp(r));
    await settle(tester);
    return r;
  }

  /// The × on the chip that shows [label].
  Finder removeOf(String label) => find.descendant(
        of: find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first,
        matching: find.byIcon(Icons.close_rounded),
      );

  testWidgets('speak, see the words and chips, change the ml, add all, then undo', (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    expect(speech.starts, 1, reason: 'opening the sheet starts listening');
    expect(find.text('Listening…'), findsOneWidget);

    speech
      ..setLevel(0.7)
      ..hear('drank 500 ml');
    await settle(tester);
    expect(find.text('“drank 500 ml”'), findsOneWidget);

    speech.hear('drank 500 ml water and had 2 eggs and a roti', isFinal: true);
    await settle(tester);
    expect(find.text('+500 ml water'), findsOneWidget);
    expect(find.text('2 eggs, 1 roti · 16 g protein'), findsOneWidget);
    expect(find.text('2 to add · tap one to change it'), findsOneWidget);

    // Tap the water chip and make it 550 ml.
    await tester.tap(find.text('+500 ml water'));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.add_rounded));
    await settle(tester);
    expect(find.text('550 ml'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.text('+550 ml water'), findsOneWidget);

    await tester.tap(find.text('Add all'));
    await waitFor(tester, () => r.water.todayMl == 550 && r.meals.logsOn(r.today.day).length == 1);
    await settle(tester);
    expect(find.text('2 things logged'), findsOneWidget);
    expect(find.text('Log by voice'), findsNothing, reason: 'the sheet closes');

    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => r.water.todayMl == 0 && r.meals.logsOn(r.today.day).isEmpty);
    await closeScene(tester, r);
  });

  testWidgets('closing the sheet while things are being added still offers Undo', (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('drank 500 ml water', isFinal: true);
    await settle(tester);

    await tester.tap(find.text('Add all'));
    await tester.pump();
    expect(find.text('Adding…'), findsOneWidget, reason: 'the writes are still under way');
    Navigator.of(tester.element(find.text('Log by voice'))).pop(); // swiped away
    await waitFor(tester, () => find.text('Undo').evaluate().isNotEmpty);
    await waitFor(tester, () => r.water.todayMl == 500);
    await settle(tester);
    expect(find.text('Log by voice'), findsNothing);
    expect(find.byKey(voicePageKey), findsOneWidget, reason: 'the page under the sheet stays open');
    expect(find.text('+500 ml water'), findsOneWidget, reason: 'the snack says what was logged');

    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => r.water.todayMl == 0);
    await closeScene(tester, r);
  });

  testWidgets('a chip goes with its ×, and words not understood go back to the typing field', (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('weight 72.4 and the weather is nice', isFinal: true);
    await settle(tester);
    expect(find.text('Weight 72.4 kg'), findsOneWidget);
    expect(find.text('“the weather is nice”'), findsOneWidget);
    expect(find.text('Not understood · tap to fix'), findsOneWidget);
    expect(find.text('1 to add · tap one to change it'), findsOneWidget);

    await tester.tap(removeOf('Weight 72.4 kg'));
    await settle(tester);
    expect(find.text('Weight 72.4 kg'), findsNothing);

    await tester.tap(find.text('“the weather is nice”'));
    await settle(tester);
    expect(find.text('“the weather is nice”'), findsNothing);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'the weather is nice');
    await closeScene(tester, r);
  });

  testWidgets('typing works the same: an example fills the field, Add all reads it', (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech, listenNow: false);
    expect(speech.starts, 0);
    expect(find.text('Try saying'), findsOneWidget);
    expect(find.text('Tap and say what you did'), findsOneWidget);

    await tester.tap(find.text('“Weight 72.4”'));
    await settle(tester);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Weight 72.4');
    await tester.enterText(find.byType(TextField), 'weight 71.9');
    await settle(tester);
    expect(find.text('Add all reads what you typed'), findsOneWidget);

    await tester.tap(find.text('Add all'));
    await waitFor(tester, () => find.text('Undo').evaluate().isNotEmpty);
    await settle(tester);
    expect(find.text('Log by voice'), findsNothing, reason: 'the sheet closes');
    expect(find.text('Weight 71.9 kg'), findsOneWidget, reason: 'the snack says what was logged');
    final rows = await tester.runAsync(() => r.app.db.select(r.app.db.bodyLogs).get());
    expect([for (final b in rows!) b.weightKg], [71.9]);
    await closeScene(tester, r);
  });

  testWidgets('tapping the microphone stops listening and keeps what was heard', (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('drank a glass of water');
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Stop listening'));
    await settle(tester);
    expect(speech.stops, 1);
    expect(find.text('+250 ml water'), findsOneWidget);
    expect(find.text('Tap to say more'), findsOneWidget);

    // Something not heard says so, and the microphone tries again.
    await tester.tap(find.bySemanticsLabel('Start listening'));
    await settle(tester);
    speech.fail();
    await settle(tester);
    expect(find.text('I didn’t catch that. Tap the microphone and try again.'), findsOneWidget);
    expect(find.text('+250 ml water'), findsOneWidget, reason: 'what was understood stays');
    await closeScene(tester, r);
  });

  testWidgets('a meal’s amounts and slot can change before it is added', (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('had 2 eggs and a roti', isFinal: true);
    await settle(tester);

    await tester.tap(find.text('2 eggs, 1 roti · 16 g protein'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('More egg'));
    await settle(tester);
    expect(find.text('3 eggs'), findsOneWidget);
    await tester.tap(find.text('Lunch'));
    await settle(tester);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.text('3 eggs, 1 roti · 22 g protein'), findsOneWidget);

    await tester.tap(find.text('Add all'));
    await waitFor(tester, () => r.meals.logsOn(r.today.day).length == 1);
    final meal = r.meals.logsOn(r.today.day).single;
    expect((meal.description, meal.proteinG, meal.slot), ('3 eggs, 1 roti', 22, 'Lunch'));
    await closeScene(tester, r);
  });

  testWidgets('a refused microphone says so and offers the settings; typing still works', (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput(allowMicrophone: false);
    await openVoiceSheet(tester, speech);
    expect(speech.phase, SpeechPhase.denied);
    expect(find.text('The microphone is off for OjasTrack'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    // No settings screen to open in a test: the sheet says where to go.
    await tester.tap(find.text('Open settings'));
    await waitFor(tester, () => find.textContaining('Settings › Apps › OjasTrack › Permissions › Microphone').evaluate().isNotEmpty);
    expect(find.text('Open settings'), findsNothing);

    speech.allow();
    await settle(tester);
    expect(find.text('The microphone is off for OjasTrack'), findsNothing);
    expect(find.text('Tap and say what you did'), findsOneWidget);
    await closeScene(tester, r);
  });

  testWidgets('without speech (the browser), the sheet is for typing', (tester) async {
    final r = await scene(tester);
    final speech = NoSpeechInput();
    addTearDown(speech.dispose);
    await openVoiceSheet(tester, speech);
    expect(find.text('Type what you did'), findsOneWidget);
    expect(find.bySemanticsLabel('Start listening'), findsNothing);

    await tester.enterText(find.byType(TextField), 'drank 2 glasses of water');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.text('+500 ml water'), findsOneWidget);
    await closeScene(tester, r);
  });

  testWidgets('the header button opens the sheet, and a phone without the plugin falls back to typing',
      (tester) async {
    final r = await scene(tester);
    await tester.tap(find.byTooltip('Log by voice'));
    await settle(tester);
    await waitFor(tester, () => find.text('Type what you did').evaluate().isNotEmpty);
    expect(find.text('Log by voice'), findsOneWidget);
    await closeScene(tester, r);
  });

  testWidgets('the language can be changed and is remembered', (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech, listenNow: false);
    await tester.tap(find.text('English (India)'));
    await settle(tester);
    await tester.tap(find.text('English (United States)').last);
    await settle(tester);
    expect(speech.localeId, 'en_US');
    await waitFor(tester, () => r.app.settings.raw[voiceLocaleKey] == 'en_US');
    await closeScene(tester, r);
  });

  testWidgets('listening in the phone’s own language still shows the language, so another can be picked',
      (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput(localeId: null);
    await openVoiceSheet(tester, speech, listenNow: false);
    await tester.tap(find.text('Phone’s language'));
    await settle(tester);
    await tester.tap(find.text('English (India)').last);
    await settle(tester);
    expect(speech.localeId, 'en_IN');
    expect(find.text('English (India)'), findsOneWidget);
    await waitFor(tester, () => r.app.settings.raw[voiceLocaleKey] == 'en_IN');
    await closeScene(tester, r);
  });

  testWidgets('what the phone heard lists only the readings tried, and none as used when none made sense',
      (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('the weather is nice', isFinal: true, alternatives: [
      'the weather is fine',
      'the weather was nice',
      'weather is nice',
      'the weather is so nice',
      'the leather is nice',
    ]);
    await settle(tester);
    expect(find.text('Not understood · tap to fix'), findsOneWidget);

    // The words line comes before the chip that shows them too.
    await tester.longPress(find.text('“the weather is nice”').first);
    await settle(tester);
    expect(find.text('What the phone heard'), findsOneWidget);
    expect(find.text('“the weather is so nice”'), findsOneWidget);
    expect(find.text('“the leather is nice”'), findsNothing, reason: 'only the first five are read');
    expect(find.text('Used'), findsNothing);
    expect(find.text('None of these could be read as something to log. Type it instead.'), findsOneWidget);
    await closeScene(tester, r);
  });

  testWidgets('a reminder asked for at a time already gone today says so on its chip', (tester) async {
    final r = await scene(tester);
    r.clock.previewAt(18 * 60);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('remind me to call mom today at 5 pm', isFinal: true);
    await settle(tester);
    expect(find.text('Call mom · today 5:00 PM'), findsOneWidget);
    expect(find.text('That time has passed · tap to change'), findsOneWidget);
    await closeScene(tester, r);
  });

  testWidgets('a plan more than a year away shows its year, and its day can still be picked', (tester) async {
    final r = await scene(tester);
    r.clock.previewAt(12 * 60);
    final now = r.clock.now;
    // The first of March two years on is always more than a year away.
    final day = DateTime(now.year + 2, 3, 1);
    final date = planDate(day, now);
    expect(date, endsWith('${day.year}'));
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('remind me to renew the passport on 1 march ${day.year}', isFinal: true);
    await settle(tester);
    expect(find.text('Renew the passport · $date'), findsOneWidget);
    expect(find.text('Set a time · tap to pick one'), findsOneWidget);

    // No time was said: a tap asks for it first.
    await tester.tap(find.text('Renew the passport · $date'));
    await settle(tester);
    expect(find.byType(TimePickerDialog), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is Text && w.data?.toLowerCase() == 'time for renew the passport'),
      findsOneWidget,
    );
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(find.text('Renew the passport · $date 9:00 AM'), findsOneWidget);
    expect(find.text('Set a time · tap to pick one'), findsNothing);

    await tester.tap(find.text('Renew the passport · $date 9:00 AM'));
    await settle(tester);
    await tester.ensureVisible(find.text(date));
    await tester.tap(find.text(date));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(DatePickerDialog), findsOneWidget);
    Navigator.of(tester.element(find.byType(DatePickerDialog))).pop();
    await settle(tester);
    await closeScene(tester, r);
  });

  testWidgets('a plan said without a time asks for one, and isn’t added until it has one', (tester) async {
    final r = await scene(tester);
    r.clock.previewAt(12 * 60);
    final now = r.clock.now;
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    PlannedItem? plumber() => r.today.planOn(tomorrow).where((p) => p.activity.title == 'Call the plumber').firstOrNull;
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('drank 500 ml water', isFinal: true);
    await settle(tester);
    speech.hear('remind me to call the plumber tomorrow', isFinal: true);
    await settle(tester);
    expect(find.text('+500 ml water'), findsOneWidget);
    expect(find.text('Call the plumber · tomorrow'), findsOneWidget);
    expect(find.text('Set a time · tap to pick one'), findsOneWidget);

    // Add all asks for the time. Closed without one, the water goes in and
    // the plan stays in the sheet.
    await tester.tap(find.text('Add all'));
    await settle(tester);
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await waitFor(tester, () => r.water.todayMl == 500);
    await settle(tester);
    expect(find.text('Log by voice'), findsOneWidget, reason: 'the sheet stays for the plan');
    expect(find.text('+500 ml water · Call the plumber wasn’t added: no time set'), findsOneWidget);
    expect(find.text('+500 ml water'), findsNothing, reason: 'the water is added and its chip gone');
    expect(find.text('Call the plumber · tomorrow'), findsOneWidget);
    expect(plumber(), isNull);

    // A time picked on its chip, Add all puts it in the plan.
    await tester.tap(find.text('Call the plumber · tomorrow'));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await settle(tester);
    final fields = find.descendant(of: find.byType(TimePickerDialog), matching: find.byType(TextField));
    await tester.enterText(fields.last, '30');
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(find.text('Call the plumber · tomorrow 9:30 AM'), findsOneWidget);
    await tester.tap(find.text('Add all'));
    await waitFor(tester, () => plumber() != null);
    await settle(tester);
    expect(find.byType(TimePickerDialog), findsNothing, reason: 'a plan with a time isn’t asked again');
    final a = plumber()!.activity;
    expect((a.startMin, a.repeat, a.onceDay), (9 * 60 + 30, RepeatKind.once, dateKey(tomorrow)));
    await closeScene(tester, r);
  });

  testWidgets('closed by an alert while asking for a time, it asks nothing more over the page', (tester) async {
    final r = await scene(tester);
    r.clock.previewAt(12 * 60);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('drank 500 ml water', isFinal: true);
    await settle(tester);
    speech.hear('remind me to call the plumber tomorrow', isFinal: true);
    await settle(tester);
    speech.hear('remind me to pay the rent tomorrow', isFinal: true);
    await settle(tester);
    expect(find.text('Set a time · tap to pick one'), findsNWidgets(2));

    await tester.tap(find.text('Add all'));
    await settle(tester);
    expect(find.byType(TimePickerDialog), findsOneWidget);
    // An alert tapped now takes the app back to its tabs.
    backToTabs(tester.element(find.byType(TimePickerDialog)));
    await settle(tester);
    expect(find.byType(TimePickerDialog), findsNothing, reason: 'the second plan isn’t asked about over the page');
    await waitFor(tester, () => r.water.todayMl == 500);
    await settle(tester);
    expect(find.byType(TimePickerDialog), findsNothing);
    expect(find.text('Log by voice'), findsNothing);
    expect(find.text('+500 ml water · 2 plans weren’t added: no time set'), findsOneWidget);
    await closeScene(tester, r);
  });

  testWidgets('a chip tapped while it’s all being added opens nothing, and the sheet still closes', (tester) async {
    final r = await scene(tester);
    r.clock.previewAt(12 * 60);
    final now = r.clock.now;
    bool asha() => r.today.planOn(DateTime(now.year, now.month, now.day)).any((p) => p.activity.title == 'Call Asha');
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('drank 500 ml water', isFinal: true);
    await settle(tester);
    speech.hear('remind me to call Asha at 6 pm', isFinal: true);
    await settle(tester);
    expect(find.text('Call Asha · today 6:00 PM'), findsOneWidget);

    await tester.tap(find.text('Add all'));
    await settle(tester);
    // The writes take real time, so they are still going.
    expect(find.text('Adding…'), findsOneWidget);
    await tester.tap(find.text('Call Asha · today 6:00 PM'));
    await settle(tester);
    expect(find.text('What to do'), findsNothing, reason: 'the plan doesn’t open while it’s being added');
    await waitFor(tester, () => r.water.todayMl == 500 && asha());
    await settle(tester);
    expect(find.text('Log by voice'), findsNothing, reason: 'all of it went in, so the sheet closed');
    await closeScene(tester, r);
  });

  testWidgets('holding the words shows what the phone heard, and which reading was used', (tester) async {
    final r = await scene(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    // Right while speaking, then changed in the final words.
    speech.hear('drank 2 glasses of water');
    speech.hear('Frank who passes the daughter', isFinal: true);
    await settle(tester);
    expect(find.text('+500 ml water'), findsOneWidget);
    expect(find.text('“drank 2 glasses of water”'), findsOneWidget, reason: 'the words used are shown');

    await tester.longPress(find.text('“drank 2 glasses of water”'));
    await settle(tester);
    expect(find.text('What the phone heard'), findsOneWidget);
    expect(find.text('Listened in English (India). Best guess first.'), findsOneWidget);
    expect(find.text('“Frank who passes the daughter”'), findsOneWidget);
    expect(find.text('“drank 2 glasses of water”'), findsNWidgets(2));
    expect(find.text('Used'), findsOneWidget);
    await closeScene(tester, r);
  });

  testWidgets('something done that isn’t in the plan is added to today, with its name and time', (tester) async {
    final r = await scene(tester);
    r.clock.previewAt(12 * 60);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('I meditated for 15 minutes', isFinal: true);
    await settle(tester);
    expect(find.text('Meditation done · 15 min · added to today'), findsOneWidget);

    await tester.tap(find.text('Meditation done · 15 min · added to today'));
    await settle(tester);
    expect(find.text('Not in today’s plan, so it’s added to today as done, ending now.'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('more time'));
    await settle(tester);
    expect(find.text('20 min'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'What you did'), 'Breathing');
    await settle(tester);
    await tester.tap(find.text('Done').last);
    await settle(tester);
    expect(find.text('Breathing done · 20 min · added to today'), findsOneWidget);

    await tester.tap(find.text('Add all'));
    await waitFor(tester, () => r.today.planOn(r.today.day).any((p) => p.activity.title == 'Breathing' && p.isDone));
    final added = r.today.planOn(r.today.day).singleWhere((p) => p.activity.title == 'Breathing').activity;
    expect(added.durationMin, 20);
    await closeScene(tester, r);
  });

  testWidgets('a plan said aloud: check it, change its time and alert, add it to the plan, then undo', (tester) async {
    final r = await scene(tester);
    r.clock.previewAt(12 * 60);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('remind me to call mom at 7 pm', isFinal: true);
    await settle(tester);
    expect(find.text('Call mom · today 7:00 PM'), findsOneWidget);
    expect(find.text('1 to add · tap one to change it'), findsOneWidget);

    await tester.tap(find.text('Call mom · today 7:00 PM'));
    await settle(tester);
    expect(find.text('Plan'), findsOneWidget);
    expect(find.text('Alerts at 7:00 PM, as it starts.'), findsOneWidget);

    // Half past seven, typed into the time picker.
    await tester.tap(find.text('7:00 PM'));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await settle(tester);
    final fields = find.descendant(of: find.byType(TimePickerDialog), matching: find.byType(TextField));
    await tester.enterText(fields.last, '30');
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(find.text('7:30 PM'), findsOneWidget);
    expect(find.text('Call mom · today 7:30 PM'), findsOneWidget);

    await tester.ensureVisible(find.text('10 min'));
    await tester.tap(find.text('10 min'));
    await settle(tester);
    expect(find.text('Alerts at 7:20 PM, 10 min before.'), findsOneWidget);
    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.text('Call mom · today 7:30 PM'), findsOneWidget);

    await tester.tap(find.text('Add all'));
    PlannedItem? added() => r.today.planOn(r.today.day).where((p) => p.activity.title == 'Call mom').firstOrNull;
    await waitFor(tester, () => added() != null);
    await settle(tester);
    expect(find.text('Log by voice'), findsNothing, reason: 'the sheet closes');
    expect(find.text('Call mom · today 7:30 PM'), findsOneWidget, reason: 'the snack says what was added');
    final a = added()!.activity;
    expect((a.startMin, a.durationMin, a.repeat, a.onceDay, a.alertBefore),
        (19 * 60 + 30, 15, RepeatKind.once, r.today.todayKey, 10));

    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => added() == null);
    await closeScene(tester, r);
  });

  testWidgets('a plan’s sheet fits a small phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    usePhoneSize(tester, size: const Size(360, 780));
    final r = await openRig(tester);
    r.clock.previewAt(12 * 60);
    await tester.pumpWidget(voiceApp(r));
    await settle(tester);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('yoga class every Monday and Thursday at 7 am, remind me 15 minutes before', isFinal: true);
    await settle(tester);
    expect(find.text('Yoga class · Mon, Thu 7:00 AM'), findsOneWidget);

    await tester.tap(find.text('Yoga class · Mon, Thu 7:00 AM'));
    await settle(tester);
    expect(find.text('Mon, Thu'), findsOneWidget, reason: 'the days said stay offered');
    expect(find.text('Alerts at 6:45 AM, 15 min before.'), findsOneWidget);
    // Once, the day can be picked too: everything still fits.
    await tester.tap(find.text('Once'));
    await settle(tester);
    expect(find.text('Tomorrow'), findsOneWidget);
    await tester.ensureVisible(find.text('Done'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    await closeScene(tester, r);
  });

  testWidgets('with activity alerts off a plan is still added, and the sheet says so', (tester) async {
    final r = await scene(tester);
    r.clock.previewAt(12 * 60);
    await tester.runAsync(() => r.app.setAlertPref(AlertPrefs.keyActivities, false));
    await waitFor(tester, () => !r.app.settings.alerts.activities);
    final speech = FakeSpeechInput();
    await openVoiceSheet(tester, speech);
    speech.hear('gym at 6 pm every weekday', isFinal: true);
    await settle(tester);

    await tester.tap(find.text('Gym · weekdays 6:00 PM'));
    await settle(tester);
    expect(find.text('Activity alerts are off in Settings › Alerts, so this only shows in your plan.'), findsOneWidget);
    expect(find.text('Pick a date'), findsNothing, reason: 'a repeat has no one day');

    // Just once, tomorrow.
    await tester.tap(find.text('Once'));
    await settle(tester);
    await tester.tap(find.text('Tomorrow'));
    await settle(tester);
    expect(find.text('Gym · tomorrow 6:00 PM'), findsOneWidget);
    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await settle(tester);

    await tester.tap(find.text('Add all'));
    final now = r.clock.now;
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    PlannedItem? added() => r.today.planOn(tomorrow).where((p) => p.activity.title == 'Gym').firstOrNull;
    await waitFor(tester, () => added() != null);
    final a = added()!.activity;
    expect((a.category, a.startMin, a.durationMin, a.repeat, a.onceDay, a.alertBefore),
        (KCategory.workout, 18 * 60, 60, RepeatKind.once, dateKey(tomorrow), 0));
    await closeScene(tester, r);
  });

  group('opened from a tile, a shortcut or a widget', () {
    testWidgets('what is understood goes in by itself after a countdown, with Undo', (tester) async {
      final r = await scene(tester);
      final speech = FakeSpeechInput();
      await openVoiceSheet(tester, speech, addWhenHeard: true);
      expect(speech.starts, 1, reason: 'it opens listening');

      speech.hear('drank 500 ml water and had 2 eggs', isFinal: true);
      await settle(tester);
      expect(find.text('Adding in 3 · tap one to change it'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Adding in 2 · tap one to change it'), findsOneWidget);
      expect(r.water.todayMl, 0, reason: 'nothing goes in before the countdown ends');

      await tester.pump(const Duration(seconds: 2));
      await waitFor(tester, () => r.water.todayMl == 500 && r.meals.logsOn(r.today.day).length == 1);
      await settle(tester);
      expect(find.text('Log by voice'), findsNothing, reason: 'the sheet closes');
      expect(find.text('2 things logged'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await waitFor(tester, () => r.water.todayMl == 0 && r.meals.logsOn(r.today.day).isEmpty);
      await closeScene(tester, r);
    });

    testWidgets('Add all adds at once, without waiting for the countdown', (tester) async {
      final r = await scene(tester);
      final speech = FakeSpeechInput();
      await openVoiceSheet(tester, speech, addWhenHeard: true);
      speech.hear('drank 500 ml water', isFinal: true);
      await settle(tester);
      await tester.tap(find.text('Add all'));
      await waitFor(tester, () => r.water.todayMl == 500);
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(r.water.todayMl, 500, reason: 'added once');
      await closeScene(tester, r);
    });

    testWidgets('saying more starts the countdown over', (tester) async {
      final r = await scene(tester);
      final speech = FakeSpeechInput();
      await openVoiceSheet(tester, speech, addWhenHeard: true);
      speech.hear('drank 500 ml water', isFinal: true);
      await settle(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Adding in 1 · tap one to change it'), findsOneWidget);

      // Speaking again: no countdown while listening, a full one after.
      speech.hear('and 2 eggs');
      await tester.pump();
      expect(find.textContaining('Adding in'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(r.water.todayMl, 0);
      speech.hear('had 2 eggs', isFinal: true);
      await settle(tester);
      expect(find.text('Adding in 3 · tap one to change it'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await waitFor(tester, () => r.water.todayMl == 500 && r.meals.logsOn(r.today.day).length == 1);
      await settle(tester);
      await closeScene(tester, r);
    });

    testWidgets('touching a chip stops the countdown, and then Add all is yours to tap', (tester) async {
      final r = await scene(tester);
      final speech = FakeSpeechInput();
      await openVoiceSheet(tester, speech, addWhenHeard: true);
      speech.hear('drank 500 ml water', isFinal: true);
      await settle(tester);
      expect(find.text('Adding in 3 · tap one to change it'), findsOneWidget);

      await tester.tap(find.text('+500 ml water'));
      await settle(tester);
      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.text('1 to add · tap one to change it'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await writesLand(tester);
      expect(r.water.todayMl, 0, reason: 'nothing goes in by itself once you have touched it');

      // Nor after saying more.
      speech.hear('had 2 eggs', isFinal: true);
      await settle(tester);
      expect(find.textContaining('Adding in'), findsNothing);
      await tester.tap(find.text('Add all'));
      await waitFor(tester, () => r.water.todayMl == 500);
      await settle(tester);
      await closeScene(tester, r);
    });

    testWidgets('typing stops the countdown too', (tester) async {
      final r = await scene(tester);
      final speech = FakeSpeechInput();
      await openVoiceSheet(tester, speech, addWhenHeard: true);
      speech.hear('drank 500 ml water', isFinal: true);
      await settle(tester);
      await tester.tap(find.byType(TextField));
      await settle(tester);
      expect(find.textContaining('Adding in'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await writesLand(tester);
      expect(r.water.todayMl, 0);
      await closeScene(tester, r);
    });

    testWidgets('nothing goes in by itself while some of it needs you: words not understood, a plan with no time',
        (tester) async {
      final r = await scene(tester);
      final speech = FakeSpeechInput();
      await openVoiceSheet(tester, speech, addWhenHeard: true);
      speech.hear('drank 500 ml water and flibbertigibbet', isFinal: true);
      await settle(tester);
      expect(find.text('+500 ml water'), findsOneWidget);
      expect(find.textContaining('Adding in'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await writesLand(tester);
      expect(r.water.todayMl, 0);
      Navigator.of(tester.element(find.text('Log by voice'))).pop();
      await settle(tester);

      await openVoiceSheet(tester, speech, addWhenHeard: true);
      speech.hear('remind me to call the plumber tomorrow', isFinal: true);
      await settle(tester);
      expect(find.text('Set a time · tap to pick one'), findsOneWidget);
      expect(find.textContaining('Adding in'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(TimePickerDialog), findsNothing, reason: 'it doesn’t ask by itself');
      await closeScene(tester, r);
    });

    testWidgets('a plan with its time goes in by itself', (tester) async {
      final r = await scene(tester);
      r.clock.previewAt(12 * 60);
      final now = r.clock.now;
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final speech = FakeSpeechInput();
      await openVoiceSheet(tester, speech, addWhenHeard: true);
      speech.hear('remind me to call mom tomorrow at 8 pm', isFinal: true);
      await settle(tester);
      expect(find.text('Adding in 3 · tap one to change it'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await waitFor(tester, () => r.today.planOn(tomorrow).any((p) => p.activity.title == 'Call mom'));
      await settle(tester);
      expect(find.text('Log by voice'), findsNothing);
      await closeScene(tester, r);
    });

    testWidgets('opened in the app, nothing goes in by itself', (tester) async {
      final r = await scene(tester);
      final speech = FakeSpeechInput();
      await openVoiceSheet(tester, speech);
      speech.hear('drank 500 ml water', isFinal: true);
      await settle(tester);
      expect(find.text('1 to add · tap one to change it'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await writesLand(tester);
      expect(r.water.todayMl, 0);
      expect(find.text('Log by voice'), findsOneWidget);
      await closeScene(tester, r);
    });
  });
}
