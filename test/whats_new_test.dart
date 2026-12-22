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
    expect(find.text('1.1'), findsOneWidget);
    expect(find.text(whatsNew.first.title), findsOneWidget);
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
}
