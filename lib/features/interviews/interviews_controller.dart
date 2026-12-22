import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../domain/interview_types.dart';
import '../../domain/interviews.dart';
import '../../domain/schedule_types.dart';
import 'interview_repository.dart';

/// Job applications and their interview rounds: live lists from the
/// database, the numbers worked out from them, and every change you make.
class InterviewsController extends ChangeNotifier {
  InterviewsController(OjasDatabase db, this._clock, {InterviewRepository? repository})
      : repo = repository ?? InterviewRepository(db) {
    _day = dayOf(_clock.minutes.value);
    _subs = [
      repo.watchApplications().listen((r) {
        _apps = r;
        _loaded |= 1;
        _index();
      }),
      repo.watchRounds().listen((r) {
        _allRounds = r;
        _loaded |= 2;
        _index();
      }),
    ];
    _clock.minutes.addListener(_onMinute);
  }

  final OjasClock _clock;
  final InterviewRepository repo;
  late final List<StreamSubscription<Object?>> _subs;
  late DateTime _day;
  int _loaded = 0;

  List<ApplicationRow> _apps = const [];
  List<RoundRow> _allRounds = const [];
  Map<String, ApplicationRow> _appById = {};
  Map<String, List<RoundRow>> _roundsByApp = {};

  /// Every application, in its order within its stage.
  List<ApplicationRow> applications = const [];

  /// Every round of those applications: by time, rounds without one last.
  List<RoundRow> rounds = const [];

  /// Ticks on the last-minute checklists, by round (kept while the app runs).
  final _checked = <String, Set<int>>{};

  bool get loaded => _loaded == 3;
  DateTime get today => _day;

  void _onMinute() {
    final d = dayOf(_clock.minutes.value);
    if (d == _day) return;
    _day = d;
    notifyListeners();
  }

  void _index() {
    applications = _apps;
    _appById = {for (final a in _apps) a.id: a};
    final far = DateTime(9999);
    rounds = [for (final r in _allRounds) if (_appById.containsKey(r.applicationId)) r]..sort((a, b) {
        final t = (a.at ?? far).compareTo(b.at ?? far);
        return t != 0 ? t : a.createdAt.compareTo(b.createdAt);
      });
    _roundsByApp = {};
    for (final r in rounds) {
      (_roundsByApp[r.applicationId] ??= []).add(r);
    }
    notifyListeners();
  }

  // ---- Reading ----

  ApplicationRow? applicationById(String? id) => id == null ? null : _appById[id];

  RoundRow? roundById(String? id) => id == null ? null : rounds.where((r) => r.id == id).firstOrNull;

  /// An application's rounds, by time (rounds without one last).
  List<RoundRow> roundsOf(String applicationId) => _roundsByApp[applicationId] ?? const [];

  /// Applications at [stage], in your order.
  List<ApplicationRow> inStage(AppStage stage) => [for (final a in applications) if (a.stage == stage) a];

  Map<AppStage, int> get counts => stageCounts(applications);

  /// Sent and waiting on a decision.
  int get activeCount => applications.where((a) => a.stage.isActive).length;

  /// Offers in hand or taken.
  int get offerCount => applications.where((a) => a.stage.isOffer).length;

  ResponseStats get response => responseStats(applications, rounds);

  /// Rounds to come or under way, soonest first.
  List<ScheduledRound> upcoming(DateTime now) => upcomingRounds(rounds, applications, now);

  ScheduledRound? next(DateTime now) => nextRound(rounds, applications, now);

  /// Rounds this week (Monday to Sunday), done or to come.
  int roundsThisWeek(DateTime now) => roundsInWeek(rounds, now).length;

  /// The round for the Today card, if one is today or tomorrow.
  ScheduledRound? forToday(DateTime now) => roundForToday(rounds, applications, now);

  /// Other rounds today or tomorrow besides [shown].
  int moreSoon(DateTime now, ScheduledRound shown) =>
      upcoming(now).where((s) => s.round.id != shown.round.id && daysBetween(now, s.at) <= 1).length;

  List<ApplicationRow> stale(DateTime now) => staleApplications(applications, rounds, now);

  NextStep nextStepOf(ApplicationRow a, DateTime now) => nextStep(a, roundsOf(a.id), now);

  /// Whole days since anything happened on [a].
  int idleDays(ApplicationRow a, DateTime now) => daysBetween(lastActivity(a, roundsOf(a.id), now), now);

  /// Reminders before upcoming rounds, for the alert planner.
  List<RoundReminder> reminders(DateTime now) => roundReminders(rounds, applications, now);

  // ---- Applications ----

  /// Room left between neighbours in a stage, so moving an application
  /// rewrites only its own row. Rewriting a row stamps its updatedAt, and
  /// that would make every application in the stage look freshly updated.
  static const positionGap = 1024;

  /// A place at the top of [stage]'s list.
  int _topOf(AppStage stage, {String? except}) {
    final positions = [
      for (final a in applications)
        if (a.stage == stage && a.id != except) a.position,
    ];
    return positions.isEmpty ? 0 : positions.reduce((x, y) => x < y ? x : y) - positionGap;
  }

  JobApplicationsCompanion _values(ApplicationDraft d) => JobApplicationsCompanion(
        company: Value(d.company),
        role: Value(d.role),
        stage: Value(d.stage),
        appliedDay: Value(d.appliedDay),
        link: Value(d.link),
        source: Value(d.source),
        location: Value(d.location),
        notes: Value(d.notes),
        trackId: Value(d.trackId),
      );

  /// Adds an application at the top of its stage; returns its id.
  Future<String> addApplication(ApplicationDraft draft) {
    final d = draft.tidy;
    return repo.addApplication(_values(d).copyWith(position: Value(_topOf(d.stage))));
  }

  /// Saves changes; a new stage puts it at the top of that stage.
  Future<void> updateApplication(ApplicationRow a, ApplicationDraft draft) {
    final d = draft.tidy;
    final moved = d.stage != a.stage;
    return repo.updateApplication(
      a.id,
      _values(d).copyWith(position: moved ? Value(_topOf(d.stage, except: a.id)) : const Value.absent()),
    );
  }

  /// Moves an application to [stage], at the top of its list. Leaving the
  /// wishlist without an applied date dates it today.
  Future<void> setStage(ApplicationRow a, AppStage stage) {
    if (stage == a.stage) return Future.value();
    final dateIt = a.appliedDay == null && a.stage == AppStage.wishlist && stage != AppStage.wishlist;
    return repo.updateApplication(
      a.id,
      JobApplicationsCompanion(
        stage: Value(stage),
        position: Value(_topOf(stage, except: a.id)),
        appliedDay: dateIt ? Value(dateKey(_clock.now)) : const Value.absent(),
      ),
    );
  }

  /// Moves an application up (negative [delta]) or down within its stage.
  /// Only the moved application gets a new position, between its new
  /// neighbours, so the others keep their "updated" day; the stage is
  /// spaced out again only when there is no room left between them.
  Future<void> moveApplication(ApplicationRow a, int delta) async {
    final list = inStage(a.stage);
    final i = list.indexWhere((x) => x.id == a.id), j = i + delta;
    if (i < 0 || j < 0 || j >= list.length) return;
    final moved = list.removeAt(i);
    list.insert(j, moved);
    final before = j > 0 ? list[j - 1].position : null;
    final after = j < list.length - 1 ? list[j + 1].position : null;
    final int? position = switch ((before, after)) {
      (null, final hi?) => hi - positionGap,
      (final lo?, null) => lo + positionGap,
      (final lo?, final hi?) when hi - lo >= 2 => lo + (hi - lo) ~/ 2,
      _ => null,
    };
    if (position != null) {
      await repo.updateApplication(moved.id, JobApplicationsCompanion(position: Value(position)));
      return;
    }
    await repo.updateApplications({
      for (final (k, x) in list.indexed)
        if (x.position != k * positionGap) x.id: JobApplicationsCompanion(position: Value(k * positionGap)),
    });
  }

  /// Soft-deletes an application with its rounds; returns the time used,
  /// for [restoreApplication].
  Future<DateTime> deleteApplication(ApplicationRow a) => repo.deleteApplication(a.id);

  Future<void> restoreApplication(String id, DateTime at) => repo.restoreApplication(id, at);

  // ---- Rounds ----

  InterviewRoundsCompanion _roundValues(RoundDraft d) => InterviewRoundsCompanion(
        kind: Value(d.kind),
        at: Value(d.at),
        durationMin: Value(d.durationMin),
        result: Value(d.result),
        topics: Value(d.topics),
        withWhom: Value(d.withWhom),
        link: Value(d.link),
        notes: Value(d.notes),
      );

  /// Adds a round to [app]. The first round moves an application that is
  /// not yet in interviews there; [moveTo] (from the round's result) moves
  /// it on instead. Returns the round's id and the stage it moved to, if any.
  Future<({String id, AppStage? movedTo})> addRound(ApplicationRow app, RoundDraft draft, {AppStage? moveTo}) async {
    final a = applicationById(app.id) ?? app;
    final first = await repo.roundCount(a.id) == 0;
    final id = await repo.addRound(_roundValues(draft.tidy).copyWith(applicationId: Value(a.id)));
    final stage = moveTo ?? (first && a.stage.index < AppStage.interviewing.index ? AppStage.interviewing : null);
    if (stage == null || stage == a.stage) return (id: id, movedTo: null);
    await setStage(a, stage);
    return (id: id, movedTo: stage);
  }

  /// Saves changes to a round; [moveTo] also moves its application.
  Future<void> updateRound(RoundRow r, RoundDraft draft, {AppStage? moveTo}) async {
    await repo.updateRound(r.id, _roundValues(draft.tidy));
    await _moveFor(r, moveTo);
  }

  /// Marks how a round went; [moveTo] also moves its application.
  Future<void> setRoundResult(RoundRow r, RoundResult result, {AppStage? moveTo}) async {
    await repo.updateRound(r.id, InterviewRoundsCompanion(result: Value(result)));
    await _moveFor(r, moveTo);
  }

  Future<void> _moveFor(RoundRow r, AppStage? stage) async {
    final a = applicationById(r.applicationId);
    if (a != null && stage != null) await setStage(a, stage);
  }

  Future<void> deleteRound(RoundRow r) => repo.deleteRound(r.id);

  Future<void> restoreRound(String id) => repo.restoreRound(id);

  // ---- Last-minute checklist ----

  /// The checklist items ticked for [roundId].
  Set<int> checked(String roundId) => _checked[roundId] ?? const {};

  void toggleCheck(String roundId, int item) {
    final set = _checked[roundId] ??= {};
    if (!set.remove(item)) set.add(item);
    notifyListeners();
  }

  @override
  void dispose() {
    _clock.minutes.removeListener(_onMinute);
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

/// Puts the [InterviewsController] where the interview screens and cards can
/// find it.
class InterviewsScope extends InheritedNotifier<InterviewsController> {
  const InterviewsScope({super.key, required InterviewsController controller, required super.child})
      : super(notifier: controller);

  /// Returns the controller without rebuilding on changes; listen explicitly.
  static InterviewsController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<InterviewsScope>()!.notifier!;

  /// Like [of], for cards that may be shown before the feature is wired in.
  static InterviewsController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<InterviewsScope>()?.notifier;
}
