import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/prep/prep_screen.dart';
import 'package:ojastrack/features/prep/track_screen.dart';
import 'package:ojastrack/state/app_state.dart';

import 'notes_reader_test.dart' show notes;
import 'revision_screen_test.dart' show settle, until;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('a long imported track name fits the Prep tab and the track screen', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // Galaxy S24 Ultra at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // Long, like the title of a roadmap document.
    const name = 'Golang Learning Journey — Complete Handoff for My Study Plan';
    late AppState app;
    late OjasClock clock;
    late PrepController prep;
    late String trackId;
    await tester.runAsync(() async {
      app = AppState(OjasDatabase(NativeDatabase.memory()));
      clock = OjasClock();
      prep = PrepController(app.db, clock);
      await until(app, () => app.loaded);
      await app.createProfile(ProfilesCompanion.insert(
        name: 'Test',
        weightKg: 70,
        heightCm: const Value(170),
        goal: Goal.maintain,
        activityLevel: ActivityLevel.light,
      ));
      await until(app, () => app.profile != null);
      await until(prep, () => prep.loaded);
      trackId = await prep.addTemplate(goBackendTrack, startAt: 16);
      await until(prep, () => prep.progressOf(trackId).done == 16); // lessons loaded
      await prep.renameTrack(prep.trackById(trackId)!, name);
      await prep.importNotes(trackId, notes);
      await until(prep, () => prep.trackById(trackId)!.name == name && prep.notePagesOf(trackId).isNotEmpty);
    });

    await tester.pumpWidget(ClockScope(
      clock: clock,
      child: AppScope(
        state: app,
        child: PrepScope(
          controller: prep,
          child: MaterialApp(
            theme: ojasTheme(ThemePack.livingSky, DayPhase.night),
            home: const Scaffold(body: PrepScreen()),
          ),
        ),
      ),
    ));
    await settle(tester);
    expect(tester.takeException(), isNull); // no overflow
    expect(find.text('UP NEXT · ${name.toUpperCase()}'), findsOneWidget);

    // The notes card further down carries the name too.
    final notesCard = find.text('NOTES · ${name.toUpperCase()}');
    await tester.scrollUntilVisible(notesCard, 300, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    expect(tester.takeException(), isNull);

    // The track screen: its title and "You are here".
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(TrackScreen.route(trackId));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('YOU ARE HERE · MODULE'), findsOneWidget);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      prep.dispose();
      clock.dispose();
      app.dispose(); // closes the database
    });
  });
}
