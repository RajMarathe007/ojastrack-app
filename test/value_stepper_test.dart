import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/format.dart';
import 'package:ojastrack/core/theme/colors.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/training.dart';
import 'package:ojastrack/features/train/train_widgets.dart';

/// Shows the stepper [make] builds, on the S24 Ultra's width, holding the
/// value it is set to, once the app's fonts have loaded (so loading them
/// doesn't ask for a frame after the test has ended). Returns every value
/// it was set to.
Future<List<double>> show(
  WidgetTester tester,
  double start,
  ValueStepper Function(double value, ValueChanged<double> onChanged) make,
) async {
  tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final changes = <double>[];
  var value = start;
  await tester.pumpWidget(MaterialApp(
    theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: StatefulBuilder(
          builder: (context, setState) => make(
            value,
            (v) => setState(() {
              changes.add(v);
              value = v;
            }),
          ),
        ),
      ),
    ),
  ));
  await tester.runAsync(() => GoogleFonts.pendingFonts());
  await tester.pump();
  return changes;
}

/// The number the stepper shows, with its unit.
Finder shown(String text) => find.text(text, findRichText: true);

TextField typing(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField));

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('minutes are typed as a plain number, and Set and Cancel close cleanly', (tester) async {
    final changes = await show(
      tester,
      90,
      (v, onChanged) => ValueStepper(
        label: 'Minutes',
        value: v,
        step: 5,
        min: 5,
        max: 600,
        format: (v) => fmtMins(v.round()),
        typeUnit: 'min',
        onChanged: onChanged,
      ),
    );
    expect(shown('1h 30m'), findsOneWidget);

    await tester.tap(shown('1h 30m'));
    await tester.pumpAndSettle();
    // Not "1h 30m", which the digits-only box would turn into 130.
    expect(typing(tester).controller!.text, '90');
    expect(typing(tester).controller!.selection, const TextSelection(baseOffset: 0, extentOffset: 2));
    expect(typing(tester).decoration!.suffixText, 'min');

    await tester.enterText(find.byType(TextField), '75');
    await tester.tap(find.text('Set'));
    // Through the dialog's closing animation, which still shows the box.
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(changes, [75]);
    expect(shown('1h 15m'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(shown('1h 15m'));
    await tester.pumpAndSettle();
    expect(typing(tester).controller!.text, '75');
    await tester.enterText(find.byType(TextField), '120');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(changes, [75], reason: 'Cancel keeps the value');
    expect(shown('1h 15m'), findsOneWidget);
  });

  testWidgets('an amount in ml is typed without its comma', (tester) async {
    final changes = await show(
      tester,
      1000,
      (v, onChanged) => ValueStepper(
        label: 'Amount',
        value: v,
        step: 100,
        min: 50,
        max: 2000,
        unit: 'ml',
        format: (v) => fmtInt(v.round()),
        color: KColors.water,
        onChanged: onChanged,
      ),
    );
    expect(shown('1,000 ml'), findsOneWidget);

    await tester.tap(shown('1,000 ml'));
    await tester.pumpAndSettle();
    expect(typing(tester).controller!.text, '1000');
    expect(typing(tester).controller!.selection, const TextSelection(baseOffset: 0, extentOffset: 4));
    expect(typing(tester).decoration!.suffixText, 'ml');

    // One backspace, as a thumb on the phone would do it.
    await tester.enterText(find.byType(TextField), '100');
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(changes, [100]);

    await tester.tap(shown('100 ml'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '750');
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(changes, [100, 750]);
    expect(shown('750 ml'), findsOneWidget);

    await tester.tap(shown('750 ml'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(changes, [100, 750]);
  });

  testWidgets('a time is typed in seconds', (tester) async {
    final times = await show(
      tester,
      90,
      (v, onChanged) => ValueStepper(
        label: 'Time',
        value: v,
        step: 5,
        min: 5,
        max: 7200,
        format: (v) => fmtSeconds(v.round()),
        typeUnit: 's',
        onChanged: onChanged,
      ),
    );
    expect(shown('1:30'), findsOneWidget);
    await tester.tap(shown('1:30'));
    await tester.pumpAndSettle();
    expect((typing(tester).controller!.text, typing(tester).decoration!.suffixText), ('90', 's'));
    await tester.enterText(find.byType(TextField), '45');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(times, [45]);
    expect(shown('45 s'), findsOneWidget);
  });

  testWidgets('a weight keeps its decimals', (tester) async {
    final weights = await show(
      tester,
      2.5,
      (v, onChanged) => ValueStepper(
        label: 'Weight step',
        value: v,
        step: 0.5,
        min: 0.5,
        max: 20,
        unit: 'kg',
        format: fmtWeight,
        onChanged: onChanged,
      ),
    );
    await tester.tap(shown('2.5 kg'));
    await tester.pumpAndSettle();
    expect((typing(tester).controller!.text, typing(tester).decoration!.suffixText), ('2.5', 'kg'));
    await tester.enterText(find.byType(TextField), '1.25');
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(weights, [1.25]);
  });

  testWidgets('the − and + buttons say what they change and are big enough to hit', (tester) async {
    final semantics = tester.ensureSemantics();
    final changes = await show(
      tester,
      3,
      (v, onChanged) => ValueStepper(label: 'Sets', value: v, min: 1, max: 10, onChanged: onChanged),
    );
    expect(find.bySemanticsLabel('Less Sets'), findsOneWidget);
    expect(find.bySemanticsLabel('More Sets'), findsOneWidget);
    for (final label in ['Less Sets', 'More Sets']) {
      final size = tester.getSize(find.bySemanticsLabel(label));
      expect(size.width >= 48 && size.height >= 48, isTrue, reason: '$label is $size');
    }

    await tester.tap(find.bySemanticsLabel('More Sets'));
    await tester.pump();
    expect(changes, [4]);
    await tester.tap(find.bySemanticsLabel('Less Sets'));
    await tester.pump();
    expect(changes, [4, 3]);
    // TalkBack's double tap.
    tester.semantics.tap(find.semantics.byLabel('More Sets'));
    await tester.pump();
    expect(changes, [4, 3, 4]);

    // Held down, each shows what it does.
    await tester.longPress(find.bySemanticsLabel('Less Sets'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Less Sets'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}
