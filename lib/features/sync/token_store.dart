import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// What this phone keeps to stay signed in to the sync server: the server's
/// address, the account and the two tokens. Saved as one piece, so the access
/// and refresh tokens always match.
@immutable
class SyncCredentials {
  const SyncCredentials({
    required this.serverUrl,
    required this.email,
    required this.userId,
    required this.accessToken,
    required this.refreshToken,
  });

  /// Reads what [toJson] wrote; throws [FormatException] for anything else.
  factory SyncCredentials.fromJson(Map<String, Object?> j) {
    String text(String key) => j[key] is String ? j[key] as String : throw FormatException('Missing $key');
    return SyncCredentials(
      serverUrl: text('server_url'),
      email: text('email'),
      userId: text('user_id'),
      accessToken: text('access_token'),
      refreshToken: text('refresh_token'),
    );
  }

  final String serverUrl;
  final String email;
  final String userId;
  final String accessToken;
  final String refreshToken;

  /// The same sign-in with new tokens (after a refresh).
  SyncCredentials withTokens(String access, String refresh) => SyncCredentials(
        serverUrl: serverUrl,
        email: email,
        userId: userId,
        accessToken: access,
        refreshToken: refresh,
      );

  /// The stored form, read back by [SyncCredentials.fromJson].
  Map<String, Object?> toJson() => {
        'server_url': serverUrl,
        'email': email,
        'user_id': userId,
        'access_token': accessToken,
        'refresh_token': refreshToken,
      };
}

/// Keeps the sync sign-in between launches. Tokens never go in the database:
/// it syncs and is backed up, and they belong to this phone alone.
abstract class TokenStore {
  /// The phone's encrypted storage; memory in the browser preview, where a
  /// reload simply asks you to sign in again.
  factory TokenStore.platform() => kIsWeb ? MemoryTokenStore() : SecureTokenStore();

  /// The saved sign-in, or null when signed out.
  Future<SyncCredentials?> read();

  /// Saves the sign-in, replacing any before it.
  Future<void> write(SyncCredentials credentials);

  /// Forgets the sign-in.
  Future<void> clear();
}

/// Keeps the sign-in in memory only: for tests and the browser preview.
class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this._credentials]);

  SyncCredentials? _credentials;

  @override
  Future<SyncCredentials?> read() async => _credentials;

  @override
  Future<void> write(SyncCredentials credentials) async => _credentials = credentials;

  @override
  Future<void> clear() async => _credentials = null;
}

/// Keeps the sign-in in the phone's encrypted storage (Android Keystore).
/// Where the plugin is missing it falls back to memory; storage that can't be
/// read (such as after a phone-to-phone copy, whose keys stay behind) reads
/// as signed out.
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'ojas_sync_credentials';

  final FlutterSecureStorage _storage;
  final _memory = MemoryTokenStore();
  bool _missing = false;

  @override
  Future<SyncCredentials?> read() async {
    if (_missing) return _memory.read();
    try {
      final saved = await _storage.read(key: _key);
      if (saved == null) return null;
      final json = jsonDecode(saved);
      return json is Map<String, Object?> ? SyncCredentials.fromJson(json) : null;
    } on MissingPluginException {
      _missing = true;
      return _memory.read();
    } on PlatformException catch (e) {
      debugPrint('Sync sign-in unreadable, signing out: $e');
      return null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(SyncCredentials credentials) async {
    if (_missing) return _memory.write(credentials);
    try {
      await _storage.write(key: _key, value: jsonEncode(credentials.toJson()));
    } on MissingPluginException {
      _missing = true;
      await _memory.write(credentials);
    } on PlatformException catch (e) {
      // Signed in for this launch; the next one asks to sign in again.
      debugPrint('Sync sign-in not saved: $e');
      await _memory.write(credentials);
    }
  }

  @override
  Future<void> clear() async {
    await _memory.clear();
    if (_missing) return;
    try {
      await _storage.delete(key: _key);
    } on MissingPluginException {
      _missing = true;
    } on PlatformException catch (e) {
      debugPrint('Could not clear the sync sign-in: $e');
    }
  }
}
