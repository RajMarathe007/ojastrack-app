// Makes OjasTrack's alert tones: short sounds built from sine waves, written
// as 16-bit mono WAV files for Android (res/raw) and the browser preview
// (web/tones). Nothing is sampled, so the sounds are the app's own.
//
// Run from the app folder after changing a tone:
//   dart tool/make_tones.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const rate = 32000;

/// Every tone keeps its partials below this, well under half the rate.
const _highest = rate * 0.45;

void main() {
  final tones = <String, Float64List Function()>{
    'chime': chime,
    'drop': drop,
    'marimba': marimba,
    'bell': bell,
    'pulse': pulse,
    'rise': rise,
    'spark': spark,
  };
  for (final dir in ['android/app/src/main/res/raw', 'web/tones']) {
    Directory(dir).createSync(recursive: true);
  }
  for (final MapEntry(key: name, value: make) in tones.entries) {
    final samples = finish(make());
    final wav = encodeWav(samples);
    for (final dir in ['android/app/src/main/res/raw', 'web/tones']) {
      File('$dir/ojas_tone_$name.wav').writeAsBytesSync(wav);
    }
    stdout.writeln('${name.padRight(8)} ${(samples.length / rate).toStringAsFixed(2)} s  '
        '${(wav.length / 1024).toStringAsFixed(0)} KB  ${stats(samples)}');
  }
}

// The tones.

/// Activities: two glassy notes a fifth apart.
Float64List chime() {
  final s = _length(1.6);
  void note(double at, double f, double amp) {
    partial(s, at: at, freq: f, amp: amp, decay: 0.55, detune: 0.6);
    partial(s, at: at, freq: f * 2, amp: amp * 0.10, decay: 0.30);
    partial(s, at: at, freq: f * 2.76, amp: amp * 0.22, decay: 0.18);
    partial(s, at: at, freq: f * 5.40, amp: amp * 0.07, decay: 0.07);
  }

  note(0, 880, 0.8); // A5
  note(0.15, 1318.5, 1); // E6
  return reverb(s, wet: 0.22);
}

/// Water: two drops, each a quick upward bloop.
Float64List drop() {
  final s = _length(0.9);
  glide(s, at: 0, from: 520, to: 1500, tau: 0.028, amp: 1, decay: 0.065);
  glide(s, at: 0, from: 1040, to: 3000, tau: 0.028, amp: 0.08, decay: 0.03);
  glide(s, at: 0.2, from: 640, to: 1800, tau: 0.024, amp: 0.65, decay: 0.055);
  glide(s, at: 0.2, from: 1280, to: 3600, tau: 0.024, amp: 0.05, decay: 0.025);
  return reverb(s, wet: 0.28, room: 0.8);
}

/// Protein: three wooden mallet notes.
Float64List marimba() {
  final s = _length(1);
  void note(double at, double f, double amp) {
    partial(s, at: at, freq: f, amp: amp, decay: 0.32, attack: 0.0015);
    partial(s, at: at, freq: f * 3.93, amp: amp * 0.22, decay: 0.06, attack: 0.001);
    partial(s, at: at, freq: f * 9.2, amp: amp * 0.05, decay: 0.02, attack: 0.001);
    tap(s, at: at, amp: amp * 0.06);
  }

  note(0, 1174.7, 0.85); // D6
  note(0.12, 880, 0.75); // A5
  note(0.24, 1174.7, 1); // D6
  return reverb(s, wet: 0.14);
}

/// Study: one small struck bell, shimmering as it fades.
Float64List bell() {
  final s = _length(2.4);
  const f = 740.0; // F#5
  for (final (ratio, amp, decay) in const [
    (0.5, 0.30, 1.9),
    (1.0, 1.00, 1.5),
    (1.19, 0.38, 1.1),
    (1.5, 0.22, 0.8),
    (2.0, 0.42, 0.7),
    (2.52, 0.14, 0.45),
    (3.0, 0.10, 0.35),
    (4.07, 0.06, 0.22),
    (5.4, 0.03, 0.12),
  ]) {
    partial(s, at: 0, freq: f * ratio, amp: amp, decay: decay, attack: 0.0025, detune: 0.9 * ratio);
  }
  tap(s, at: 0, amp: 0.04);
  return reverb(s, wet: 0.18);
}

/// Timers: two rounds of three beeps, the last one higher.
Float64List pulse() {
  final s = _length(1.35);
  void beep(double at, double f) {
    const on = 0.085, rise = 0.004, fall = 0.008;
    final i0 = (at * rate).round();
    final n = math.min(s.length - i0, ((on + fall * 8) * rate).round());
    for (var i = 0; i < n; i++) {
      final t = i / rate;
      final env = t < rise
          ? math.sin(math.pi / 2 * t / rise)
          : t < on
              ? 1.0
              : math.exp(-(t - on) / fall);
      var y = 0.0;
      for (final (h, a) in const [(1, 1.0), (3, 0.30), (5, 0.12), (7, 0.05)]) {
        if (f * h < _highest) y += a * math.sin(2 * math.pi * f * h * t);
      }
      s[i0 + i] += 0.8 * env * y;
    }
  }

  for (final at in const [0.0, 0.62]) {
    beep(at, 1046.5); // C6
    beep(at + 0.14, 1046.5);
    beep(at + 0.28, 1318.5); // E6
  }
  return reverb(s, wet: 0.08);
}

/// Three notes climbing a major chord.
Float64List rise() {
  final s = _length(1.4);
  for (final (i, f) in const [1046.5, 1318.5, 1568.0].indexed) {
    final last = i == 2;
    final at = i * 0.11;
    partial(s, at: at, freq: f, amp: last ? 1 : 0.8, decay: last ? 0.6 : 0.3, attack: 0.004, detune: 0.5);
    partial(s, at: at, freq: f * 2, amp: 0.18, decay: last ? 0.3 : 0.15);
    partial(s, at: at, freq: f * 3, amp: 0.06, decay: 0.1);
  }
  return reverb(s, wet: 0.2);
}

/// A quick bright run up five notes.
Float64List spark() {
  final s = _length(1.2);
  for (final (i, f) in const [1318.5, 1568.0, 1760.0, 2093.0, 2637.0].indexed) {
    final at = i * 0.05;
    final amp = 0.55 + 0.1 * i;
    partial(s, at: at, freq: f, amp: amp, decay: i == 4 ? 0.45 : 0.18, attack: 0.002, detune: 1.2);
    partial(s, at: at, freq: f * 2.4, amp: amp * 0.16, decay: 0.06);
    partial(s, at: at, freq: f * 4.1, amp: amp * 0.05, decay: 0.03);
  }
  return reverb(s, wet: 0.26, room: 0.8);
}

// Building blocks.

Float64List _length(double seconds) => Float64List((seconds * rate).round());

/// Adds a sine starting [at] seconds in, rising over [attack] and fading
/// with time constant [decay]. With [detune], two sines that far apart in Hz
/// beat slowly, as real bells do.
void partial(
  Float64List out, {
  required double at,
  required double freq,
  required double amp,
  required double decay,
  double attack = 0.002,
  double detune = 0,
}) {
  if (freq + detune >= _highest) throw ArgumentError('$freq Hz is too high for $rate Hz');
  final i0 = (at * rate).round();
  final n = math.min(out.length - i0, (decay * 10 * rate).round());
  final pairs = detune == 0 ? [(freq, amp)] : [(freq - detune / 2, amp / 2), (freq + detune / 2, amp / 2)];
  for (final (f, a) in pairs) {
    final w = 2 * math.pi * f / rate;
    for (var i = 0; i < n; i++) {
      final t = i / rate;
      final env = (t < attack ? math.sin(math.pi / 2 * t / attack) : 1) * math.exp(-t / decay);
      out[i0 + i] += a * env * math.sin(w * i);
    }
  }
}

/// Adds a sine whose pitch slides from [from] towards [to] (time constant
/// [tau]), as a drop of water does.
void glide(
  Float64List out, {
  required double at,
  required double from,
  required double to,
  required double tau,
  required double amp,
  required double decay,
  double attack = 0.002,
}) {
  if (math.max(from, to) >= _highest) throw ArgumentError('$to Hz is too high for $rate Hz');
  final i0 = (at * rate).round();
  final n = math.min(out.length - i0, (decay * 10 * rate).round());
  var phase = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    final f = from + (to - from) * (1 - math.exp(-t / tau));
    phase += 2 * math.pi * f / rate;
    out[i0 + i] += amp * (1 - math.exp(-t / attack)) * math.exp(-t / decay) * math.sin(phase);
  }
}

var _seed = 20261225;

/// Even noise between -1 and 1, the same on every run.
double _noise() {
  _seed = (_seed * 1103515245 + 12345) & 0x7fffffff;
  return _seed / 0x3fffffff - 1;
}

/// Adds the soft knock of a mallet: a few milliseconds of band-limited noise.
void tap(Float64List out, {required double at, required double amp}) {
  final i0 = (at * rate).round();
  final n = math.min(out.length - i0, (0.012 * rate).round());
  var low = 0.0, lower = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    // Two smoothing steps take off the hiss; subtracting the slower one
    // takes off the rumble.
    low += 0.35 * (_noise() - low);
    lower += 0.05 * (low - lower);
    out[i0 + i] += amp * (low - lower) * math.exp(-t / 0.003) * 3;
  }
}

/// A small room: four echoes fed back through a gentle damper (Schroeder's
/// design), then smeared by two all-pass filters. [wet] is how much of it
/// is heard; [room] how long it rings.
Float64List reverb(Float64List dry, {double wet = 0.15, double room = 0.78}) {
  final echoes = Float64List(dry.length);
  const combs = [0.0297, 0.0371, 0.0411, 0.0437];
  for (final d in combs) {
    final buf = Float64List((d * rate).round());
    var j = 0;
    var damp = 0.0;
    for (var i = 0; i < dry.length; i++) {
      final y = buf[j];
      damp = y * 0.7 + damp * 0.3;
      buf[j] = dry[i] + damp * room;
      j = (j + 1) % buf.length;
      echoes[i] += y / combs.length;
    }
  }
  for (final d in const [0.005, 0.0017]) {
    const g = 0.7;
    final buf = Float64List((d * rate).round());
    var j = 0;
    for (var i = 0; i < echoes.length; i++) {
      final w = echoes[i] + g * buf[j];
      echoes[i] = -g * w + buf[j];
      buf[j] = w;
      j = (j + 1) % buf.length;
    }
  }
  return Float64List.fromList([
    for (var i = 0; i < dry.length; i++) dry[i] * (1 - wet * 0.5) + echoes[i] * wet * 2.2,
  ]);
}

/// Loudest 200 ms, as RMS: how loud a tone sounds, near enough.
double _loudness(Float64List s) {
  final window = (0.2 * rate).round();
  final hop = (0.01 * rate).round();
  var best = 0.0;
  for (var start = 0; start + window <= s.length; start += hop) {
    var sum = 0.0;
    for (var i = start; i < start + window; i++) {
      sum += s[i] * s[i];
    }
    best = math.max(best, math.sqrt(sum / window));
  }
  return best;
}

double _peak(Float64List s) => s.fold(0.0, (m, x) => math.max(m, x.abs()));

/// Makes every tone about as loud as the others without clipping, takes off
/// any offset, and fades the last 60 ms to silence.
Float64List finish(Float64List s) {
  final mean = s.fold(0.0, (a, x) => a + x) / s.length;
  for (var i = 0; i < s.length; i++) {
    s[i] -= mean;
  }
  const target = 0.28; // about -11 dBFS over the loudest 200 ms
  const ceiling = 0.89; // -1 dBFS
  var gain = target / _loudness(s);
  gain = math.min(gain, ceiling / _peak(s));
  final fade = (0.06 * rate).round();
  for (var i = 0; i < s.length; i++) {
    final left = s.length - 1 - i;
    final fadeOut = left < fade ? 0.5 - 0.5 * math.cos(math.pi * left / fade) : 1.0;
    final fadeIn = i < 32 ? i / 32 : 1.0;
    s[i] *= gain * fadeOut * fadeIn;
  }
  return s;
}

String stats(Float64List s) {
  String db(double v) => '${(20 * math.log(v) / math.ln10).toStringAsFixed(1)} dBFS';
  return 'peak ${db(_peak(s))}, loudest 200 ms ${db(_loudness(s))}';
}

/// 16-bit PCM WAV, mono, with a touch of noise to smooth the rounding.
Uint8List encodeWav(Float64List s) {
  final data = ByteData(44 + s.length * 2);
  void text(int at, String t) {
    for (var i = 0; i < t.length; i++) {
      data.setUint8(at + i, t.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + s.length * 2, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, 1, Endian.little); // mono
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, s.length * 2, Endian.little);
  for (var i = 0; i < s.length; i++) {
    final dither = (_noise() + _noise()) / 2;
    final v = (s[i] * 32767 + dither).round().clamp(-32768, 32767);
    data.setInt16(44 + i * 2, v, Endian.little);
  }
  return data.buffer.asUint8List();
}
