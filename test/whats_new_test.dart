import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/features/shell/whats_new.dart';

import 'alert_service_test.dart' show Rig, eventually;
import 'photos_test.dart' show wrapAll;
import 'revision_screen_test.dart' show settle;
import 'support/capture.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the news shows once after an update, and not right after setup', (tester) async {
    usePhoneSize(tester);
    late Rig r;
    await tester.runAsync(() async => r = await Rig.open());
    late BuildContext context;
    await tester.pumpWidget(capturable(wrapAll(r, Builder(builder: (c) {
      context = c;
      return const SizedBox.expand();
    }))));
    await settle(tester);
    final created = r.app.profile!.createdAt;

    // Just set up: nothing to compare with, but the news counts as seen.
    await tester.runAsync(() => maybeShowWhatsNew(context, now: created.add(const Duration(minutes: 5))));
    await tester.runAsync(() => eventually('seen', () => r.app.settings.raw[kWhatsNewKey] == kWhatsNewVersion));
    await settle(tester);
    expect(find.text("What's new"), findsNothing);

    // Someone who has used an older version sees it once.
    await tester.runAsync(() => r.app.setSetting(kWhatsNewKey, '1.0.0'));
    await tester.runAsync(() => eventually('reset', () => r.app.settings.raw[kWhatsNewKey] == '1.0.0'));
    maybeShowWhatsNew(context, now: created.add(const Duration(days: 9)));
    await tester.runAsync(() => eventually('seen', () => r.app.settings.raw[kWhatsNewKey] == kWhatsNewVersion));
    await settle(tester);
    await settle(tester);
    expect(find.text("What's new"), findsOneWidget);
    expect(find.text('1.5'), findsOneWidget);
    expect(find.text(whatsNew.first.title), findsOneWidget);
    // Coming from before 1.1, the news of 1.4, 1.3, 1.2 and 1.1 follows,
    // each under its own heading.
    await tester.scrollUntilVisible(find.text('New in 1.4'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('New in 1.4'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('New in 1.3'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('New in 1.3'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('New in 1.2'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('New in 1.2'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('New in 1.1'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('New in 1.1'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await settle(tester);
    expect(find.text("What's new"), findsNothing);

    await tester.runAsync(() => maybeShowWhatsNew(context, now: created.add(const Duration(days: 9))));
    await settle(tester);
    expect(find.text("What's new"), findsNothing);

    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.runAsync(r.close);
  });

  testWidgets('after the last version, only the newest news shows', (tester) async {
    usePhoneSize(tester);
    late Rig r;
    await tester.runAsync(() async => r = await Rig.open());
    late BuildContext context;
    await tester.pumpWidget(capturable(wrapAll(r, Builder(builder: (c) {
      context = c;
      return const SizedBox.expand();
    }))));
    await settle(tester);
    final created = r.app.profile!.createdAt;

    await tester.runAsync(() => r.app.setSetting(kWhatsNewKey, '1.4.0'));
    await tester.runAsync(() => eventually('set', () => r.app.settings.raw[kWhatsNewKey] == '1.4.0'));
    maybeShowWhatsNew(context, now: created.add(const Duration(days: 9)));
    await tester.runAsync(() => eventually('seen', () => r.app.settings.raw[kWhatsNewKey] == kWhatsNewVersion));
    await settle(tester);
    await settle(tester);
    expect(find.text("What's new"), findsOneWidget);
    expect(find.text(whatsNew.last.title), findsOneWidget);
    expect(find.textContaining('New in'), findsNothing);
    await tester.tap(find.text('Got it'));
    await settle(tester);

    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.runAsync(r.close);
  });

  test('which versions are news, from the last one seen', () {
    List<String> since(String? seen) => [for (final v in whatsNewSince(seen)) v.version];
    expect(whatsNewVersions.first.version, kWhatsNewVersion);
    expect(since(null), [kWhatsNewVersion, '1.4.0', '1.3.0', '1.2.0', '1.1.0']);
    expect(since('1.0.0'), [kWhatsNewVersion, '1.4.0', '1.3.0', '1.2.0', '1.1.0']);
    expect(since('1.1.0'), [kWhatsNewVersion, '1.4.0', '1.3.0', '1.2.0']);
    expect(since('1.2.0'), [kWhatsNewVersion, '1.4.0', '1.3.0']);
    expect(since('1.3.0'), [kWhatsNewVersion, '1.4.0']);
    expect(since('1.4.0'), [kWhatsNewVersion]);
    expect(since(kWhatsNewVersion), isEmpty);
    expect(since('not a version'), [kWhatsNewVersion, '1.4.0', '1.3.0', '1.2.0', '1.1.0']);
  });
}
