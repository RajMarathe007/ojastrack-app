// Pictures of every Masters screen, to check by eye: the hub, the seven
// lists, each editor holding a long name, the quick changes, the routine's
// Apply sheet with what it overlaps, the Log water sheet and the activity
// editor's type chips. Each PNG shows four looks side by side on a phone
// 412 dp wide with the app's fonts: day, day with text twice the size,
// night, and night with text twice the size. Run with OJAS_SHOTS set to the
// folder for the PNGs, or to 1 for ojas_shots/masters in the system's temp
// folder. They never go into the repo. report.txt beside them lists, for
// each picture, what overflowed, text cut short or shrunk to fit, and
// buttons a screen reader has no name for.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/foundation.dart' show FlutterExceptionHandler;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/core/widgets/ambient_background.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/exercise_book.dart';
import 'package:ojastrack/domain/exercise_muscles.dart';
import 'package:ojastrack/domain/food_estimate.dart' show FoodCategory;
import 'package:ojastrack/domain/routines.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/training.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/features/alerts/reminder_sheet.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart' show TallPill;
import 'package:ojastrack/features/masters/activity_type_editor.dart';
import 'package:ojastrack/features/masters/activity_type_writes.dart';
import 'package:ojastrack/features/masters/activity_types_screen.dart';
import 'package:ojastrack/features/masters/exercise_editor.dart';
import 'package:ojastrack/features/masters/exercise_writes.dart';
import 'package:ojastrack/features/masters/exercises_screen.dart';
import 'package:ojastrack/features/masters/food_editor.dart';
import 'package:ojastrack/features/masters/food_writes.dart';
import 'package:ojastrack/features/masters/foods_screen.dart';
import 'package:ojastrack/features/masters/masters_controller.dart';
import 'package:ojastrack/features/masters/masters_screen.dart';
import 'package:ojastrack/features/masters/meal_editor.dart';
import 'package:ojastrack/features/masters/my_meals_screen.dart';
import 'package:ojastrack/features/masters/routine_editor.dart';
import 'package:ojastrack/features/masters/routine_sheets.dart';
import 'package:ojastrack/features/masters/routine_writes.dart';
import 'package:ojastrack/features/masters/routines_screen.dart';
import 'package:ojastrack/features/masters/water_size_editor.dart';
import 'package:ojastrack/features/masters/water_size_writes.dart';
import 'package:ojastrack/features/masters/water_sizes_screen.dart';
import 'package:ojastrack/features/masters/workout_plans_screen.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/meals/meal_sheets.dart';
import 'package:ojastrack/features/meals/meals_view.dart';
import 'package:ojastrack/features/plan/activity_editor.dart';
import 'package:ojastrack/features/plan/plan_screen.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/train/train_screen.dart';
import 'package:ojastrack/features/train/train_widgets.dart' show ValueStepper;
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/train/workout_editor.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/features/water/water_sheets.dart';
import 'package:ojastrack/state/app_state.dart';

import 'support/capture.dart' show loadIconFont, usePhoneSize;
import 'support/interviews_rig.dart' show until, waitFor;
import 'support/masters_rig.dart';

final skip = !Platform.environment.containsKey('OJAS_SHOTS');
final shots = switch (Platform.environment['OJAS_SHOTS']) {
  null || '1' => '${Directory.systemTemp.path}/ojas_shots/masters',
  final folder => folder,
};

// Made-up names, each as long as its field takes.
const food60 = 'Homemade paneer tikka wrap with mint chutney and onion rings';
const meal60 = 'Sunday brunch plate: masala omelette, toast and fresh fruits';
const exercise60 = 'Single-arm landmine press, with a slow pause at the very top';
const rename60 = 'Half-kneeling landmine press with a two-second pause on top.';
const type60 = 'Evening walk with my neighbours around the lake and the park';
const routine60 = 'Long office day with an evening class, then dinner and sleep';
const item60 = 'Evening class on data structures and graphs and a short quiz';
const size40 = 'Insulated steel water bottle for the gym';
const plan40 = 'Upper body strength and conditioning day';
const nothing60 = 'Grandmother special sprouted moong salad with lemon, sev too';

typedef Look = ({String name, bool night, double scale});

/// The four looks of every picture, left to right.
const looks = <Look>[
  (name: 'day', night: false, scale: 1.0),
  (name: 'day 2x', night: false, scale: 2.0),
  (name: 'night', night: true, scale: 1.0),
  (name: 'night 2x', night: true, scale: 2.0),
];

/// Day or night, for the app's theme.
final _night = ValueNotifier(false);

/// What the pictures show: the whole app, sheets and dialogs too.
final _frame = GlobalKey();

/// A widget by its class name, for sheets whose class is private.
Finder widgetNamed(String type) => find.byWidgetPredicate((w) => w.runtimeType.toString() == type);

/// The outermost list inside [of] that scrolls up and down.
Finder listIn(Finder of) => find
    .descendant(
      of: of,
      matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down),
    )
    .first;

/// The app around [home] as app.dart puts it together, in the day or night
/// theme as [_night] says.
Widget frame(MastersRig rig, Widget home) => RepaintBoundary(
      key: _frame,
      child: ClockScope(
        clock: rig.clock,
        child: AppScope(
          state: rig.app,
          child: WaterScope(
            controller: rig.water,
            child: MealScope(
              controller: rig.meals,
              child: TrainingScope(
                controller: rig.training,
                child: PrepScope(
                  controller: rig.prep,
                  child: TodayScope(
                    controller: rig.today,
                    child: MastersScope(
                      controller: rig.masters,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _night,
                        builder: (context, night, _) => MaterialApp(
                          debugShowCheckedModeBanner: false,
                          theme: ojasTheme(ThemePack.livingSky, night ? DayPhase.night : DayPhase.day),
                          home: home,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

/// A tab's page on the sky, as the app's shell shows it.
Widget onSky(Widget page) => Scaffold(backgroundColor: Colors.transparent, body: AmbientBackground(child: page));

/// Buttons that open sheets, on the sky.
Widget launcher(Map<String, void Function(BuildContext)> buttons) => onSky(
      Builder(
        builder: (context) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final MapEntry(:key, :value) in buttons.entries)
                TextButton(onPressed: () => value(context), child: Text(key)),
            ],
          ),
        ),
      ),
    );

/// Something of everything: a profile, foods, exercises, a workout, activity
/// types, a routine with two things in your plan it overlaps, and water
/// sizes, each with a long name of yours, a changed or hidden built-in one.
Future<void> seed(MastersRig rig, {bool meals = true}) async {
  final m = rig.masters;
  await addProfile(rig);

  await rig.addFood(FoodDraft(
    name: food60,
    aliases: 'tikka wrap, paneer roll',
    category: FoodCategory.dishes,
    protein: 11,
    carbs: 24,
    fat: 9,
    kcal: 230,
    servingG: 220,
    servingWord: 'wrap',
  ));
  final paneer = m.foodBook.named('paneer')!;
  await m.saveFood(paneer, FoodDraft.of(paneer)..protein = 20);
  final eggWhite = m.foodBook.named('egg white')!;
  await m.saveFood(eggWhite, FoodDraft.of(eggWhite)..hidden = true);
  await until(m, () => m.foodBook.named('egg white')!.hidden && m.foodBook.named('paneer')!.row != null);
  if (meals) await addMeals(rig);

  await m.saveExercise(
    null,
    ExerciseForm(
      name: exercise60,
      aliases: 'landmine press',
      muscle: Muscle.shoulders,
      main: {MuscleRegion.frontDelts},
      helping: {MuscleRegion.sideDelts, MuscleRegion.triceps},
      equipment: Equipment.barbell,
      movesLike: 'Overhead press',
      sets: 4,
      reps: 8,
      restSec: 120,
      notes: 'Brace, press up and out, and pause for two seconds at the top',
    ),
  );
  final squat = m.exerciseBook.builtInNamed('Back squat')!;
  await m.saveExercise(squat, ExerciseForm.of(squat)..hidden = true);
  await until(m, () => m.exerciseBook.yoursCount == 1 && m.exerciseBook.hiddenCount == 1);
  await rig.training.savePlan(
    PlanDraft(name: plan40, exercises: [
      ExerciseDraft.forName(exercise60, book: m.exerciseBook),
      ExerciseDraft.forName('Bench press', book: m.exerciseBook),
    ]),
    activities: rig.today.activities,
  );

  await m.saveActivityType(
    null,
    ActivityTypeForm(
      name: type60,
      category: KCategory.workout,
      icon: 'walk',
      minutes: 45,
      alertBefore: 15,
      note: 'Bring a torch after dark, and water for the way back',
      words: 'lake walk, neighbours',
    ),
  );
  final bills = m.activityTypeBook.entries.firstWhere((e) => e.builtin?.name == 'Pay bills');
  await m.saveActivityType(bills, ActivityTypeForm.of(bills)..hidden = true);

  await m.saveRoutineForm(
    null,
    RoutineForm(name: routine60, icon: 'work', days: DayMask.weekdays, items: [
      const RoutineItemDraft(
        title: 'Wake up and drink a big glass of water',
        category: KCategory.routine,
        icon: 'wake',
        startMin: 390,
        minutes: 15,
        note: '500 ml water, then stretch for five minutes',
      ),
      const RoutineItemDraft(
        title: item60,
        category: KCategory.focus,
        icon: 'study',
        startMin: 19 * 60,
        minutes: 90,
        alertBefore: 10,
      ),
    ]),
  );
  // Two things in your plan the routine overlaps, for the Apply sheet.
  await rig.today.addActivity(ActivitiesCompanion.insert(
    title: 'Team call with the people in the other office',
    category: KCategory.focus,
    startMin: 19 * 60 + 30,
    durationMin: 60,
    repeat: RepeatKind.days,
  ));
  await rig.today.addActivity(ActivitiesCompanion.insert(
    title: 'Morning run around the colony park',
    category: KCategory.workout,
    startMin: 6 * 60,
    durationMin: 60,
    repeat: RepeatKind.days,
  ));

  await m.saveWaterSizeForOneTap(null, WaterSizeForm(name: size40, ml: 750, words: 'gym bottle, flask'));
  final big = m.waterSizes.entries.firstWhere((e) => e.builtin?.name == 'Bottle');
  await m.saveWaterSize(big, WaterSizeForm.of(big)..hidden = true);

  await until(rig.today, () => rig.today.activities.length == 2);
  await until(rig.training, () => rig.training.plans.length == 1);
  await until(
    m,
    () =>
        m.activityTypeBook.yoursCount == 1 &&
        m.activityTypeBook.entries.any((e) => e.hidden) &&
        m.routines.length == 1 &&
        m.itemsOf(m.routines.single.id).length == 2 &&
        m.waterSizes.oneTapMl == 750 &&
        m.waterSizes.entries.any((e) => e.hidden),
  );
}

/// Two of your meals: one made of foods, with a long name, and one of
/// totals alone.
Future<void> addMeals(MastersRig rig) async {
  final book = rig.masters.foodBook;
  await rig.addMeal(meal60, slot: 'Breakfast', parts: [
    MealPartDraft.of(book.named('egg')!, amount: 2),
    MealPartDraft.of(book.named('toast')!, amount: 2),
    MealPartDraft.of(book.named(food60)!),
    MealPartDraft.of(book.named('banana')!),
  ]);
  await rig.addMeal('Protein shake after the gym', protein: 30, slot: 'Post-workout');
}

/// Takes the pictures of one test: opens the rig, catches layout errors for
/// the report instead of failing, and reads what a screen reader would.
class Camera {
  Camera._(this.tester, this.rig);

  final WidgetTester tester;
  final MastersRig rig;
  final _errors = <FlutterErrorDetails>[];
  late final FlutterExceptionHandler? _was;
  late final SemanticsHandle _semantics;
  Look _look = looks.first;

  static Future<Camera> open(WidgetTester tester, {bool meals = true}) async {
    usePhoneSize(tester);
    tester.view.padding = const FakeViewPadding(top: 96, bottom: 48);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await seed(rig, meals: meals);
    });
    final cam = Camera._(tester, rig);
    // Soft shadows and glows as on the phone (tests draw them flat).
    debugDisableShadows = false;
    _night.value = false;
    rig.clock.previewAt(12 * 60);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    cam._was = FlutterError.onError;
    FlutterError.onError = cam._errors.add;
    cam._semantics = tester.ensureSemantics();
    return cam;
  }

  /// Closes the rig, then notes in the report what went wrong after the
  /// last picture.
  Future<void> close() async {
    try {
      _semantics.dispose();
      await closeRig(tester, rig);
    } finally {
      if (_errors.isNotEmpty) {
        File('$shots/report.txt').writeAsStringSync(
          '== after the last picture\n${[for (final e in _errors) '  ${_brief(e)}\n'].join()}',
          mode: FileMode.append,
        );
        _errors.clear();
      }
      FlutterError.onError = _was;
      debugDisableShadows = true;
      _night.value = false;
    }
  }

  Future<void> wait([int frames = 8]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Shows [home] in place of what was there.
  Future<void> show(Widget home) async {
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpWidget(frame(rig, home));
    await wait(30);
  }

  Future<void> tap(Finder f) async {
    await tester.ensureVisible(f.first);
    await wait(3);
    await tester.tap(f.first);
    await wait();
  }

  Future<void> longPress(Finder f) async {
    await tester.ensureVisible(f.first);
    await wait(3);
    await tester.longPress(f.first);
    await wait();
  }

  /// Closes the sheet, dialog or page that holds [inside].
  Future<void> dismiss(Finder inside) async {
    Navigator.of(tester.element(inside.first)).pop();
    await wait();
  }

  /// Types [text] into the search field of [list].
  Future<void> search(Finder list, String hint, String text) async {
    await top(list)();
    await tester.enterText(find.widgetWithText(TextField, hint), text);
    await wait();
  }

  Future<void> Function() top(Finder list) => () async {
        tester.state<ScrollableState>(list).position.jumpTo(0);
        await tester.pump(const Duration(milliseconds: 50));
      };

  Future<void> Function() end(Finder list) => () async {
        for (var i = 0; i < 4; i++) {
          final p = tester.state<ScrollableState>(list).position;
          p.jumpTo(p.maxScrollExtent);
          await tester.pump(const Duration(milliseconds: 50));
        }
      };

  /// Scrolls [list] until [target] shows near the top.
  Future<void> Function() reveal(Finder list, Finder target, {double alignment = 0.15}) => () async {
        final p = tester.state<ScrollableState>(list).position;
        p.jumpTo(0);
        await tester.pump();
        for (var i = 0; i < 80 && target.evaluate().isEmpty && p.pixels < p.maxScrollExtent; i++) {
          p.jumpTo(math.min(p.pixels + 250, p.maxScrollExtent));
          await tester.pump();
        }
        if (target.evaluate().isEmpty) return;
        await Scrollable.ensureVisible(tester.element(target.first), alignment: alignment);
        await tester.pump(const Duration(milliseconds: 50));
      };

  Future<void> _set(Look l) async {
    final turned = l.night != _look.night;
    _look = l;
    if (turned) {
      _night.value = l.night;
      rig.clock.previewAt(l.night ? 22 * 60 : 12 * 60);
    }
    tester.platformDispatcher.textScaleFactorTestValue = l.scale;
    // The sky takes a second and a half to change.
    await wait(turned ? 17 : 4);
  }

  /// Saves `name.png` with the four looks side by side, [reveal] run in each
  /// to scroll to the part to show, and notes what went wrong in [scope] (the
  /// whole app when null) in report.txt.
  Future<void> shoot(String name, {Finder? scope, Future<void> Function()? reveal}) async {
    final images = <ui.Image>[];
    final notes = <String>[];
    for (final l in looks) {
      await _set(l);
      if (reveal != null) await reveal();
      // Text laid out before the app's fonts arrive would measure wrong.
      await tester.runAsync(GoogleFonts.pendingFonts);
      await wait(3);
      notes.addAll([for (final e in _errors) '${l.name}: ${_brief(e)}']);
      _errors.clear();
      notes.addAll([for (final c in _cut(scope)) '${l.name}: $c']);
      if (l == looks.first) notes.addAll(_unnamed());
      images.add(await _grab());
    }
    await _save(name, images);
    File('$shots/report.txt')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('== $name\n${[for (final n in notes) '  $n\n'].join()}', mode: FileMode.append);
    await _set(looks.first);
    if (reveal != null) await reveal();
    await wait(2);
    _errors.clear();
  }

  static String _brief(FlutterErrorDetails d) {
    final first = d.exceptionAsString().split('\n').first.trim();
    final at = {
      for (final m in RegExp(r'lib/[\w/]+\.dart:\d+').allMatches(d.toString())) m.group(0)!,
    }.take(3).join(', ');
    return 'ERROR $first${at.isEmpty ? '' : ' ($at)'}';
  }

  /// Text cut short (ellipsis, clipped, too many lines) or shrunk to fit.
  List<String> _cut(Finder? scope) {
    final screen = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
    Finder within(Type t) => scope == null ? find.byType(t) : find.descendant(of: scope, matching: find.byType(t));
    bool isIcon(String t) => t.runes.every((r) => r >= 0xE000 && r <= 0xF8FF);
    final out = <String>{};
    for (final e in within(RichText).evaluate()) {
      final r = e.renderObject;
      if (r is! RenderParagraph || !r.attached || !r.hasSize || r.debugNeedsLayout) continue;
      final text = r.text.toPlainText().replaceAll('\n', ' ');
      if (text.trim().isEmpty || isIcon(text)) continue;
      final cut = r.didExceedMaxLines ||
          r.textSize.width > r.size.width + 0.5 ||
          r.textSize.height > r.size.height + 0.5;
      if (!cut) continue;
      final at = r.localToGlobal(Offset.zero) & r.size;
      out.add('cut${at.overlaps(screen) ? '' : ' (off screen)'}: "$text"');
    }
    for (final e in within(FittedBox).evaluate()) {
      final r = e.renderObject;
      if (r is! RenderFittedBox || !r.hasSize) continue;
      final c = r.child;
      if (c == null || !c.hasSize || c.size.isEmpty) continue;
      final s = math.min(r.size.width / c.size.width, r.size.height / c.size.height);
      if (s > 0.97) continue;
      final words = <String>[];
      void visit(Element el) {
        final w = el.widget;
        if (w is RichText && !isIcon(w.text.toPlainText())) words.add(w.text.toPlainText());
        el.visitChildren(visit);
      }

      e.visitChildren(visit);
      if (words.isNotEmpty) out.add('shrunk to ${(s * 100).round()}%: "${words.join(' ')}"');
    }
    return out.toList();
  }

  /// Things you can tap that a screen reader has no name for, and how many
  /// headings it finds.
  List<String> _unnamed() {
    final out = <String>[];
    var headings = 0;
    for (final n in tester.semantics.simulatedAccessibilityTraversal()) {
      final d = n.getSemanticsData();
      if (d.flagsCollection.isHeader) headings++;
      if (!d.hasAction(SemanticsAction.tap) && !d.hasAction(SemanticsAction.longPress)) continue;
      if ('${d.label}${d.value}${d.tooltip}'.trim().isNotEmpty) continue;
      var named = false;
      bool look(SemanticsNode c) {
        if (c.getSemanticsData().label.trim().isNotEmpty) named = true;
        if (!named) c.visitChildren(look);
        return !named;
      }

      n.visitChildren(look);
      final r = _rect(n);
      out.add('no name${named ? ' (its parts have one)' : ''}: '
          'tap at ${r.left.round()},${r.top.round()}, ${r.width.round()} x ${r.height.round()}');
    }
    out.add('headings: $headings');
    return out;
  }

  Rect _rect(SemanticsNode n) {
    var r = n.rect;
    for (SemanticsNode? m = n; m != null; m = m.parent) {
      if (m.transform case final t?) r = MatrixUtils.transformRect(t, r);
    }
    final dpr = tester.view.devicePixelRatio;
    return Rect.fromLTRB(r.left / dpr, r.top / dpr, r.right / dpr, r.bottom / dpr);
  }

  Future<ui.Image> _grab() async {
    await loadIconFont(tester);
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.pump(const Duration(milliseconds: 50));
    final boundary = _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() => boundary.toImage()))!;
  }

  Future<void> _save(String name, List<ui.Image> images) async {
    const gap = 16.0;
    final width = images.fold<double>(-gap, (w, i) => w + i.width + gap);
    final height = images.map((i) => i.height).reduce(math.max).toDouble();
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..drawColor(const Color(0xFF777777), BlendMode.src);
      var x = 0.0;
      for (final i in images) {
        canvas.drawImage(i, Offset(x, 0), ui.Paint());
        x += i.width + gap;
      }
      final picture = recorder.endRecording();
      final sheet = await picture.toImage(width.round(), height.round());
      final data = await sheet.toByteData(format: ui.ImageByteFormat.png);
      sheet.dispose();
      picture.dispose();
      return data!.buffer.asUint8List();
    });
    for (final i in images) {
      i.dispose();
    }
    File('$shots/$name.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes!);
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final report = File('$shots/report.txt');
    if (!skip && report.existsSync()) report.deleteSync();
  });

  const long = Timeout(Duration(minutes: 9));

  testWidgets('the hub', skip: skip, timeout: long, (tester) async {
    final cam = await Camera.open(tester);
    try {
      await cam.show(const MastersScreen());
      final list = listIn(find.byType(MastersScreen));
      await cam.shoot('hub-1-top', reveal: cam.top(list));
      await cam.shoot('hub-2-day', reveal: cam.reveal(list, find.text('Activity types')));
      await cam.shoot('hub-3-end', reveal: cam.end(list));
    } finally {
      await cam.close();
    }
  });

  testWidgets('Foods', skip: skip, timeout: long, (tester) async {
    final cam = await Camera.open(tester, meals: false);
    try {
      await cam.show(const FoodsScreen());
      final list = listIn(find.byType(FoodsScreen));
      await cam.shoot('foods-1-list', reveal: cam.top(list));
      await cam.shoot('foods-2-hidden', reveal: cam.end(list));
      await cam.search(list, 'Search foods', 'paneer');
      await cam.shoot('foods-3-search', reveal: cam.top(list));
      final mine = find.descendant(of: find.byType(FoodRow), matching: find.text(food60));
      await cam.longPress(mine);
      await cam.shoot('foods-4-quick-changes', scope: widgetNamed('_FoodActions'));
      final editor = find.byType(FoodEditor);
      await cam.tap(find.descendant(of: widgetNamed('_FoodActions'), matching: find.text('Duplicate')));
      await cam.shoot('foods-4b-duplicate', scope: editor, reveal: cam.top(listIn(editor)));
      await cam.dismiss(editor);
      await cam.tap(mine);
      await cam.shoot('foods-5-editor', scope: editor, reveal: cam.top(listIn(editor)));
      await cam.shoot('foods-6-editor-end', scope: editor, reveal: cam.end(listIn(editor)));
      await cam.dismiss(editor);
      await cam.tap(find.descendant(of: find.byType(FoodRow), matching: find.text('paneer')));
      await cam.shoot('foods-7-built-in-editor', scope: editor, reveal: cam.top(listIn(editor)));
      await cam.shoot('foods-8-built-in-editor-end', scope: editor, reveal: cam.end(listIn(editor)));
      await cam.dismiss(editor);
      await cam.search(list, 'Search foods', nothing60);
      await cam.shoot('foods-9-search-nothing', reveal: cam.top(list));
    } finally {
      await cam.close();
    }
  });

  testWidgets('My meals and the meal sheet', skip: skip, timeout: long, (tester) async {
    final cam = await Camera.open(tester, meals: false);
    try {
      await cam.show(const MyMealsScreen());
      await cam.shoot('meals-1-empty');
      await tester.runAsync(() => addMeals(cam.rig));
      await cam.wait();
      final list = listIn(find.byType(MyMealsScreen));
      await cam.shoot('meals-2-list', reveal: cam.top(list));
      await cam.longPress(find.text(meal60));
      await cam.shoot('meals-3-quick-changes', scope: widgetNamed('_MealActions'));
      await cam.dismiss(widgetNamed('_MealActions'));
      await cam.tap(find.text(meal60));
      final editor = find.byType(MealEditor);
      await cam.shoot('meals-4-editor', scope: editor, reveal: cam.top(listIn(editor)));
      await cam.shoot('meals-5-editor-end', scope: editor, reveal: cam.end(listIn(editor)));
      await cam.tap(find.widgetWithText(TallPill, 'Add food'));
      await cam.shoot('meals-6-food-picker', scope: widgetNamed('_FoodPicker'));
      await cam.dismiss(widgetNamed('_FoodPicker'));
      await cam.dismiss(editor);

      // The meal sheet: an estimate to save as one of your meals, and From
      // my meals.
      await cam.show(launcher({'log a meal': (context) => showMealEntrySheet(context)}));
      await cam.tap(find.text('log a meal'));
      await tester.enterText(
        find.widgetWithText(TextField, 'What did you eat?'),
        '2 eggs, 1 bowl dal and some kimchee',
      );
      await cam.wait();
      final sheet = widgetNamed('_MealEntrySheet');
      await cam.shoot('meals-7-meal-sheet', scope: sheet, reveal: cam.top(listIn(sheet)));
      await cam.tap(find.text('From my meals'));
      await cam.shoot('meals-8-from-my-meals', scope: widgetNamed('_MyMealPicker'));
      await cam.dismiss(widgetNamed('_MyMealPicker'));
      await cam.dismiss(sheet);

      // Fuel: the My meals card and its Manage.
      await cam.show(onSky(ListView(
        padding: const EdgeInsets.fromLTRB(20, 60, 20, 120),
        children: const [MealsView()],
      )));
      final fuel = listIn(find.byType(AmbientBackground));
      await cam.shoot('meals-9-fuel', reveal: cam.reveal(fuel, find.text('My meals')));
    } finally {
      await cam.close();
    }
  });

  testWidgets('Exercises and Workout plans', skip: skip, timeout: long, (tester) async {
    final cam = await Camera.open(tester, meals: false);
    try {
      await cam.show(const ExercisesScreen());
      final list = listIn(find.byType(ExercisesScreen));
      await cam.shoot('exercises-01-list', reveal: cam.top(list));
      await cam.shoot('exercises-02-hidden', reveal: cam.end(list));
      await cam.search(list, 'Search exercises', 'landmine');
      await cam.shoot('exercises-03-search', reveal: cam.top(list));
      final mine = find.descendant(of: find.byType(ExerciseRow), matching: find.text(exercise60));
      await cam.longPress(mine);
      await cam.shoot('exercises-04-quick-changes', scope: widgetNamed('_ExerciseActions'));
      await cam.dismiss(widgetNamed('_ExerciseActions'));
      await cam.tap(mine);
      final editor = find.byType(ExerciseEditor);
      await cam.shoot('exercises-05-editor', scope: editor, reveal: cam.top(listIn(editor)));
      await cam.shoot(
        'exercises-06-editor-muscles',
        scope: editor,
        reveal: cam.reveal(listIn(editor), find.text('Front shoulders: main')),
      );
      await cam.shoot(
        'exercises-07-editor-targets',
        scope: editor,
        reveal: cam.reveal(listIn(editor), find.byType(ValueStepper)),
      );
      await cam.shoot('exercises-08-editor-end', scope: editor, reveal: cam.end(listIn(editor)));
      await cam.reveal(listIn(editor), find.text('Overhead press'))();
      await cam.tap(find.descendant(of: editor, matching: find.text('Overhead press')));
      await cam.shoot('exercises-09-moves-like', scope: widgetNamed('_MovesLikePicker'));
      await cam.dismiss(widgetNamed('_MovesLikePicker'));

      // Renaming one your workout uses asks first.
      await cam.top(listIn(editor))();
      await tester.enterText(find.descendant(of: editor, matching: find.byType(TextField)).first, rename60);
      await cam.wait(2);
      await cam.tap(find.descendant(of: editor, matching: find.text('Save')));
      await waitFor(tester, () => find.byType(AlertDialog).evaluate().isNotEmpty);
      await cam.wait();
      await cam.shoot('exercises-10-rename', scope: find.byType(AlertDialog));
      await cam.tap(find.text('Cancel'));
      await cam.dismiss(editor);

      await cam.search(list, 'Search exercises', 'bench press');
      await cam.tap(find.descendant(of: find.byType(ExerciseRow), matching: find.text('Bench press')));
      await cam.shoot('exercises-11-built-in-editor', scope: editor, reveal: cam.top(listIn(editor)));
      await cam.shoot('exercises-12-built-in-editor-end', scope: editor, reveal: cam.end(listIn(editor)));
      await cam.dismiss(editor);
      await cam.search(list, 'Search exercises', nothing60);
      await cam.shoot('exercises-13-search-nothing', reveal: cam.top(list));

      await cam.show(const WorkoutPlansScreen());
      final plans = listIn(find.byType(WorkoutPlansScreen));
      await cam.shoot('plans-1-list', reveal: cam.top(plans));
      await cam.longPress(find.text(plan40));
      await cam.shoot('plans-2-quick-changes');
      await cam.dismiss(find.text('Duplicate'));
      await cam.tap(find.text(plan40));
      final workout = find.byType(WorkoutEditorScreen);
      await cam.shoot('plans-3-editor', scope: workout, reveal: cam.top(listIn(workout)));
      await cam.shoot('plans-4-editor-end', scope: workout, reveal: cam.end(listIn(workout)));
      await cam.dismiss(workout);

      await cam.show(onSky(const TrainScreen()));
      final train = listIn(find.byType(TrainScreen));
      await cam.shoot('plans-5-train-tab', reveal: cam.reveal(train, find.text('My workouts')));
    } finally {
      await cam.close();
    }
  });

  testWidgets('Activity types and where you pick them', skip: skip, timeout: long, (tester) async {
    final cam = await Camera.open(tester, meals: false);
    try {
      await cam.show(const ActivityTypesScreen());
      final list = listIn(find.byType(ActivityTypesScreen));
      await cam.shoot('types-01-list', reveal: cam.top(list));
      await cam.shoot('types-02-hidden', reveal: cam.end(list));
      await cam.search(list, 'Search activity types', 'lake');
      await cam.shoot('types-03-search', reveal: cam.top(list));
      final mine = find.descendant(of: find.byType(ActivityTypeTile), matching: find.text(type60));
      await cam.longPress(mine);
      await cam.shoot('types-04-quick-changes', scope: widgetNamed('_TypeActions'));
      await cam.dismiss(widgetNamed('_TypeActions'));
      await cam.tap(mine);
      final editor = find.byType(ActivityTypeEditor);
      await cam.shoot('types-05-editor', scope: editor, reveal: cam.top(listIn(editor)));
      await cam.shoot(
        'types-06-editor-middle',
        scope: editor,
        reveal: cam.reveal(listIn(editor), find.byType(ValueStepper)),
      );
      await cam.shoot('types-07-editor-end', scope: editor, reveal: cam.end(listIn(editor)));
      await cam.dismiss(editor);
      await cam.search(list, 'Search activity types', nothing60);
      await cam.shoot('types-07b-search-nothing', reveal: cam.top(list));

      await cam.show(launcher({
        'new activity': (context) => showActivityEditor(context),
        'reminder': (context) => showReminderSheet(context),
      }));
      await cam.tap(find.text('new activity'));
      final activity = find.byType(ActivityEditor);
      await cam.shoot('types-08-activity-editor', scope: activity, reveal: cam.top(listIn(activity)));
      await cam.tap(find.descendant(of: activity, matching: find.textContaining('Evening walk with')));
      await cam.shoot('types-09-activity-editor-picked', scope: activity, reveal: cam.top(listIn(activity)));
      await cam.dismiss(activity);
      await cam.tap(find.text('reminder'));
      await cam.shoot('types-10-reminder', scope: find.byType(ReminderSheet));
      await cam.dismiss(find.byType(ReminderSheet));
    } finally {
      await cam.close();
    }
  });

  testWidgets('Routines and the Plan tab', skip: skip, timeout: long, (tester) async {
    final cam = await Camera.open(tester, meals: false);
    try {
      await cam.show(const RoutinesScreen());
      final list = listIn(find.byType(RoutinesScreen));
      await cam.shoot('routines-01-list', reveal: cam.top(list));
      await cam.shoot('routines-02-yours', reveal: cam.reveal(list, find.text(routine60)));
      await cam.longPress(find.text(routine60));
      await cam.shoot('routines-03-quick-changes', scope: widgetNamed('_RoutineActions'));
      await cam.dismiss(widgetNamed('_RoutineActions'));
      await cam.top(list)();
      await cam.tap(find.byTooltip('Add a routine'));
      await cam.shoot('routines-04-new');
      await cam.tap(find.text('From a day of your plan'));
      await cam.shoot('routines-05-pick-a-day');
      await cam.dismiss(find.text('Save a day as a routine'));

      await cam.reveal(list, find.text(routine60))();
      await cam.tap(find.widgetWithText(TallPill, 'Apply').last);
      final apply = find.byType(RoutineApplySheet);
      await cam.shoot('routines-06-apply', scope: apply, reveal: cam.top(listIn(apply)));
      await cam.shoot(
        'routines-07-apply-overlaps',
        scope: apply,
        reveal: cam.reveal(listIn(apply), find.textContaining('overlap your plan')),
      );
      await cam.shoot('routines-08-apply-end', scope: apply, reveal: cam.end(listIn(apply)));
      await cam.top(listIn(apply))();
      await cam.tap(find.text('One date'));
      await cam.shoot('routines-09-apply-one-date', scope: apply, reveal: cam.top(listIn(apply)));
      await cam.dismiss(apply);

      await cam.reveal(list, find.text(routine60))();
      await cam.tap(find.text(routine60));
      final editor = find.byType(RoutineEditorScreen);
      await cam.shoot('routines-10-editor', scope: editor, reveal: cam.top(listIn(editor)));
      await cam.shoot('routines-11-editor-end', scope: editor, reveal: cam.end(listIn(editor)));
      await cam.reveal(listIn(editor), find.text(item60))();
      await cam.tap(find.text(item60));
      final item = find.byType(RoutineItemSheet);
      await cam.shoot('routines-12-item', scope: item, reveal: cam.top(listIn(item)));
      await cam.shoot('routines-13-item-end', scope: item, reveal: cam.end(listIn(item)));
      await cam.dismiss(item);
      await cam.dismiss(editor);

      await cam.show(onSky(const PlanScreen()));
      await cam.shoot('routines-14-plan-tab', reveal: cam.top(listIn(find.byType(PlanScreen))));
    } finally {
      await cam.close();
    }
  });

  testWidgets('Water sizes and the Log water sheet', skip: skip, timeout: long, (tester) async {
    final cam = await Camera.open(tester, meals: false);
    try {
      await cam.show(const WaterSizesScreen());
      final list = listIn(find.byType(WaterSizesScreen));
      await cam.shoot('water-1-list', reveal: cam.top(list));
      await cam.shoot('water-2-end', reveal: cam.end(list));
      final mine = find.descendant(of: widgetNamed('_SizeRow'), matching: find.text(size40));
      await cam.longPress(mine);
      await cam.shoot('water-3-quick-changes', scope: widgetNamed('_SizeActions'));
      await cam.dismiss(widgetNamed('_SizeActions'));
      await cam.tap(mine);
      final editor = find.byType(WaterSizeEditor);
      await cam.shoot('water-4-editor', scope: editor, reveal: cam.top(listIn(editor)));
      await cam.shoot('water-5-editor-end', scope: editor, reveal: cam.end(listIn(editor)));
      await cam.dismiss(editor);

      await cam.show(launcher({'log water': (context) => showWaterEntrySheet(context)}));
      await cam.tap(find.text('log water'));
      await cam.shoot('water-6-log-water', scope: widgetNamed('_WaterEntrySheet'));
    } finally {
      await cam.close();
    }
  });

  // Last, as what it finds can leave the app's widgets broken.
  testWidgets('typing a number into a stepper', skip: skip, timeout: long, (tester) async {
    final cam = await Camera.open(tester, meals: false);
    try {
      await cam.show(launcher({
        'item': (context) => showRoutineItemSheet(
              context,
              item: const RoutineItemDraft(title: item60, category: KCategory.focus, startMin: 19 * 60, minutes: 90),
            ),
      }));
      await cam.tap(find.text('item'));
      final item = find.byType(RoutineItemSheet);
      // Where the stepper shows "1h 30m", one backspace takes the m off and
      // the field keeps the digits alone.
      final takes = find.descendant(of: find.byType(ValueStepper), matching: find.text('1h 30m', findRichText: true));
      await cam.reveal(listIn(item), takes)();
      await cam.tap(takes);
      final typing = find.byType(AlertDialog);
      await cam.shoot('stepper-1-typing', scope: typing);
      await tester.enterText(find.descendant(of: typing, matching: find.byType(TextField)), '1h 30');
      await cam.wait(2);
      await cam.shoot('stepper-2-backspace', scope: typing);
      // The dialog stays open: Set or Cancel throws away its text field's
      // controller while the dialog is still closing, which breaks the
      // widgets around it in a debug build.
    } finally {
      await cam.close();
    }
  });
}
