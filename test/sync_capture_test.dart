// Pictures of the sync screen in its states, in the day and night looks, to
// check by eye. Run with OJAS_SHOTS set to the folder for the PNGs, or to 1
// for ojas_shots/sync-client in the system's temp folder. They never go into
// the repo.
// ignore_for_file: file_names
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/bits.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/features/sync/sync_service.dart';

import 'support/capture.dart';
import 'support/sync_rig.dart';

final skip = !Platform.environment.containsKey('OJAS_SHOTS');
final shots = switch (Platform.environment['OJAS_SHOTS']) {
  null || '1' => '${Directory.systemTemp.path}/ojas_shots/sync-client',
  final folder => folder,
};

const noon = 12 * 60;
const night = 22 * 60;

Future<void> show(WidgetTester tester, SyncRig rig) async {
  await tester.pumpWidget(capturable(rig.screen()));
  await settle(tester);
  await settle(tester);
}

Future<void> scrollDown(WidgetTester tester, double by) async {
  await tester.drag(find.byType(Scrollable).first, Offset(0, -by));
  await settle(tester);
  await settle(tester);
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('signed out, by day', (tester) async {
    usePhoneSize(tester);
    final rig = SyncRig();
    await rig.open(tester, previewAt: noon);
    await show(tester, rig);
    await savePng(tester, '$shots/signed-out-day.png');

    await tester.enterText(fieldWith(Icons.dns_rounded), 'ojastrack.onrender.com');
    await tester.tap(find.widgetWithText(PillButton, 'Check'));
    await waitFor(tester, () => find.text('Server is awake').evaluate().isNotEmpty);
    await tester.enterText(fieldWith(Icons.alternate_email_rounded), syncEmail);
    await tester.enterText(fieldWith(Icons.key_rounded), syncPassword);
    await tester.tap(find.byTooltip('Show password'));
    FocusManager.instance.primaryFocus?.unfocus();
    await scrollDown(tester, 420);
    await savePng(tester, '$shots/form-filled-day.png');
    await rig.close(tester);
  }, skip: skip);

  testWidgets('a wrong password and a sleeping server, at night', (tester) async {
    usePhoneSize(tester);
    final rig = SyncRig();
    await rig.open(tester, previewAt: night);
    await show(tester, rig);
    rig.server.intercept = (req) async =>
        req.url.path == '/healthz' ? throw http.ClientException('Failed host lookup') : null;
    await tester.enterText(fieldWith(Icons.dns_rounded), 'ojastrack.onrender.com');
    await tester.tap(find.widgetWithText(PillButton, 'Check'));
    await waitFor(tester, () => find.textContaining('Can’t reach that address').evaluate().isNotEmpty);
    rig.server.intercept = null;
    await tester.enterText(fieldWith(Icons.alternate_email_rounded), syncEmail);
    await tester.enterText(fieldWith(Icons.key_rounded), 'not the password');
    await tester.pump();
    await tester.tap(find.widgetWithText(PillButton, 'Sign in').last);
    await waitFor(tester, () => find.text('That email and password don’t match.').evaluate().isNotEmpty);
    await scrollDown(tester, 420);
    await savePng(tester, '$shots/form-error-night.png');

    await tester.tap(find.widgetWithText(PillButton, 'Create account').first);
    await settle(tester);
    await savePng(tester, '$shots/create-account-night.png');
    await rig.close(tester);
  }, skip: skip);

  for (final (name, at) in [('day', noon), ('night', night)]) {
    testWidgets('signed in, $name', (tester) async {
      usePhoneSize(tester);
      final rig = SyncRig();
      await rig.open(tester, signedIn: true, previewAt: at);
      await tester.runAsync(() async {
        final water = WaterRepository(rig.app.db);
        for (var i = 0; i < 12; i++) {
          await water.add('2026-12-23', 250, DateTime(2026, 12, 23, 8 + i));
        }
        await rig.sync.syncNow();
      });
      await show(tester, rig);
      await waitFor(tester, () => rig.sync.account?.records == 12);
      await settle(tester);
      await savePng(tester, '$shots/signed-in-$name.png');
      if (name == 'day') {
        await tester.runAsync(() => WaterRepository(rig.app.db).add('2026-12-23', 300, DateTime(2026, 12, 23, 21)));
        await waitFor(tester, () => rig.sync.pending);
        await settle(tester);
        await savePng(tester, '$shots/changes-waiting-day.png');
      }
      await scrollDown(tester, 500);
      await savePng(tester, '$shots/signed-in-bottom-$name.png');
      await rig.close(tester);
    }, skip: skip);
  }

  testWidgets('waking the server, then sending in batches, by day', (tester) async {
    usePhoneSize(tester);
    final rig = SyncRig();
    await rig.open(tester, signedIn: true, previewAt: noon);
    await show(tester, rig);
    await waitFor(tester, () => rig.sync.account != null);

    var gate = Completer<void>();
    rig.server.intercept = (req) async {
      if (req.url.path == '/v1/sync') await gate.future;
      return null;
    };
    var before = rig.server.syncCalls;
    await tester.tap(find.text('Sync now'));
    await waitFor(tester, () => rig.server.syncCalls > before);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    await savePng(tester, '$shots/syncing-waking-day.png');
    gate.complete();
    await waitFor(tester, () => rig.sync.status == SyncStatus.idle);

    await tester.runAsync(() async {
      final water = WaterRepository(rig.app.db);
      for (var i = 0; i < 450; i++) {
        await water.add('2026-12-23', 100, DateTime(2026, 12, 23, 6).add(Duration(minutes: i)));
      }
    });
    // Let the first batch through, then hold the second.
    gate = Completer<void>();
    before = rig.server.syncCalls;
    rig.server.intercept = (req) async {
      if (req.url.path == '/v1/sync' && rig.server.syncCalls > before + 1) await gate.future;
      return null;
    };
    await tester.tap(find.text('Sync now'));
    await waitFor(tester, () => rig.server.syncCalls > before + 1 && rig.sync.progress != null);
    await settle(tester);
    await savePng(tester, '$shots/syncing-progress-day.png');
    gate.complete();
    await waitFor(tester, () => rig.sync.status == SyncStatus.idle && rig.sync.account?.records == 450);
    await rig.close(tester);
  }, skip: skip);

  testWidgets('paused after losing the connection, at night', (tester) async {
    usePhoneSize(tester);
    final rig = SyncRig();
    await rig.open(tester, signedIn: true, previewAt: night);
    await show(tester, rig);
    await waitFor(tester, () => rig.sync.account != null);
    rig.server.intercept = (_) async => throw http.ClientException('No route to host');
    await tester.tap(find.text('Sync now'));
    await waitFor(tester, () => rig.sync.status == SyncStatus.error);
    await settle(tester);
    await savePng(tester, '$shots/error-night.png');
    await rig.close(tester);
  }, skip: skip);

  testWidgets('deleting the cloud copy, by day', (tester) async {
    usePhoneSize(tester);
    final rig = SyncRig();
    await rig.open(tester, signedIn: true, previewAt: noon);
    await show(tester, rig);
    await waitFor(tester, () => rig.sync.account != null);
    await scrollDown(tester, 500);
    await tester.tap(find.text('Delete cloud copy'));
    await settle(tester);
    await savePng(tester, '$shots/delete-ask-day.png');
    await tester.tap(find.text('Continue'));
    await settle(tester);
    await savePng(tester, '$shots/delete-sure-day.png');
    await tester.tap(find.text('Delete'));
    await waitFor(tester, () => !rig.sync.signedIn);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
    await settle(tester);
    await settle(tester);
    await savePng(tester, '$shots/deleted-day.png');
    await rig.close(tester);
  }, skip: skip);

  testWidgets('twice the text size with a long email, at night', (tester) async {
    usePhoneSize(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const longEmail = 'someone.with.a.rather.long.name@a-long-domain-name-for-mail.example.com';
    final rig = SyncRig();
    rig.server.addUser(longEmail, syncPassword);
    await rig.open(tester, previewAt: night);
    await show(tester, rig);
    await scrollDown(tester, 1300);
    await savePng(tester, '$shots/large-text-form-night.png');
    await tester.runAsync(() => rig.sync.signIn(server: 'ojastrack.onrender.com', email: longEmail, password: syncPassword));
    await waitFor(tester, () => rig.sync.lastOk != null && rig.sync.account != null);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await settle(tester);
    await scrollDown(tester, 1100);
    await savePng(tester, '$shots/large-text-account-night.png');
    await rig.close(tester);
  }, skip: skip);
}
