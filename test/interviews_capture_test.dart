/// Pictures of the interview screens, cards and sheets in the day and night
/// looks, to check them by eye. Runs only with OJAS_SHOTS set; the PNGs go
/// to the folder it names, or to the git-ignored build/shots/interviews when
/// it is just a flag such as 1. They never go into the repository.
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/ambient_background.dart';
import 'package:ojastrack/domain/interview_types.dart';
import 'package:ojastrack/domain/interviews.dart';
import 'package:ojastrack/features/interviews/application_screen.dart';
import 'package:ojastrack/features/interviews/interview_cards.dart';
import 'package:ojastrack/features/interviews/interviews_screen.dart';
import 'package:ojastrack/features/interviews/mock_interview_screen.dart';

import 'support/capture.dart';
import 'support/interviews_rig.dart';

/// The folder the PNGs go to: the one OJAS_SHOTS names, or build/shots/interviews.
String get _dir {
  final value = Platform.environment['OJAS_SHOTS'] ?? '';
  return value.contains('/') || value.contains(r'\') ? value : 'build/shots/interviews';
}

final _skip = !Platform.environment.containsKey('OJAS_SHOTS');

/// A page with one button that opens [route], so screens open as they do in the app.
Widget _launcher(Route<void> Function() route) => Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(route()),
            child: const Text('open'),
          ),
        ),
      ),
    );

/// Sample applications at every stage; returns the one with the most going on.
Future<String> _seed(InterviewsRig rig) async {
  final trackId = await rig.goTrack();
  final acme = await rig.addApp(
    'Acme Payments',
    role: 'Backend engineer (Go)',
    stage: AppStage.interviewing,
    location: 'Pune',
    source: 'Referral',
    link: 'acme.example.com/careers/go',
    notes: 'Team owns the payments API. Ask about on-call and how they review code.',
    trackId: trackId,
    daysOld: 12,
  );
  await rig.addRound(
    acme,
    RoundDraft(
      kind: RoundKind.phone,
      at: rig.todayAt(11 * 60, days: -9),
      durationMin: 30,
      result: RoundResult.passed,
      withWhom: 'Neha, recruiter',
    ),
  );
  await rig.addRound(
    acme,
    RoundDraft(
      kind: RoundKind.technical,
      at: rig.todayAt(15 * 60),
      topics: 'Goroutines, channels, REST APIs, Postgres indexes',
      withWhom: 'Priya, engineering manager',
      link: 'meet.google.com/abc-defg-hij',
    ),
  );
  await rig.addRound(
    acme,
    RoundDraft(kind: RoundKind.hr, at: rig.todayAt(17 * 60 + 30, days: 1), durationMin: 30, withWhom: 'Kavya'),
  );
  final big = await rig.addApp(
    'Tyrell Consolidated Systems Global Engineering and Research Centre',
    role: 'Senior software engineer, platform and developer tooling',
    stage: AppStage.screening,
    location: 'Bengaluru',
    daysOld: 4,
  );
  await rig.addRound(big, const RoundDraft(kind: RoundKind.managerial));
  await rig.addApp('Initech', role: 'Go developer', source: 'Naukri', daysOld: 18);
  await rig.addApp('Globex', role: 'Backend engineer', stage: AppStage.offer, location: 'Chennai', daysOld: 2);
  await rig.addApp('Hooli', role: 'Software engineer II', stage: AppStage.wishlist);
  final turnedDown = await rig.addApp('Vandelay Industries', role: 'Backend engineer', stage: AppStage.rejected, daysOld: 30);
  await rig.addRound(
    turnedDown,
    RoundDraft(kind: RoundKind.coding, at: rig.todayAt(15 * 60, days: -20), result: RoundResult.failed),
  );
  return acme.id;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  for (final (look, minute) in const [('day', 12 * 60), ('night', 22 * 60)]) {
    testWidgets('interview screens, $look', skip: _skip, (tester) async {
      usePhoneSize(tester);
      late InterviewsRig rig;
      late String acmeId;
      await tester.runAsync(() async {
        rig = await InterviewsRig.open();
        rig.clock.previewAt(minute);
      });

      Future<void> shot(String name) => savePng(tester, '$_dir/${look}_$name.png');
      // A new key each time starts the app afresh, without the pages opened before.
      Future<void> show(Widget home) async {
        await tester.pumpWidget(capturable(KeyedSubtree(key: UniqueKey(), child: rig.wrap(home))));
        await settle(tester);
      }

      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await settle(tester);
      }

      // The first visit.
      await show(_launcher(InterviewsScreen.route));
      await tap(find.text('open'));
      await shot('list_empty');

      await tester.runAsync(() async => acmeId = await _seed(rig));
      await show(_launcher(InterviewsScreen.route));
      await tap(find.text('open'));
      await shot('list');
      await tap(find.byTooltip('Add application'));
      await shot('application_sheet');
      await tap(find.byTooltip('Close'));
      await tester.drag(find.byType(ListView).first, const Offset(0, -700));
      await settle(tester);
      await shot('list_scrolled');

      await show(_launcher(() => ApplicationScreen.route(acmeId)));
      await tap(find.text('open'));
      await shot('application');
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await settle(tester);
      await shot('application_rounds');
      await tap(find.text('Technical round'));
      await shot('round_sheet');

      // The cards for the Today and Prep tabs.
      await show(Scaffold(
        backgroundColor: Colors.transparent,
        body: AmbientBackground(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 56, 16, 24),
            children: const [TodayInterviewCard(), SizedBox(height: 12), PrepInterviewsCard()],
          ),
        ),
      ));
      await shot('cards');

      // A mock interview from start to score.
      await show(_launcher(MockInterviewScreen.route));
      await tap(find.text('open'));
      await shot('mock_setup');
      await tap(find.text('Start'));
      await shot('mock_question');
      await tap(find.text('Reveal answer'));
      await shot('mock_answer');
      for (final r in const ['Got it', 'Missed']) {
        await tap(find.text(r));
        await tap(find.text('Reveal answer'));
      }
      await tap(find.text('Shaky'));
      await waitFor(tester, () => rig.prep.scores.isNotEmpty);
      await settle(tester);
      await shot('mock_end');

      if (look == 'day') {
        // The Today card while the round is on, large text.
        rig.clock.previewAt(15 * 60 + 10);
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await show(Scaffold(
          backgroundColor: Colors.transparent,
          body: AmbientBackground(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 56, 16, 24),
              children: const [TodayInterviewCard(), SizedBox(height: 12), PrepInterviewsCard()],
            ),
          ),
        ));
        await shot('cards_live_large_text');

        // A mock interview at the largest text, with last time's marks.
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        await show(_launcher(MockInterviewScreen.route));
        await tap(find.text('open'));
        await tap(find.text('Start'));
        await tap(find.text('Reveal answer'));
        await shot('mock_answer_large_text');
        for (final r in const ['Missed', 'Shaky']) {
          await tap(find.text(r));
          await tap(find.text('Reveal answer'));
        }
        await tap(find.text('Got it'));
        await waitFor(tester, () => rig.prep.scores.length == 2);
        await settle(tester);
        await shot('mock_end_large_text');
      }
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(rig.close);
    });
  }
}
