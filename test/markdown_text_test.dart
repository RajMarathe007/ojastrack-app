import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/prep/markdown_text.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('inline marks become styled spans', () {
    final span = inlineMarkdown('Use **make** or `new`, see [docs](https://go.dev) *now*.', null, Colors.black);
    final parts = span.children!.cast<TextSpan>();
    expect(span.toPlainText(), 'Use make or new, see docs now.');
    expect(parts.firstWhere((s) => s.text == 'make').style?.fontWeight, FontWeight.w800);
    expect(parts.firstWhere((s) => s.text == 'new').style?.fontFamily, 'monospace');
    expect(parts.firstWhere((s) => s.text == 'now').style?.fontStyle, FontStyle.italic);
    expect(parts.firstWhere((s) => s.text == 'docs').style?.decoration, TextDecoration.underline);
  });

  testWidgets('blocks: headings, lists, code and paragraphs', (tester) async {
    const md = '''
## Slices

A slice points at an array.
It has a length and a capacity.

- append may copy
- [x] checked item

```go
s := make([]int, 0, 4)
```

> Keep it simple.
''';
    await tester.pumpWidget(MaterialApp(
      theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
      home: const Scaffold(body: SingleChildScrollView(child: MarkdownText(md))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Slices'), findsOneWidget);
    // Lines of one paragraph join into one.
    expect(find.textContaining('A slice points at an array. It has a length', findRichText: true), findsOneWidget);
    expect(find.textContaining('append may copy', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);
    expect(find.textContaining('s := make([]int, 0, 4)', findRichText: true), findsOneWidget);
    expect(find.textContaining('```', findRichText: true), findsNothing);
    expect(find.textContaining('Keep it simple.', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Let the theme's font loads finish, so no frame is left at the end.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
