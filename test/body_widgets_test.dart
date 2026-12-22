import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/glass_card.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/features/body/body_cards.dart';
import 'package:ojastrack/features/body/body_charts.dart';
import 'package:ojastrack/features/body/body_controller.dart';
import 'package:ojastrack/features/body/body_repository.dart';
import 'package:ojastrack/features/body/body_screen.dart';
import 'package:ojastrack/features/body/photo_compare.dart';
import 'package:ojastrack/features/body/progress_photos.dart';
import 'package:ojastrack/features/body/weigh_in_sheet.dart';

import 'support/body_rig.dart';
import 'support/capture.dart';

/// The − or + beside the number, found by its spoken name.
Finder stepButton(String label) =>
    find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);

TextEditingController field(WidgetTester tester, String key) =>
    tester.widget<TextField>(find.byKey(ValueKey(key))).controller!;

/// A page with one button that opens the weigh-in sheet.
Widget opener() => Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(onPressed: () => showWeighInSheet(context), child: const Text('Open')),
        ),
      ),
    );

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the weigh-in sheet starts at your last weight, steps by 0.1 and saves', (tester) async {
    usePhoneSize(tester);
    final rig = await BodyRig.open(tester, seed: (db, now) async {
      await BodyRepository(db).add(at: ago(now, 1), weightKg: 72.4, waistCm: 84);
    });
    await tester.pumpWidget(rig.wrap(opener()));
    await settle(tester);
    await tester.tap(find.text('Open'));
    await settle(tester);

    expect(field(tester, 'weigh-in-kg').text, '72.4');
    expect(find.text('Same as yesterday'), findsOneWidget);
    expect(find.text('Save 72.4 kg'), findsOneWidget);

    await tester.tap(stepButton('More 0.1 kg'));
    await tester.pump();
    expect(field(tester, 'weigh-in-kg').text, '72.5');
    await tester.tap(stepButton('Less 0.1 kg'));
    await tester.pump();
    await tester.tap(stepButton('Less 0.1 kg'));
    await tester.pump();
    expect(field(tester, 'weigh-in-kg').text, '72.3');
    expect(find.text('−0.1 kg since yesterday'), findsOneWidget);

    // Out of range: a calm hint, and saving does nothing.
    await tester.enterText(find.byKey(const ValueKey('weigh-in-kg')), '500');
    await tester.pump();
    expect(find.text('Enter a weight between 20 and 300 kg'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await settle(tester, 3);
    expect(find.byType(WeighInSheet), findsOneWidget);

    // A comma works as the decimal point.
    await tester.enterText(find.byKey(const ValueKey('weigh-in-kg')), '71,8');
    await tester.pump();
    expect(find.text('Save 71.8 kg'), findsOneWidget);

    // Waist and body fat stay folded away until asked for.
    expect(find.byKey(const ValueKey('weigh-in-waist')), findsNothing);
    await tester.tap(find.text('Waist and body fat'));
    await settle(tester, 4);
    expect(find.text('Last 84 cm'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('weigh-in-waist')), '82');
    await tester.enterText(find.byKey(const ValueKey('weigh-in-fat')), '90');
    await tester.pump();
    expect(find.text('2 to 75%'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('weigh-in-fat')), '18.5');
    await tester.enterText(find.byKey(const ValueKey('weigh-in-note')), '  after travel ');
    await tester.pump();

    final save = find.text('Save 71.8 kg');
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    await waitFor(tester, () => rig.body.todayWeight != null);
    final log = rig.body.todayWeight!.log;
    expect(log.weightKg, 71.8);
    expect(log.waistCm, 82);
    expect(log.bodyFatPct, 18.5);
    expect(log.note, 'after travel');
    expect(log.source, BodySource.manual);
    await settle(tester);
    expect(find.byType(WeighInSheet), findsNothing);
    expect(find.text('Weighed in at 71.8 kg'), findsOneWidget);
    await waitFor(tester, () => rig.app.profile!.weightKg == 71.8);

    // Undo takes it back.
    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => rig.body.todayWeight == null);
    await tester.pump(const Duration(seconds: 7));
    await rig.close(tester);
  });

  testWidgets('editing a weigh-in changes it; deleting it can be undone', (tester) async {
    usePhoneSize(tester);
    final rig = await BodyRig.open(tester, seed: (db, now) async {
      await BodyRepository(db).add(at: ago(now, 0, 6, 50), weightKg: 80.2, bodyFatPct: 21);
    });
    final entry = rig.body.logs.single;
    await tester.pumpWidget(rig.wrap(Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(onPressed: () => showWeighInSheet(context, entry: entry), child: const Text('Edit')),
        ),
      ),
    )));
    await settle(tester);
    await tester.tap(find.text('Edit'));
    await settle(tester);
    expect(find.text('Edit weigh-in'), findsOneWidget);
    expect(field(tester, 'weigh-in-fat').text, '21'); // measurements open when there are some

    // An edit out of range says why it cannot be saved.
    await tester.enterText(find.byKey(const ValueKey('weigh-in-kg')), '500');
    await tester.pump();
    expect(find.text('Enter a weight between 20 and 300 kg'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('weigh-in-kg')), '80.2');
    await tester.pump();
    expect(find.text('Enter a weight between 20 and 300 kg'), findsNothing);

    await tester.tap(stepButton('Less 0.1 kg'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await waitFor(tester, () => rig.body.logs.single.weightKg == 80.1);
    expect(rig.body.logs.single.bodyFatPct, 21);
    await settle(tester);
    expect(find.text('Weigh-in updated'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));

    await tester.tap(find.text('Edit'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await waitFor(tester, () => rig.body.logs.isEmpty);
    await settle(tester);
    expect(find.text('Removed 80.2 kg'), findsOneWidget); // the row as it was when the sheet opened
    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => rig.body.logs.length == 1);
    await tester.pump(const Duration(seconds: 7));
    await rig.close(tester);
  });

  testWidgets('saving an edit unchanged keeps two decimals; long readings are tidied', (tester) async {
    usePhoneSize(tester);
    final rig = await BodyRig.open(tester, seed: (db, now) async {
      await BodyRepository(db).add(
        at: ago(now, 0, 6, 30),
        weightKg: 72.35,
        bodyFatPct: 21.4567,
        source: BodySource.health,
        externalId: 'hc-1',
      );
    });
    final entry = rig.body.logs.single;
    await tester.pumpWidget(rig.wrap(Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(onPressed: () => showWeighInSheet(context, entry: entry), child: const Text('Edit')),
        ),
      ),
    )));
    await settle(tester);
    await tester.tap(find.text('Edit'));
    await settle(tester);
    expect(field(tester, 'weigh-in-kg').text, '72.35');
    expect(field(tester, 'weigh-in-fat').text, '21.46');
    expect(find.text('Read from Samsung Health'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await waitFor(tester, () => rig.body.logs.single.bodyFatPct == 21.46);
    expect(rig.body.logs.single.weightKg, 72.35);
    expect(rig.body.logs.single.source, BodySource.health);
    await settle(tester);
    await tester.pump(const Duration(seconds: 3));
    await rig.close(tester);
  });

  testWidgets('the body screen shows the trend, pace and history; a swipe deletes with undo', (tester) async {
    usePhoneSize(tester);
    final rig = await BodyRig.open(tester, seed: (db, now) => seedDemo(db, now, photos: false));
    final body = rig.body;
    await tester.pumpWidget(rig.wrap(const BodyScreen()));
    await settle(tester, 12);

    expect(find.text('TREND WEIGHT'), findsOneWidget);
    expect(find.text(body.trendKg!.toStringAsFixed(1)), findsOneWidget);
    expect(find.text(body.status.title), findsOneWidget);
    expect(find.byType(WeightChart), findsOneWidget);
    expect(find.text('WEIGHT · LAST 30 DAYS'), findsOneWidget);

    await tester.tap(find.text('3M'));
    await settle(tester, 8);
    expect(find.text('WEIGHT · LAST 3 MONTHS'), findsOneWidget);

    // Touching the chart reads a day.
    final chart = find.byType(WeightChart);
    await tester.tapAt(tester.getCenter(chart));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ChartBubble), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(ChartBubble), findsNothing);

    final newest = body.logs.last;
    final row = find.byKey(ValueKey('weigh-in-${newest.id}'));
    await tester.scrollUntilVisible(row, 300, scrollable: find.byType(Scrollable).first);
    await tester.pump();
    await tester.drag(row, const Offset(-600, 0));
    await settle(tester);
    await waitFor(tester, () => body.logs.every((l) => l.id != newest.id));
    await settle(tester);
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => body.logs.any((l) => l.id == newest.id));
    await tester.pump(const Duration(seconds: 7));
    expect(tester.takeException(), isNull);
    await rig.close(tester);
  });

  testWidgets('the body screen keeps up with new, deleted and restored weigh-ins and photos', (tester) async {
    usePhoneSize(tester);
    final rig = await BodyRig.open(tester, seed: (db, now) => seedDemo(db, now, today: false, photos: false));
    final body = rig.body;
    await tester.pumpWidget(rig.wrap(const BodyScreen()));
    await settle(tester, 12);
    final before = body.trendKg!.toStringAsFixed(1);
    expect(find.text(before), findsOneWidget);

    // A new weigh-in shows in the header and the history at once.
    final id = (await tester.runAsync(() => body.add(60.0)))!;
    await waitFor(tester, () => body.todayWeight != null);
    await settle(tester, 4);
    final after = body.trendKg!.toStringAsFixed(1);
    expect(after, isNot(before));
    expect(find.text(after), findsOneWidget);
    expect(find.text(before), findsNothing);
    final row = find.byKey(ValueKey('weigh-in-$id'));
    await tester.scrollUntilVisible(row, 300, scrollable: find.byType(Scrollable).first);
    await tester.pump();

    // Swiping it away takes the row out; undo puts it back.
    await tester.drag(row, const Offset(-600, 0));
    await settle(tester);
    await waitFor(tester, () => body.todayWeight == null);
    await settle(tester);
    expect(row, findsNothing);
    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => body.todayWeight != null);
    await settle(tester);
    expect(row, findsOneWidget);

    // Progress photos added elsewhere show in the photos card.
    final invite = find.textContaining('Front, side and back every few weeks');
    await tester.scrollUntilVisible(invite, -300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Compare'), findsNothing);
    await tester.runAsync(() async {
      await body.addPhoto(fakePhoto(BodyPose.front, 1), pose: BodyPose.front, at: ago(body.now, 30));
      await body.addPhoto(fakePhoto(BodyPose.front, 0.9), pose: BodyPose.front);
    });
    await waitFor(tester, () => body.photos.length == 2);
    await settle(tester);
    expect(invite, findsNothing);
    expect(find.text('Compare'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(tester.takeException(), isNull);
    await rig.close(tester);
  });

  testWidgets('screen readers can press the buttons that speak for themselves', (tester) async {
    usePhoneSize(tester);
    final semantics = tester.ensureSemantics();
    final rig = await BodyRig.open(tester, seed: (db, now) => seedDemo(db, now, today: false, photos: false));
    await tester.pumpWidget(rig.wrap(Scaffold(
      body: Builder(
        builder: (context) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const WeighInNudgeCard(),
            TextButton(onPressed: () => Navigator.push(context, BodyScreen.route()), child: const Text('Body')),
          ],
        ),
      ),
    )));
    await settle(tester);

    // The nudge opens the sheet.
    tester.semantics.tap(find.semantics.byLabel(RegExp('^No weigh-in yet today')));
    await settle(tester);
    expect(find.byType(WeighInSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(WeighInSheet))).pop();
    await settle(tester);

    // On the Body screen: the range choices and the back button.
    await tester.tap(find.text('Body'));
    await settle(tester, 12);
    expect(find.text('WEIGHT · LAST 30 DAYS'), findsOneWidget);
    tester.semantics.tap(find.semantics.byLabel('Show 3M'));
    await settle(tester, 6);
    expect(find.text('WEIGHT · LAST 3 MONTHS'), findsOneWidget);
    tester.semantics.tap(find.semantics.byLabel('Back'));
    await settle(tester, 6);
    expect(find.byType(BodyScreen), findsNothing);

    // The pose picker's choices.
    final picked = pickPose(tester.element(find.byType(WeighInNudgeCard)));
    await settle(tester);
    tester.semantics.tap(find.semantics.byLabel(RegExp('^Side photo')));
    await settle(tester);
    expect(await picked, BodyPose.side);
    semantics.dispose();
    await rig.close(tester);
  });

  testWidgets('the nudge shows on Today until you weigh in; the Progress card opens the screen', (tester) async {
    usePhoneSize(tester);
    final rig = await BodyRig.open(tester, seed: (db, now) => seedDemo(db, now, today: false, photos: false));
    await tester.pumpWidget(rig.wrap(Scaffold(
      body: ListView(padding: const EdgeInsets.all(20), children: const [WeighInNudgeCard(), BodyCard()]),
    )));
    await settle(tester);
    expect(find.text('No weigh-in yet today'), findsOneWidget);
    expect(find.textContaining('You usually weigh in around'), findsOneWidget);

    await tester.tap(find.text('No weigh-in yet today'));
    await settle(tester);
    expect(find.byType(WeighInSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(WeighInSheet))).pop();
    await settle(tester);

    await tester.runAsync(() => rig.body.add(77.1));
    await waitFor(tester, () => rig.body.todayWeight != null);
    await settle(tester);
    expect(find.text('No weigh-in yet today'), findsNothing);

    await tester.tap(find.text('WEIGHT · LAST 30 DAYS'));
    await settle(tester, 12);
    expect(find.byType(BodyScreen), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('screens shown without the body controller leave its cards out', (tester) async {
    BodyController? seen;
    var builds = 0;
    Widget probe() => Builder(builder: (context) {
          builds++;
          seen = BodyScope.maybeWatch(context);
          return const Column(children: [WeighInNudgeCard(), BodyCard()]);
        });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: probe())));
    expect(seen, isNull);
    expect(find.byType(GlassCard), findsNothing);

    // With it, a watcher rebuilds when the weigh-ins change.
    final rig = await BodyRig.open(tester);
    await tester.pumpWidget(rig.wrap(Scaffold(body: probe())));
    await settle(tester);
    expect(seen, same(rig.body));
    final before = builds;
    await tester.runAsync(() => rig.body.add(80.4));
    await waitFor(tester, () => rig.body.todayWeight != null);
    await tester.pump();
    expect(builds, greaterThan(before));
    await rig.close(tester);
  });

  testWidgets('nothing overflows with large text on a small phone', (tester) async {
    usePhoneSize(tester, size: const Size(360, 740));
    final rig = await BodyRig.open(tester, seed: (db, now) => seedDemo(db, now, today: false));
    await tester.pumpWidget(rig.wrap(const BodyScreen(), textScale: 1.6));
    await settle(tester, 12);
    final list = find.byType(Scrollable).first;
    for (var i = 0; i < 12; i++) {
      await tester.drag(list, const Offset(0, -500));
      await settle(tester, 3);
    }
    showWeighInSheet(tester.element(find.byType(BodyScreen)), entry: rig.body.logs.last);
    await settle(tester, 10);
    expect(find.byType(WeighInSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(WeighInSheet))).pop();
    await settle(tester);

    await tester.pumpWidget(rig.wrap(
      const Scaffold(body: Column(children: [WeighInNudgeCard(), BodyCard()])),
      textScale: 1.6,
    ));
    await settle(tester);
    expect(find.byType(WeighInNudgeCard), findsOneWidget);
    expect(find.text('No weigh-in yet today'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await rig.close(tester);
  });

  testWidgets('before and after: a divider to drag over two days of the same pose', (tester) async {
    usePhoneSize(tester);
    final rig = await BodyRig.open(tester, seed: seedDemo);
    await tester.pumpWidget(rig.wrap(const PhotoCompareScreen(pose: BodyPose.front)));
    await settle(tester, 10);
    await settleDb(tester);
    expect(find.byType(BeforeAfterSlider), findsOneWidget);
    expect(find.text('BEFORE'), findsOneWidget);
    expect(find.text('AFTER'), findsOneWidget);
    await tester.drag(find.byType(BeforeAfterSlider), const Offset(-120, 0));
    await settle(tester, 4);

    // With one back photo left there is nothing to compare yet.
    final backs = rig.body.photos.where((p) => p.pose == BodyPose.back).toList()
      ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
    await tester.runAsync(() => rig.body.removePhoto(backs.first.id));
    await waitFor(tester, () => rig.body.photos.where((p) => p.pose == BodyPose.back).length == 1);
    await tester.tap(find.text('Back'));
    await settle(tester, 4);
    expect(find.text('One back photo so far'), findsOneWidget);
    expect(find.byType(BeforeAfterSlider), findsNothing);
    expect(tester.takeException(), isNull);
    await rig.close(tester);
  });
}
