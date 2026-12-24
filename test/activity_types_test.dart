/// Activity types: the built-in ones in code, your changes to them and your
/// own types; smart entry, the activity editor's chips and Remind me's ideas.
/// A type is copied into a new activity, never linked to it.
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/bits.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/activity_types.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/schedule.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/alerts/reminder_sheet.dart';
import 'package:ojastrack/features/masters/activity_type_writes.dart';
import 'package:ojastrack/features/masters/masters_controller.dart';
import 'package:ojastrack/features/plan/activity_editor.dart';
import 'package:ojastrack/features/today/data/today_models.dart' show activityIcons;

import 'support/interviews_rig.dart' show settle, until, waitFor;
import 'support/masters_rig.dart';

final _made = DateTime(2026, 12, 1);

/// A type of yours, or with an [id] from [builtinId] your change to a
/// built-in one.
ActivityTypeRow typeRow(
  String name, {
  String? id,
  KCategory category = KCategory.routine,
  String icon = '',
  int minutes = 30,
  int? alertBefore,
  String? note,
  String? words,
  required int position,
  bool hidden = false,
  DateTime? updated,
  DateTime? deleted,
}) =>
    ActivityTypeRow(
      id: id ?? 'mine-${normalizeName(name)}',
      createdAt: _made,
      updatedAt: updated ?? _made,
      deletedAt: deleted,
      name: name,
      category: category,
      icon: icon,
      minutes: minutes,
      alertBefore: alertBefore,
      note: note,
      words: words,
      position: position,
      hidden: hidden,
    );

/// The app around a button that runs [open] on tap.
Widget opener(MastersRig rig, String label, void Function(BuildContext context) open) => rig.wrap(Scaffold(
      body: Builder(
        builder: (context) => Center(child: TextButton(onPressed: () => open(context), child: Text(label))),
      ),
    ));

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('built-in types', () {
    test('come with the app, with stable keys and what smart entry always gave', () {
      final book = ActivityTypeBook.builtIn;
      expect(book.entries.map((e) => e.name), [for (final b in builtinActivityTypes) b.name]);
      expect({for (final b in builtinActivityTypes) normalizeName(b.name)}, hasLength(builtinActivityTypes.length));
      expect(book.byId('builtin:morning walk')?.name, 'Morning walk');
      for (final b in builtinActivityTypes) {
        final e = book.byId(builtinId(b.name))!;
        expect((e.isBuiltin, e.isChanged, e.hidden), (true, false, false), reason: b.name);
        expect(activityIcons.containsKey(b.icon), isTrue, reason: b.name);
        // Typing the name guesses these values; a name no rule knows is what
        // Remind me always made of it.
        final g = guessActivity(b.name);
        expect(
          (b.category, b.icon, b.minutes),
          g == null ? (KCategory.routine, 'alarm', 5) : (g.category, g.iconKey, g.durationMin),
          reason: b.name,
        );
        // Left alone, a built-in name goes to the rules, as before.
        expect(book.match(b.name), isNull, reason: b.name);
      }
    });
  });

  group('smart entry', () {
    test('your types come before the built-in rules', () {
      final book = ActivityTypeBook.of([
        typeRow('Team standup', category: KCategory.focus, icon: 'work', minutes: 15, words: 'standup, scrum', position: 16),
      ]);
      // The rules alone take a call for a call.
      expect(guessActivity('Daily standup call')?.iconKey, 'call');
      expect(book.match('Daily standup call')?.name, 'Team standup');
      final g = book.guess('Daily standup call')!;
      expect((g.category, g.iconKey, g.durationMin), (KCategory.focus, 'work', 15));
      expect(book.match('TEAM   STANDUP')?.name, 'Team standup');

      // A title without your words goes to the rules, as it always has.
      expect(book.match('Read study notes'), isNull);
      final read = book.guess('Read study notes')!;
      expect((read.category, read.iconKey, read.durationMin), (KCategory.focus, 'read', 30));
    });

    test('a changed built-in type is found by its name and its words', () {
      final book = ActivityTypeBook.of([
        typeRow('Gym', id: builtinId('Gym'), category: KCategory.workout, icon: 'gym', minutes: 75, words: 'iron', position: 1),
      ]);
      final gym = book.byId(builtinId('Gym'))!;
      expect((gym.isChanged, gym.minutes, book.changedCount), (true, 75, 1));
      expect(book.match('Gym after work')?.id, builtinId('Gym'));
      expect(book.guess('Pump iron')?.durationMin, 75);

      // Only hidden or moved is not a change, and leaves typing to the rules.
      final moved = ActivityTypeBook.of([
        typeRow('Gym', id: builtinId('Gym'), category: KCategory.workout, icon: 'gym', minutes: 60, position: 9, hidden: true),
      ]);
      expect((moved.byId(builtinId('Gym'))!.isChanged, moved.changedCount), (false, 0));
      expect(moved.match('Gym'), isNull);
    });

    test('the longest phrase wins, hidden types count, and only whole words match', () {
      final book = ActivityTypeBook.of([
        typeRow('Run', category: KCategory.workout, icon: 'run', position: 16, hidden: true),
        typeRow('Long run', category: KCategory.workout, icon: 'run', minutes: 90, position: 17),
        typeRow('Swim laps', category: KCategory.workout, icon: 'run', minutes: 45, words: 'pool', position: 18),
      ]);
      expect(book.match('Sunday long run')?.name, 'Long run');
      expect(book.match('Morning run')?.name, 'Run');
      expect(book.match('Two runs')?.name, 'Run');
      expect(book.match('Pools then sauna')?.name, 'Swim laps');
      expect(book.match('Runner meetup'), isNull);
      expect(book.match('Carpool to office'), isNull);
      expect(book.guess('Carpool to office')?.iconKey, guessActivity('Carpool to office')?.iconKey);
    });
  });

  test('the book: your order, deleted rows left out, the newest of one name kept', () {
    final book = ActivityTypeBook.of([
      typeRow('Water plants', minutes: 10, position: 3),
      typeRow('Guitar', id: 'old', category: KCategory.focus, icon: 'music', position: 20, updated: DateTime(2026, 12, 2)),
      typeRow('guitar ', id: 'new', category: KCategory.focus, icon: 'music', minutes: 45, position: 21, updated: DateTime(2026, 12, 3)),
      typeRow('Old habit', position: 22, deleted: DateTime(2026, 12, 4)),
      typeRow('Lunch', id: builtinId('Lunch'), category: KCategory.meal, icon: 'meal', position: 6, hidden: true),
    ]);
    final names = [for (final e in book.entries) e.name];
    expect(names, hasLength(builtinActivityTypes.length + 2));
    expect(names.indexOf('Water plants'), names.indexOf('Drink water') + 1);
    expect(names.last, 'guitar');
    expect(names, isNot(contains('Old habit')));
    expect(book.byId('old'), isNull);
    expect(book.byId('new')?.minutes, 45);
    expect(book.visible.map((e) => e.name), isNot(contains('Lunch')));
    expect((book.yoursCount, book.changedCount, book.nextPosition), (2, 0, 22));
    expect(book.yours.map((e) => e.name), ['Water plants', 'guitar']);
    expect(book.taken('GUITAR')?.id, 'new');
    expect(book.taken('Guitar', id: 'new'), isNull);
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

    ActivityTypeBook book() => masters.activityTypeBook;
    ActivityTypeEntry named(String name) => book().entries.firstWhere((e) => e.name == name);

    test('add one, change, hide, move and reset', () async {
      final id = await masters.saveActivityType(
        null,
        ActivityTypeForm(name: 'Water plants', icon: 'clean', minutes: 10, words: 'balcony'),
      );
      await until(masters, () => book().byId(id) != null);
      final plants = book().byId(id)!;
      expect((plants.isYours, plants.position, plants.category), (true, builtinActivityTypes.length, KCategory.routine));
      expect(plants.words, ['balcony']);

      await masters.saveActivityType(named('Gym'), ActivityTypeForm.of(named('Gym'))..minutes = 75);
      await until(masters, () => named('Gym').minutes == 75);
      expect((named('Gym').isChanged, book().changedCount), (true, 1));

      await masters.hideActivityType(named('Lunch'), true);
      await until(masters, () => named('Lunch').hidden);
      expect(book().visible.map((e) => e.name), isNot(contains('Lunch')));
      expect(named('Lunch').isChanged, isFalse);

      // One place up among the routine types: above Pay bills.
      expect(await masters.moveActivityType(book().byId(id)!, -1), isTrue);
      await until(masters, () => book().byId(id)!.position < named('Pay bills').position);
      final routine = [for (final e in book().entries) if (e.category == KCategory.routine) e.name];
      expect(routine.sublist(routine.length - 2), ['Water plants', 'Pay bills']);
      expect(named('Pay bills').isChanged, isFalse);
      // The first routine type can't go higher.
      expect(await masters.moveActivityType(named('Meditate'), -1), isFalse);

      await masters.resetActivityType(named('Gym'));
      await until(masters, () => named('Gym').minutes == 60);
      expect(book().changedCount, 0);
    });
  });

  testWidgets('the activity editor offers your types; a picked one is copied, not linked', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    late String swim;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      swim = await rig.masters.saveActivityType(
        null,
        ActivityTypeForm(
          name: 'Swim laps',
          category: KCategory.workout,
          icon: 'run',
          minutes: 45,
          alertBefore: 10,
          note: 'Bring goggles',
          words: 'pool',
        ),
      );
      await rig.masters.hideActivityType(rig.masters.activityTypeBook.byId(builtinId('Lunch'))!, true);
      await until(
        rig.masters,
        () =>
            rig.masters.activityTypeBook.byId(swim) != null &&
            rig.masters.activityTypeBook.byId(builtinId('Lunch'))!.hidden,
      );
    });
    await tester.pumpWidget(opener(rig, 'open', (context) => showActivityEditor(context)));
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.text('New activity'), findsOneWidget);
    expect(find.widgetWithText(PillButton, 'Morning walk'), findsOneWidget);
    expect(find.widgetWithText(PillButton, 'Lunch'), findsNothing);

    final chip = find.widgetWithText(PillButton, 'Swim laps');
    await tester.ensureVisible(chip);
    await settle(tester);
    await tester.tap(chip);
    await settle(tester);
    // Making the chip visible scrolled the sheet down; back to the title.
    final sheet = find.descendant(of: find.byType(ActivityEditor), matching: find.byType(Scrollable)).first;
    tester.state<ScrollableState>(sheet).position.jumpTo(0);
    await settle(tester);
    expect(find.widgetWithText(TextField, 'Swim laps'), findsOneWidget);
    expect(find.text('Auto-set: Workout · 45m'), findsOneWidget);
    await tester.ensureVisible(find.text('Add to plan'));
    await settle(tester);
    await tester.tap(find.text('Add to plan'));
    await waitFor(tester, () => rig.today.activities.length == 1);
    await settle(tester);
    final made = rig.today.activities.single;
    expect(
      (made.title, made.category, made.iconKey, made.durationMin, made.alertBefore, made.note),
      ('Swim laps', KCategory.workout, 'run', 45, 10, 'Bring goggles'),
    );

    // Changing the type later leaves the activity made from it as it is.
    await tester.runAsync(() async {
      final type = rig.masters.activityTypeBook.byId(swim)!;
      await rig.masters.saveActivityType(
        type,
        ActivityTypeForm.of(type)
          ..name = 'Pool laps'
          ..minutes = 60
          ..note = 'Cap too',
      );
      await until(rig.masters, () => rig.masters.activityTypeBook.byId(swim)!.minutes == 60);
    });
    final rows = (await tester.runAsync(() => rig.db.select(rig.db.activities).get()))!;
    expect(rows.single, made);

    // Typing one of its words fills in the type as it is now.
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Evening pool');
    await settle(tester);
    expect(find.text('Auto-set: Workout · 1h'), findsOneWidget);
    await tester.ensureVisible(find.text('Add to plan'));
    await settle(tester);
    await tester.tap(find.text('Add to plan'));
    await waitFor(tester, () => rig.today.activities.length == 2);
    await settle(tester);
    final typed = rig.today.activities.firstWhere((a) => a.title == 'Evening pool');
    expect(
      (typed.category, typed.iconKey, typed.durationMin, typed.alertBefore, typed.note),
      (KCategory.workout, 'run', 60, 10, null),
    );

    await closeRig(tester, rig);
  });

  testWidgets('Remind me offers your shown types, short ones first, and copies the one picked', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      final id = await rig.masters.saveActivityType(
        null,
        ActivityTypeForm(name: 'Water plants', icon: 'clean', minutes: 10, note: 'The balcony ones'),
      );
      await rig.masters.hideActivityType(rig.masters.activityTypeBook.byId(builtinId('Pay bills'))!, true);
      await until(
        rig.masters,
        () =>
            rig.masters.activityTypeBook.byId(id) != null &&
            rig.masters.activityTypeBook.byId(builtinId('Pay bills'))!.hidden,
      );
    });
    await tester.pumpWidget(opener(rig, 'remind', (context) => showReminderSheet(context)));
    await tester.tap(find.text('remind'));
    await settle(tester);
    expect(find.text('Remind me'), findsOneWidget);
    expect(find.widgetWithText(PillButton, 'Pay bills'), findsNothing);
    final idea = find.widgetWithText(PillButton, 'Water plants');
    expect(idea, findsOneWidget);
    // A reminder is a five-minute item: short types come before longer ones.
    expect(tester.getTopLeft(idea).dx, lessThan(tester.getTopLeft(find.widgetWithText(PillButton, 'Morning walk')).dx));

    await tester.ensureVisible(idea);
    await settle(tester);
    await tester.tap(idea);
    await settle(tester);
    final set = find.widgetWithText(PillButton, 'Set reminder');
    await tester.ensureVisible(set);
    await settle(tester);
    await tester.tap(set);
    await waitFor(tester, () => rig.today.activities.length == 1);
    await settle(tester);
    final a = rig.today.activities.single;
    expect(
      (a.title, a.category, a.iconKey, a.note, a.durationMin, a.alertBefore, a.repeat),
      ('Water plants', KCategory.routine, 'clean', 'The balcony ones', 5, 0, RepeatKind.once),
    );

    await closeRig(tester, rig);
  });
}
