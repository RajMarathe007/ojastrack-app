// Renders the exercise figures, muscle maps, sheet, thumbs and gallery to
// PNGs for looking at while building them. Skipped unless OJAS_SHOTS is set:
//   OJAS_SHOTS=1 flutter test test/figures_capture_test.dart
// writes them to a folder in the system's temp folder, and
//   OJAS_SHOTS=C:/some/folder flutter test test/figures_capture_test.dart
// to that folder instead. Never inside the project.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/theme/tokens.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/core/widgets/ambient_background.dart';
import 'package:ojastrack/core/widgets/glass_card.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/exercise_library.dart';
import 'package:ojastrack/domain/exercise_motion.dart';
import 'package:ojastrack/domain/exercise_muscles.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/figures/exercise_figure.dart';
import 'package:ojastrack/features/figures/exercise_info_sheet.dart';
import 'package:ojastrack/features/figures/figure_painter.dart';
import 'package:ojastrack/features/figures/figures_gallery_screen.dart';
import 'package:ojastrack/features/figures/muscle_map.dart';
import 'package:ojastrack/state/app_state.dart';

import 'revision_screen_test.dart' show settle, until;
import 'support/capture.dart';

/// Where the PNGs go: the folder OJAS_SHOTS names, else one in temp.
final _dir = switch (Platform.environment['OJAS_SHOTS']) {
  final folder? when folder.contains('/') || folder.contains(r'\') => folder,
  _ => '${Directory.systemTemp.path}/ojastrack_shots/figures',
};
final _skip = !Platform.environment.containsKey('OJAS_SHOTS');

/// Which exercises to draw: OJAS_ONLY="Bench press,Plank" narrows it down.
List<String> _names() {
  final only = Platform.environment['OJAS_ONLY'];
  final all = [for (final e in exerciseLibrary) e.name];
  if (only == null || only.isEmpty) return [for (final n in all) if (motionNamed(n) != null) n];
  return only.split(',').map((s) => s.trim()).where((n) => motionNamed(n) != null).toList();
}

/// The keys to show for a motion: each key, or the two ends and the middle.
List<double> _frames(Motion m) => m.keys.length == 2 ? [0, 0.5, 1] : [for (var i = 0; i < m.keys.length; i++) i.toDouble()];

Widget _contact(DayPhase phase, List<String> names, {double cell = 150}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      // Switch looks at once: the theme's own fade would catch a blend of both.
      themeAnimationDuration: Duration.zero,
      theme: ojasTheme(ThemePack.livingSky, phase),
      home: Builder(builder: (context) {
        final k = context.k;
        final style = FigureStyle.of(context);
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: k.gradient),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final name in names)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 92,
                          child: Text(name, style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                        ),
                        for (final f in _frames(motionNamed(name)!))
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Container(
                              width: cell,
                              height: cell,
                              decoration: BoxDecoration(
                                color: k.glassFill,
                                border: Border.all(color: k.glassBorder),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: CustomPaint(
                                  painter: FigurePainter(
                                    rig: rigFor(motionNamed(name)!),
                                    style: style,
                                    seconds: motionNamed(name)!.timeOfKey(f),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        // The still at thumbnail size.
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: k.glassFill,
                            border: Border.all(color: k.glassBorder),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: CustomPaint(
                              painter: FigurePainter(
                                rig: rigFor(motionNamed(name)!),
                                style: style,
                                seconds: motionNamed(name)!.stillTime,
                                fit: FigureFit.still,
                                padding: 0.1,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      }),
    );

/// One figure, large, at its keys: for checking details.
Widget _closeUp(DayPhase phase, String name) => MaterialApp(
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: Duration.zero,
      theme: ojasTheme(ThemePack.livingSky, phase),
      home: Builder(builder: (context) {
        final k = context.k;
        final m = motionNamed(name)!;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: k.gradient),
          ),
          child: Row(
            children: [
              for (final f in _frames(m))
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Container(
                    width: 360,
                    height: 360,
                    decoration: BoxDecoration(
                      color: k.glassFill,
                      border: Border.all(color: k.glassBorder),
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: CustomPaint(
                        painter: FigurePainter(rig: rigFor(m), style: FigureStyle.of(context), seconds: m.timeOfKey(f)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      }),
    );

/// Muscle maps for [names] in a grid, each with its legend.
Widget _muscleSheet(DayPhase phase, List<String> names) => MaterialApp(
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: Duration.zero,
      theme: ojasTheme(ThemePack.livingSky, phase),
      home: Builder(builder: (context) {
        final k = context.k;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: k.gradient),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in names)
                  Container(
                    width: 300,
                    height: 372,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: k.glassFill,
                      border: Border.all(color: k.glassBorder),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        Center(child: MuscleMap(work: musclesFor(name), height: 190)),
                        const SizedBox(height: 8),
                        MuscleLegend(work: musclesFor(name)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      }),
    );

/// The app around a page: its state on an empty in-memory database, and the
/// clock at noon or 10 pm so the page takes the real day or night look.
class _Host {
  _Host._(this.app, this.clock);

  final AppState app;
  final OjasClock clock;

  static Future<_Host> open(WidgetTester tester, {required bool night}) async {
    late _Host host;
    await tester.runAsync(() async {
      final app = AppState(OjasDatabase(NativeDatabase.memory()));
      final clock = OjasClock()..previewAt(night ? 22 * 60 : 12 * 60);
      await until(app, () => app.loaded);
      host = _Host._(app, clock);
    });
    return host;
  }

  Widget wrap(Widget home) => capturable(ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            themeAnimationDuration: Duration.zero,
            theme: ojasTheme(ThemePack.livingSky, clock.phase.value),
            home: home,
          ),
        ),
      ));

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    // Closing the database's streams leaves a zero-length timer to run.
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(() async {
      clock.dispose();
      app.dispose();
    });
  }
}

/// The looks to capture: both, or the one OJAS_LOOK names.
List<bool> _nights() => switch (Platform.environment['OJAS_LOOK']) {
      'day' => [false],
      'night' => [true],
      _ => [false, true],
    };

/// A page like the Train tab's, with a button that opens [name]'s sheet.
Widget _sheetHost(String name) => Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: Builder(
          builder: (context) => Center(
            child: TextButton(onPressed: () => showExerciseInfo(context, name), child: const Text('Open')),
          ),
        ),
      ),
    );

/// Workout rows with a thumb in front, as the Train screens would show them,
/// then every exercise's thumb at 64 for checking them side by side.
Widget _thumbsPage(List<String> names) => Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: Builder(builder: (context) {
          final k = context.k;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            children: [
              for (final name in ['Bench press', 'Barbell row', 'Bulgarian split squat', 'Plank', 'Sandbag carry'])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    radius: 18,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Row(
                      children: [
                        ExerciseThumb(exercise: name),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                              Text('3 × 8 · 90 s rest', style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final name in names)
                    SizedBox(
                      width: 70,
                      child: Column(
                        children: [
                          ExerciseThumb(exercise: name, size: 64, opensInfo: false),
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.labelSmall?.copyWith(fontSize: 8, color: k.inkMuted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          );
        }),
      ),
    );

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('the info sheet, day and night', (tester) async {
    final only = Platform.environment['OJAS_ONLY'];
    final names = only == null || only.isEmpty
        ? ['Bench press', 'Jump rope', 'Sandbag carry', 'Tai chi']
        : only.split(',').map((s) => s.trim()).toList();
    for (final night in _nights()) {
      final host = await _Host.open(tester, night: night);
      usePhoneSize(tester);
      for (final name in names) {
        final file = '${night ? 'night' : 'day'}_${name.replaceAll(RegExp('[^A-Za-z]'), '_')}';
        // A fresh page each time, so the last sheet is gone.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pumpWidget(host.wrap(_sheetHost(name)));
        await settle(tester);
        await tester.tap(find.text('Open'));
        await settle(tester);
        await savePng(tester, '$_dir/info_${file}_1.png');
        await tester.drag(find.byType(ListView).last, const Offset(0, -520));
        await settle(tester);
        await savePng(tester, '$_dir/info_${file}_2.png');
        await tester.drag(find.byType(ListView).last, const Offset(0, -900));
        await settle(tester);
        await savePng(tester, '$_dir/info_${file}_3.png');
      }
      await host.close(tester);
    }
  }, skip: _skip);

  testWidgets('thumbs in rows and side by side, day and night', (tester) async {
    for (final night in _nights()) {
      final host = await _Host.open(tester, night: night);
      usePhoneSize(tester, size: const Size(412, 1860));
      await tester.pumpWidget(host.wrap(_thumbsPage(_names())));
      await settle(tester);
      await savePng(tester, '$_dir/thumbs_${night ? 'night' : 'day'}.png');
      await host.close(tester);
    }
  }, skip: _skip);

  testWidgets('the gallery, day and night', (tester) async {
    for (final night in _nights()) {
      final host = await _Host.open(tester, night: night);
      usePhoneSize(tester);
      await tester.pumpWidget(host.wrap(const FiguresGalleryScreen()));
      await settle(tester);
      await savePng(tester, '$_dir/gallery_${night ? 'night' : 'day'}_1.png');
      await tester.drag(find.byType(ListView), const Offset(0, -2600));
      await settle(tester);
      await savePng(tester, '$_dir/gallery_${night ? 'night' : 'day'}_2.png');
      await host.close(tester);
    }
  }, skip: _skip);

  testWidgets('a muscle map close up', (tester) async {
    final look = Platform.environment['OJAS_LOOK'] == 'night' ? DayPhase.night : DayPhase.day;
    final name = _names().first;
    usePhoneSize(tester, size: const Size(560, 620), pixelRatio: 1);
    await tester.pumpWidget(capturable(MaterialApp(
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: Duration.zero,
      theme: ojasTheme(ThemePack.livingSky, look),
      home: Builder(
        builder: (context) => ColoredBox(
          color: context.k.gradient[1],
          child: Center(child: MuscleMap(work: musclesFor(name), height: 560)),
        ),
      ),
    )));
    await tester.pump();
    await savePng(tester, '$_dir/map_close.png', pixelRatio: 1);
  }, skip: _skip || !Platform.environment.containsKey('OJAS_CLOSE'));

  testWidgets('muscle maps of every exercise, day and night', (tester) async {
    final names = _names();
    const perSheet = 16;
    for (final (label, phase) in [('day', DayPhase.day), ('night', DayPhase.night)]) {
      if (Platform.environment['OJAS_LOOK'] case final look? when look != label) continue;
      for (var i = 0; i < names.length; i += perSheet) {
        final chunk = names.sublist(i, (i + perSheet).clamp(0, names.length));
        usePhoneSize(tester, size: Size(16 + 4 * 308.0, 16 + ((chunk.length + 3) ~/ 4) * 380.0), pixelRatio: 1);
        await tester.pumpWidget(capturable(_muscleSheet(phase, chunk)));
        await tester.pump();
        await savePng(tester, '$_dir/muscles_${label}_${i ~/ perSheet + 1}.png', pixelRatio: 1);
      }
    }
  }, skip: _skip);

  testWidgets('close-ups of chosen figures', (tester) async {
    final look = Platform.environment['OJAS_LOOK'] == 'night' ? DayPhase.night : DayPhase.day;
    for (final name in _names()) {
      usePhoneSize(tester, size: Size(16 + _frames(motionNamed(name)!).length * 376.0, 376), pixelRatio: 1);
      await tester.pumpWidget(capturable(_closeUp(look, name)));
      await tester.pump();
      await savePng(tester, '$_dir/close_${name.replaceAll(RegExp('[^A-Za-z]'), '_')}.png', pixelRatio: 1);
    }
  }, skip: _skip || !Platform.environment.containsKey('OJAS_CLOSE'));

  testWidgets('contact sheets of every figure, day and night', (tester) async {
    // OJAS_CELL, OJAS_PER and OJAS_RATIO make bigger cells, fewer to a sheet.
    final env = Platform.environment;
    final names = _names();
    final cell = double.tryParse(env['OJAS_CELL'] ?? '') ?? 150;
    final perSheet = int.tryParse(env['OJAS_PER'] ?? '') ?? 10;
    final ratio = double.tryParse(env['OJAS_RATIO'] ?? '') ?? 1.5;
    for (final (label, phase) in [('day', DayPhase.day), ('night', DayPhase.night)]) {
      if (env['OJAS_LOOK'] case final look? when look != label) continue;
      for (var i = 0; i < names.length; i += perSheet) {
        final chunk = names.sublist(i, (i + perSheet).clamp(0, names.length));
        final cols = chunk.map((n) => _frames(motionNamed(n)!).length).reduce((a, b) => a > b ? a : b);
        usePhoneSize(tester, size: Size(110 + cols * (cell + 6) + 80, 16 + chunk.length * (cell + 6)), pixelRatio: 1);
        await tester.pumpWidget(capturable(_contact(phase, chunk, cell: cell)));
        await tester.pump();
        await savePng(tester, '$_dir/sheet_${label}_${i ~/ perSheet + 1}.png', pixelRatio: ratio);
      }
    }
  }, skip: _skip);
}
