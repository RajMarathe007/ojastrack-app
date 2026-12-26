/// A page with the app's state around it, for the voice sheet's tests and
/// pictures: the Rig's controllers on an in-memory database, the living-sky
/// background, and a way to open the sheet with a fake microphone.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/theme/tokens.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/core/widgets/ambient_background.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/voice/speech_input.dart';
import 'package:ojastrack/features/voice/voice_sheet.dart';
import 'package:ojastrack/state/app_state.dart';

import '../alert_service_test.dart' show Rig;
import '../revision_screen_test.dart' show settle;
import 'capture.dart';

/// The page under the sheet.
final voicePageKey = GlobalKey();

/// The app around a quiet page in the look of [phase] (the clock's own
/// by default), with a microphone button like the Today header's.
Widget voiceApp(Rig r, {DayPhase? phase}) => ClockScope(
      clock: r.clock,
      child: AppScope(
        state: r.app,
        child: TodayScope(
          controller: r.today,
          child: capturable(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ojasTheme(ThemePack.livingSky, phase ?? r.clock.phase.value),
              home: Scaffold(
                key: voicePageKey,
                backgroundColor: Colors.transparent,
                body: const AmbientBackground(child: _Page()),
              ),
            ),
          ),
        ),
      ),
    );

class _Page extends StatelessWidget {
  const _Page();

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [Spacer(), VoiceLogButton()]),
              const SizedBox(height: 12),
              Text('Your day,', style: context.text.headlineSmall?.copyWith(color: context.k.inkMuted)),
              Text('Today', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      );
}

/// Opens the Rig (in real time, as the database needs).
Future<Rig> openRig(WidgetTester tester) async {
  late Rig r;
  await tester.runAsync(() async {
    r = await Rig.open();
  });
  return r;
}

/// Opens the voice sheet over the page with [speech] and lets it settle;
/// with [addWhenHeard] as a tile, shortcut or widget opens it.
Future<void> openVoiceSheet(
  WidgetTester tester,
  SpeechInput speech, {
  bool listenNow = true,
  bool addWhenHeard = false,
}) async {
  unawaited(showVoiceSheet(
    tester.element(find.byKey(voicePageKey)),
    speech: speech,
    listenNow: listenNow,
    addWhenHeard: addWhenHeard,
  ));
  await settle(tester);
}

/// Lets pending writes finish, then closes everything.
Future<void> closeScene(WidgetTester tester, Rig r) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(r.close);
}
