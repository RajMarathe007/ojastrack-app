// The phone's recogniser wrapper, against a stand-in for the speech plugin's
// channel: what happens when Android doesn't answer, or the sheet goes away
// while the microphone is still waking up.
//
// The plugin is one object for the whole run, so these tests share it and
// run in order: the first one wakes it up and reads (or fails to read) the
// phone's languages.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/features/voice/speech_input.dart';

const _plugin = MethodChannel('plugin.csdcorp.com/speech_to_text');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// The methods the plugin was asked for, in order.
  final calls = <String>[];

  /// Whether the phone answers when asked for its languages.
  var answersLocales = true;

  setUp(() {
    calls.clear();
    answersLocales = true;
    messenger.setMockMethodCallHandler(_plugin, (call) {
      calls.add(call.method);
      return switch (call.method) {
        // Android 13 and later never answer this without on-device speech.
        'locales' => answersLocales ? Future.value(['en_IN:English (India)']) : Completer<List<Object?>>().future,
        'initialize' || 'listen' || 'stop' || 'cancel' => Future.value(true),
        _ => Future.value(),
      };
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(_plugin, null));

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

  test('the language: the one picked before, then Indian English, then the phone’s English', () {
    const india = SpeechLocale('en_IN', 'English (India)');
    const us = SpeechLocale('en_US', 'English (United States)');
    const hindi = SpeechLocale('hi_IN', 'Hindi (India)');
    expect(pickLocale([us, india], saved: 'en-US'), 'en_US');
    expect(pickLocale([us, india]), 'en_IN');
    expect(pickLocale([us, hindi]), 'en_US');
    expect(pickLocale([hindi, us]), 'en_US');
    expect(pickLocale([hindi]), isNull);
    expect(pickLocale(const []), isNull);
  });
}
