import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/prep/notes_reader.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/state/app_state.dart';

import 'revision_screen_test.dart' show settle, until, waitFor;

/// Made-up notes: three lessons, two with interview questions.
const notes = '''
# MODULE 1 — GO BASICS

# LESSON 2 — Variables

Declared with var, or := inside functions.

### Q1. What is the difference between var and :=?

var works anywhere; := only inside functions.

# LESSON 5 — Zero values

Every type starts at its zero value: 0, "", false or nil.

# MODULE 2 — COLLECTIONS

# LESSON 1 — Arrays

Arrays have a fixed length and are copied on assignment.

### Q1. Can an array be nil?

No. Only slices, maps, channels, pointers and interfaces can be nil.
''';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('notes read like a book: pages, quiz mode, search and contents', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late AppState app;
    late OjasClock clock;
    late PrepController prep;
    late String trackId;
    PrepLessonRow lesson(String title) => prep.itemsOf(trackId).firstWhere((l) => l.title == title);

    await tester.runAsync(() async {
      app = AppState(OjasDatabase(NativeDatabase.memory()));
      clock = OjasClock();
      prep = PrepController(app.db, clock);
      await until(app, () => app.loaded);
      await until(prep, () => prep.loaded);
      trackId = await prep.addTemplate(goBackendTrack, startAt: 15);
      await until(prep, () => prep.progressOf(trackId).done == 15);
      await prep.importNotes(trackId, notes);
      await until(prep, () => prep.notePagesOf(trackId).length == 3);
    });

    await tester.pumpWidget(ClockScope(
      clock: clock,
      child: AppScope(
        state: app,
        child: PrepScope(
          controller: prep,
          child: MaterialApp(
            theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => openNotes(context, trackId, lessonId: lesson('Variables').id),
                    child: const Text('read'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('read'));
    await settle(tester);

    // The first page: its own heading isn't repeated under the title.
    expect(find.text('Notes · 1 of 3'), findsOneWidget);
    expect(find.text('Variables'), findsOneWidget);
    expect(find.textContaining('LESSON 2 —', findRichText: true), findsNothing);
    expect(find.textContaining('Declared with var', findRichText: true), findsOneWidget);
    expect(find.textContaining('only inside functions', findRichText: true), findsOneWidget);
    expect(find.text('NEXT · MODULE 1 · LESSON 5'), findsOneWidget);

    // Quiz mode covers the answer until it's tapped.
    await tester.tap(find.byTooltip('Quiz mode'));
    await waitFor(tester, () => app.settings.readerHideAnswers);
    await settle(tester);
    expect(find.textContaining('only inside functions', findRichText: true), findsNothing);
    await tester.tap(find.text('Answer it in your head, then tap to check'));
    await settle(tester);
    expect(find.textContaining('only inside functions', findRichText: true), findsOneWidget);

    // Next page, and the place is remembered.
    await tester.tap(find.byTooltip('Next'));
    await settle(tester);
    expect(find.text('Notes · 2 of 3'), findsOneWidget);
    expect(find.textContaining('Every type starts at its zero value', findRichText: true), findsOneWidget);
    await waitFor(tester, () => app.settings.readAt[trackId] == lesson('Zero values').id);

    // Search finds "nil" on two pages and jumps to the one picked.
    await tester.tap(find.byTooltip('Search'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'nil');
    await settle(tester);
    expect(find.text('3 matches in 2 lessons'), findsOneWidget);
    await tester.tap(find.text('Arrays').last); // the result, over the page
    await settle(tester);
    expect(find.text('Notes · 3 of 3'), findsOneWidget);
    expect(find.text('Marked: “nil”'), findsOneWidget);
    // The match was in a covered answer, so it's open.
    expect(find.textContaining('Only slices, maps', findRichText: true), findsOneWidget);
    expect(find.text('That’s the end of your notes for this track.'), findsOneWidget);

    // Contents jumps back to the start.
    await tester.tap(find.byTooltip('Contents'));
    await settle(tester);
    expect(find.text('3 lessons with notes · 2 Q&A'), findsOneWidget);
    await tester.tap(find.text('Variables').last);
    await settle(tester);
    expect(find.text('Notes · 1 of 3'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      prep.dispose();
      clock.dispose();
      app.dispose(); // closes the database
    });
  });
}
