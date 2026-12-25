// Pictures of the voice sheet, its states and the sheets for changing
// what was understood, in the day and night looks, to check by eye. Run
// with OJAS_SHOTS set to the folder for the PNGs, or to 1 for
// ojas_shots/voice in the system's temp folder. They never go into the repo.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/features/voice/speech_input.dart';

import 'alert_service_test.dart' show Rig;
import 'revision_screen_test.dart' show settle, until, waitFor;
import 'support/capture.dart';
import 'support/voice_scene.dart';

final skip = !Platform.environment.containsKey('OJAS_SHOTS');
final shots = switch (Platform.environment['OJAS_SHOTS']) {
  null || '1' => '${Directory.systemTemp.path}/ojas_shots/voice',
  final folder => folder,
};

String look(bool night) => night ? 'night' : 'day';

/// Everything at once, as one breath.
const aBusyMorning = 'drank 2 glasses of water, had 2 eggs and a roti, did 3 sets of 12 push-ups, '
    'studied channels for 45 minutes, weight 72.4, done with gym and the weather is nice';

/// The page at noon or at 10 PM in that time's look, with a Gym session in
/// today's plan, and the sheet open over it.
Future<Rig> scene(
  WidgetTester tester,
  SpeechInput speech, {
  required bool night,
  bool listenNow = true,
  Size size = phoneSize,
}) async {
  usePhoneSize(tester, size: size);
  final r = await openRig(tester);
  await tester.runAsync(() async {
    await r.addSoon('Gym');
    await until(r.today, () => r.today.planOn(r.today.day).any((p) => p.activity.title == 'Gym'));
  });
  r.clock.previewAt(night ? 22 * 60 : 12 * 60);
  await tester.pumpWidget(voiceApp(r));
  await settle(tester);
  await openVoiceSheet(tester, speech, listenNow: listenNow);
  await settle(tester);
  return r;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  for (final night in [false, true]) {
    testWidgets('waiting, with things to say, ${look(night)}', skip: skip, (tester) async {
      final speech = FakeSpeechInput();
      final r = await scene(tester, speech, night: night, listenNow: false);
      await savePng(tester, '$shots/idle-${look(night)}.png');
      await closeScene(tester, r);
    });

    testWidgets('listening, ${look(night)}', skip: skip, (tester) async {
      final speech = FakeSpeechInput();
      final r = await scene(tester, speech, night: night);
      speech
        ..setLevel(0.65)
        ..hear('drank 2 glasses of water and had');
      await settle(tester);
      await savePng(tester, '$shots/listening-${look(night)}.png');
      await closeScene(tester, r);
    });

    testWidgets('understood, ${look(night)}', skip: skip, (tester) async {
      final speech = FakeSpeechInput();
      final r = await scene(tester, speech, night: night);
      speech.hear(aBusyMorning, isFinal: true);
      await settle(tester);
      await savePng(tester, '$shots/understood-${look(night)}.png');
      await closeScene(tester, r);
    });

    testWidgets('the microphone refused, ${look(night)}', skip: skip, (tester) async {
      final speech = FakeSpeechInput(allowMicrophone: false);
      final r = await scene(tester, speech, night: night);
      await savePng(tester, '$shots/denied-${look(night)}.png');
      await tester.tap(find.text('Open settings'));
      await waitFor(tester, () => find.textContaining('Settings › Apps').evaluate().isNotEmpty);
      await settle(tester);
      await savePng(tester, '$shots/denied-by-hand-${look(night)}.png');
      await closeScene(tester, r);
    });

    testWidgets('typing only, ${look(night)}', skip: skip, (tester) async {
      final speech = NoSpeechInput();
      addTearDown(speech.dispose);
      final r = await scene(tester, speech, night: night);
      await tester.enterText(find.byType(TextField), 'had a bowl of poha and green tea');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      await savePng(tester, '$shots/typing-${look(night)}.png');
      await closeScene(tester, r);
    });

    testWidgets('changing a meal, ${look(night)}', skip: skip, (tester) async {
      final speech = FakeSpeechInput();
      final r = await scene(tester, speech, night: night);
      speech.hear('had 2 eggs, a roti and a bowl of dal for lunch', isFinal: true);
      await settle(tester);
      await tester.tap(find.textContaining('g protein'));
      await settle(tester);
      await savePng(tester, '$shots/adjust-meal-${look(night)}.png');
      await closeScene(tester, r);
    });

    testWidgets('changing water, ${look(night)}', skip: skip, (tester) async {
      final speech = FakeSpeechInput();
      final r = await scene(tester, speech, night: night);
      speech.hear('drank a bottle of water', isFinal: true);
      await settle(tester);
      await tester.tap(find.textContaining(RegExp(r'^\+')));
      await settle(tester);
      await savePng(tester, '$shots/adjust-water-${look(night)}.png');
      await closeScene(tester, r);
    });

    testWidgets('changing a plan, ${look(night)}', skip: skip, (tester) async {
      final speech = FakeSpeechInput();
      final r = await scene(tester, speech, night: night);
      speech.hear('remind me to call Asha tomorrow at 6 pm', isFinal: true);
      await settle(tester);
      await tester.tap(find.textContaining('Call Asha'));
      await settle(tester);
      await savePng(tester, '$shots/adjust-plan-${look(night)}.png');
      await closeScene(tester, r);
    });
  }

  testWidgets('understood, with plans', skip: skip, (tester) async {
    final speech = FakeSpeechInput();
    final r = await scene(tester, speech, night: false);
    speech.hear('drank 2 glasses of water, remind me to call mom at 7 and gym at 6 pm every weekday', isFinal: true);
    await settle(tester);
    await savePng(tester, '$shots/understood-plans-day.png');
    await closeScene(tester, r);
  });

  testWidgets('changing a workout', skip: skip, (tester) async {
    final speech = FakeSpeechInput();
    final r = await scene(tester, speech, night: false);
    speech.hear('did 3 sets of 10 bench press at 40 kg', isFinal: true);
    await settle(tester);
    await tester.tap(find.textContaining('Bench press'));
    await settle(tester);
    await savePng(tester, '$shots/adjust-workout-day.png');
    await closeScene(tester, r);
  });

  testWidgets('changing study time', skip: skip, (tester) async {
    final speech = FakeSpeechInput();
    final r = await scene(tester, speech, night: true);
    speech.hear('studied channels for 45 minutes', isFinal: true);
    await settle(tester);
    await tester.tap(find.textContaining('min study'));
    await settle(tester);
    await savePng(tester, '$shots/adjust-study-night.png');
    await closeScene(tester, r);
  });

  testWidgets('something did not come through', skip: skip, (tester) async {
    final speech = FakeSpeechInput();
    final r = await scene(tester, speech, night: false);
    speech.fail('error_network');
    await settle(tester);
    await savePng(tester, '$shots/failed-day.png');
    await closeScene(tester, r);
  });

  testWidgets('added, with Undo', skip: skip, (tester) async {
    final speech = FakeSpeechInput();
    final r = await scene(tester, speech, night: false);
    speech.hear('drank 500 ml water and had 2 eggs', isFinal: true);
    await settle(tester);
    await tester.tap(find.text('Add all'));
    await waitFor(tester, () => find.text('Undo').evaluate().isNotEmpty);
    await settle(tester);
    await savePng(tester, '$shots/added-day.png');
    await closeScene(tester, r);
  });

  testWidgets('large text on a small phone', skip: skip, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final speech = FakeSpeechInput();
    final r = await scene(tester, speech, night: false, size: const Size(360, 780));
    speech.hear(aBusyMorning, isFinal: true);
    await settle(tester);
    await savePng(tester, '$shots/large-text-day.png');
    await closeScene(tester, r);
  });

  testWidgets('large text, waiting', skip: skip, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final speech = FakeSpeechInput();
    final r = await scene(tester, speech, night: true, listenNow: false, size: const Size(360, 780));
    await savePng(tester, '$shots/large-text-idle-night.png');
    await closeScene(tester, r);
  });

  testWidgets('large text, changing a plan', skip: skip, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final speech = FakeSpeechInput();
    final r = await scene(tester, speech, night: false, size: const Size(360, 780));
    speech.hear('yoga class every Monday and Thursday at 7 am, remind me 15 minutes before', isFinal: true);
    await settle(tester);
    await tester.tap(find.textContaining('Yoga class'));
    await settle(tester);
    await savePng(tester, '$shots/large-text-adjust-plan-day.png');
    await tester.ensureVisible(find.text('Done'));
    await settle(tester);
    await savePng(tester, '$shots/large-text-adjust-plan-end-day.png');
    await closeScene(tester, r);
  });
}
