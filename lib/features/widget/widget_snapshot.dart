import 'dart:convert';

import '../../domain/schedule_types.dart';
import '../../domain/water_sizes.dart';
import '../today/data/today_models.dart';

/// Where the app saves the widget's state; OjasWidgetProvider.kt reads it.
const kWidgetStateKey = 'ojas_state';

/// The Android class that draws the Today widget (the Day Score, now and
/// next, water and protein).
const kWidgetProvider = 'com.ojastrack.app.OjasWidgetProvider';

/// The other home-screen widgets: water with its one-tap button, Say it
/// (log by voice) and the quick bar.
const kWaterWidgetProvider = 'com.ojastrack.app.WaterWidgetProvider';
const kSayWidgetProvider = 'com.ojastrack.app.SayWidgetProvider';
const kQuickWidgetProvider = 'com.ojastrack.app.QuickWidgetProvider';

/// Every widget, all drawn from the same saved state.
const kWidgetProviders = [kWidgetProvider, kWaterWidgetProvider, kSayWidgetProvider, kQuickWidgetProvider];

/// What the Say it widget suggests saying, one at a time. Each is read the
/// way the voice sheet reads it (voice_examples_test.dart).
const sayHints = [
  'Drank 2 glasses of water',
  'Had 2 eggs and a roti',
  'Remind me to call mom at 8 pm',
  'Did 3 sets of 12 push-ups',
  'Gym done',
  'Weight 72.4',
  'Walk tomorrow at 7 am',
];

/// One planned item as the widget lists it.
class WidgetItem {
  const WidgetItem({
    required this.id,
    required this.title,
    required this.startMin,
    required this.endMin,
    this.done = false,
  });

  /// The activity id, so the widget's Done button can tick it off.
  final String id;
  final String title;
  final int startMin;
  final int endMin;
  final bool done;

  Map<String, Object> toJson() => {'id': id, 't': title, 's': startMin, 'e': endMin, 'd': done};
}

/// What the home-screen widget shows: today's Day Score, plan, water and
/// protein, plus the next day's plan, so after midnight the widget shows the
/// new day before the app has run, and what its water button adds. Saved as
/// one JSON string because the Android side reads it as is.
class WidgetSnapshot {
  const WidgetSnapshot({
    required this.day,
    required this.score,
    required this.streakDays,
    required this.waterMl,
    required this.waterGoalMl,
    required this.proteinG,
    required this.proteinGoalG,
    required this.proteinOn,
    required this.items,
    required this.nextDay,
    required this.nextItems,
    this.waterTapMl = oneTapDefaultMl,
  });

  /// Today's state from the same snapshot the Today screen shows, with
  /// [waterTapMl], your one-tap water size, on the water button.
  factory WidgetSnapshot.from(
    TodaySnapshot snap, {
    required DateTime now,
    required List<TimelineItem> tomorrow,
    int waterTapMl = oneTapDefaultMl,
  }) =>
      WidgetSnapshot(
        day: dateKey(now),
        score: snap.score,
        streakDays: snap.streakDays,
        waterMl: snap.waterMl,
        waterGoalMl: snap.waterTargetMl,
        proteinG: snap.proteinG,
        proteinGoalG: snap.proteinTargetG,
        proteinOn: snap.proteinTracked,
        items: [
          for (final v in snap.items)
            WidgetItem(
              id: v.item.id,
              title: v.item.title,
              startMin: v.item.startMin,
              endMin: v.item.endMin,
              done: v.status == ItemStatus.done,
            ),
        ],
        nextDay: dateKey(dayOf(now).add(const Duration(days: 1))),
        nextItems: [
          for (final t in tomorrow) WidgetItem(id: t.id, title: t.title, startMin: t.startMin, endMin: t.endMin),
        ],
        waterTapMl: waterTapMl,
      );

  final String day;
  final int score;
  final int streakDays;
  final int waterMl;
  final int waterGoalMl;
  final int proteinG;
  final int proteinGoalG;

  /// Protein shows once meals are being logged, like the Day Score's ring.
  final bool proteinOn;
  final List<WidgetItem> items;
  final String nextDay;
  final List<WidgetItem> nextItems;

  /// What the water button shows and adds, in ml: your one-tap water size.
  final int waterTapMl;

  String toJson() => jsonEncode({
        'v': 1,
        'day': day,
        'score': score,
        'streak': streakDays,
        'waterMl': waterMl,
        'waterGoalMl': waterGoalMl,
        'proteinG': proteinG,
        'proteinGoalG': proteinGoalG,
        'proteinOn': proteinOn,
        'items': [for (final i in items) i.toJson()],
        'nextDay': nextDay,
        'nextItems': [for (final i in nextItems) i.toJson()],
        'waterTapMl': waterTapMl,
        'hints': sayHints,
      });

  /// When the widget must redraw by itself, because an item starts or ends or
  /// the day turns, so "now" and "next" stay right while the app is closed.
  /// Oldest first, from [now] until the end of the next day.
  List<DateTime> redrawTimes(DateTime now) {
    final today = dayOf(now);
    final tomorrow = today.add(const Duration(days: 1));
    DateTime at(DateTime day, int minute) => DateTime(day.year, day.month, day.day, 0, minute);
    final times = <DateTime>{
      for (final i in items) ...[at(today, i.startMin), at(today, i.endMin)],
      // Just after midnight, to switch to the next day's plan.
      tomorrow.add(const Duration(seconds: 30)),
      for (final i in nextItems) ...[at(tomorrow, i.startMin), at(tomorrow, i.endMin)],
    }.where((t) => t.isAfter(now)).toList()
      ..sort();
    return times.take(40).toList();
  }

  /// Just after the coming midnight, when the day's water starts again.
  DateTime dayTurn(DateTime now) => dayOf(now).add(const Duration(days: 1, seconds: 30));
}

/// What a tap on a widget asks the app to show. Quick-panel tiles and app
/// shortcuts open the app the same way, with something to do at once
/// ([action]).
class WidgetOpen {
  const WidgetOpen({this.tab, this.action});

  /// A tab of the home shell (HomeTab), or null for Today (or the action's).
  final int? tab;

  /// What to do as the app opens, if anything.
  final QuickAction? action;

  /// Reads ojastrack://widget/open, with ?tab=2 or ?do=say; null for
  /// anything else. An action the app doesn't know just opens it.
  static WidgetOpen? parse(Uri uri) {
    if (uri.scheme != 'ojastrack' || uri.host != 'widget' || uri.path != '/open') return null;
    final q = uri.queryParameters;
    return WidgetOpen(tab: int.tryParse(q['tab'] ?? ''), action: QuickAction.parse(q['do']));
  }
}

/// Something to do as soon as the app opens, from a quick-panel tile, an
/// app shortcut or a widget button (ojastrack://widget/open?do=...).
enum QuickAction {
  /// Log by voice: the microphone starts at once, and what is understood
  /// is added by itself, with Undo.
  say('say'),

  /// Log a meal.
  meal('meal'),

  /// Log water, in an amount of your choice.
  water('water'),

  /// Today's water, on the Fuel tab.
  waterDay('water-day'),

  /// Start a focus session.
  focus('focus'),

  /// Set a reminder.
  remind('remind');

  const QuickAction(this.id);

  /// How the link names it.
  final String id;

  static QuickAction? parse(String? id) {
    for (final a in values) {
      if (a.id == id) return a;
    }
    return null;
  }
}

/// A widget button the app carries out in the background.
sealed class WidgetAction {
  const WidgetAction();

  /// Reads ojastrack://widget/water?ml=250 (your one-tap size) and
  /// ojastrack://widget/done?id=...&day=YYYY-MM-DD; null for anything else.
  static WidgetAction? parse(Uri? uri) {
    if (uri == null || uri.scheme != 'ojastrack' || uri.host != 'widget') return null;
    final q = uri.queryParameters;
    switch (uri.path) {
      case '/water':
        final ml = int.tryParse(q['ml'] ?? '');
        return ml == null || ml <= 0 || ml > 2000 ? null : WaterAction(ml);
      case '/done':
        final id = q['id'];
        final day = q['day'];
        return id == null || id.isEmpty || day == null || day.isEmpty ? null : DoneAction(id, day);
    }
    return null;
  }
}

/// Logs a drink of water: your one-tap size.
class WaterAction extends WidgetAction {
  const WaterAction(this.ml);
  final int ml;
}

/// Ticks off the activity on now.
class DoneAction extends WidgetAction {
  const DoneAction(this.activityId, this.day);
  final String activityId;
  final String day;
}
