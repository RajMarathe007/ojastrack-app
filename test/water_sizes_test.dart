/// Water sizes: the built-in ones and yours; one-tap water on the home-screen
/// widget, the alert's water button ("+250 ml") and a spoken "drank water";
/// voice with your words; the Log water sheet, Quick add and the water day
/// list.
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/bits.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/masters_repository.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/domain/alerts.dart';
import 'package:ojastrack/domain/hydration.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/voice_intents.dart';
import 'package:ojastrack/domain/water_sizes.dart';
import 'package:ojastrack/features/alerts/alert_engine.dart';
import 'package:ojastrack/features/alerts/alert_service.dart';
import 'package:ojastrack/features/masters/masters_controller.dart';
import 'package:ojastrack/features/masters/water_size_editor.dart' show waterIconOf, waterSizeIcon;
import 'package:ojastrack/features/masters/water_size_writes.dart';
import 'package:ojastrack/features/masters/water_sizes_screen.dart';
import 'package:ojastrack/features/shell/quick_add.dart';
import 'package:ojastrack/features/voice/voice_actions.dart';
import 'package:ojastrack/features/water/hydration_view.dart';
import 'package:ojastrack/features/water/water_sheets.dart';
import 'package:ojastrack/features/widget/home_widget_service.dart';
import 'package:ojastrack/features/widget/widget_snapshot.dart';

import 'alerts_test.dart' show settings;
import 'schedule_test.dart' show activity;
import 'support/interviews_rig.dart' show settle, until, waitFor;
import 'support/masters_rig.dart';

final _made = DateTime(2026, 12, 1);

/// A size of yours, or with an [id] from [builtinId] your change to a
/// built-in one.
WaterPresetRow sizeRow(
  String name,
  int ml, {
  String? id,
  String? icon,
  required int position,
  bool hidden = false,
  bool oneTap = false,
  String? words,
  DateTime? updated,
  DateTime? deleted,
}) =>
    WaterPresetRow(
      id: id ?? 'mine-${normalizeName(name)}',
      createdAt: _made,
      updatedAt: updated ?? _made,
      deletedAt: deleted,
      name: name,
      ml: ml,
      icon: icon,
      position: position,
      hidden: hidden,
      oneTap: oneTap,
      words: words,
    );

/// Adds a size of yours called [name] and waits for it; returns its id.
Future<String> addSize(MastersRig rig, String name, int ml, {String words = ''}) async {
  final id = await rig.masters.saveWaterSize(null, WaterSizeForm(name: name, ml: ml, words: words));
  await until(rig.masters, () => rig.masters.waterSizes.byId(id) != null);
  return id;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('the book', () {
    test('the built-in sizes, with the glass for one tap', () {
      final book = WaterSizeBook.builtIn;
      expect([for (final e in book.entries) e.label], [
        'Small glass · 150 ml',
        'Glass · 250 ml',
        'Mug · 300 ml',
        'Small bottle · 500 ml',
        'Sports bottle · 750 ml',
        'Bottle · 1,000 ml',
      ]);
      expect((book.oneTap.name, book.oneTapMl), ('Glass', oneTapDefaultMl));
      // Voice knows them by their names.
      expect(book.spoken, [for (final b in builtinWaterSizes) (b.name, b.ml)]);
      expect(book.quickAmounts([150, 250, 330, 600]), [150, 250, 330, 600]);
      expect(book.labelFor(500), 'Small bottle');
      expect(book.labelFor(1000), 'Bottle');
      expect(book.labelFor(330), containerName(330));
    });

    test('your sizes: first in Quick add, known to voice, named in the day list', () {
      final book = WaterSizeBook.of([
        sizeRow('Glass', 300, id: builtinId('Glass'), position: 1),
        sizeRow('Steel bottle', 750, position: 6, words: 'flask, thermos', oneTap: true, updated: DateTime(2026, 12, 2)),
        sizeRow('Mug', 300, id: builtinId('Mug'), position: 2, oneTap: true, updated: DateTime(2026, 12, 3)),
        sizeRow('Tumbler', 400, position: 7, hidden: true),
        sizeRow('Old jug', 900, position: 8, deleted: DateTime(2026, 12, 4)),
      ]);
      // Two flags (as two phones can leave them): the newest wins.
      expect((book.oneTap.name, book.oneTapMl), ('Mug', 300));
      // The Mug row only makes it one tap: not a change, nor a size of your own making.
      expect((book.byId(builtinId('Mug'))!.isChanged, book.byId(builtinId('Mug'))!.isYourSize), (false, false));
      expect((book.yoursCount, book.changedCount), (2, 1));
      expect(book.visible.map((e) => e.name), isNot(contains('Tumbler')));

      expect(book.quickAmounts([150, 250, 330, 600]), [300, 750, 150, 250]);
      // Yours and your words first, hidden ones too; then the built-in names left alone.
      expect(book.spoken, [
        ('Glass', 300),
        ('Steel bottle', 750),
        ('flask', 750),
        ('thermos', 750),
        ('Tumbler', 400),
        ('Small glass', 150),
        ('Mug', 300),
        ('Small bottle', 500),
        ('Sports bottle', 750),
        ('Bottle', 1000),
      ]);
      expect(book.labelFor(750), 'Steel bottle');
      expect(book.labelFor(400), 'Tumbler');
      expect(book.labelFor(900), containerName(900));

      // With no flag, one tap is the glass as you set it.
      expect(WaterSizeBook.of([sizeRow('Glass', 300, id: builtinId('Glass'), position: 1)]).oneTapMl, 300);
    });

    test('a built-in size opened and saved unchanged is still the built-in one', () {
      for (final e in WaterSizeBook.builtIn.entries) {
        final b = e.builtin!;
        // What a save keeps, read back as the Water sizes list reads it.
        WaterSizeEntry saved(WaterSizeForm f, {int? position, bool oneTap = false}) {
          final c = f.toCompanion(position: position ?? e.position, oneTap: oneTap);
          return WaterSizeBook.of([
            sizeRow(
              c.name.value,
              c.ml.value,
              id: builtinId(b.name),
              icon: c.icon.value,
              position: c.position.value,
              hidden: c.hidden.value,
              oneTap: c.oneTap.value,
              words: c.words.value,
            ),
          ]).byId(builtinId(b.name))!;
        }

        expect(WaterSizeForm.of(e).sameAs(b), isTrue, reason: b.name);
        expect(WaterSizeForm.ofBuiltin(b).sameAs(b), isTrue, reason: b.name);
        expect(e.isChanged, isFalse, reason: b.name);
        // Hidden, moved or the one-tap size only: a row is kept, but the
        // size isn't changed.
        final hidden = WaterSizeForm.of(e)..hidden = true;
        expect(hidden.sameAs(b), isFalse, reason: b.name);
        expect((saved(hidden).isChanged, saved(hidden).hidden), (false, true), reason: b.name);
        expect(saved(WaterSizeForm.of(e), position: 9).isChanged, isFalse, reason: b.name);
        expect(saved(WaterSizeForm.of(e), oneTap: true).isChanged, isFalse, reason: b.name);
        // Any one value changed is a change, both before a save and after it.
        for (final (what, change) in <(String, void Function(WaterSizeForm))>[
          ('name', (f) => f.name = '${b.name} two'),
          ('amount', (f) => f.ml = b.ml + 50),
          for (final key in WaterIcon.all) ('the $key picture', (f) => f.icon = key),
          ('words', (f) => f.words = 'flask'),
        ]) {
          final f = WaterSizeForm.of(e);
          change(f);
          expect(f.sameAs(b), isFalse, reason: '${b.name}: $what');
          expect(saved(f).isChanged, isTrue, reason: '${b.name}: $what');
        }
      }
    });

    test('a drink shows the picture of the size it is called by, else the one its amount suggests', () {
      // By the amount alone: a glass below 300 ml, a mug up to 400, then a
      // bottle, as the day list names them.
      for (final (ml, icon, name) in [
        (150, Icons.local_drink_rounded, 'Small glass'),
        (299, Icons.local_drink_rounded, 'Glass'),
        (300, Icons.coffee_rounded, 'Mug'),
        (400, Icons.coffee_rounded, 'Mug'),
        (401, Icons.water_drop_rounded, 'Small bottle'),
        (1000, Icons.water_drop_rounded, 'Bottle'),
      ]) {
        expect((waterIconOf(null, ml), containerName(ml)), (icon, name), reason: '$ml ml');
        expect(drinkIcon(ml), icon, reason: '$ml ml');
      }
      // Each built-in size goes by the usual word for its amount and shows
      // its picture: the Mug is a mug.
      final builtIn = WaterSizeBook.builtIn;
      for (final e in builtIn.entries) {
        expect(containerName(e.ml), e.name);
        expect(drinkIcon(e.ml, builtIn), waterSizeIcon(e), reason: e.name);
      }
      expect(waterSizeIcon(builtIn.byId(builtinId('Mug'))!), Icons.coffee_rounded);

      // A size with a picture of its own shows it beside its name.
      final book = WaterSizeBook.of([sizeRow('Chai', 150, icon: WaterIcon.tea, position: 6)]);
      expect(book.sizeFor(150)?.name, 'Chai');
      expect((book.labelFor(150), drinkIcon(150, book)), ('Chai', Icons.emoji_food_beverage_rounded));
      // An amount no size holds goes by its amount.
      expect(book.sizeFor(330), isNull);
      expect((book.labelFor(330), drinkIcon(330, book)), ('Mug', Icons.coffee_rounded));
    });
  });

  group('writes', () {
    late OjasDatabase db;
    late MastersController masters;

    setUp(() async {
      db = OjasDatabase(NativeDatabase.memory());
      masters = MastersController(db);
      await until(masters, () => masters.loaded);
    });

    tearDown(() async {
      masters.dispose();
      await db.close();
    });

    WaterSizeBook book() => masters.waterSizes;
    WaterSizeEntry named(String name) => book().entries.firstWhere((e) => e.name == name);

    test('add one, pick the one-tap size, hide, move and reset', () async {
      final steel = await masters.saveWaterSize(null, WaterSizeForm(name: 'Steel bottle', ml: 750, words: 'flask'));
      await until(masters, () => book().byId(steel) != null);
      expect((book().byId(steel)!.position, book().oneTapMl), (builtinWaterSizes.length, oneTapDefaultMl));

      await masters.useWaterSizeForOneTap(book().byId(steel)!);
      await until(masters, () => book().oneTapMl == 750);

      // A built-in size with no row of its own gets one, and only it is one tap.
      await masters.useWaterSizeForOneTap(named('Mug'));
      await until(masters, () => book().oneTapMl == 300);
      expect((book().byId(steel)!.oneTapOn, named('Mug').isChanged), (false, false));

      // Back to the glass: no size is flagged.
      await masters.useWaterSizeForOneTap(named('Glass'));
      await until(masters, () => book().oneTapMl == oneTapDefaultMl);
      expect(book().entries.where((e) => e.oneTapOn), isEmpty);

      // Saved and made one tap in one go.
      final thermos = await masters.saveWaterSizeForOneTap(null, WaterSizeForm(name: 'Thermos', ml: 600));
      await until(masters, () => book().oneTapMl == 600);
      expect(book().oneTap.id, thermos);

      await masters.hideWaterSize(named('Small glass'), true);
      await until(masters, () => named('Small glass').hidden);
      expect(book().visible.map((e) => e.name), isNot(contains('Small glass')));

      expect(await masters.moveWaterSize(book().byId(steel)!, -1), isTrue);
      await until(masters, () => book().entries.indexWhere((e) => e.id == steel) == builtinWaterSizes.length - 1);
      expect(await masters.moveWaterSize(book().entries.first, -1), isFalse);

      await masters.saveWaterSize(named('Glass'), WaterSizeForm.of(named('Glass'))..ml = 300);
      await until(masters, () => named('Glass').ml == 300);
      expect(named('Glass').isChanged, isTrue);
      await masters.resetWaterSize(named('Glass'));
      await until(masters, () => named('Glass').ml == oneTapDefaultMl);
      expect(book().oneTapMl, 600);
    });
  });

  test('one tap reaches the widget, the alert button and a spoken "drank water"', () async {
    final rig = await MastersRig.open();
    addTearDown(rig.close);
    await addProfile(rig);
    await rig.masters.saveWaterSizeForOneTap(null, WaterSizeForm(name: 'Steel bottle', ml: 750, words: 'flask'));
    await until(rig.masters, () => rig.masters.waterSizes.oneTapMl == 750);
    final now = rig.clock.now;

    // The widget's water button.
    final snap = widgetStateOf(rig.app, rig.today, now, waterTapMl: rig.masters.waterSizes.oneTapMl)!;
    expect(snap.waterTapMl, 750);
    expect((jsonDecode(snap.toJson()) as Map<String, Object?>)['waterTapMl'], 750);
    expect(widgetStateOf(rig.app, rig.today, now)!.waterTapMl, oneTapDefaultMl);

    // The alert's "Drank water" button; without Masters, the amount you log most.
    final alerts = AlertService(
      app: rig.app,
      today: rig.today,
      clock: rig.clock,
      engine: const NoAlertEngine(),
      masters: rig.masters,
    );
    addTearDown(alerts.dispose);
    expect(alerts.inputs(now).drinkMl, 750);
    final plain = AlertService(app: rig.app, today: rig.today, clock: rig.clock, engine: const NoAlertEngine());
    addTearDown(plain.dispose);
    expect(plain.inputs(now).drinkMl, rig.water.usual);

    // Voice: "drank water" with no amount is one tap, and your words count.
    final voice = VoiceActions(today: rig.today, db: rig.db, clock: rig.clock, masters: rig.masters);
    final ctx = voice.context();
    expect(ctx.usualWaterMl, 750);
    expect(ctx.waterSizes?.spoken, containsAll([('Steel bottle', 750), ('flask', 750)]));
    expect((voice.understand(['drank water']).intents.single as WaterIntent).ml, 750);
    await voice.applyAll(voice.understand(['drank my flask']).intents);
    await until(rig.water, () => rig.water.todayMl == 750);
  });

  test('the alert button adds your one-tap size', () {
    final now = DateTime(2026, 12, 21, 9);
    final drink = activity(title: 'Drink water', category: KCategory.water, start: 11 * 60, duration: 5);
    AlertInputs inputs({int? oneTapMl}) => AlertInputs(
          now: now,
          settings: settings(const AlertPrefs(protein: false, revision: false, timers: false)),
          activities: [drink],
          waterTargetOn: (_) => 2800,
          waterTodayMl: 500,
          sipMl: 300,
          oneTapMl: oneTapMl,
        );
    final mine = planAlerts(inputs(oneTapMl: 750));
    final planned = mine.firstWhere((a) => a.activityId == drink.id);
    expect((planned.ml, planned.buttonLabel(AlertButton.water)), (750, '+750 ml'));
    final checks = [for (final a in mine) if (a.activityId == null && a.buttons.contains(AlertButton.water)) a];
    expect(checks, isNotEmpty);
    expect(checks.map((a) => a.ml).toSet(), {750});
    // Without a size of yours it is the amount you log most.
    expect(planAlerts(inputs()).firstWhere((a) => a.activityId == drink.id).ml, 300);
  });

  test('in the background the widget gets your one-tap size', () async {
    final dir = await Directory.systemTemp.createTemp('ojas_sizes');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/ojas.sqlite');
    final setup = OjasDatabase(NativeDatabase(file));
    await ProfileRepository(setup).create(ProfilesCompanion.insert(
      name: 'Test',
      weightKg: 70,
      heightCm: const Value(170),
      goal: Goal.maintain,
      activityLevel: ActivityLevel.light,
    ));
    final repo = MastersRepository(setup);
    final id = await repo.addWaterPreset(WaterPresetsCompanion.insert(name: 'Steel bottle', ml: 750, position: const Value(6)));
    await repo.useForOneTap(id);
    await setup.close();

    WidgetSnapshot? saved;
    await refreshWidgetFrom(OjasDatabase(NativeDatabase(file)), DateTime.now(), save: (s, _) async => saved = s);
    expect(saved?.waterTapMl, 750);
  });

  test('voice hears the sizes by their names and your words, at their amounts', () {
    final ctx = VoiceContext(
      usualWaterMl: 600,
      waterSizes: WaterSizeBook.of([
        sizeRow('Steel bottle', 750, position: 6),
        sizeRow('Thermos', 600, position: 7, words: 'flask', hidden: true),
        sizeRow('Glass', 300, id: builtinId('Glass'), position: 1),
        sizeRow('Mug', 350, id: builtinId('Mug'), position: 2),
      ]),
    );
    int? ml(String said) => switch (parseUtterance(said, context: ctx)) {
          [WaterIntent(:final ml)] => ml,
          _ => null,
        };
    expect(ml('drank my steel bottle'), 750);
    expect(ml('drank 2 steel bottles of water'), 1500);
    // A hidden size is still heard, by its name and its words.
    expect(ml('drank my thermos'), 600);
    expect(ml('drank a flask'), 600);
    expect(ml('drank 2 flasks'), 1200);
    // A built-in size is what you made it, else as the app has it.
    expect(ml('drank a glass of water'), 300);
    expect(ml('drank 2 mugs of water'), 700);
    expect(ml('drank a small bottle of water'), 500);
    expect(ml('drank a bottle of water'), 1000);
    // "Big glasses" and cups are no size: the usual words still know them.
    expect(ml('drank 2 big glasses of water'), 700);
    expect(ml('drank a cup of water'), cupMl);
    expect(ml('drank water'), 600);
    expect(ml('drank 500 ml water'), 500);
    // Your words don't turn a drink of milk into water.
    expect(parseUtterance('had a glass of milk', context: ctx).single, isA<MealIntent>());
    // Without your sizes, the built-in ones.
    expect((parseUtterance('drank a mug of water').single as WaterIntent).ml, 300);
    expect((parseUtterance('drank a small glass of water').single as WaterIntent).ml, 150);
  });

  testWidgets('the Log water sheet shows your sizes in your order and logs the one picked', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addSize(rig, 'Steel bottle', 750);
      await rig.masters.hideWaterSize(rig.masters.waterSizes.entries.first, true);
      await until(rig.masters, () => rig.masters.waterSizes.entries.first.hidden);
    });
    await tester.pumpWidget(opener(rig, 'log', (context) => showWaterEntrySheet(context)));
    await tester.tap(find.text('log'));
    await settle(tester);
    final pills = [
      for (final p in tester.widgetList<PillButton>(find.byType(PillButton)))
        if (p.label.contains(' · ')) p.label,
    ];
    expect(pills, [
      'Glass · 250 ml',
      'Mug · 300 ml',
      'Small bottle · 500 ml',
      'Sports bottle · 750 ml',
      'Bottle · 1,000 ml',
      'Steel bottle · 750 ml',
    ]);

    await tester.tap(find.widgetWithText(PillButton, 'Steel bottle · 750 ml'));
    await settle(tester);
    expect(find.text('Steel bottle'), findsOneWidget);
    final log = find.widgetWithText(PillButton, 'Log 750 ml');
    await tester.ensureVisible(log);
    await settle(tester);
    await tester.tap(log);
    await waitFor(tester, () => rig.water.todayMl == 750);
    await settle(tester);

    // Edit sizes opens Water sizes.
    await tester.tap(find.text('log'));
    await settle(tester);
    await tester.tap(find.text('Edit sizes'));
    await settle(tester);
    expect(find.byType(WaterSizesScreen), findsOneWidget);

    await closeRig(tester, rig);
  });

  testWidgets('Quick add offers your sizes first', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addSize(rig, 'Steel bottle', 750);
    });
    await tester.pumpWidget(rig.wrap(const Scaffold(body: Center(child: QuickAddButton()))));
    await tester.tap(find.byType(QuickAddButton));
    await settle(tester);
    final amounts = [
      for (final p in tester.widgetList<PillButton>(find.byType(PillButton)))
        if (RegExp(r'^\+\d+$').hasMatch(p.label)) p.label,
    ];
    expect(amounts, ['+750', for (final ml in rig.water.quickAmounts.where((m) => m != 750).take(3)) '+$ml']);

    await tester.tap(find.widgetWithText(PillButton, '+750'));
    await waitFor(tester, () => rig.water.todayMl == 750);
    await settle(tester);

    await closeRig(tester, rig);
  });

  testWidgets('the water day list and its quick add call a drink by your size', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await addSize(rig, 'Steel bottle', 750);
      final chai = await rig.masters.saveWaterSize(null, WaterSizeForm(name: 'Chai', ml: 150, icon: WaterIcon.tea));
      await until(rig.masters, () => rig.masters.waterSizes.byId(chai) != null);
      for (final ml in [250, 250, 750, 300, 150]) {
        await rig.today.addWater(ml);
      }
      await until(rig.water, () => rig.water.todayMl == 1700);
    });
    await tester.pumpWidget(rig.wrap(const Scaffold(body: SingleChildScrollView(child: HydrationView()))));
    await settle(tester);
    // Quick add's tile for your size, and the drink in today's list.
    expect(find.text('Steel bottle'), findsNWidgets(2));
    expect(find.text('Sports bottle'), findsNothing);
    // Each drink in the list shows the picture of the size it is called by:
    // the Mug a mug, and your Chai the tea you picked for it, in Quick add
    // too.
    Finder drink(String amount) => find.ancestor(of: find.text(amount), matching: find.byType(Row)).first;
    expect(find.descendant(of: drink('300 ml'), matching: find.text('Mug')), findsOneWidget);
    expect(find.descendant(of: drink('300 ml'), matching: find.byIcon(Icons.coffee_rounded)), findsOneWidget);
    expect(find.descendant(of: drink('150 ml'), matching: find.text('Chai')), findsOneWidget);
    expect(find.descendant(of: drink('150 ml'), matching: find.byIcon(Icons.emoji_food_beverage_rounded)),
        findsOneWidget);
    expect(find.byIcon(Icons.emoji_food_beverage_rounded), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    await closeRig(tester, rig);
  });

  // Last, as the app's fonts stay loaded for the rest of the file.
  testWidgets('at twice the text size the Log water sheet puts a long name on more lines', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    const name = 'Insulated steel bottle for the long walk';
    expect(name.length, waterSizeNameMaxLength);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addSize(rig, name, 750);
    });
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(opener(rig, 'log', (context) => showWaterEntrySheet(context)));
    await tester.runAsync(GoogleFonts.pendingFonts);
    await settle(tester);
    await tester.tap(find.text('log'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the Log water sheet');

    const label = '$name · 750 ml';
    final pill = find.widgetWithText(PillButton, label);
    await tester.ensureVisible(pill);
    await settle(tester);
    // Not shrunk to fit: taller than a pill on one line, and all of it there.
    expect(find.descendant(of: pill, matching: find.byType(FittedBox)), findsNothing);
    final oneLine = tester.getSize(find.text('Glass · 250 ml')).height;
    expect(tester.getSize(find.descendant(of: pill, matching: find.text(label))).height, greaterThan(oneLine * 1.5));
    expectNotCut(pill, 'your size in the Log water sheet');

    await closeRig(tester, rig);
  });
}
