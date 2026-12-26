import 'dart:js_interop';

/// The browser's audio player, as much of it as a short sound needs.
@JS('Audio')
extension type _Audio._(JSObject _) implements JSObject {
  external factory _Audio(String src);
  external JSPromise<JSAny?> play();
  external void pause();
}

_Audio? _playing;

/// Plays web/tones/[file].wav; false when the browser won't.
Future<bool> playToneFile(String file) async {
  stopToneFile();
  final audio = _playing = _Audio('tones/$file.wav');
  try {
    await audio.play().toDart;
    return true;
  } on Object {
    if (identical(_playing, audio)) _playing = null;
    return false;
  }
}

void stopToneFile() {
  _playing?.pause();
  _playing = null;
}
