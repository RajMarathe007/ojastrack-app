// The figures' words and maps for every library exercise, and the widgets
// built on them: the info sheet, the thumb, the moving figure and the gallery.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/exercise_library.dart';
import 'package:ojastrack/domain/exercise_motion.dart';
import 'package:ojastrack/domain/exercise_muscles.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/training.dart' show exerciseKey;
import 'package:ojastrack/features/figures/exercise_figure.dart';
import 'package:ojastrack/features/figures/exercise_guide.dart';
import 'package:ojastrack/features/figures/exercise_info_sheet.dart';
import 'package:ojastrack/features/figures/figure_painter.dart';
import 'package:ojastrack/features/figures/figures_gallery_screen.dart';
import 'package:ojastrack/features/figures/muscle_map.dart';
import 'package:ojastrack/features/photos/photo_widgets.dart';
import 'package:ojastrack/state/app_state.dart';

import 'revision_screen_test.dart' show settle, until;
import 'support/capture.dart' show usePhoneSize;

/// [home] in the app's day look.
Widget _app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
      home: home,
    );

/// [body] on a plain page in the app's day look.
Widget _page(Widget body) => _app(Scaffold(body: body));

/// A button that opens [exercise]'s sheet.
Widget _opener(String exercise) => Center(
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () => showExerciseInfo(context, exercise),
          child: const Text('Open'),
        ),
      ),
    );

/// Opens [exercise]'s sheet from a plain page.
Future<void> _openSheet(WidgetTester tester, String exercise, {Widget Function(Widget)? around}) async {
  final page = _page(_opener(exercise));
  await tester.pumpWidget(around == null ? page : around(page));
  await tester.tap(find.text('Open'));
  await settle(tester);
}

/// Scrolls the open sheet until [text] shows (its photo strip scrolls too,
/// so the sheet's own list is the first).
Future<void> _scrollTo(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(
    find.text(text),
    200,
    scrollable: find.descendant(of: find.byType(ExerciseInfoSheet), matching: find.byType(Scrollable)).first,
  );
  expect(find.text(text), findsOneWidget);
}

/// The figure painters built, on screen or just off it.
List<FigurePainter> _painters(WidgetTester tester) => [
      for (final paint in tester.widgetList<CustomPaint>(find.byType(CustomPaint, skipOffstage: false)))
        if (paint.painter case final FigurePainter painter) painter,
    ];

/// Whether [painter]'s figure is moving right now.
bool _ticking(FigurePainter painter) => switch (painter.clock) {
      final AnimationController clock => clock.isAnimating,
      _ => false,
    };

/// The app's state on an empty in-memory database, with its clock at noon,
/// for pages that read them.
class _App {
  _App._(this.state, this.clock);

  final AppState state;
  final OjasClock clock;

  static Future<_App> open(WidgetTester tester) async {
    late _App app;
    await tester.runAsync(() async {
      final state = AppState(OjasDatabase(NativeDatabase.memory()));
      final clock = OjasClock()..previewAt(12 * 60);
      await until(state, () => state.loaded);
      app = _App._(state, clock);
    });
    return app;
  }

  Widget wrap(Widget page) => ClockScope(clock: clock, child: AppScope(state: state, child: page));

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    // Closing the database's streams leaves a zero-length timer to run.
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(() async {
      clock.dispose();
      state.dispose();
    });
  }
}

void main() {
  final names = [for (final e in exerciseLibrary) e.name];

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    // Load the theme's fonts up front: one landing halfway through a test
    // asks for a frame after the test has ended.
    ojasTheme(ThemePack.livingSky, DayPhase.day);
    await GoogleFonts.pendingFonts();
    await Future<void>.delayed(Duration.zero);
  });

  test('every library exercise has its muscles marked', () {
    for (final name in names) {
      final work = exerciseMuscles[name];
      expect(work, isNotNull, reason: name);
      expect(work!.primary, isNotEmpty, reason: name);
      expect(work.primary.intersection(work.secondary), isEmpty, reason: name);
      expect(musclesFor(name), same(work), reason: name);
    }
    expect(exerciseMuscles.keys, everyElement(isIn(names)));
    // Names are matched to the library like everywhere else in the app.
    expect(musclesFor('db bench'), same(exerciseMuscles['Dumbbell bench press']));
    expect(musclesFor('Tai chi').isEmpty, isTrue);
  });

  test('every library exercise has three or four cues and two mistakes', () {
    for (final name in names) {
      final guide = exerciseGuides[name];
      expect(guide, isNotNull, reason: name);
      expect(guide!.cues.length, inInclusiveRange(3, 4), reason: name);
      expect(guide.mistakes, hasLength(2), reason: name);
      for (final line in [...guide.cues, ...guide.mistakes]) {
        // Calm, whole sentences with curly apostrophes.
        expect(line, matches(RegExp(r'^[A-Z0-9].*\.$')), reason: '$name: $line');
        expect(line, isNot(contains('!')), reason: '$name: $line');
        expect(line, isNot(contains("'")), reason: '$name: $line');
      }
      expect(guideFor(name), same(guide), reason: name);
    }
    expect(exerciseGuides.keys, everyElement(isIn(names)));
    expect(guideFor('dumbbell rows'), same(exerciseGuides['Dumbbell row']));
    expect(guideFor('Tai chi'), same(genericGuide));
  });

  test('photos are filed under the exercise’s own name, like its history', () {
    expect(exercisePhotoKey('Dumbbell Bench Press'), 'dumbbell bench press');
    expect(exercisePhotoKey('  Tai   Chi '), 'tai chi');
    expect(exercisePhotoKey('db bench'), exerciseKey('db bench'));
    // The library lumps these together for the figure; their photos (a
    // machine's settings) stay apart.
    expect(motionFor('Hack squat'), same(motionFor('Back squat')));
    expect(exercisePhotoKey('Hack squat'), isNot(exercisePhotoKey('Back squat')));
  });

  testWidgets('every library exercise’s sheet lays out on a narrow phone', (tester) async {
    // Tall enough that the whole list is built at once.
    usePhoneSize(tester, size: const Size(360, 2600));
    for (final name in names) {
      await tester.pumpWidget(_page(ExerciseInfoSheet(exercise: name)));
      expect(find.text(name), findsOneWidget, reason: name);
      expect(find.byType(ExerciseFigure), findsOneWidget, reason: name);
      expect(find.byType(MuscleMap), findsOneWidget, reason: name);
      expect(find.byType(MuscleLegend), findsOneWidget, reason: name);
      final guide = guideFor(name);
      for (final line in [...guide.cues, ...guide.mistakes]) {
        expect(find.text(line), findsOneWidget, reason: '$name: $line');
      }
    }
  });

  testWidgets('the sheet shows the figure, the muscles, the cues and the mistakes', (tester) async {
    final semantics = tester.ensureSemantics();
    usePhoneSize(tester);
    await _openSheet(tester, 'Bench press');

    expect(find.byType(ExerciseInfoSheet), findsOneWidget);
    expect(find.text('Bench press'), findsOneWidget);
    expect(find.text('Chest'), findsOneWidget);
    expect(find.bySemanticsLabel('Figure doing Bench press'), findsOneWidget);
    expect(_ticking(_painters(tester).single), isTrue);

    await _scrollTo(tester, 'Muscles worked');
    expect(find.byType(MuscleMap), findsOneWidget);
    expect(find.bySemanticsLabel('Muscle map: works chest, with help from front shoulders and triceps'), findsOneWidget);
    expect(find.text('Main  Chest'), findsOneWidget);
    expect(find.text('Helping  Front shoulders, Triceps'), findsOneWidget);

    final guide = guideFor('Bench press');
    for (final line in [...guide.cues, ...guide.mistakes]) {
      await _scrollTo(tester, line);
    }
    // No app state around this page, so no photo store to show.
    expect(find.text('Your photos'), findsNothing);
    semantics.dispose();
  });

  testWidgets('the sheet for a name the library doesn’t know gives general advice', (tester) async {
    usePhoneSize(tester);
    await _openSheet(tester, 'Tai chi');

    expect(find.text('Tai chi'), findsOneWidget);
    expect(find.text('Not in the exercise library yet'), findsOneWidget);
    expect(_painters(tester).single.rig.motion, same(genericMotion));
    await _scrollTo(tester, 'No muscle map for this one yet.');
    expect(find.byType(MuscleMap), findsNothing);
    for (final line in [...genericGuide.cues, ...genericGuide.mistakes]) {
      await _scrollTo(tester, line);
    }
  });

  testWidgets('the sheet’s figure pauses, plays and slows down', (tester) async {
    final semantics = tester.ensureSemantics();
    usePhoneSize(tester);
    await _openSheet(tester, 'Deadlift');
    ExerciseFigure figure() => tester.widget(find.byType(ExerciseFigure));

    expect(figure().animate, isTrue);
    expect(figure().speed, 1);
    expect(_ticking(_painters(tester).single), isTrue);

    await tester.tap(find.bySemanticsLabel('Pause'));
    await tester.pump();
    expect(figure().animate, isFalse);
    expect(_painters(tester).single.clock, isNull);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Slow motion'));
    await tester.pump();
    expect(figure().speed, 0.5);

    await tester.tap(find.bySemanticsLabel('Play'));
    await tester.pump();
    expect(figure().animate, isTrue);
    expect(_ticking(_painters(tester).single), isTrue);
    semantics.dispose();
  });

  testWidgets('when the phone asks for less motion, the sheet’s figure holds still with no play buttons',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final semantics = tester.ensureSemantics();
    usePhoneSize(tester);
    await _openSheet(tester, 'Deadlift');

    expect(find.byType(ExerciseFigure), findsOneWidget);
    expect(_painters(tester).single.clock, isNull);
    expect(find.bySemanticsLabel('Pause'), findsNothing);
    expect(find.bySemanticsLabel('Play'), findsNothing);
    expect(find.bySemanticsLabel('Slow motion'), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('the sheet keeps your photos of the exercise under its own name', (tester) async {
    final app = await _App.open(tester);
    usePhoneSize(tester);
    await _openSheet(tester, '  DB   Bench ', around: app.wrap);

    // Drawn and explained as the library's match ...
    expect(find.text('Chest'), findsOneWidget);
    await _scrollTo(tester, 'Your photos');
    // ... with photos under the name you gave it, as its history is.
    final strip = tester.widget<PhotoStrip>(find.byType(PhotoStrip));
    expect(strip.kind, PhotoKind.exercise);
    expect(strip.refId, 'db bench');
    await app.close(tester);
  });

  testWidgets('a thumb is a still figure that opens the exercise’s sheet', (tester) async {
    final semantics = tester.ensureSemantics();
    usePhoneSize(tester);
    await tester.pumpWidget(_page(const Center(child: ExerciseThumb(exercise: 'Barbell row', size: 38))));

    final painter = _painters(tester).single;
    expect(painter.rig.motion, same(motionNamed('Barbell row')));
    expect(painter.clock, isNull);
    expect(tester.getSize(find.descendant(of: find.byType(ExerciseThumb), matching: find.byType(CustomPaint))), const Size(38, 38));
    // Smaller than a fingertip to look at, but as easy to hit as a button.
    expect(tester.getSize(find.byType(ExerciseThumb)), const Size(44, 44));
    expect(find.bySemanticsLabel('How to do Barbell row'), findsOneWidget);

    await tester.tap(find.byType(ExerciseThumb));
    await settle(tester);
    expect(find.byType(ExerciseInfoSheet), findsOneWidget);
    expect(find.text('Barbell row'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a thumb can do something else when tapped, or nothing at all', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(_page(Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExerciseThumb(exercise: 'Plank', onTap: () => taps++),
          const ExerciseThumb(exercise: 'Lunges', size: 64, opensInfo: false),
        ],
      ),
    )));

    await tester.tap(find.byType(ExerciseThumb).first);
    await settle(tester);
    expect(taps, 1);
    expect(find.byType(ExerciseInfoSheet), findsNothing);

    await tester.tap(find.byType(ExerciseThumb).last, warnIfMissed: false);
    await settle(tester);
    expect(find.byType(ExerciseInfoSheet), findsNothing);
    expect(find.bySemanticsLabel('How to do Lunges'), findsNothing);
    expect(find.descendant(of: find.byType(ExerciseThumb).last, matching: find.byType(GestureDetector)), findsNothing);
    semantics.dispose();
  });

  testWidgets('thumbs match names to the library, and draw a plain figure for the rest', (tester) async {
    for (final (name, match) in [
      ('db bench', 'Dumbbell bench press'),
      ('Sandbag carry', "Farmer's walk"),
      ('dumbbell rows', 'Dumbbell row'),
      ('Tai chi', null),
    ]) {
      await tester.pumpWidget(_page(Center(child: ExerciseThumb(exercise: name))));
      final expected = match == null ? genericMotion : motionNamed(match);
      expect(_painters(tester).single.rig.motion, same(expected), reason: name);
    }
  });

  testWidgets('a figure moves only when asked to and while it can be seen', (tester) async {
    usePhoneSize(tester);
    await tester.pumpWidget(_page(const Center(child: ExerciseFigure(exercise: 'Back squat'))));
    expect(_ticking(_painters(tester).single), isTrue);

    await tester.pumpWidget(_page(const Center(child: ExerciseFigure(exercise: 'Back squat', animate: false))));
    expect(_painters(tester).single.clock, isNull);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);

    // Reduced motion in the phone's settings holds it still too.
    await tester.pumpWidget(_page(Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: const Center(child: ExerciseFigure(exercise: 'Back squat')),
      ),
    )));
    expect(_painters(tester).single.clock, isNull);

    // Scrolled just out of view, still built, it stops; back in view, it goes on.
    await tester.pumpWidget(_page(ListView(
      children: const [
        ExerciseFigure(exercise: 'Back squat'),
        SizedBox(height: 3000),
      ],
    )));
    await tester.pump();
    expect(_ticking(_painters(tester).single), isTrue);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    expect(_painters(tester), hasLength(1), reason: 'still built, in the list’s cache');
    expect(_ticking(_painters(tester).single), isFalse);
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pump();
    expect(_ticking(_painters(tester).single), isTrue);
  });

  testWidgets('a muscle map shrinks to fit a narrow space, even with large text', (tester) async {
    await tester.pumpWidget(_app(Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
        child: Scaffold(
          body: Center(
            child: SizedBox(width: 90, child: MuscleMap(work: musclesFor('Bench press'), height: 132)),
          ),
        ),
      ),
    )));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(MuscleMap)).width, lessThanOrEqualTo(90));
    expect(find.text('Front'), findsOneWidget);
  });

  testWidgets('the gallery shows every exercise, holds still on request and opens guides', (tester) async {
    final app = await _App.open(tester);
    usePhoneSize(tester);
    await tester.pumpWidget(app.wrap(_app(const FiguresGalleryScreen())));
    await settle(tester);

    expect(find.text('Exercise figures'), findsOneWidget);
    expect(find.textContaining('${exerciseLibrary.length} exercises'), findsOneWidget);
    expect(_painters(tester).where(_ticking), isNotEmpty);

    await tester.tap(find.text('Hold still'));
    await tester.pump();
    expect(find.text('Move'), findsOneWidget);
    expect(_painters(tester).where((p) => p.clock != null), isEmpty);

    final last = exerciseLibrary.last.name;
    await tester.scrollUntilVisible(find.text(last), 500, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    await tester.tap(find.text(last));
    await settle(tester);
    expect(find.byType(ExerciseInfoSheet), findsOneWidget);
    await app.close(tester);
  });
}
