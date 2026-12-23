/// Pictures of the emoji gallery and of rows dressed with the pictures (a
/// meal list, a timeline, prep tracks, workouts) in the day and night looks,
/// to judge them by eye at 24, 32 and 48 px; nothing is compared. Run with
/// OJAS_SHOTS set to the folder for the pictures (or to 1 for one in the
/// temp folder).
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/art/emoji_art.dart';
import 'package:ojastrack/core/art/pictures.dart';
import 'package:ojastrack/core/format.dart';
import 'package:ojastrack/core/theme/colors.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/theme/tokens.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/core/widgets/ambient_background.dart';
import 'package:ojastrack/core/widgets/bits.dart';
import 'package:ojastrack/core/widgets/glass_card.dart';
import 'package:ojastrack/core/widgets/motion.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/dev/emoji_gallery_screen.dart';
import 'package:ojastrack/features/meals/meal_sheets.dart' show slotIcon;
import 'package:ojastrack/features/prep/prep_widgets.dart' show ProgressRing;
import 'package:ojastrack/features/today/data/today_models.dart';
import 'package:ojastrack/state/app_state.dart';

import 'support/capture.dart';

final _skip = !Platform.environment.containsKey('OJAS_SHOTS');
final _dir = () {
  final folder = Platform.environment['OJAS_SHOTS'] ?? '';
  return folder.length > 1 ? folder : '${Directory.systemTemp.path}/ojas_shots/emoji';
}();

Future<void> _shot(WidgetTester tester, String name, {double pixelRatio = 2}) =>
    savePng(tester, '$_dir/$name.png', pixelRatio: pixelRatio);

/// The background drifts for ever, so pump past transitions instead of settling.
Future<void> _settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Decodes every picture on screen, which only happens in real time, then
/// lets them fade in.
Future<void> _loadImages(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await _settle(tester, 4);
}

/// The app's state and clock over an in-memory database, at [minute] today.
class _Rig {
  _Rig._(this.app, this.clock);

  final AppState app;
  final OjasClock clock;

  static Future<_Rig> open(WidgetTester tester, int minute) async {
    late _Rig rig;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await tester.runAsync(() async {
      final app = AppState(OjasDatabase(NativeDatabase.memory()));
      final clock = OjasClock()..previewAt(minute);
      final loaded = Completer<void>();
      void check() {
        if (app.loaded && !loaded.isCompleted) loaded.complete();
      }

      app.addListener(check);
      check();
      await loaded.future.timeout(const Duration(seconds: 5));
      app.removeListener(check);
      rig = _Rig._(app, clock);
    });
    return rig;
  }

  /// [home] in the app's scopes and theme; a new [name] starts a new app.
  Widget wrap(String name, Widget home, {double textScale = 1}) => capturable(ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: MaterialApp(
            key: ValueKey(name),
            debugShowCheckedModeBanner: false,
            theme: ojasTheme(ThemePack.livingSky, clock.phase.value),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: home,
          ),
        ),
      ));

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      clock.dispose();
      app.dispose();
    });
  }
}

/// A page on the app's background with one card on it.
class _Page extends StatelessWidget {
  const _Page(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, pad.top + 24, 20, 32),
          children: [
            for (final (i, w) in children.indexed)
              Padding(padding: const EdgeInsets.only(bottom: 16), child: StaggeredEntrance(index: i, child: w)),
          ],
        ),
      ),
    );
  }
}

/// Today's meals as Fuel lists them, each meal with its picture in the
/// gutter under its slot's icon.
class _MealsMock extends StatelessWidget {
  const _MealsMock(this.size);

  final double size;

  static const _slots = [
    ('Breakfast', '8:10 am', [('Masala dosa', 7), ('Masala chai', 2)]),
    ('Lunch', '1:20 pm', [('2 rotis with dal and paneer', 24), ('Curd rice', 6)]),
    ('Snack', '4:45 pm', [('Protein shake', 24), ('Banana', 1)]),
    ('Dinner', '8:30 pm', [('Chicken biryani', 28), ('Greek yogurt with berries', 9)]),
  ];

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text("Today's meals", style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const Spacer(),
              Text('101 g protein', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
            ],
          ),
          for (final (slot, time, meals) in _slots) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                IconBubble(icon: slotIcon(slot), color: KColors.protein, size: 30),
                const SizedBox(width: 10),
                Text(slot, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(width: 8),
                Text(time, style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                const Spacer(),
                Text('${meals.fold(0, (s, m) => s + m.$2)} g',
                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: KColors.protein)),
              ],
            ),
            for (final (description, protein) in meals)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 2, 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 30,
                      child: Center(
                        child: EmojiArt(foodPicture(description), size: size, fallback: slotIcon(slot)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(description, style: context.text.bodyMedium)),
                    const SizedBox(width: 8),
                    Text('$protein g', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Icon(Icons.chevron_right_rounded, color: k.inkMuted, size: 20),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// The day's timeline as Today shows it, each activity's icon bubble
/// replaced by its picture on the same tile.
class _TimelineMock extends StatelessWidget {
  const _TimelineMock();

  static const _items = [
    (7 * 60, 'Wake up & hydrate', KCategory.routine, 'done', '15 min · 500 ml water'),
    (7 * 60 + 20, 'Mobility & stretch', KCategory.routine, 'done', '15 min · Routine'),
    (8 * 60, 'Breakfast', KCategory.meal, 'done', '20 min · 25 g protein'),
    (9 * 60 + 30, 'Deep work', KCategory.focus, 'now', '2 h · Phone on Do Not Disturb'),
    (13 * 60, 'Lunch', KCategory.meal, 'upcoming', '30 min · 30 g protein'),
    (16 * 60 + 30, 'Snack', KCategory.meal, 'upcoming', '15 min · Meal'),
    (18 * 60, 'Strength training', KCategory.workout, 'upcoming', '1 h · Workout'),
    (19 * 60 + 15, 'Call mom', KCategory.routine, 'upcoming', '15 min · Routine'),
    (20 * 60 + 15, 'Read 20 pages', KCategory.focus, 'upcoming', '30 min · Focus'),
    (22 * 60 + 30, 'Lights out', KCategory.routine, 'upcoming', '15 min · Routine'),
  ];

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(12, 18, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 12),
            child: Row(
              children: [
                Text("Today's rhythm", style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text('3 / 10 done', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          for (final (start, title, category, status, meta) in _items)
            Row(
              children: [
                SizedBox(
                  width: 58,
                  child: Text(fmtMinutes(start),
                      textAlign: TextAlign.right,
                      style: context.text.labelSmall?.copyWith(
                        color: status == 'now' ? k.ink : k.inkMuted,
                        fontWeight: status == 'now' ? FontWeight.w800 : FontWeight.w500,
                      )),
                ),
                SizedBox(
                  width: 32,
                  child: Center(
                    child: switch (status) {
                      'done' => Container(
                          width: 20,
                          height: 20,
                          decoration: const BoxDecoration(color: KColors.success, shape: BoxShape.circle),
                          child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                        ),
                      'now' => PulsingDot(color: category.color, size: 10),
                      _ => Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: k.inkMuted.withValues(alpha: 0.6), width: 2),
                          ),
                        ),
                    },
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: status == 'now' ? category.color.withValues(alpha: 0.14) : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          EmojiArt(activityPicture(title, category), size: 38, backdrop: category.color),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.titleSmall!.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: status == 'done' ? k.inkMuted : k.ink,
                                      decoration: status == 'done' ? TextDecoration.lineThrough : null,
                                      decorationColor: k.inkMuted,
                                    )),
                                const SizedBox(height: 2),
                                Text(meta,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Prep's tracks: the starter card's 48 px tile, and the track list with a
/// picture inside each progress ring.
class _TracksMock extends StatelessWidget {
  const _TracksMock();

  static const _tracks = [
    ('Go backend', 0.42, 'Module 4 · done ~Mar 18', '51/120'),
    ('DSA in Go', 0.25, 'Module 2 · done ~Apr 2', '12/48'),
    ('SQL & PostgreSQL', 0.1, 'Module 1 · done ~Apr 20', '3/30'),
    ('System design', 0.0, 'Up next · 24 items', '0/24'),
    ('Docker & Kubernetes', 0.0, 'Up next · 18 items', '0/18'),
    ('Behavioral & resume', 0.6, 'Module 3 · done ~Jan 9', '9/15'),
    ('Computer networking', 0.0, 'Up next · 20 items', '0/20'),
  ];

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final label = context.text.labelMedium
        ?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.4);
    return Column(
      children: [
        GlassCard(
          tint: KColors.study,
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              EmojiArt(trackPicture('Go backend'), size: 48, backdrop: KColors.study),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('START HERE', style: label),
                    Text('Go backend', style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('YOUR TRACKS', style: label),
              for (final (name, frac, detail, count) in _tracks)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      ProgressRing(
                        fraction: frac,
                        size: 46,
                        stroke: 5,
                        child: EmojiArt(trackPicture(name), size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            Text(detail, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                          ],
                        ),
                      ),
                      Text(count, style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                      Icon(Icons.chevron_right_rounded, color: k.inkMuted),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Train's workouts, each with its picture on the workout tile.
class _WorkoutsMock extends StatelessWidget {
  const _WorkoutsMock();

  static const _plans = [
    ('Push day', 'Mon, Thu · 6:00 pm · 6 exercises', 'Last done 2 days ago'),
    ('Pull day', 'Tue, Fri · 6:00 pm · 6 exercises', 'Last done yesterday'),
    ('Leg day', 'Wed, Sat · 6:00 pm · 5 exercises', 'Last done 4 days ago'),
    ('Morning run', 'Sun · 6:30 am · 1 exercise', 'Last done 6 days ago'),
    ('Yoga flow', 'Every day · 7:00 am · 4 exercises', 'Not done yet'),
    ('Cricket nets', 'Sat · 7:00 am · 1 exercise', 'Not done yet'),
  ];

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your workouts', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final (name, schedule, last) in _plans)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  EmojiArt(workoutPicture(name, kind: WorkoutKind.strength), size: 40, backdrop: KColors.workout),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                        Text(schedule,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                        Text(last, style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.play_circle_fill_rounded, color: KColors.workout, size: 34),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The same pictures at 24, 32 and 48 px, plain and on tiles, to judge how
/// sharp they are.
class _SizesMock extends StatelessWidget {
  const _SizesMock();

  static const _pictures = [
    ('flatbread', KColors.protein),
    ('curry', KColors.protein),
    ('plate', KColors.protein),
    ('milk', KColors.protein),
    ('walking', KColors.workout),
    ('lifting', KColors.workout),
    ('hamster', KColors.study),
    ('file_cabinet', KColors.study),
    ('people', KColors.focus),
    ('sleeping', KColors.routine),
    ('sparkles', KColors.routine),
    ('droplet', KColors.water),
  ];

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    Widget cell(Widget child) => SizedBox(width: 50, height: 52, child: Center(child: child));
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 6),
              for (final s in const [24, 32, 48, 24, 32, 48])
                SizedBox(
                  width: 50,
                  child: Text('$s',
                      textAlign: TextAlign.center,
                      style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
                ),
            ],
          ),
          for (final (picture, color) in _pictures)
            Row(
              children: [
                const SizedBox(width: 6),
                for (final s in const [24.0, 32.0, 48.0]) cell(EmojiArt(picture, size: s)),
                for (final s in const [24.0, 32.0, 48.0]) cell(EmojiArt(picture, size: s, backdrop: color)),
              ],
            ),
        ],
      ),
    );
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final (look, minute) in [('day', 12 * 60), ('night', 22 * 60)]) {
    testWidgets('the gallery, $look', skip: _skip, (tester) async {
      usePhoneSize(tester);
      final rig = await _Rig.open(tester, minute);
      await tester.pumpWidget(rig.wrap('gallery', const EmojiGalleryScreen()));
      await _settle(tester, 10);
      await _loadImages(tester);
      await _shot(tester, 'gallery_top_$look');

      final list = find.byType(Scrollable).first;
      await tester.drag(list, const Offset(0, -1500));
      await _settle(tester, 8);
      await _loadImages(tester);
      await _shot(tester, 'gallery_day_shelf_$look');

      await tester.drag(list, const Offset(0, -1400));
      await _settle(tester, 8);
      await _loadImages(tester);
      await _shot(tester, 'gallery_move_$look');

      await tester.scrollUntilVisible(find.text('hamster'), 400, scrollable: list);
      await tester.drag(list, const Offset(0, -500));
      await _settle(tester, 8);
      await _loadImages(tester);
      await _shot(tester, 'gallery_learn_$look');

      await tester.tap(find.text('hamster'));
      await _settle(tester, 8);
      await _loadImages(tester);
      await _shot(tester, 'gallery_sheet_$look');
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await _settle(tester, 6);

      await tester.drag(list, const Offset(0, 6000));
      await _settle(tester, 6);
      await tester.tap(find.text('48 px'));
      await tester.tap(find.text('On tiles'));
      await _settle(tester, 4);
      await _loadImages(tester);
      await _shot(tester, 'gallery_tiles48_$look');

      await tester.tap(find.text('24 px'));
      await tester.tap(find.text('Plain'));
      await _settle(tester, 4);
      await _loadImages(tester);
      await _shot(tester, 'gallery_plain24_$look');
      await rig.close(tester);
    });

    testWidgets('rows with pictures, $look', skip: _skip, (tester) async {
      usePhoneSize(tester);
      final rig = await _Rig.open(tester, minute);
      for (final (name, children) in [
        ('meals24', [const _MealsMock(24)]),
        ('meals32', [const _MealsMock(32)]),
        ('timeline', [const _TimelineMock()]),
        ('tracks', [const _TracksMock()]),
        ('workouts', [const _WorkoutsMock()]),
      ]) {
        await tester.pumpWidget(rig.wrap(name, _Page(children)));
        await _settle(tester, 10);
        await _loadImages(tester);
        await _shot(tester, '${name}_$look');
      }
      await rig.close(tester);
    });

    testWidgets('sizes at 3x, $look', skip: _skip, (tester) async {
      usePhoneSize(tester, pixelRatio: 3);
      final rig = await _Rig.open(tester, minute);
      await tester.pumpWidget(rig.wrap('sizes', const _Page([_SizesMock()])));
      await _settle(tester, 10);
      await _loadImages(tester);
      await _shot(tester, 'sizes_$look', pixelRatio: 3);
      await rig.close(tester);
    });
  }

  testWidgets('the gallery with large text', skip: _skip, (tester) async {
    usePhoneSize(tester);
    final rig = await _Rig.open(tester, 12 * 60);
    await tester.pumpWidget(rig.wrap('big', const EmojiGalleryScreen(), textScale: 1.4));
    await _settle(tester, 10);
    await _loadImages(tester);
    await _shot(tester, 'gallery_bigtext_day');
    await tester.tap(find.text('apple'));
    await _settle(tester, 8);
    await _loadImages(tester);
    await _shot(tester, 'gallery_bigtext_sheet_day');
    await rig.close(tester);
  });
}
