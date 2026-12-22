/// The mock interview at the largest text size the phone offers. It uses
/// the app's own fonts, as the phone does: the test font draws every letter
/// a full square wide, so it would overflow where the phone never does. It
/// lives in its own file because loaded fonts stay for the rest of a file.
library;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/features/interviews/mock_interview_screen.dart';

import 'support/interviews_rig.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('a mock interview fits twice the text size, ratings and all', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late InterviewsRig rig;
    await tester.runAsync(() async {
      rig = await InterviewsRig.open();
      rig.clock.previewAt(10 * 60);
      final trackId = await rig.goTrack();
      // Every card was shaky last time, so each question shows that too.
      await rig.prep.repo.updateCards({
        for (final l in rig.prep.itemsOf(trackId))
          for (final c in rig.prep.cardsOf(l.id)) c.id: const PrepCardsCompanion(lastResult: Value(Recall.shaky)),
      });
      await until(rig.prep, () => rig.prep.itemsOf(trackId).every(
            (l) => rig.prep.cardsOf(l.id).every((c) => c.lastResult == Recall.shaky),
          ));
    });
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(rig.wrap(Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(MockInterviewScreen.route()),
            child: const Text('open'),
          ),
        ),
      ),
    )));
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Start'));
    await settle(tester);
    expect(find.text('Last time: shaky'), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (final rating in const ['Missed', 'Shaky', 'Got it']) {
      await tester.tap(find.text('Reveal answer'));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: 'the answer before rating it $rating');
      await tester.tap(find.text(rating));
      await settle(tester);
    }
    await waitFor(tester, () => rig.prep.scores.isNotEmpty);
    await settle(tester);
    expect(find.text('How it went'), findsOneWidget);
    expect(find.text('GO OVER THESE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(rig.close);
  });
}
