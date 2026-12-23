import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/features/voice/speech_input.dart';

import 'alert_service_test.dart' show Rig;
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
}
