/// The sync screen on an in-memory database, talking to a [FakeSyncServer],
/// for widget tests and captures.
library;

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/sync/sync_engine.dart';
import 'package:ojastrack/features/sync/sync_screen.dart';
import 'package:ojastrack/features/sync/sync_service.dart';
import 'package:ojastrack/features/sync/token_store.dart';
import 'package:ojastrack/state/app_state.dart';

import 'fake_sync_server.dart';

const syncEmail = 'me@ojas.test';
const syncPassword = 'correct horse';

/// Waits until [test] holds, checking each time [c] changes.
Future<void> until(Listenable c, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  c.addListener(check);
  try {
    await done.future.timeout(const Duration(seconds: 5));
  } finally {
    c.removeListener(check);
  }
}

/// The background animates for ever, so pump past transitions instead of settling.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Waits for work started by a tap: it runs in the test's zone, so it takes
/// real time and frames, turn about.
Future<void> waitFor(WidgetTester tester, bool Function() test) async {
  for (var i = 0; i < 150 && !test(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(test(), isTrue);
}

/// A text field found by the icon at its start.
Finder fieldWith(IconData icon) => find.ancestor(of: find.byIcon(icon), matching: find.byType(TextField));

class SyncRig {
  final server = FakeSyncServer()..addUser(syncEmail, syncPassword);
  final store = MemoryTokenStore();
  late final AppState app;
  late final OjasClock clock;
  late final SyncService sync;

  /// Builds everything outside the test's fake time, signed in when asked.
  /// [previewAt] shows the app at that minute of the day.
  Future<void> open(WidgetTester tester, {bool signedIn = false, int? previewAt}) async {
    await tester.runAsync(() async {
      app = AppState(OjasDatabase(NativeDatabase.memory()));
      clock = OjasClock();
      if (previewAt != null) clock.previewAt(previewAt);
      sync = SyncService(
        db: app.db,
        tokens: store,
        client: server.client,
        deviceName: 'Test phone',
        watchLifecycle: false,
        changeDelay: const Duration(minutes: 5),
        slowAfter: const Duration(seconds: 2),
      );
      await until(app, () => app.loaded);
      await sync.start();
      if (signedIn) {
        await sync.signIn(server: 'ojastrack.onrender.com', email: syncEmail, password: syncPassword);
        await until(sync, () => sync.status == SyncStatus.idle && sync.lastOk != null);
        await until(app, () => app.settings.raw[SyncKeys.email] == syncEmail);
        // Lets the first run let go before the test's fake time takes over.
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
  }

  /// The sync screen as the app shows it.
  Widget screen() => ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: SyncScope(
            service: sync,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ojasTheme(ThemePack.livingSky, clock.phase.value),
              home: const SyncScreen(),
            ),
          ),
        ),
      );

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      sync.dispose();
      clock.dispose();
      app.dispose();
    });
  }
}
