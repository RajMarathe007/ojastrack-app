/// The whole Today screen, on a narrow and a wide phone with the text at its
/// normal size and much larger: the header (with the microphone), the weekly
/// review prompt, the week's focus and every other section lay out without
/// overflowing.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/domain/progress.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/week_review.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/review/review_cards.dart';
import 'package:ojastrack/features/review/review_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/today/today_screen.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/voice/voice_sheet.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

import 'revision_screen_test.dart' show settle;
import 'support/capture.dart' show usePhoneSize;
import 'support/review_rig.dart';

Widget _wrap(ReviewRig r, double textScale) => ClockScope(
      clock: r.clock,
      child: AppScope(
        state: r.app,
        child: WaterScope(
          controller: r.water,
          child: MealScope(
            controller: r.meals,
            child: TrainingScope(
              controller: r.training,
              child: PrepScope(
                controller: r.prep,
                child: TodayScope(
                  controller: r.today,
                  child: ReviewScope(
                    controller: r.reviews,
                    child: MaterialApp(
                      debugShowCheckedModeBanner: false,
                      theme: ojasTheme(ThemePack.livingSky, r.clock.phase.value),
                      builder: (context, child) => MediaQuery(
                        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
                        child: child!,
                      ),
                      home: const Scaffold(body: TodayScreen()),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

/// Lays Today out at every size and text scale, scrolling to the end of it,
/// and fails on the first overflow.
Future<void> _fitsEverywhere(WidgetTester tester, ReviewRig r, void Function() expectCards) async {
  for (final size in const [Size(360, 800), Size(412, 915)]) {
    for (final scale in const [1.0, 1.6, 2.0]) {
      final where = '${size.width.round()} dp wide, text ×$scale';
      usePhoneSize(tester, size: size);
      // A fresh screen each time, scrolled to the top.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_wrap(r, scale));
      await settle(tester);
      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull, reason: where);
      expectCards();
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$where, scrolled ${i + 1}');
      }
    }
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('Sunday evening: the header and the review prompt fit at every size', (tester) async {
    late ReviewRig r;
    await tester.runAsync(() async => r = await ReviewRig.open(DateTime(2026, 12, 20, 18, 30)));
    await _fitsEverywhere(tester, r, () {
      expect(find.byType(VoiceLogButton), findsOneWidget);
      expect(find.byType(ReviewPromptCard, skipOffstage: false), findsOneWidget);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });

  testWidgets('late at night: the review and tomorrow fit at every size', (tester) async {
    late ReviewRig r;
    await tester.runAsync(() async => r = await ReviewRig.open(DateTime(2026, 12, 20, 22, 40)));
    await _fitsEverywhere(tester, r, () {
      expect(find.byType(VoiceLogButton), findsOneWidget);
      expect(find.byType(ReviewPromptCard, skipOffstage: false), findsOneWidget);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });

  testWidgets('a weekday: the week\u2019s focus fits at every size', (tester) async {
    late ReviewRig r;
    await tester.runAsync(() async {
      r = await ReviewRig.open(DateTime(2026, 12, 23, 12));
      await r.reviews.save(
        WeekReview(
          weekStart: DateTime(2026, 12, 14),
          rating: 4,
          focus: Area.protein,
          intention: 'Protein at breakfast every day, even on the busy mornings.',
        ),
        finish: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await _fitsEverywhere(tester, r, () {
      expect(find.byType(VoiceLogButton), findsOneWidget);
      expect(find.byType(ReviewPromptCard, skipOffstage: false), findsNothing);
      expect(find.byType(WeekFocusCard, skipOffstage: false), findsOneWidget);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });
}
