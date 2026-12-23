import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../data/repositories.dart';
import 'sync_api.dart';
import 'sync_engine.dart';
import 'token_store.dart';

/// Where sync stands.
enum SyncStatus {
  /// No account on this phone: everything stays here.
  signedOut,

  /// Signed in, nothing running.
  idle,

  /// A run is going.
  syncing,

  /// The last run failed; [SyncService.message] says why and
  /// [SyncService.lastOk] when it last worked.
  error,
}

/// What a check of the server's address found.
enum ServerCheck {
  awake('Server is awake'),
  wokeUp('Server is awake. It was asleep, so that took a moment.'),
  asleep('No answer yet. Free servers can take a minute to wake up, so try again shortly.'),
  unreachable('Can’t reach that address. Check it and your connection.'),
  notOjas('Something answers there, but it isn’t an OjasTrack server.'),
  invalid('Enter an address like https://your-app.onrender.com.');

  const ServerCheck(this.message);

  /// What to tell the person, in plain words.
  final String message;

  /// Whether the server answered as it should.
  bool get ok => this == awake || this == wokeUp;
}

/// A name for this phone in the server's list of sign-ins.
String defaultDeviceName() {
  if (kIsWeb) return 'Chrome preview';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'Android phone',
    TargetPlatform.iOS => 'iPhone',
    TargetPlatform.windows => 'Windows PC',
    TargetPlatform.macOS => 'Mac',
    TargetPlatform.linux => 'Linux PC',
    TargetPlatform.fuchsia => 'Device',
  };
}

/// Whether [email] has the shape of an address (the server checks it too).
bool looksLikeEmail(String email) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim());

/// A sync problem in plain words, for the sync screen. With [retries] off
/// (signing in, deleting the cloud copy) nothing tries again by itself, so
/// the words ask the person to.
String describeSyncError(SyncException e, {bool retries = true}) => switch (e) {
      SyncOffline(timedOut: true) =>
        'The server didn’t answer in time. Free servers can take a minute to wake up, so try again shortly.',
      SyncOffline() => 'Can’t reach the server. Check your connection and the address.',
      SyncUnauthorized(code: 'invalid_credentials') => 'That email and password don’t match.',
      SyncUnauthorized() => 'Your sign-in has ended. Sign in again to keep syncing.',
      SyncRateLimited(:final retryAfter) => retries
          ? 'The server asked for a short break. Sync tries again in ${_wait(retryAfter)}.'
          : 'The server asked for a short break. Try again in ${_wait(retryAfter)}.',
      SyncRejected(code: 'email_taken') => 'That email already has an account. Sign in instead.',
      SyncRejected(code: 'invalid_email') => 'That email address doesn’t look right.',
      SyncRejected(code: 'weak_password') => 'Use a password of 8 to 72 characters.',
      SyncRejected(:final message) => message.isEmpty ? 'The server turned that down.' : message,
      SyncServerError() => retries
          ? 'The server ran into a problem. Sync tries again in a few minutes.'
          : 'The server ran into a problem. Try again in a few minutes.',
    };

String _wait(Duration d) => d.inSeconds < 90 ? '${d.inSeconds} seconds' : '${(d.inSeconds / 60).round()} minutes';

/// Keeps this phone in step with the owner's own server.
///
/// Signed in, it syncs when the app starts, when it comes back to the front,
/// and 45 seconds after local changes (later changes push that back, up to
/// three minutes), but never more than once a minute. Its own writes to the
/// database don't count as changes. Failed runs try again later, waiting
/// longer each time. Tokens live in a [TokenStore], never in the database.
class SyncService extends ChangeNotifier {
  SyncService({
    required this.db,
    TokenStore? tokens,
    http.Client? client,
    String? deviceName,
    this.changeDelay = const Duration(seconds: 45),
    this.maxDelay = const Duration(minutes: 3),
    this.minGap = const Duration(minutes: 1),
    this.coldTimeout = const Duration(seconds: 75),
    this.warmTimeout = const Duration(seconds: 30),
    this.slowAfter = const Duration(seconds: 4),
    this.batchRows = 200,
    this.pageSize = 500,
    this.watchLifecycle = true,
    DateTime Function()? now,
  })  : tokens = tokens ?? TokenStore.platform(),
        deviceName = deviceName ?? defaultDeviceName(),
        _client = client ?? http.Client(),
        _ownsClient = client == null,
        _now = now ?? DateTime.now;

  final OjasDatabase db;
  final TokenStore tokens;
  final String deviceName;

  /// How long after a local change to sync, and the longest a stream of
  /// changes can push that back.
  final Duration changeDelay;
  final Duration maxDelay;

  /// Automatic runs start at least this far apart.
  final Duration minGap;
  final Duration coldTimeout;
  final Duration warmTimeout;
  final Duration slowAfter;
  final int batchRows;
  final int pageSize;

  /// Whether to sync when the app comes back to the front (off in tests that
  /// run without a Flutter binding).
  final bool watchLifecycle;

  final http.Client _client;
  final bool _ownsClient;

  /// Real time: [lastOk] and the run timing match the database's updated_at.
  final DateTime Function() _now;

  SyncStatus _status = SyncStatus.signedOut;
  SyncCredentials? _creds;
  SyncApi? _api;
  SyncEngine? _engine;

  /// Why the last run or account action failed, or a note such as "Cloud
  /// copy deleted"; null when all is well.
  String? message;

  /// When the last run finished without a problem.
  DateTime? lastOk;

  /// How far the current run has got.
  SyncProgress? progress;

  /// The account as the server last described it (see [refreshAccount]).
  SyncAccount? account;

  /// Signing in, creating an account or deleting the cloud copy.
  bool busy = false;

  /// Checking a server address.
  bool checking = false;

  /// The first request is slow: the server is probably waking up.
  bool waking = false;

  bool _started = false;
  bool _disposed = false;
  bool _deleting = false;
  int _holds = 0;
  bool _heldBack = false;
  int _generation = 0;
  Future<void>? _running;
  bool _again = false;
  Timer? _timer;
  DateTime? _dueAt;
  bool _dueByChange = false;
  DateTime? _pendingSince;
  DateTime? _lastRun;
  Duration? _backoff;
  StreamSubscription<Set<TableUpdate>>? _changes;
  AppLifecycleListener? _lifecycle;

  /// Where sync stands now.
  SyncStatus get status => _status;

  /// Whether this phone has a sign-in to a server.
  bool get signedIn => _creds != null;

  /// Local changes are waiting for the next run.
  bool get pending => _pendingSince != null;

  /// The account signed in to, while signed in.
  String? get email => _creds?.email;

  /// The server signed in to (https://...), while signed in.
  String? get serverUrl => _creds?.serverUrl;

  /// A word or two for the Settings row.
  String get summary => switch (_status) {
        SyncStatus.signedOut => 'Off',
        SyncStatus.idle => 'On',
        SyncStatus.syncing => 'Syncing',
        SyncStatus.error => 'Paused',
      };

  /// Loads the saved sign-in, starts watching for changes and the app coming
  /// back to the front, and syncs once if signed in.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    final saved = await tokens.read();
    lastOk = await _quietly<DateTime?>(() => SyncEngine.lastSyncedAt(db));
    if (_disposed) return;
    if (saved != null) _useSession(saved);
    _listen();
    if (watchLifecycle) _lifecycle = AppLifecycleListener(onResume: _resumed, onHide: _hidden);
    _notify();
    if (signedIn) _plan(_now(), byChange: false);
  }

  /// Whether [server] answers as an OjasTrack server (GET /healthz).
  Future<ServerCheck> checkServer(String server) async {
    final url = normalizeServerUrl(server);
    if (url == null) return ServerCheck.invalid;
    final api = _newApi(url)..startRun();
    checking = true;
    _notify();
    final watch = Stopwatch()..start();
    try {
      final health = await api.health();
      if (!health.ok) return ServerCheck.notOjas;
      return watch.elapsed >= slowAfter ? ServerCheck.wokeUp : ServerCheck.awake;
    } on SyncOffline catch (e) {
      return e.timedOut ? ServerCheck.asleep : ServerCheck.unreachable;
    } on SyncException {
      return ServerCheck.notOjas;
    } finally {
      _closeApi(api);
      checking = false;
      _notify();
    }
  }

  /// Signs this phone in to an existing account on [server]. Returns what
  /// went wrong in plain words, or null when signed in (a first sync starts).
  Future<String?> signIn({required String server, required String email, required String password}) =>
      _enter(server, email, password, create: false);

  /// Creates an account on [server] and signs this phone in to it.
  Future<String?> register({required String server, required String email, required String password}) =>
      _enter(server, email, password, create: true);

  Future<String?> _enter(String server, String email, String password, {required bool create}) async {
    final url = normalizeServerUrl(server);
    if (url == null) return 'Enter your server’s address first, like https://your-app.onrender.com.';
    final address = email.trim().toLowerCase();
    if (!looksLikeEmail(address)) return 'Enter your email address.';
    final bytes = utf8.encode(password).length;
    if (bytes < 8) return 'Passwords have at least 8 characters.';
    if (bytes > 72) return 'Use a password of 8 to 72 characters.';
    if (busy) return null;
    busy = true;
    message = null;
    _notify();
    final api = _newApi(url)..startRun();
    try {
      final session = create
          ? await api.register(address, password, deviceName)
          : await api.login(address, password, deviceName);
      final creds = SyncCredentials(
        serverUrl: url,
        email: session.user.email,
        userId: session.user.id,
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
      );
      await _stopRun();
      // A fresh start with this account: a new device id (a phone copied
      // from another must not share its id), and everything sent and read.
      // Done before the sign-in is saved, so a phone closed in between can't
      // wake up signed in with another account's cursor.
      await SyncEngine.forget(db, newDevice: true);
      await tokens.write(creds);
      final settings = SettingsRepository(db);
      await settings.set(SyncKeys.server, url);
      await settings.set(SyncKeys.email, creds.email);
      if (_disposed) return null;
      lastOk = null;
      _useSession(creds, api);
      unawaited(_sync());
      return null;
    } on SyncException catch (e) {
      _closeApi(api);
      return describeSyncError(e, retries: false);
    } on Object catch (e, st) {
      debugPrint('Sync: signing in stopped on this phone: $e\n$st');
      _closeApi(api);
      return 'Something went wrong on this phone. Try again.';
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Signs this phone out and tells the server to forget its sign-in. Its
  /// entries stay on the phone; the cloud copy stays on the server.
  ///
  /// Completes once this phone is signed out and no run is touching the
  /// database any more, so erasing data right after is safe. Telling the
  /// server carries on in the background: a sleeping server can take a
  /// minute to answer, and the phone has already forgotten the sign-in.
  Future<void> signOut() async {
    final creds = _creds;
    if (creds == null) return;
    _dropSession();
    _status = SyncStatus.signedOut;
    message = null;
    _notify();
    await tokens.clear();
    await _settle();
    unawaited(_endOnServer(creds));
  }

  /// Revokes [creds]' refresh token on the server. Offline, the server lets
  /// it run out on its own.
  Future<void> _endOnServer(SyncCredentials creds) async {
    SyncApi? api;
    try {
      api = SyncApi(
        creds.serverUrl,
        client: _client,
        coldTimeout: coldTimeout,
        warmTimeout: warmTimeout,
        slowAfter: slowAfter,
      )..refreshToken = creds.refreshToken;
      await api.logout();
    } on Object catch (e) {
      debugPrint('Sync: sign-out not confirmed by the server: $e');
    } finally {
      api?.close();
    }
  }

  /// Deletes the account and everything on the server, then signs out. The
  /// phone keeps all its data. Returns what went wrong, or null.
  Future<String?> deleteCloudCopy() async {
    if (_creds == null || busy) return null;
    busy = true;
    // No run may start until this is over: rows sent while the account is
    // being deleted could outlive it on the server.
    _deleting = true;
    _timer?.cancel();
    _timer = null;
    _dueAt = null;
    _notify();
    try {
      await _stopRun();
      final api = _api;
      if (api == null) return null;
      api.startRun();
      await api.deleteMe();
      _dropSession();
      await tokens.clear();
      await SyncEngine.forget(db, newDevice: true);
      lastOk = null;
      _status = SyncStatus.signedOut;
      message = 'Cloud copy deleted. Everything is still on this phone.';
      return null;
    } on SyncUnauthorized {
      await _sessionEnded();
      return 'Your sign-in has ended. Sign in again, then delete the cloud copy.';
    } on SyncException catch (e) {
      return describeSyncError(e, retries: false);
    } finally {
      _deleting = false;
      busy = false;
      // Still signed in (the server couldn't be reached): changes made
      // meanwhile go up as usual.
      if (pending) _plan(_now(), byChange: false);
      _notify();
    }
  }

  /// Syncs now, without the once-a-minute wait. While a run is going, this
  /// waits for it and runs once more afterwards.
  Future<void> syncNow() => _sync();

  /// Reads how much the server holds (GET /v1/me) into [account].
  Future<void> refreshAccount() async {
    final api = _api;
    if (api == null) return;
    try {
      // Between runs the server may be asleep: allow for it waking up.
      if (_running == null) api.startRun();
      final a = await api.me();
      if (api != _api) return;
      account = a;
      _notify();
    } on SyncUnauthorized {
      if (api == _api) await _sessionEnded();
    } on SyncException catch (e) {
      debugPrint('Sync: could not read the account: $e');
    }
  }

  /// After a backup is restored: forgets where sync had got to and takes a
  /// new device id (a backup from another phone may carry that phone's).
  /// Signed in, the restored data also becomes the newest copy, so the next
  /// run makes the server and other phones match it instead of undoing the
  /// restore (SyncEngine.claimRestore). Call it once the restore has
  /// finished.
  Future<void> resetAfterRestore() async {
    await _stopRun();
    if (signedIn) {
      // The restored data becomes the newest copy, here and on the server,
      // so the next sync can't undo the restore.
      await SyncEngine.claimRestore(db, now: _now());
    } else {
      await SyncEngine.forget(db, newDevice: true);
    }
    lastOk = null;
    _notify();
    if (signedIn) _plan(_now(), byChange: false);
  }

  /// Runs [task] with sync on hold: a run that is going stops first, and
  /// none starts until [task] is over; one that was asked for meanwhile
  /// then goes ahead. A restore goes through here, so no sync run writes
  /// into the data while it is replaced.
  Future<T> pausedFor<T>(Future<T> Function() task) async {
    _holds++;
    try {
      await _stopRun();
      return await task();
    } finally {
      _holds--;
      if (_holds == 0 && _heldBack) {
        _heldBack = false;
        _plan(_now(), byChange: false);
      }
    }
  }

  void _resumed() => _plan(_now(), byChange: false);

  /// Leaving the app with changes waiting: send them while it still can.
  void _hidden() {
    if (_pendingSince != null) _plan(_now(), byChange: false);
  }

  void _listen() {
    if (_disposed) return;
    _changes ??= db.tableUpdates(TableUpdateQuery.onAllTables(SyncEngine.tablesOf(db))).listen((_) => _changed());
  }

  void _mute() {
    _changes?.cancel();
    _changes = null;
  }

  /// A local change: sync [changeDelay] after the last one.
  void _changed() {
    if (!signedIn || _disposed) return;
    final now = _now();
    if (_pendingSince == null) {
      _pendingSince = now;
      _notify();
    }
    final first = _pendingSince!;
    // A planned retry after a failure keeps its time.
    if (_backoff != null && _timer != null) return;
    var at = now.add(changeDelay);
    final latest = first.add(maxDelay);
    if (at.isAfter(latest)) at = latest;
    _plan(at, byChange: true);
  }

  /// Plans an automatic run at [at], at least [minGap] after the last one.
  /// A sooner plan stays, unless both come from changes (then the later
  /// change moves it).
  void _plan(DateTime at, {required bool byChange}) {
    if (!signedIn || _disposed) return;
    final last = _lastRun;
    if (last != null && at.isBefore(last.add(minGap))) at = last.add(minGap);
    final due = _dueAt;
    if (_timer != null && due != null && !at.isBefore(due) && !(byChange && _dueByChange)) return;
    _timer?.cancel();
    _dueAt = at;
    _dueByChange = byChange;
    final wait = at.difference(_now());
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
      _timer = null;
      _dueAt = null;
      _sync();
    });
  }

  Future<void> _sync() {
    if (!signedIn || _disposed || _deleting) return Future.value();
    if (_holds > 0) {
      _heldBack = true;
      return Future.value();
    }
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    final run = _running = _run();
    return run.whenComplete(() {
      if (identical(_running, run)) _running = null;
      if (_again && !_disposed) {
        _again = false;
        _plan(_now(), byChange: false);
      }
    });
  }

  Future<void> _run() async {
    final engine = _engine;
    if (engine == null) return;
    final generation = _generation;
    _timer?.cancel();
    _timer = null;
    _dueAt = null;
    _pendingSince = null;
    final startedAt = _now();
    _lastRun = startedAt;
    // The run's own writes are not changes to send back.
    _mute();
    _status = SyncStatus.syncing;
    progress = null;
    _notify();
    try {
      final report = await engine.run(onProgress: (p) {
        if (generation != _generation) return;
        progress = p;
        _notify();
      });
      if (generation != _generation) return;
      debugPrint('Sync: $report');
      lastOk = await SyncEngine.lastSyncedAt(db);
      _status = SyncStatus.idle;
      message = null;
      _backoff = null;
    } on SyncUnauthorized {
      if (generation == _generation) await _sessionEnded();
    } on SyncRateLimited catch (e) {
      if (generation == _generation) _failed(describeSyncError(e), retryAfter: e.retryAfter);
    } on SyncRejected catch (e) {
      // The same request would be turned down again: wait for a change.
      if (generation == _generation) _failed(describeSyncError(e), retry: false);
    } on SyncException catch (e) {
      if (generation == _generation) _failed(describeSyncError(e));
    } on Object catch (e, st) {
      debugPrint('Sync stopped: $e\n$st');
      if (generation == _generation) {
        _failed('Sync stopped because of a problem on this phone. It tries again in a few minutes.');
      }
    } finally {
      progress = null;
      if (!_disposed) {
        _listen();
        // Changes made during the run went unheard: look for them.
        if (generation == _generation) {
          final since = toUnixSeconds(startedAt);
          final until = toUnixSeconds(_now()) + 60;
          if (await _quietly(() => engine.hasChangesSince(since, until: until)) == true) _changed();
        }
        _notify();
      }
    }
  }

  void _failed(String why, {bool retry = true, Duration? retryAfter}) {
    _status = SyncStatus.error;
    message = why;
    if (!retry) return;
    final next = retryAfter ?? (_backoff == null ? const Duration(minutes: 1) : _backoff! * 2);
    _backoff = next > const Duration(minutes: 30) ? const Duration(minutes: 30) : next;
    _plan(_now().add(retryAfter ?? _backoff!), byChange: false);
  }

  /// The server no longer accepts this phone's sign-in.
  Future<void> _sessionEnded() async {
    _dropSession();
    _status = SyncStatus.signedOut;
    message = 'Your sign-in has ended. Sign in again to keep syncing.';
    _notify();
    await tokens.clear();
  }

  void _useSession(SyncCredentials creds, [SyncApi? signedInApi]) {
    _dropSession();
    final api = signedInApi ?? _newApi(creds.serverUrl);
    api
      ..accessToken = creds.accessToken
      ..refreshToken = creds.refreshToken
      ..onSession = (session) => _saveTokens(api, session);
    _creds = creds;
    _api = api;
    _engine = SyncEngine(db, api, now: _now, batchRows: batchRows, pageSize: pageSize);
    _status = SyncStatus.idle;
  }

  /// Keeps refreshed tokens: the old refresh token no longer works.
  Future<void> _saveTokens(SyncApi api, SyncSession session) async {
    final creds = _creds;
    if (api != _api || creds == null) return;
    final next = creds.withTokens(session.accessToken, session.refreshToken);
    _creds = next;
    await tokens.write(next);
  }

  void _dropSession() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _dueAt = null;
    _pendingSince = null;
    _backoff = null;
    _again = false;
    final api = _api;
    _api = null;
    _engine = null;
    _creds = null;
    account = null;
    progress = null;
    if (api != null) _closeApi(api);
  }

  /// Stops a run that is going (its requests are dropped and its outcome
  /// ignored) and waits for it to let go of the database.
  Future<void> _stopRun() async {
    final creds = _creds;
    if (_running == null) return;
    if (creds != null) {
      final status = _status == SyncStatus.syncing ? SyncStatus.idle : _status;
      _useSession(creds);
      _status = status;
    }
    await _settle();
  }

  Future<void> _settle() async {
    final running = _running;
    if (running == null) return;
    try {
      await running;
    } on Object catch (e) {
      debugPrint('Sync: an earlier run ended with $e');
    }
  }

  SyncApi _newApi(String url) {
    final api = SyncApi(
      url,
      client: _client,
      coldTimeout: coldTimeout,
      warmTimeout: warmTimeout,
      slowAfter: slowAfter,
    );
    api.waking.addListener(() {
      if (waking == api.waking.value) return;
      waking = api.waking.value;
      _notify();
    });
    return api;
  }

  void _closeApi(SyncApi api) {
    if (api.waking.value) {
      waking = false;
      _notify();
    }
    api.close();
  }

  Future<T?> _quietly<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on Object catch (e) {
      debugPrint('Sync: $e');
      return null;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _mute();
    _lifecycle?.dispose();
    final api = _api;
    _api = null;
    _engine = null;
    if (api != null) api.close();
    if (_ownsClient) _client.close();
    super.dispose();
  }
}

/// Makes the [SyncService] available to the screens below it.
class SyncScope extends InheritedNotifier<SyncService> {
  const SyncScope({super.key, required SyncService service, required super.child}) : super(notifier: service);

  /// Read without rebuilding on changes.
  static SyncService of(BuildContext context) => maybeOf(context)!;

  /// Like [of], for widgets that may be shown without sync around them.
  static SyncService? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SyncScope>()?.notifier;

  /// Read and rebuild whenever sync changes.
  static SyncService watch(BuildContext context) => maybeWatch(context)!;

  /// Like [watch], for widgets that may be shown without sync around them.
  static SyncService? maybeWatch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SyncScope>()?.notifier;
}
