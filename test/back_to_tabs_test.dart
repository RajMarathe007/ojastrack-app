import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/features/shell/home_shell.dart';

void main() {
  testWidgets('going back to the tabs closes what is open, but never a screen that refuses to close', (tester) async {
    late BuildContext home;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) {
        home = c;
        return const Text('tabs');
      }),
    ));
    final nav = Navigator.of(home);

    // A screen and a dialog: both close.
    nav.push(MaterialPageRoute<void>(builder: (_) => const Text('details')));
    await tester.pumpAndSettle();
    showDialog<void>(context: home, builder: (_) => const Text('dialog'));
    await tester.pumpAndSettle();
    expect(backToTabs(home), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('tabs'), findsOneWidget);
    expect(find.text('details'), findsNothing);

    // A mock interview under way stays; the dialog above it goes.
    nav.push(MaterialPageRoute<void>(builder: (_) => const PopScope(canPop: false, child: Text('interview'))));
    await tester.pumpAndSettle();
    showDialog<void>(context: home, builder: (_) => const Text('dialog'));
    await tester.pumpAndSettle();
    expect(backToTabs(home), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('interview'), findsOneWidget);
    expect(find.text('dialog'), findsNothing);
  });
}
