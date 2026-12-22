import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/format.dart';
import 'package:ojastrack/core/widgets/bits.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/features/sync/sync_engine.dart';
import 'package:ojastrack/features/sync/sync_screen.dart';
import 'package:ojastrack/features/sync/sync_service.dart';

import 'support/capture.dart';
import 'support/sync_rig.dart';

/// Tall enough that the whole screen is built and on view.
const tall = Size(412, 1700);

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  test('sync times read the way people say them', () {
    final now = DateTime(2026, 12, 23, 9, 30);
    expect(syncWhen(now.subtract(const Duration(seconds: 20)), now), 'just now');
    expect(syncWhen(DateTime(2026, 12, 23, 8, 5), now), 'today at ${fmtTime(DateTime(2026, 12, 23, 8, 5))}');
    expect(syncWhen(DateTime(2026, 12, 22, 21, 40), now), 'yesterday at ${fmtTime(DateTime(2026, 12, 22, 21, 40))}');
    expect(syncWhen(DateTime(2026, 12, 20, 7), now), 'Sun 20 Dec at ${fmtTime(DateTime(2026, 12, 20, 7))}');
    expect(kDefaultSyncServer, isEmpty);
  });

  testWidgets('a Settings row can show sync’s state, with or without sync around it', (tester) async {
    String? seen;
    Widget row() => Builder(builder: (context) {
          seen = SyncScope.maybeWatch(context)?.summary ?? 'Off';
          return const SizedBox();
        });
    await tester.pumpWidget(row());
    expect(seen, 'Off');

    final rig = SyncRig();
    await rig.open(tester, signedIn: true);
    await tester.pumpWidget(SyncScope(service: rig.sync, child: row()));
    expect(seen, 'On');
    await tester.runAsync(rig.sync.signOut);
    await tester.pump();
    expect(seen, 'Off');
    await rig.close(tester);
  });

  testWidgets('signed out: it explains sync, checks the server and signs in', (tester) async {
    usePhoneSize(tester, size: tall);
    final rig = SyncRig();
    await rig.open(tester);
    await tester.pumpWidget(rig.screen());
    await settle(tester);

    expect(find.text('Sync is off'), findsOneWidget);
    expect(find.textContaining('stay in step with your own server'), findsOneWidget);
    expect(find.textContaining('Photos stay on this phone'), findsOneWidget);
    expect(tester.widget<TextField>(fieldWith(Icons.dns_rounded)).controller!.text, kDefaultSyncServer);

    await tester.enterText(fieldWith(Icons.dns_rounded), 'ojastrack.onrender.com/');
    await tester.tap(find.widgetWithText(PillButton, 'Check'));
    await waitFor(tester, () => find.text('Server is awake').evaluate().isNotEmpty);
    expect(tester.widget<TextField>(fieldWith(Icons.dns_rounded)).controller!.text, 'https://ojastrack.onrender.com');
    expect(rig.app.settings.raw[SyncKeys.server], 'https://ojastrack.onrender.com');

    await tester.enterText(fieldWith(Icons.alternate_email_rounded), syncEmail);
    await tester.enterText(fieldWith(Icons.key_rounded), syncPassword);
    expect(tester.widget<TextField>(fieldWith(Icons.key_rounded)).obscureText, isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(tester.widget<TextField>(fieldWith(Icons.key_rounded)).obscureText, isFalse);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(tester.widget<TextField>(fieldWith(Icons.key_rounded)).obscureText, isTrue);

    await tester.tap(find.widgetWithText(PillButton, 'Sign in').last);
    await waitFor(tester, () => rig.sync.signedIn && rig.sync.lastOk != null && rig.sync.account != null);
    await settle(tester);
    expect(find.text('Signed in as $syncEmail'), findsOneWidget);
    expect(find.text('Up to date'), findsOneWidget);
    expect(find.text(syncEmail), findsOneWidget);
    expect(find.text('ojastrack.onrender.com'), findsOneWidget);
    expect(find.text('0 entries'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Delete cloud copy'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('sign-in problems show under the form, and creating an account is one tap away', (tester) async {
    usePhoneSize(tester, size: tall);
    final rig = SyncRig();
    await rig.open(tester);
    await tester.pumpWidget(rig.screen());
    await settle(tester);

    await tester.enterText(fieldWith(Icons.dns_rounded), 'ojastrack.onrender.com');
    await tester.enterText(fieldWith(Icons.alternate_email_rounded), syncEmail);
    await tester.enterText(fieldWith(Icons.key_rounded), 'not the password');
    await tester.pump();
    await tester.tap(find.widgetWithText(PillButton, 'Sign in').last);
    await waitFor(tester, () => find.text('That email and password don’t match.').evaluate().isNotEmpty);
    expect(rig.sync.signedIn, isFalse);

    await tester.tap(find.widgetWithText(PillButton, 'Create account').first);
    await settle(tester);
    expect(find.text('That email and password don’t match.'), findsNothing);
    expect(find.textContaining('At least 8 characters'), findsOneWidget);
    await tester.tap(find.widgetWithText(PillButton, 'Create account').last);
    await waitFor(tester, () => find.text('That email already has an account. Sign in instead.').evaluate().isNotEmpty);
    await rig.close(tester);
  });

  testWidgets('signed in: sync now updates the count, a lost connection says so, sign out keeps the form filled',
      (tester) async {
    usePhoneSize(tester, size: tall);
    final rig = SyncRig();
    await rig.open(tester, signedIn: true);
    await tester.pumpWidget(rig.screen());
    await waitFor(tester, () => rig.sync.account != null);
    await settle(tester);
    expect(find.text('0 entries'), findsOneWidget);
    expect(find.text('Up to date'), findsOneWidget);

    await tester.runAsync(() => WaterRepository(rig.app.db).add('2026-12-23', 250, DateTime(2026, 12, 23, 9)));
    await waitFor(tester, () => rig.sync.pending);
    await settle(tester);
    expect(find.text('Changes waiting'), findsOneWidget);
    await tester.tap(find.text('Sync now'));
    await waitFor(tester, () => rig.sync.account?.records == 1);
    await settle(tester);
    expect(find.text('1 entry'), findsOneWidget);
    expect(find.text('Up to date'), findsOneWidget);

    rig.server.intercept = (_) async => throw http.ClientException('No route to host');
    await tester.tap(find.text('Sync now'));
    await waitFor(tester, () => rig.sync.status == SyncStatus.error);
    await settle(tester);
    expect(find.text('Sync is paused'), findsOneWidget);
    expect(find.text('Can’t reach the server. Check your connection and the address.'), findsOneWidget);
    expect(find.text('Last synced just now'), findsOneWidget);

    rig.server.intercept = null;
    await tester.tap(find.text('Sign out'));
    await waitFor(tester, () => !rig.sync.signedIn && rig.server.log.last == 'POST /v1/auth/logout');
    await settle(tester);
    expect(find.text('Sync is off'), findsOneWidget);
    expect(tester.widget<TextField>(fieldWith(Icons.alternate_email_rounded)).controller!.text, syncEmail);
    expect(tester.widget<TextField>(fieldWith(Icons.dns_rounded)).controller!.text, 'https://ojastrack.onrender.com');
    await rig.close(tester);
  });

  testWidgets('a slow first answer shows that the server is waking up', (tester) async {
    usePhoneSize(tester, size: tall);
    final rig = SyncRig();
    await rig.open(tester, signedIn: true);
    await tester.pumpWidget(rig.screen());
    await waitFor(tester, () => rig.sync.account != null);
    await settle(tester);

    final gate = Completer<void>();
    rig.server.intercept = (req) async {
      if (req.url.path == '/v1/sync') await gate.future;
      return null;
    };
    final before = rig.server.syncCalls;
    await tester.tap(find.text('Sync now'));
    await waitFor(tester, () => rig.server.syncCalls > before);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Syncing'), findsWidgets);
    expect(find.text('Checking for changes'), findsOneWidget);
    expect(find.text('Waking the server up, this can take a minute'), findsOneWidget);

    gate.complete();
    await waitFor(tester, () => rig.sync.status == SyncStatus.idle && !rig.sync.waking);
    await settle(tester);
    expect(find.text('Waking the server up, this can take a minute'), findsNothing);
    expect(find.text('Up to date'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('large text, a long email and a long address still fit', (tester) async {
    // Tall enough that every section is built at twice the text size.
    usePhoneSize(tester, size: const Size(412, 4200));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const longEmail = 'someone.with.a.rather.long.name@a-long-domain-name-for-mail.example.com';
    final rig = SyncRig();
    rig.server.addUser(longEmail, syncPassword);
    await rig.open(tester);
    await tester.pumpWidget(rig.screen());
    await settle(tester);

    // Checking a long address, with the busy spinner beside the button.
    final gate = Completer<void>();
    rig.server.intercept = (req) async {
      if (req.url.path == '/healthz') await gate.future;
      return null;
    };
    await tester.enterText(fieldWith(Icons.dns_rounded), 'ojastrack-sync-server-for-a-long-name.onrender.com');
    await tester.tap(find.widgetWithText(PillButton, 'Check'));
    await waitFor(tester, () => rig.sync.checking);
    await settle(tester);
    expect(find.text('Checking'), findsOneWidget);
    gate.complete();
    await waitFor(tester, () => find.text('Server is awake').evaluate().isNotEmpty);
    rig.server.intercept = null;

    await tester.enterText(fieldWith(Icons.alternate_email_rounded), longEmail);
    await tester.enterText(fieldWith(Icons.key_rounded), syncPassword);
    await tester.pump();
    await tester.tap(find.widgetWithText(PillButton, 'Sign in').last);
    await waitFor(tester, () => rig.sync.signedIn && rig.sync.lastOk != null && rig.sync.account != null);
    await settle(tester);
    expect(find.text(longEmail), findsOneWidget);
    expect(find.text('Delete cloud copy'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('deleting the cloud copy asks twice, and either answer can back out', (tester) async {
    usePhoneSize(tester, size: tall);
    final rig = SyncRig();
    await rig.open(tester, signedIn: true);
    await tester.pumpWidget(rig.screen());
    await waitFor(tester, () => rig.sync.account != null);
    await settle(tester);

    await tester.tap(find.text('Delete cloud copy'));
    await settle(tester);
    expect(find.text('Delete the cloud copy?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);

    await tester.tap(find.text('Delete cloud copy'));
    await settle(tester);
    await tester.tap(find.text('Continue'));
    await settle(tester);
    expect(find.text('Delete it for good?'), findsOneWidget);
    await tester.tap(find.text('Keep it'));
    await settle(tester);
    expect(rig.server.hasUser(syncEmail), isTrue);
    expect(rig.sync.signedIn, isTrue);

    await tester.tap(find.text('Delete cloud copy'));
    await settle(tester);
    await tester.tap(find.text('Continue'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await waitFor(tester, () => !rig.server.hasUser(syncEmail) && !rig.sync.signedIn);
    await settle(tester);
    expect(find.text('Sync is off'), findsOneWidget);
    expect(find.text('Cloud copy deleted. Everything is still on this phone.'), findsOneWidget);
    await rig.close(tester);
  });
}
