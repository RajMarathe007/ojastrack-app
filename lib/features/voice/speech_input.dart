import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// What the microphone is doing, as the voice sheet shows it.
enum SpeechPhase {
  /// Ready: tap to talk.
  idle,

  /// Asking for the microphone or waking the recogniser.
  starting,

  /// Hearing you; words arrive while you speak.
  listening,

  /// The microphone permission was refused: only the phone's settings can
  /// turn it back on, so the sheet offers them (and typing).
  denied,

  /// No speech recognition here (the browser, or a phone without it):
  /// typing only.
  unavailable,

  /// It didn't work this time (nothing heard, no network): try again.
  failed,
}

/// A language the phone can listen in, such as "en_IN" · "English (India)".
@immutable
class SpeechLocale {
  const SpeechLocale(this.id, this.name);

  final String id;
  final String name;

  @override
  bool operator ==(Object other) => other is SpeechLocale && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'SpeechLocale($id)';
}

/// The setting that remembers the language you picked for speaking.
const voiceLocaleKey = 'voice_locale';

/// The language to listen in: the one you picked, else Indian English, else
/// the phone's own English, else any English, else the phone's default
/// (null). [available] lists the phone's own language first, as Android does.
String? pickLocale(List<SpeechLocale> available, {String? saved}) {
  String norm(String id) => id.replaceAll('-', '_').toLowerCase();
  SpeechLocale? find(bool Function(String id) test) => available.where((l) => test(norm(l.id))).firstOrNull;
  if (saved != null) {
    final mine = find((id) => id == norm(saved));
    if (mine != null) return mine.id;
  }
  final english = find((id) => id == 'en_in') ??
      (available.isNotEmpty && norm(available.first.id).startsWith('en') ? available.first : null) ??
      find((id) => id.startsWith('en'));
  return english?.id;
}

/// Listens to you and turns speech into words for the voice sheet. One
/// [SpeechInput] lives as long as one sheet; [SpeechInput.forPlatform]
/// picks the phone's recogniser on Android and typing-only elsewhere, and
/// [FakeSpeechInput] stands in for tests.
abstract class SpeechInput extends ChangeNotifier {
  SpeechInput([this._phase = SpeechPhase.idle]);

  /// The phone's recogniser on Android; typing only in the browser and elsewhere.
  static SpeechInput forPlatform({String? savedLocale}) =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? DeviceSpeechInput(savedLocale: savedLocale)
          : NoSpeechInput();

  SpeechPhase _phase;
  String _words = '';
  String? _problem;
  List<SpeechLocale> _locales = const [];
  String? _localeId;
  bool _disposed = false;

  /// True once the current utterance has been handed over, so a final
  /// result and a "done" for the same words don't log them twice.
  bool _over = true;
  final _heard = StreamController<List<String>>.broadcast();

  /// How loud you are right now, 0 (quiet) to 1, for the rings around the
  /// microphone. Kept apart so only the rings redraw as it changes.
  final level = ValueNotifier<double>(0);

  SpeechPhase get phase => _phase;

  /// The words heard so far: partial while you speak, then the final ones.
  String get words => _words;

  /// What went wrong, in plain words, when [phase] is [SpeechPhase.failed].
  String? get problem => _problem;

  /// Languages the phone can listen in (empty until the microphone first starts).
  List<SpeechLocale> get locales => _locales;

  /// The language used for listening; null is the phone's default.
  String? get localeId => _localeId;

  SpeechLocale? get locale => _locales.where((l) => l.id == _localeId).firstOrNull;

  bool get listening => _phase == SpeechPhase.listening || _phase == SpeechPhase.starting;

  /// Whether speaking is possible at all here; when false, only typing is.
  bool get canSpeak => _phase != SpeechPhase.unavailable;

  /// Each finished utterance: what was heard, best reading first, then the
  /// recogniser's other guesses (so "drank to glasses" can be read either way).
  Stream<List<String>> get heard => _heard.stream;

  /// Starts listening (asking for the microphone the first time).
  Future<void> start();

  /// Stops listening and keeps what was heard.
  Future<void> stop();

  /// Stops listening and drops what was heard.
  Future<void> cancel();

  /// Listens in [id] from the next [start] on.
  void useLocale(String id) {
    if (id == _localeId) return;
    _localeId = id;
    _changed();
  }

  void _set(SpeechPhase phase, {String? problem}) {
    if (_disposed) return;
    _phase = phase;
    _problem = problem;
    if (phase != SpeechPhase.listening) level.value = 0;
    if (phase != SpeechPhase.listening && phase != SpeechPhase.starting) _over = true;
    _changed();
  }

  void _setWords(String words) {
    if (words == _words) return;
    _words = words;
    _changed();
  }

  /// Starts a new utterance: nothing heard yet.
  void _begin(SpeechPhase phase) {
    _words = '';
    _over = false;
    _set(phase);
  }

  /// An utterance is over: shows [readings].first and hands them to the
  /// sheet, once per utterance.
  void _finish(List<String> readings) {
    if (_over) return;
    _over = true;
    final clean = [
      for (final r in readings)
        if (r.trim().isNotEmpty) r.trim(),
    ];
    if (clean.isNotEmpty) _words = clean.first;
    _set(SpeechPhase.idle);
    if (clean.isNotEmpty && !_heard.isClosed) _heard.add(clean);
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _heard.close();
    level.dispose();
    super.dispose();
  }
}

/// Speech in the browser preview and on phones without a recogniser:
/// nothing to listen with, so the sheet offers typing only.
class NoSpeechInput extends SpeechInput {
  NoSpeechInput() : super(SpeechPhase.unavailable);

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {}
}

/// The phone's own speech recognition, through speech_to_text.
///
/// The plugin is one object for the whole app and takes its listeners only
/// on the first successful start, so each sheet points them back at itself
/// before it listens.
class DeviceSpeechInput extends SpeechInput {
  DeviceSpeechInput({this.savedLocale});

  /// The language you picked before (the [voiceLocaleKey] setting).
  final String? savedLocale;

  final _stt = SpeechToText();

  /// The phone's languages, read once per run of the app.
  static List<SpeechLocale>? _knownLocales;

  /// That one read of the languages. Android 13 and later never answer it
  /// on a phone without on-device recognition, so listening waits for it
  /// only briefly, and only the first time.
  static Future<void>? _readingLocales;
  static const _localesWait = Duration(seconds: 2);

  /// The recogniser waking up, shared while it is under way: it takes one
  /// request at a time and fails any other.
  static Future<bool>? _waking;

  /// Quiet and loud ends of Android's sound level (in dB), for the rings.
  static const _quietDb = -2.0, _loudDb = 10.0;

  /// How long a pause ends what you are saying, and the longest you can talk.
  static const pauseFor = Duration(seconds: 3);
  static const listenFor = Duration(seconds: 40);

  /// Waits for the final words after the microphone closes; some phones
  /// never send them, and then what was heard last is used.
  Timer? _lateFinal;

  @override
  Future<void> start() async {
    if (listening) return;
    _lateFinal?.cancel();
    _begin(SpeechPhase.starting);
    if (!await _ready()) return;
    // Closed, stopped or cancelled while the recogniser woke up: the
    // microphone must not open for a sheet that no longer wants it.
    if (_disposed || _phase != SpeechPhase.starting) return;
    _stt.errorListener = _onError;
    _stt.statusListener = _onStatus;
    try {
      await _stt.listen(
        onResult: _onResult,
        onSoundLevelChange: _onLevel,
        listenOptions: SpeechListenOptions(
          partialResults: true,
          listenMode: ListenMode.dictation,
          cancelOnError: true,
          localeId: _localeId,
          pauseFor: pauseFor,
          listenFor: listenFor,
        ),
      );
      if (_disposed) {
        await _stt.cancel();
        return;
      }
      if (_phase == SpeechPhase.starting) _set(SpeechPhase.listening);
    } on Object catch (e) {
      debugPrint('Could not start listening: $e');
      _set(SpeechPhase.failed, problem: 'The microphone didn’t start. Try again, or type instead.');
    }
  }

  /// Wakes the recogniser (asking for the microphone if needed) and reads
  /// the phone's languages. False, with [phase] saying why, when it can't.
  Future<bool> _ready() async {
    try {
      final ok = await (_waking ??= _stt
          .initialize(
            onError: _onError,
            onStatus: _onStatus,
            options: [SpeechToText.androidNoBluetooth],
          )
          .whenComplete(() => _waking = null));
      if (!ok) {
        _set(SpeechPhase.denied);
        return false;
      }
    } on PlatformException catch (e) {
      debugPrint('Speech is not available: $e');
      _set(SpeechPhase.unavailable);
      return false;
    } on MissingPluginException {
      _set(SpeechPhase.unavailable);
      return false;
    }
    if (_knownLocales == null) {
      final first = _readingLocales == null;
      final reading = _readingLocales ??= _readLocales(_stt);
      if (first) await reading.timeout(_localesWait, onTimeout: () {});
    }
    _locales = _knownLocales ?? const [];
    // Without the list, the language picked before is still worth asking for.
    _localeId ??= pickLocale(_locales, saved: savedLocale) ?? (_locales.isEmpty ? savedLocale : null);
    return true;
  }

  /// Reads the phone's languages into [_knownLocales] (none when it can't).
  static Future<void> _readLocales(SpeechToText stt) async {
    try {
      _knownLocales = [for (final l in await stt.locales()) SpeechLocale(l.localeId, l.name)];
    } on Object catch (e) {
      debugPrint('Could not read speech languages: $e');
      _knownLocales = const [];
    }
  }

  void _onResult(SpeechRecognitionResult r) {
    if (_disposed || _over) return;
    if (_phase == SpeechPhase.starting) _phase = SpeechPhase.listening;
    if (r.finalResult) {
      _finish([for (final a in r.alternates) a.recognizedWords]);
    } else {
      _setWords(r.recognizedWords);
    }
  }

  void _onLevel(double db) {
    if (_disposed) return;
    final v = ((db - _quietDb) / (_loudDb - _quietDb)).clamp(0.0, 1.0);
    // Smoothed, so the rings swell and settle instead of flickering.
    level.value = level.value * 0.55 + v * 0.45;
  }

  void _onStatus(String status) {
    if (_disposed) return;
    switch (status) {
      case SpeechToText.listeningStatus:
        if (_phase == SpeechPhase.starting) _set(SpeechPhase.listening);
      case SpeechToText.notListeningStatus:
        // The microphone closed; the final words follow shortly.
        level.value = 0;
        _lateFinal?.cancel();
        _lateFinal = Timer(const Duration(seconds: 3), _finishWithHeard);
      case SpeechToText.doneStatus:
        _finishWithHeard();
    }
  }

  /// Ends the utterance with what was heard so far, if it isn't over yet.
  void _finishWithHeard() {
    _lateFinal?.cancel();
    if (_disposed || _over) return;
    _finish(_words.isEmpty ? const [] : [_words]);
  }

  void _onError(SpeechRecognitionError e) {
    // Errors after the words were handed over (or after cancel) change nothing.
    if (_disposed || _over) return;
    debugPrint('Speech error: ${e.errorMsg}');
    if (e.errorMsg == 'error_permission') {
      _set(SpeechPhase.denied);
      return;
    }
    // A pause after some words is not an error: use what was heard.
    if (_words.isNotEmpty && (e.errorMsg == 'error_no_match' || e.errorMsg == 'error_speech_timeout')) {
      _finish([_words]);
      return;
    }
    _set(SpeechPhase.failed, problem: speechProblem(e.errorMsg));
  }

  @override
  Future<void> stop() async {
    if (!listening) return;
    if (_phase == SpeechPhase.starting) {
      // Not listening yet: back to idle, so it doesn't start after all.
      _set(SpeechPhase.idle);
      return;
    }
    try {
      await _stt.stop();
    } on Object catch (e) {
      debugPrint('Could not stop listening: $e');
      _finish(_words.isEmpty ? const [] : [_words]);
      return;
    }
    // The final words follow a stop. If the recogniser never sends them
    // (or never really started), what was heard is used, so the sheet
    // can't stay on "Listening…".
    _lateFinal?.cancel();
    _lateFinal = Timer(const Duration(seconds: 3), _finishWithHeard);
  }

  @override
  Future<void> cancel() async {
    final was = listening;
    _words = '';
    _set(SpeechPhase.idle);
    if (!was) return;
    try {
      await _stt.cancel();
    } on Object catch (e) {
      debugPrint('Could not cancel listening: $e');
    }
  }

  @override
  void dispose() {
    _lateFinal?.cancel();
    if (listening) _stt.cancel().catchError((Object _) {});
    // The plugin outlives this sheet: stop it calling into a closed one.
    if (_stt.errorListener == _onError) _stt.errorListener = null;
    if (_stt.statusListener == _onStatus) _stt.statusListener = null;
    super.dispose();
  }
}

/// The recogniser's error codes, in plain words.
String speechProblem(String code) => switch (code) {
      'error_no_match' || 'error_speech_timeout' => 'I didn’t catch that. Tap the microphone and try again.',
      'error_network' || 'error_network_timeout' || 'error_server' || 'error_server_disconnected' =>
        'Speech needs a connection right now. Try again, or type instead.',
      'error_busy' || 'error_too_many_requests' => 'The microphone is busy. Try again in a moment.',
      'error_audio_error' => 'The microphone isn’t working right now. Type instead.',
      'error_language_not_supported' || 'error_language_unavailable' =>
        'That language isn’t available for speech. Pick another one.',
      _ => 'Listening stopped. Try again, or type instead.',
    };

/// A speech input you drive by hand, for tests and screenshots: [hear]
/// what was said, [deny] the microphone, or make it [fail].
class FakeSpeechInput extends SpeechInput {
  FakeSpeechInput({
    SpeechPhase phase = SpeechPhase.idle,
    List<SpeechLocale> locales = const [
      SpeechLocale('en_IN', 'English (India)'),
      SpeechLocale('en_US', 'English (United States)'),
    ],
    String? localeId = 'en_IN',
    bool allowMicrophone = true,
  })  : _allow = allowMicrophone,
        super(phase) {
    _locales = locales;
    _localeId = localeId;
  }

  bool _allow;
  var starts = 0, stops = 0, cancels = 0;

  @override
  Future<void> start() async {
    starts++;
    if (_phase == SpeechPhase.unavailable) return;
    if (!_allow) {
      _set(SpeechPhase.denied);
      return;
    }
    _begin(SpeechPhase.listening);
  }

  @override
  Future<void> stop() async {
    stops++;
    if (listening) _finish(_words.isEmpty ? const [] : [_words]);
  }

  @override
  Future<void> cancel() async {
    cancels++;
    _words = '';
    _set(SpeechPhase.idle);
  }

  /// Words arriving: partial ones show as you speak; final ones end the utterance.
  void hear(String words, {bool isFinal = false, List<String> alternatives = const []}) {
    if (_over) _begin(SpeechPhase.listening);
    if (isFinal) {
      _finish([words, ...alternatives]);
    } else {
      _setWords(words);
    }
  }

  /// Sets the sound level (0–1).
  void setLevel(double v) => level.value = v.clamp(0.0, 1.0);

  /// Refuses the microphone, as if the permission was turned off.
  void deny() {
    _allow = false;
    _set(SpeechPhase.denied);
  }

  /// Gives the microphone back.
  void allow() {
    _allow = true;
    if (_phase == SpeechPhase.denied) _set(SpeechPhase.idle);
  }

  /// Fails this utterance with the recogniser's [code].
  void fail([String code = 'error_no_match']) => _set(SpeechPhase.failed, problem: speechProblem(code));
}

const _voiceChannel = MethodChannel('com.ojastrack.app/voice');

/// Opens this app's page in the phone's settings, where the microphone can
/// be allowed again. False when that isn't possible (the browser, or an
/// app without the voice channel), so the caller can explain instead.
Future<bool> openAppSettings() async {
  if (kIsWeb) return false;
  try {
    return await _voiceChannel.invokeMethod<bool>('openAppSettings') ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException catch (e) {
    debugPrint('Could not open app settings: $e');
    return false;
  }
}
