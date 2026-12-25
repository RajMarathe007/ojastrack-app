// The phone's recogniser wrapper, against a stand-in for the speech plugin's
// channel: what happens when Android doesn't answer, or the sheet goes away
// while the microphone is still waking up.
//
// The plugin is one object for the whole run, so these tests share it and
// run in order: the first one wakes it up and reads (or fails to read) the
// phone's languages.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/features/voice/speech_input.dart';

const _plugin = MethodChannel('plugin.csdcorp.com/speech_to_text');

/// Words the phone heard, as the plugin sends them: 0 while you speak, 1 for
/// a settled part, 2 for the final words.
String _result(List<String> readings, {required int type}) => jsonEncode({
      'alternates': [
        for (final r in readings) {'recognizedWords': r, 'confidence': 0.9},
      ],
      'resultType': type,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// The methods the plugin was asked for, in order.
  final calls = <String>[];

  /// The language each listen asked for (null: the phone's own).
  final listenedIn = <String?>[];

  /// Whether the phone answers when asked for its languages, and what it lists.
  var answersLocales = true;
  var phoneLocales = ['en_IN:English (India)'];

  setUp(() {
    calls.clear();
    listenedIn.clear();
    answersLocales = true;
    phoneLocales = ['en_IN:English (India)'];
    messenger.setMockMethodCallHandler(_plugin, (call) {
      calls.add(call.method);
      if (call.method == 'listen') listenedIn.add((call.arguments as Map?)?['localeId'] as String?);
      return switch (call.method) {
        // Android 13 and later never answer this without on-device speech.
        'locales' => answersLocales ? Future.value(phoneLocales) : Completer<List<Object?>>().future,
        'initialize' || 'listen' || 'stop' || 'cancel' => Future.value(true),
        _ => Future.value(),
      };
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(_plugin, null));

  /// The phone calling back, as Android does through the plugin.
  Future<void> phoneSays(String method, String arguments) => messenger.handlePlatformMessage(
        _plugin.name,
        _plugin.codec.encodeMethodCall(MethodCall(method, arguments)),
        (_) {},
      );

  testWidgets('a phone that never lists its languages still listens, after a short wait', (tester) async {
    answersLocales = false;
    final speech = DeviceSpeechInput(savedLocale: 'en_IN');
    unawaited(speech.start());
    await tester.pump();
    expect(speech.phase, SpeechPhase.starting);
    expect(calls, ['initialize', 'locales']);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(speech.phase, SpeechPhase.listening);
    expect(calls, contains('listen'));
    expect(speech.localeId, 'en_IN', reason: 'the language picked before is still asked for');

    await speech.cancel();
    speech.dispose();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the second time, it doesn’t wait for the languages again', (tester) async {
    final speech = DeviceSpeechInput();
    unawaited(speech.start());
    await tester.pump();
    expect(speech.phase, SpeechPhase.listening);
    expect(calls, isNot(contains('locales')));

    await speech.cancel();
    speech.dispose();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('closing the sheet while the microphone wakes up never opens it', (tester) async {
    final speech = DeviceSpeechInput();
    unawaited(speech.start());
    expect(speech.phase, SpeechPhase.starting);
    speech.dispose();
    await tester.pump(const Duration(seconds: 3));
    expect(calls, isNot(contains('listen')));
  });

  testWidgets('stopping while the microphone wakes up keeps it from listening', (tester) async {
    final speech = DeviceSpeechInput();
    unawaited(speech.start());
    await speech.stop();
    await tester.pump(const Duration(seconds: 3));
    expect(speech.phase, SpeechPhase.idle);
    expect(calls, isNot(contains('listen')));
    speech.dispose();
  });

  testWidgets('a stop that never gets its final words still ends listening', (tester) async {
    final speech = DeviceSpeechInput();
    unawaited(speech.start());
    await tester.pump();
    expect(speech.phase, SpeechPhase.listening);

    await speech.stop();
    await tester.pump(const Duration(seconds: 1));
    expect(speech.phase, SpeechPhase.listening, reason: 'the final words may still be on their way');
    await tester.pump(const Duration(seconds: 3));
    expect(speech.phase, SpeechPhase.idle);
    speech.dispose();
  });

  testWidgets('the final words come with the last ones shown while you spoke', (tester) async {
    final speech = DeviceSpeechInput();
    final heard = <List<String>>[];
    final sub = speech.heard.listen(heard.add);
    unawaited(speech.start());
    await tester.pump();
    expect(speech.phase, SpeechPhase.listening);

    await phoneSays('textRecognition', _result(['drank 2 glasses of water'], type: 0));
    expect(speech.words, 'drank 2 glasses of water');
    await phoneSays('textRecognition', _result(['Prank two glassess of water', 'prank 2 glasses of water'], type: 2));
    await phoneSays('notifyStatus', 'notListening');
    await phoneSays('notifyStatus', 'done');
    await tester.pump(const Duration(seconds: 4));
    expect(heard, [
      ['Prank two glassess of water', 'drank 2 glasses of water', 'prank 2 glasses of water'],
    ]);
    expect(speech.phase, SpeechPhase.idle);

    unawaited(sub.cancel());
    speech.dispose();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a “done” before the final words waits a moment for them', (tester) async {
    final speech = DeviceSpeechInput();
    final heard = <List<String>>[];
    final sub = speech.heard.listen(heard.add);
    unawaited(speech.start());
    await tester.pump();

    // A settled part, and then "done" before the final words.
    await phoneSays('textRecognition', _result(['had 2 eggs'], type: 1));
    await phoneSays('notifyStatus', 'notListening');
    await phoneSays('notifyStatus', 'done');
    await tester.pump(const Duration(milliseconds: 300));
    expect(heard, isEmpty, reason: 'the final words may still be on their way');

    await phoneSays('textRecognition', _result(['had 2 eggs', 'had two eggs'], type: 2));
    await tester.pump(const Duration(seconds: 4));
    expect(heard, [
      ['had 2 eggs', 'had two eggs'],
    ]);

    unawaited(sub.cancel());
    speech.dispose();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('Indian English the phone doesn’t have gives way to its own language, quietly', (tester) async {
    DeviceSpeechInput.forgetPhone();
    phoneLocales = ['en_US:English (United States)', 'hi_IN:Hindi (India)'];
    final speech = DeviceSpeechInput();
    unawaited(speech.start());
    await tester.pump();
    await tester.pump();
    expect(speech.phase, SpeechPhase.listening);
    expect(listenedIn, ['en_IN'], reason: 'asked for, though the phone doesn’t list it');
    expect(speech.locale?.name, 'English (India)');

    // Android closes the microphone, then says why.
    await phoneSays('notifyStatus', 'notListening');
    await phoneSays('notifyStatus', 'doneNoResult');
    await phoneSays('notifyError', jsonEncode({'errorMsg': 'error_language_not_supported', 'permanent': true}));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(listenedIn, ['en_IN', 'en_US']);
    expect(speech.phase, SpeechPhase.listening);
    expect(speech.problem, isNull);
    expect(speech.locale?.name, 'English (United States)');
    await speech.cancel();
    speech.dispose();

    // The next sheet this run asks for the phone's own language straight away…
    final next = DeviceSpeechInput();
    unawaited(next.start());
    await tester.pump();
    expect(listenedIn.last, 'en_US');
    await next.cancel();

    // …until Indian English is picked again.
    next.useLocale('en_IN');
    unawaited(next.start());
    await tester.pump();
    expect(listenedIn.last, 'en_IN');
    await next.cancel();
    next.dispose();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('on a phone set to Hindi, missing Indian English gives way to its English, not Hindi', (tester) async {
    DeviceSpeechInput.forgetPhone();
    // The phone lists its own language first.
    phoneLocales = ['hi_IN:Hindi (India)', 'en_US:English (United States)'];
    final speech = DeviceSpeechInput();
    unawaited(speech.start());
    await tester.pump();
    await tester.pump();
    expect(listenedIn, ['en_IN']);

    await phoneSays('notifyStatus', 'notListening');
    await phoneSays('notifyStatus', 'doneNoResult');
    await phoneSays('notifyError', jsonEncode({'errorMsg': 'error_language_not_supported', 'permanent': true}));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(listenedIn, ['en_IN', 'en_US'], reason: 'the app understands English');
    expect(speech.locale?.name, 'English (United States)');
    await speech.cancel();
    speech.dispose();
    await tester.pump(const Duration(seconds: 3));
  });

  test('the language: the one picked before, else Indian English, listed or not', () {
    const india = SpeechLocale('en_IN', 'English (India)');
    const us = SpeechLocale('en_US', 'English (United States)');
    const hindi = SpeechLocale('hi_IN', 'Hindi (India)');
    expect(pickLocale([us, india], saved: 'en-US'), 'en_US');
    expect(pickLocale([us], saved: 'hi_IN'), 'hi_IN', reason: 'picked, so asked for though not listed');
    expect(pickLocale([us, india]), 'en_IN');
    expect(pickLocale([const SpeechLocale('en-IN', 'English (India)')]), 'en-IN', reason: 'as the phone spells it');
    expect(pickLocale([us, hindi]), 'en_IN');
    expect(pickLocale([hindi]), 'en_IN');
    expect(pickLocale(const []), 'en_IN');
  });

  test('Indian English is named and offered even when the phone doesn’t list it', () {
    final speech = FakeSpeechInput(locales: const [SpeechLocale('en_US', 'English (United States)')]);
    expect(speech.locale?.name, 'English (India)');
    expect([for (final l in speech.localeChoices) l.id], ['en_IN', 'en_US']);
    speech.useLocale('en_US');
    expect(speech.locale?.name, 'English (United States)');
    speech.dispose();

    // One English language and others: every language is offered.
    final hindi = FakeSpeechInput(locales: const [SpeechLocale('hi_IN', 'Hindi (India)')]);
    expect([for (final l in hindi.localeChoices) l.id], ['en_IN', 'hi_IN']);
    hindi.dispose();
  });

  test('the last words shown while you spoke are read too, when the final ones differ', () async {
    final speech = FakeSpeechInput();
    final heard = <List<String>>[];
    final sub = speech.heard.listen(heard.add);
    await speech.start();
    speech.hear('drank 2 glasses');
    speech.hear('drank 2 glasses of water');
    speech.hear(
      'Prank two glassess of water',
      isFinal: true,
      alternatives: ['prank 2 glasses of water', 'Drank 2 glasses of water'],
    );
    await Future<void>.delayed(Duration.zero);
    expect(heard, [
      ['Prank two glassess of water', 'drank 2 glasses of water', 'prank 2 glasses of water'],
    ]);
    expect(speech.words, 'Prank two glassess of water');

    // The same words are one reading, and one utterance is handed over once.
    await speech.start();
    speech.hear('had 2 eggs');
    speech.hear('had 2 eggs', isFinal: true);
    await speech.stop();
    await Future<void>.delayed(Duration.zero);
    expect(heard, hasLength(2));
    expect(heard.last, ['had 2 eggs']);

    await sub.cancel();
    speech.dispose();
  });
}
