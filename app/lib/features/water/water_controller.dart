import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../data/repositories.dart';
import '../../domain/hydration.dart';
import '../../domain/schedule_types.dart';

/// Live water logs for today and the last few months.
class WaterController extends ChangeNotifier {
  WaterController(OjasDatabase db, this._clock) : repo = WaterRepository(db) {
    _day = dayOf(_clock.minutes.value);
    final since = dateKey(_day.subtract(const Duration(days: historyDays)));
    _sub = repo.watchSince(since).listen((rows) {
      logs = rows;
      _totals = totalsByDay(rows);
      _loaded = true;
      notifyListeners();
    });
    _clock.minutes.addListener(_onMinute);
  }

  /// History kept in memory: enough for the month view, streaks and learning.
  static const historyDays = 120;

  final OjasClock _clock;
  final WaterRepository repo;
  late final StreamSubscription<List<WaterLogRow>> _sub;
  late DateTime _day;
  bool _loaded = false;

  List<WaterLogRow> logs = const [];
  Map<String, int> _totals = const {};

  bool get loaded => _loaded;
  DateTime get today => _day;
  Map<String, int> get totals => _totals;

  int totalOn(DateTime day) => _totals[dateKey(day)] ?? 0;
  int get todayMl => totalOn(_day);

  /// One day's logs, in time order.
  List<WaterLogRow> logsOn(DateTime day) {
    final key = dateKey(day);
    return [for (final l in logs) if (l.day == key) l];
  }

  /// The amounts you use most, for quick-add buttons, smallest first.
  List<int> get quickAmounts => learnedAmounts(logs, _clock.now);

  /// Your [n] most-used amounts, smallest first.
  List<int> topAmounts(int n) => learnedAmounts(logs, _clock.now, count: n);

  /// The amount you log most often.
  int get usual => usualAmount(logs, _clock.now);

  void _onMinute() {
    final d = dayOf(_clock.minutes.value);
    if (d == _day) return;
    _day = d; // Midnight: a new day begins.
    notifyListeners();
  }

  /// Logs [ml] now, or on [day] at [minute] when back-filling.
  /// Returns the entry id so it can be undone.
  Future<String> add(int ml, {DateTime? day, int? minute}) {
    final d = day == null ? _day : dayOf(day);
    final now = _clock.now;
    final at = minute == null
        ? (d == _day ? now : d.add(const Duration(hours: 12)))
        : d.add(Duration(minutes: minute));
    return repo.add(dateKey(d), ml, at);
  }

  Future<void> update(WaterLogRow entry, {required int ml, required int minute}) {
    final d = parseDateKey(entry.day);
    return repo.update(entry.id, ml: ml, at: d.add(Duration(minutes: minute)));
  }

  Future<void> remove(String id) => repo.remove(id);

  Future<void> restore(String id) => repo.restore(id);

  @override
  void dispose() {
    _clock.minutes.removeListener(_onMinute);
    _sub.cancel();
    super.dispose();
  }
}

class WaterScope extends InheritedNotifier<WaterController> {
  const WaterScope({super.key, required WaterController controller, required super.child})
      : super(notifier: controller);

  /// Returns the controller without rebuilding on changes; listen explicitly.
  static WaterController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<WaterScope>()!.notifier!;
}
