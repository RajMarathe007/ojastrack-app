import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the PIN record and the count of wrong tries are kept.
abstract class SecretStore {
  /// The value kept under [key], or null when there is none.
  Future<String?> read(String key);

  /// Keeps [value] under [key], replacing what was there.
  Future<void> write(String key, String value);

  /// Forgets [key] and its value.
  Future<void> delete(String key);
}

/// The phone’s secure storage: values are encrypted with a key that stays in
/// the Android keystore, and they never go into OjasTrack’s backups.
class SecureSecretStore implements SecretStore {
  const SecureSecretStore([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Keeps secrets in memory only, for tests.
class MemorySecretStore implements SecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// PBKDF2 with HMAC-SHA256 (RFC 8018) for one 32-byte block: [rounds]
/// chained HMACs make every guess at a short PIN slow to check.
Uint8List pbkdf2Sha256(List<int> password, List<int> salt, int rounds) {
  final mac = Hmac(sha256, password);
  final first = Uint8List(salt.length + 4)
    ..setAll(0, salt)
    ..[salt.length + 3] = 1;
  var u = mac.convert(first).bytes;
  final out = Uint8List.fromList(u);
  for (var i = 1; i < rounds; i++) {
    u = mac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return out;
}

Uint8List _hashJob((String, Uint8List, int) job) => pbkdf2Sha256(utf8.encode(job.$1), job.$2, job.$3);

/// A stored PIN: how it was hashed, how many digits it has (the lock screen
/// shows that many dots and checks once they’re filled), its salt and hash.
/// Never the digits themselves.
@immutable
class PinRecord {
  const PinRecord({required this.rounds, required this.length, required this.salt, required this.hash});

  static const scheme = 'pbkdf2-sha256';

  final int rounds;
  final int length;
  final Uint8List salt;
  final Uint8List hash;

  /// `pbkdf2-sha256$rounds$length$salt$hash`, salt and hash in base64.
  String encode() => [scheme, rounds, length, base64.encode(salt), base64.encode(hash)].join(r'$');

  /// Reads [encode]’s text back; null for anything else.
  static PinRecord? decode(String? text) {
    final parts = text?.split(r'$');
    if (parts == null || parts.length != 5 || parts[0] != scheme) return null;
    final rounds = int.tryParse(parts[1]);
    final length = int.tryParse(parts[2]);
    if (rounds == null || rounds < 1 || length == null) return null;
    try {
      return PinRecord(rounds: rounds, length: length, salt: base64.decode(parts[3]), hash: base64.decode(parts[4]));
    } on FormatException {
      return null;
    }
  }
}

/// How a PIN check went.
enum PinStatus {
  /// The right PIN.
  right,

  /// Not the PIN; the try was counted.
  wrong,

  /// Too many wrong tries: nothing is checked until the wait is over.
  waiting,

  /// There is no PIN to check against.
  noPin,
}

/// The answer to [PinStore.check].
@immutable
class PinCheck {
  const PinCheck(this.status, {this.triesLeft = 0, this.waitUntil});

  final PinStatus status;

  /// After a wrong PIN: wrong tries left before a wait starts.
  final int triesLeft;

  /// When the PIN can be tried again, if there is a wait now (also right
  /// after the wrong try that started it).
  final DateTime? waitUntil;

  /// Whether it was the right PIN.
  bool get ok => status == PinStatus.right;
}

/// The app PIN: 4 to 6 digits, kept only as a salted, slow hash in the
/// phone’s secure storage. After [freeTries] wrong tries in a row each miss
/// brings a wait, [firstWait] at first and doubling up to [longestWait], and
/// the count survives restarting the app.
class PinStore {
  PinStore({SecretStore? store, this.rounds = defaultRounds, Random? random})
      : store = store ?? const SecureSecretStore(),
        _random = random ?? Random.secure();

  /// About a third of a second on a recent phone, off the UI thread.
  static const defaultRounds = 100000;

  /// A PIN has 4 to 6 digits.
  static const minLength = 4;
  static const maxLength = 6;

  /// Wrong tries in a row before each miss brings a wait.
  static const freeTries = 5;
  static const firstWait = Duration(seconds: 30);
  static const longestWait = Duration(hours: 1);

  /// Secure storage keys: the PIN record, the wrong tries in a row and when
  /// the wait ends. They start with lock_ like the lock’s settings.
  static const keyPin = 'lock_pin';
  static const keyFails = 'lock_pin_fails';
  static const keyWaitUntil = 'lock_pin_wait_until';

  final SecretStore store;

  /// Hash rounds for new PINs; a stored PIN keeps the rounds it was made with.
  final int rounds;
  final Random _random;

  /// Whether [pin] has 4 to 6 digits and nothing else.
  static bool isValid(String pin) => RegExp(r'^[0-9]{4,6}$').hasMatch(pin);

  /// The wait after the [fails]th wrong try in a row: none for the first
  /// four, then 30 seconds, doubling with each further miss up to an hour.
  static Duration? waitAfter(int fails) {
    if (fails < freeTries) return null;
    final seconds = firstWait.inSeconds << min(fails - freeTries, 16);
    return Duration(seconds: min(seconds, longestWait.inSeconds));
  }

  /// How many digits the PIN has, or null when there is none (or it can’t
  /// be read any more).
  Future<int?> pinLength() async => (await _record())?.length;

  /// Replaces the PIN with [pin] and forgets earlier wrong tries.
  Future<void> setPin(String pin) async {
    if (!isValid(pin)) throw ArgumentError.value(pin, 'pin', 'needs 4 to 6 digits');
    final salt = Uint8List.fromList(List.generate(16, (_) => _random.nextInt(256)));
    final hash = await _hash(pin, salt, rounds);
    await store.write(keyPin, PinRecord(rounds: rounds, length: pin.length, salt: salt, hash: hash).encode());
    await forgetMisses();
  }

  /// Forgets the PIN and the wrong tries.
  Future<void> clear() async {
    await store.delete(keyPin);
    await forgetMisses();
  }

  /// Forgets the wrong tries in a row and any wait, as the right PIN or the
  /// phone’s own unlock does. Storage that won’t let go only means fewer
  /// free tries next time, so it never stands in the way of getting in.
  Future<void> forgetMisses() async {
    try {
      await store.delete(keyFails);
      await store.delete(keyWaitUntil);
    } on Object catch (e) {
      debugPrint('Could not forget wrong PIN tries: $e');
    }
  }

  /// When the PIN can be tried again, or null if it can be tried now.
  Future<DateTime?> waitUntil(DateTime now) async {
    final ms = int.tryParse(await _read(keyWaitUntil) ?? '');
    if (ms == null) return null;
    var until = DateTime.fromMillisecondsSinceEpoch(ms);
    if (!until.isAfter(now)) return null;
    // A wait is never longer than it was set for. If it seems to be, the
    // clock went back, so the wait starts again from now.
    final longest = waitAfter(max(await _fails(), freeTries))!;
    if (until.difference(now) > longest) {
      until = now.add(longest);
      await store.write(keyWaitUntil, '${until.millisecondsSinceEpoch}');
    }
    return until;
  }

  /// Checks [pin] at [now]. Each try is counted before the slow hash runs,
  /// so closing the app halfway through gains nothing.
  Future<PinCheck> check(String pin, DateTime now) async {
    final record = await _record();
    if (record == null) return const PinCheck(PinStatus.noPin);
    final wait = await waitUntil(now);
    if (wait != null) return PinCheck(PinStatus.waiting, waitUntil: wait);
    final fails = await _fails() + 1;
    await store.write(keyFails, '$fails');
    if (_same(await _hash(pin, record.salt, record.rounds), record.hash)) {
      await forgetMisses();
      return const PinCheck(PinStatus.right);
    }
    final after = waitAfter(fails);
    if (after == null) return PinCheck(PinStatus.wrong, triesLeft: freeTries - fails);
    final until = now.add(after);
    await store.write(keyWaitUntil, '${until.millisecondsSinceEpoch}');
    return PinCheck(PinStatus.wrong, waitUntil: until);
  }

  /// The slow hash, on a background isolate when it takes long enough to
  /// stall the screen (starting one costs more than a few thousand rounds).
  Future<Uint8List> _hash(String pin, Uint8List salt, int rounds) =>
      rounds <= 20000 ? Future.value(_hashJob((pin, salt, rounds))) : compute(_hashJob, (pin, salt, rounds));

  Future<PinRecord?> _record() async => PinRecord.decode(await _read(keyPin));

  Future<int> _fails() async => int.tryParse(await _read(keyFails) ?? '') ?? 0;

  /// A value, or null when the phone’s storage can’t give it back (it resets
  /// itself when its key is lost, for example after moving to a new phone).
  Future<String?> _read(String key) async {
    try {
      return await store.read(key);
    } on Object catch (e) {
      debugPrint('Could not read $key: $e');
      return null;
    }
  }

  /// Compares in constant time, so timing reveals nothing about the hash.
  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
