import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../data/repositories.dart';
import '../../domain/prep.dart';
import '../../domain/prep_import.dart';
import '../../domain/prep_library.dart';
import '../../domain/prep_types.dart';
import '../../domain/schedule_types.dart';

/// How far a track has got.
class TrackProgress {
  const TrackProgress(this.done, this.total);

  final int done;
  final int total;

  int get left => total - done;
  double get frac => total == 0 ? 0 : done / total;
  bool get complete => total > 0 && done == total;
}

/// What a notes import did.
class NotesImportResult {
  const NotesImportResult({required this.lessons, required this.added, required this.updated, required this.unmatched});

  final int lessons;
  final int added;
  final int updated;
  final List<String> unmatched;
}

/// Study tracks, lessons, revision cards, focus time, practice and scores,
/// plus the focus break timer.
class PrepController extends ChangeNotifier {
  PrepController(OjasDatabase db, this._clock) : repo = PrepRepository(db) {
    _day = dayOf(_clock.minutes.value);
    final since = dateKey(_day.subtract(const Duration(days: 400)));
    _subs = [
      repo.watchTracks().listen((r) {
        tracks = r;
        _loaded |= 1;
        _index();
      }),
      repo.watchModules().listen((r) {
        _modules = r;
        _loaded |= 2;
        _index();
      }),
      repo.watchLessons().listen((r) {
        _lessons = r;
        _loaded |= 4;
        _index();
      }),
      repo.watchCards().listen((r) {
        _cards = r;
        _loaded |= 8;
        _index();
      }),
      repo.watchFocus(since).listen((r) {
        focus = r;
        _loaded |= 16;
        _indexFocus();
      }),
      repo.watchPractice().listen((r) {
        practice = r;
        _loaded |= 32;
        notifyListeners();
      }),
      repo.watchScores().listen((r) {
        scores = r;
        _loaded |= 64;
        notifyListeners();
      }),
    ];
    _clock.minutes.addListener(_onMinute);
  }

  final OjasClock _clock;
  final PrepRepository repo;
  late final List<StreamSubscription<Object?>> _subs;
  late DateTime _day;
  int _loaded = 0;

  List<PrepTrackRow> tracks = const [];
  List<PrepModuleRow> _modules = const [];
  List<PrepLessonRow> _lessons = const [];
  List<PrepCardRow> _cards = const [];
  List<FocusRow> focus = const [];
  List<PracticeRow> practice = const [];
  List<PrepScoreRow> scores = const [];

  Map<String, PrepTrackRow> _trackById = {};
  Map<String, PrepModuleRow> _moduleById = {};
  Map<String, PrepLessonRow> _lessonById = {};
  Map<String, List<PrepModuleRow>> _modulesByTrack = {};
  Map<String, List<PrepLessonRow>> _lessonsByModule = {};
  Map<String, List<PrepCardRow>> _cardsByLesson = {};

  /// Finished focus minutes by day ("yyyy-mm-dd").
  Map<String, int> _minutesByDay = {};

  bool get loaded => _loaded == 127;
  DateTime get today => _day;
  String get todayKey => dateKey(_day);

  void _onMinute() {
    final d = dayOf(_clock.minutes.value);
    if (d == _day) return;
    _day = d;
    notifyListeners();
  }

  void _index() {
    _trackById = {for (final t in tracks) t.id: t};
    _moduleById = {for (final m in _modules) if (_trackById.containsKey(m.trackId)) m.id: m};
    _modulesByTrack = {};
    for (final m in _moduleById.values) {
      (_modulesByTrack[m.trackId] ??= []).add(m);
    }
    _lessonById = {};
    _lessonsByModule = {};
    for (final l in _lessons) {
      if (!_moduleById.containsKey(l.moduleId)) continue;
      _lessonById[l.id] = l;
      (_lessonsByModule[l.moduleId] ??= []).add(l);
    }
    _cardsByLesson = {};
    for (final c in _cards) {
      if (_lessonById.containsKey(c.lessonId)) (_cardsByLesson[c.lessonId] ??= []).add(c);
    }
    notifyListeners();
    if (loaded) _settleTracks();
  }

  void _indexFocus() {
    _minutesByDay = {};
    for (final f in focus) {
      if (f.endedAt == null) continue;
      _minutesByDay[f.day] = (_minutesByDay[f.day] ?? 0) + (focusSeconds(f, f.endedAt!) / 60).round();
    }
    notifyListeners();
  }

  /// A finished track is marked done, and the next one in line starts.
  bool _settling = false;
  Future<void> _settleTracks() async {
    if (_settling) return;
    final finished = [
      for (final t in tracks)
        if (t.status != TrackStatus.done && progressOf(t.id).complete) t,
    ];
    if (finished.isEmpty) return;
    _settling = true;
    try {
      for (final t in finished) {
        await repo.updateTrack(t.id, const PrepTracksCompanion(status: Value(TrackStatus.done)));
      }
      final stillActive = tracks.any((t) => t.status == TrackStatus.active && !finished.contains(t));
      final next = tracks.where((t) => t.status == TrackStatus.next).firstOrNull;
      if (!stillActive && next != null) {
        await repo.updateTrack(next.id, const PrepTracksCompanion(status: Value(TrackStatus.active)));
      }
    } finally {
      _settling = false;
    }
  }

  // ---- Tracks, modules and lessons ----

  PrepTrackRow? trackById(String? id) => id == null ? null : _trackById[id];
  PrepModuleRow? moduleById(String? id) => id == null ? null : _moduleById[id];
  PrepLessonRow? lessonById(String? id) => id == null ? null : _lessonById[id];

  List<PrepTrackRow> get activeTracks => [for (final t in tracks) if (t.status == TrackStatus.active) t];

  /// The track your study time goes to by default.
  PrepTrackRow? get currentTrack => activeTracks.firstOrNull;

  /// Active tracks first, then those up next, then finished ones.
  List<PrepTrackRow> get orderedTracks => [...tracks]..sort((a, b) {
      final s = a.status.index.compareTo(b.status.index);
      return s != 0 ? s : a.position.compareTo(b.position);
    });

  List<PrepModuleRow> modulesOf(String trackId) => _modulesByTrack[trackId] ?? const [];
  List<PrepLessonRow> lessonsOf(String moduleId) => _lessonsByModule[moduleId] ?? const [];

  /// Every item of a track, in order.
  List<PrepLessonRow> itemsOf(String trackId) => [for (final m in modulesOf(trackId)) ...lessonsOf(m.id)];

  List<PrepCardRow> cardsOf(String lessonId) => _cardsByLesson[lessonId] ?? const [];

  /// The pages of a track's notes: its items with notes or cards, in order.
  List<PrepLessonRow> notePagesOf(String trackId) =>
      [for (final l in itemsOf(trackId)) if (l.notes != null || cardsOf(l.id).isNotEmpty) l];

  /// The track whose notes to offer: the current one if it has notes,
  /// else the first that does.
  PrepTrackRow? get notesTrack {
    final current = currentTrack;
    if (current != null && notePagesOf(current.id).isNotEmpty) return current;
    return orderedTracks.where((t) => notePagesOf(t.id).isNotEmpty).firstOrNull;
  }
  int get cardCount => _cardsByLesson.values.fold(0, (n, c) => n + c.length);

  TrackProgress progressOf(String trackId) {
    final items = itemsOf(trackId);
    return TrackProgress(items.where((l) => l.doneAt != null).length, items.length);
  }

  /// The first item not done yet.
  PrepLessonRow? currentLesson(String trackId) => itemsOf(trackId).where((l) => l.doneAt == null).firstOrNull;

  /// What to study next: the current lesson of the current track.
  PrepLessonRow? get nextUp {
    final t = currentTrack;
    return t == null ? null : currentLesson(t.id);
  }

  int moduleNo(PrepLessonRow l) => modulesOf(l.trackId).indexWhere((m) => m.id == l.moduleId) + 1;
  int itemNo(PrepLessonRow l) => lessonsOf(l.moduleId).indexWhere((x) => x.id == l.id) + 1;

  /// "Module 2 · Lesson 4", or "Module 2 · Project".
  String placeOf(PrepLessonRow l) =>
      'Module ${moduleNo(l)} · ${l.kind == LessonKind.lesson ? 'Lesson ${itemNo(l)}' : l.kind.label}';

  List<OutlineItem> outlineOf(String trackId) => [
        for (final (mi, m) in modulesOf(trackId).indexed)
          for (final (li, l) in lessonsOf(m.id).indexed)
            OutlineItem(
              moduleNo: mi + 1,
              moduleTitle: m.title,
              itemNo: li + 1,
              title: l.title,
              kind: l.kind,
              ticks: l.ticks,
              done: l.doneAt != null,
            ),
      ];

  OutlineItem? outlineItem(PrepLessonRow l) {
    final m = moduleById(l.moduleId);
    if (m == null) return null;
    return OutlineItem(
      moduleNo: moduleNo(l),
      moduleTitle: m.title,
      itemNo: itemNo(l),
      title: l.title,
      kind: l.kind,
      ticks: l.ticks,
      done: l.doneAt != null,
    );
  }

  /// A message for your AI tutor to teach [l] (or the next lesson).
  String promptFor(PrepLessonRow l) {
    final t = trackById(l.trackId)!;
    return lessonPrompt(t.name, outlineOf(t.id), outlineItem(l)!, style: t.teachingStyle);
  }

  String progressFor(String trackId) => progressText(trackById(trackId)!.name, outlineOf(trackId));

  /// Lessons finished per week on a track, leaving out what was ticked
  /// while setting it up.
  double paceOf(String trackId) {
    final t = trackById(trackId);
    if (t == null) return 0;
    final since = t.createdAt.add(const Duration(minutes: 10));
    return pacePerWeek([
      for (final l in itemsOf(trackId))
        if (l.doneAt case final d? when d.isAfter(since)) d,
    ], _clock.now);
  }

  /// When a track will be finished at your pace (three a week until you have one).
  DateTime forecastOf(String trackId) {
    final pace = paceOf(trackId);
    return forecastFinish(progressOf(trackId).left, pace > 0 ? pace : defaultPacePerWeek, _day);
  }

  Future<String> _createTrack({
    required String name,
    required String iconKey,
    String? templateKey,
    required List<(String, List<(String, LessonKind, bool)>)> modules,
  }) async {
    final now = _clock.now;
    final doneCount = modules.fold(0, (n, m) => n + m.$2.where((i) => i.$3).length);
    final reviews = staggeredReviews(now, doneCount);
    var r = 0;
    return repo.createTrack(
      PrepTracksCompanion.insert(
        name: name.substring(0, math.min(60, name.length)),
        iconKey: Value(iconKey),
        templateKey: Value(templateKey),
        status: activeTracks.isEmpty ? TrackStatus.active : TrackStatus.next,
        position: Value(tracks.fold(0, (p, t) => math.max(p, t.position + 1))),
      ),
      [
        for (final (title, items) in modules)
          (
            title.substring(0, math.min(120, title.length)),
            [
              for (final (t, kind, done) in items)
                PrepLessonsCompanion.insert(
                  moduleId: '',
                  trackId: '',
                  position: 0,
                  title: t.substring(0, math.min(160, t.length)),
                  kind: kind,
                  ticks: Value(done ? Ticks.all : 0),
                  doneAt: Value(done ? now : null),
                  // Already learned before tracking: revise them a couple a day.
                  revStep: Value(done ? 1 : 0),
                  nextReview: Value(done && kind == LessonKind.lesson ? reviews[r++] : null),
                ),
            ]
          ),
      ],
    );
  }

  /// Adds a ready-made track. Items before [startAt] (in order) are ticked
  /// as done: where you already are.
  Future<String> addTemplate(TrackTemplate t, {int startAt = 0}) {
    var i = 0;
    return _createTrack(
      name: t.name,
      iconKey: t.iconKey,
      templateKey: t.key,
      modules: [
        for (final m in t.modules)
          (
            m.title,
            [
              for (final item in m.items)
                if (templateItem(item) case (final title, final kind)) (title, kind, i++ < startAt),
            ]
          ),
      ],
    );
  }

  /// Adds a track from an imported roadmap.
  Future<String> addRoadmap(String name, List<ParsedModule> modules, {String iconKey = 'book'}) => _createTrack(
        name: name.trim().isEmpty ? 'My roadmap' : name.trim(),
        iconKey: iconKey,
        modules: [
          for (final m in modules) (m.title, [for (final i in m.items) (i.title, i.kind, i.done)]),
        ],
      );

  /// Imports a roadmap into an existing track: matching modules and items
  /// keep their progress (titles update), new ones are added. Returns how
  /// many items were added.
  Future<int> mergeRoadmap(String trackId, List<ParsedModule> parsed) async {
    final now = _clock.now;
    var added = 0;
    final existing = modulesOf(trackId);
    final changes = <String, PrepLessonsCompanion>{};
    for (final (pi, pm) in parsed.indexed) {
      PrepModuleRow? module;
      var best = 0.6;
      for (final m in existing) {
        final s = titleSimilarity(m.title, pm.title);
        if (s >= best) {
          best = s;
          module = m;
        }
      }
      module ??= pi < existing.length && titleSimilarity(existing[pi].title, pm.title) > 0 ? existing[pi] : null;
      final String moduleId;
      var items = <PrepLessonRow>[];
      if (module == null) {
        moduleId = await repo.addModule(PrepModulesCompanion.insert(
          trackId: trackId,
          position: existing.length + pi,
          title: pm.title.substring(0, math.min(120, pm.title.length)),
        ));
      } else {
        moduleId = module.id;
        items = lessonsOf(module.id);
      }
      var position = items.length;
      for (final item in pm.items) {
        PrepLessonRow? match;
        var score = 0.8;
        for (final l in items) {
          final s = titleSimilarity(l.title, item.title);
          if (s >= score) {
            score = s;
            match = l;
          }
        }
        if (match == null) {
          await repo.addLesson(PrepLessonsCompanion.insert(
            moduleId: moduleId,
            trackId: trackId,
            position: position++,
            title: item.title.substring(0, math.min(160, item.title.length)),
            kind: item.kind,
            ticks: Value(item.done ? Ticks.all : 0),
            doneAt: Value(item.done ? now : null),
          ));
          added++;
        } else if (match.title != item.title || (item.done && match.doneAt == null)) {
          changes[match.id] = PrepLessonsCompanion(
            title: Value(item.title.substring(0, math.min(160, item.title.length))),
            ticks: item.done && match.doneAt == null ? Value(match.ticks | Ticks.done) : const Value.absent(),
            doneAt: item.done && match.doneAt == null ? Value(now) : const Value.absent(),
          );
        }
      }
    }
    await repo.updateLessons(changes);
    return added;
  }

  /// Sets where you are on a track: everything before [lesson] is done (and
  /// spread out for revision), everything from it on is not.
  Future<void> setCurrent(String trackId, PrepLessonRow lesson) async {
    final now = _clock.now;
    final items = itemsOf(trackId);
    final at = items.indexWhere((l) => l.id == lesson.id);
    if (at < 0) return;
    final reviews = staggeredReviews(now, at);
    final changes = <String, PrepLessonsCompanion>{};
    for (final (i, l) in items.indexed) {
      if (i < at && l.doneAt == null) {
        changes[l.id] = PrepLessonsCompanion(
          ticks: const Value(Ticks.all),
          doneAt: Value(now),
          revStep: const Value(1),
          nextReview: Value(l.kind == LessonKind.lesson ? reviews[i] : null),
        );
      } else if (i >= at && (l.doneAt != null || l.ticks != 0)) {
        changes[l.id] = const PrepLessonsCompanion(
          ticks: Value(0),
          doneAt: Value(null),
          revStep: Value(0),
          nextReview: Value(null),
        );
      }
    }
    await repo.updateLessons(changes);
  }

  /// Changes a lesson's ticks. Learned and practised together finish it,
  /// which starts its revision schedule; taking one away reopens it.
  Future<void> setTicks(PrepLessonRow l, int ticks) {
    final now = _clock.now;
    final done = l.kind == LessonKind.lesson ? doneByTicks(ticks) : l.doneAt != null;
    return repo.updateLesson(
      l.id,
      PrepLessonsCompanion(
        ticks: Value(ticks),
        doneAt: Value(done ? (l.doneAt ?? now) : null),
        revStep: Value(done ? l.revStep : 0),
        nextReview: Value(done ? (l.nextReview ?? (l.kind == LessonKind.lesson ? reviewDayAfter(now, 0) : null)) : null),
      ),
    );
  }

  Future<void> toggleTick(PrepLessonRow l, int tick) => setTicks(l, l.ticks ^ tick);

  /// Ticks an item off (or opens it again).
  Future<void> setDone(PrepLessonRow l, bool done) {
    if (l.kind == LessonKind.lesson) return setTicks(l, done ? l.ticks | Ticks.done : l.ticks & ~Ticks.done);
    return repo.updateLesson(
      l.id,
      PrepLessonsCompanion(ticks: Value(done ? Ticks.all : 0), doneAt: Value(done ? _clock.now : null)),
    );
  }

  Future<void> renameTrack(PrepTrackRow t, String name) =>
      repo.updateTrack(t.id, PrepTracksCompanion(name: Value(name.trim().substring(0, math.min(60, name.trim().length)))));

  Future<void> setTrackStatus(PrepTrackRow t, TrackStatus status) =>
      repo.updateTrack(t.id, PrepTracksCompanion(status: Value(status)));

  Future<void> setTargetDay(PrepTrackRow t, DateTime? day) =>
      repo.updateTrack(t.id, PrepTracksCompanion(targetDay: Value(day == null ? null : dateKey(day))));

  Future<void> setTeachingStyle(PrepTrackRow t, String? style) => repo.updateTrack(
      t.id, PrepTracksCompanion(teachingStyle: Value(style == null || style.trim().isEmpty ? null : style.trim())));

  /// Moves a track up or down in its group's order.
  Future<void> moveTrack(PrepTrackRow t, int delta) async {
    final list = orderedTracks;
    final i = list.indexOf(t), j = i + delta;
    if (i < 0 || j < 0 || j >= list.length) return;
    list.insert(j, list.removeAt(i));
    for (final (k, x) in list.indexed) {
      if (x.position != k) await repo.updateTrack(x.id, PrepTracksCompanion(position: Value(k)));
    }
  }

  Future<DateTime> deleteTrack(PrepTrackRow t) => repo.deleteTrack(t.id);
  Future<void> restoreTrack(String id, DateTime at) => repo.restoreTrack(id, at);

  Future<String> addModule(String trackId, String title) => repo.addModule(PrepModulesCompanion.insert(
        trackId: trackId,
        position: modulesOf(trackId).fold(0, (p, m) => math.max(p, m.position + 1)),
        title: title.trim().substring(0, math.min(120, title.trim().length)),
      ));

  Future<void> renameModule(PrepModuleRow m, String title) =>
      repo.updateModule(m.id, PrepModulesCompanion(title: Value(title.trim().substring(0, math.min(120, title.trim().length)))));

  Future<void> deleteModule(PrepModuleRow m) => repo.deleteModule(m.id);

  Future<String> addLesson(String moduleId, String title, {LessonKind? kind}) {
    final m = moduleById(moduleId)!;
    final t = title.trim().substring(0, math.min(160, title.trim().length));
    return repo.addLesson(PrepLessonsCompanion.insert(
      moduleId: moduleId,
      trackId: m.trackId,
      position: lessonsOf(moduleId).fold(0, (p, l) => math.max(p, l.position + 1)),
      title: t,
      kind: kind ?? guessLessonKind(t),
    ));
  }

  Future<void> editLesson(PrepLessonRow l, {String? title, LessonKind? kind, String? link, bool clearLink = false}) =>
      repo.updateLesson(
        l.id,
        PrepLessonsCompanion(
          title: title == null ? const Value.absent() : Value(title.trim().substring(0, math.min(160, title.trim().length))),
          kind: kind == null ? const Value.absent() : Value(kind),
          link: clearLink ? const Value(null) : (link == null ? const Value.absent() : Value(link.trim())),
        ),
      );

  Future<void> deleteLesson(PrepLessonRow l) => repo.deleteLesson(l.id);
  Future<void> restoreLesson(String id) => repo.restoreLesson(id);

  /// Moves a lesson up or down within its module.
  Future<void> moveLesson(PrepLessonRow l, int delta) async {
    final list = [...lessonsOf(l.moduleId)];
    final i = list.indexWhere((x) => x.id == l.id), j = i + delta;
    if (i < 0 || j < 0 || j >= list.length) return;
    list.insert(j, list.removeAt(i));
    await repo.updateLessons({
      for (final (k, x) in list.indexed)
        if (x.position != k) x.id: PrepLessonsCompanion(position: Value(k)),
    });
  }

  // ---- Notes and revision ----

  /// Reads your notes file into a track: each lesson gets its notes and
  /// interview cards (matched by question, so importing again only adds
  /// what is new), and "Notes saved" / "Interview Q&A" are ticked.
  Future<NotesImportResult> importNotes(String trackId, String md) async {
    final match = matchNotes(parseNotes(md), [
      for (final m in modulesOf(trackId)) OutlineModule([for (final l in lessonsOf(m.id)) (l.id, l.title, l.kind)]),
    ]);
    final lessonChanges = <String, PrepLessonsCompanion>{};
    for (final id in {...match.notes.keys, ...match.cards.keys}) {
      final l = lessonById(id)!;
      final notes = match.notes[id];
      lessonChanges[id] = PrepLessonsCompanion(
        notes: notes == null ? const Value.absent() : Value(notes.join('\n\n')),
        ticks: Value(l.ticks | (notes == null ? 0 : Ticks.notes) | ((match.cards[id] ?? const []).isEmpty ? 0 : Ticks.qa)),
      );
    }
    await repo.updateLessons(lessonChanges);
    final added = <PrepCardsCompanion>[];
    final updated = <String, PrepCardsCompanion>{};
    for (final e in match.cards.entries) {
      final existing = {for (final c in cardsOf(e.key)) questionKey(c.question): c};
      var position = existing.length;
      final seen = <String>{};
      for (final card in e.value) {
        final key = questionKey(card.question);
        if (!seen.add(key)) continue;
        final old = existing[key];
        if (old == null) {
          added.add(PrepCardsCompanion.insert(
              lessonId: e.key, position: position++, question: card.question, answer: card.answer));
        } else if (old.answer != card.answer || old.question != card.question) {
          updated[old.id] = PrepCardsCompanion(question: Value(card.question), answer: Value(card.answer));
        }
      }
    }
    await repo.addCards(added);
    await repo.updateCards(updated);
    return NotesImportResult(
      lessons: lessonChanges.length,
      added: added.length,
      updated: updated.length,
      unmatched: match.unmatched,
    );
  }

  /// Finished lessons due for revision today (or earlier), most overdue first.
  List<PrepLessonRow> get dueLessons {
    final key = todayKey;
    final order = {for (final (i, t) in orderedTracks.indexed) t.id: i};
    return [
      for (final l in _lessonById.values)
        if (l.doneAt != null && l.nextReview != null && l.nextReview!.compareTo(key) <= 0) l,
    ]..sort((a, b) {
        final d = a.nextReview!.compareTo(b.nextReview!);
        if (d != 0) return d;
        final t = (order[a.trackId] ?? 0).compareTo(order[b.trackId] ?? 0);
        if (t != 0) return t;
        final m = moduleNo(a).compareTo(moduleNo(b));
        return m != 0 ? m : a.position.compareTo(b.position);
      });
  }

  /// How many finished lessons are due for revision by [dayKey], and about
  /// how long they take (for alerts on coming days).
  (int, int) revisionLoadBy(String dayKey) {
    final due = [
      for (final l in _lessonById.values)
        if (l.doneAt != null && l.nextReview != null && l.nextReview!.compareTo(dayKey) <= 0) l,
    ];
    return (due.length, revisionMinutes(due));
  }

  /// The next lesson to come back after today, if none is due.
  PrepLessonRow? get nextReviewLesson {
    final key = todayKey;
    return ([
      for (final l in _lessonById.values)
        if (l.doneAt != null && l.nextReview != null && l.nextReview!.compareTo(key) > 0) l,
    ]..sort((a, b) => a.nextReview!.compareTo(b.nextReview!)))
        .firstOrNull;
  }

  /// About how long revising these takes: 20 seconds a card, a minute at least each.
  int revisionMinutes(Iterable<PrepLessonRow> lessons) =>
      lessons.fold(0, (n, l) => n + math.max(1, (cardsOf(l.id).length * 20 / 60).ceil()));

  /// A lesson's cards for revision: missed first, then shaky, then new, then the rest.
  List<PrepCardRow> cardsForReview(String lessonId) {
    int rank(PrepCardRow c) => switch (c.lastResult) {
          Recall.missed => 0,
          Recall.shaky => 1,
          null => 2,
          Recall.gotIt => 3,
        };
    return [...cardsOf(lessonId)]..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.position.compareTo(b.position);
      });
  }

  /// Records a revision: each card's result (or one result for a lesson
  /// without cards) moves the lesson along its schedule.
  Future<void> reviewLesson(PrepLessonRow l, Map<String, Recall> results, {Recall? overall}) async {
    final now = _clock.now;
    int count(Recall r) => results.values.where((x) => x == r).length + (overall == r ? 1 : 0);
    final step = nextRevisionStep(l.revStep, got: count(Recall.gotIt), shaky: count(Recall.shaky), missed: count(Recall.missed));
    final cards = {for (final c in cardsOf(l.id)) c.id: c};
    await repo.updateCards({
      for (final e in results.entries)
        if (cards[e.key] case final c?)
          e.key: PrepCardsCompanion(
            lastResult: Value(e.value),
            reviewedAt: Value(now),
            missedCount: Value(c.missedCount + (e.value == Recall.missed ? 1 : 0)),
          ),
    });
    await repo.updateLesson(l.id, PrepLessonsCompanion(revStep: Value(step), nextReview: Value(reviewDayAfter(now, step))));
  }

  // ---- Focus time ----

  /// The focus block running now, if any.
  FocusRow? get live => focus.where((f) => f.endedAt == null).lastOrNull;
  bool get paused => live?.pausedAt != null;

  /// Seconds left in the live block (negative once it runs over).
  int secondsLeft(DateTime now) {
    final f = live;
    return f == null ? 0 : f.plannedMin * 60 - focusSeconds(f, now);
  }

  FocusRow? focusById(String id) => focus.where((f) => f.id == id).firstOrNull;

  /// Minutes studied on [day], including the live block.
  int minutesOn(DateTime day, {DateTime? now}) {
    final key = dateKey(day);
    final f = live;
    final liveMin = f != null && f.day == key ? focusSeconds(f, now ?? _clock.now) ~/ 60 : 0;
    return (_minutesByDay[key] ?? 0) + liveMin;
  }

  int minutesToday({DateTime? now}) => minutesOn(_day, now: now);

  int get streak => studyStreak({..._minutesByDay, todayKey: minutesToday()}, _day);

  /// Minutes studied from [from] to [to] (whole days).
  int minutesBetween(DateTime from, DateTime to) {
    var n = 0;
    for (var d = dayOf(from); !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) {
      n += minutesOn(d);
    }
    return n;
  }

  /// Focus blocks and logged time, newest first.
  List<FocusRow> get history => [for (final f in focus.reversed) if (f.endedAt != null) f];

  int minutesFor(String lessonId) =>
      focus.where((f) => f.lessonId == lessonId && f.endedAt != null).fold(0, (n, f) => n + focusSeconds(f, f.endedAt!) ~/ 60);

  int minutesForTrack(String trackId) =>
      focus.where((f) => f.trackId == trackId && f.endedAt != null).fold(0, (n, f) => n + focusSeconds(f, f.endedAt!) ~/ 60);

  /// Starts a focus block on [lesson] (or returns the live one).
  Future<String> startFocus({PrepLessonRow? lesson, FocusMode mode = FocusMode.learn, int minutes = 50}) async {
    final f = live;
    if (f != null) return f.id;
    skipBreak();
    final now = _clock.now;
    return repo.addFocus(FocusSessionsCompanion.insert(
      day: dateKey(now),
      trackId: Value(lesson?.trackId ?? currentTrack?.id),
      lessonId: Value(lesson?.id),
      mode: mode,
      startedAt: now,
      plannedMin: minutes,
    ));
  }

  Future<void> pauseFocus() async {
    final f = live;
    if (f == null || f.pausedAt != null) return;
    await repo.updateFocus(f.id, FocusSessionsCompanion(pausedAt: Value(_clock.now)));
  }

  Future<void> resumeFocus() async {
    final f = live;
    final at = f?.pausedAt;
    if (f == null || at == null) return;
    await repo.updateFocus(
      f.id,
      FocusSessionsCompanion(pausedSec: Value(f.pausedSec + _clock.now.difference(at).inSeconds), pausedAt: const Value(null)),
    );
  }

  Future<void> extendFocus(int minutes) async {
    final f = live;
    if (f == null) return;
    await repo.updateFocus(f.id, FocusSessionsCompanion(plannedMin: Value(f.plannedMin + minutes)));
  }

  /// Switches what the live block is about.
  Future<void> setFocusLesson(PrepLessonRow? lesson, FocusMode mode) async {
    final f = live;
    if (f == null) return;
    await repo.updateFocus(
      f.id,
      FocusSessionsCompanion(lessonId: Value(lesson?.id), trackId: Value(lesson?.trackId ?? f.trackId), mode: Value(mode)),
    );
  }

  /// Ends the live block and returns the minutes logged (a block under a
  /// minute is dropped).
  Future<int> finishFocus() async {
    final f = live;
    if (f == null) return 0;
    final now = _clock.now;
    final at = f.pausedAt;
    final paused = f.pausedSec + (at == null ? 0 : now.difference(at).inSeconds);
    final seconds = math.max(0, now.difference(f.startedAt).inSeconds - paused);
    if (seconds < 60) {
      await repo.removeFocus(f.id);
      return 0;
    }
    await repo.updateFocus(
      f.id,
      FocusSessionsCompanion(endedAt: Value(now), pausedSec: Value(paused), pausedAt: const Value(null)),
    );
    return (seconds / 60).round();
  }

  Future<void> discardFocus() async {
    final f = live;
    if (f != null) await repo.removeFocus(f.id);
  }

  /// Logs study done away from the timer.
  Future<String> logTime({
    required DateTime day,
    required int minutes,
    PrepLessonRow? lesson,
    FocusMode mode = FocusMode.learn,
  }) {
    final now = _clock.now;
    final end = dayOf(day) == _day ? now : DateTime(day.year, day.month, day.day, 21);
    return repo.addFocus(FocusSessionsCompanion.insert(
      day: dateKey(day),
      trackId: Value(lesson?.trackId ?? currentTrack?.id),
      lessonId: Value(lesson?.id),
      mode: mode,
      startedAt: end.subtract(Duration(minutes: minutes)),
      endedAt: Value(end),
      plannedMin: minutes,
    ));
  }

  Future<void> removeFocus(String id) => repo.removeFocus(id);
  Future<void> restoreFocus(String id) => repo.restoreFocus(id);

  // ---- Break timer ----

  DateTime? breakEndsAt;
  int breakTotalSec = 0;

  bool get onBreak => breakEndsAt != null;

  Duration breakLeft(DateTime now) => breakEndsAt == null ? Duration.zero : breakEndsAt!.difference(now);

  void startBreak(int minutes) {
    breakEndsAt = _clock.now.add(Duration(minutes: minutes));
    breakTotalSec = minutes * 60;
    notifyListeners();
  }

  void skipBreak() {
    if (breakEndsAt == null) return;
    breakEndsAt = null;
    notifyListeners();
  }

  // ---- Practice and scores ----

  Future<String> addPractice({required String title, String? link, Difficulty? difficulty, PrepLessonRow? lesson}) {
    final now = _clock.now;
    return repo.addPractice(PracticeLogsCompanion.insert(
      day: dateKey(now),
      loggedAt: now,
      trackId: Value(lesson?.trackId ?? currentTrack?.id),
      lessonId: Value(lesson?.id),
      title: title.trim().substring(0, math.min(160, title.trim().length)),
      link: Value(link == null || link.trim().isEmpty ? null : link.trim()),
      difficulty: Value(difficulty),
    ));
  }

  Future<void> removePractice(String id, {bool restore = false}) => repo.setPracticeDeleted(id, !restore);

  /// Practice logged from [from] on.
  List<PracticeRow> practiceSince(DateTime from) {
    final key = dateKey(from);
    return [for (final p in practice) if (p.day.compareTo(key) >= 0) p];
  }

  /// Saves a score; lessons that went badly come back for revision tomorrow.
  Future<String> addScore({
    required ScoreKind kind,
    required String title,
    required double score,
    required double maxScore,
    String? trackId,
    String? moduleId,
    String? notes,
    List<String> weakLessonIds = const [],
  }) async {
    final now = _clock.now;
    final id = await repo.addScore(PrepScoresCompanion.insert(
      day: dateKey(now),
      trackId: Value(trackId ?? currentTrack?.id),
      moduleId: Value(moduleId),
      kind: kind,
      title: title.trim().substring(0, math.min(120, title.trim().length)),
      score: score,
      maxScore: maxScore,
      notes: Value(notes == null || notes.trim().isEmpty ? null : notes.trim()),
      weakLessonIds: Value(weakLessonIds.isEmpty ? null : weakLessonIds.join(',')),
    ));
    final tomorrow = reviewDayAfter(now, 0);
    await repo.updateLessons({
      for (final lid in weakLessonIds)
        if (lessonById(lid) case final l? when l.doneAt != null)
          lid: PrepLessonsCompanion(revStep: const Value(0), nextReview: Value(tomorrow)),
    });
    return id;
  }

  Future<void> removeScore(String id, {bool restore = false}) => repo.setScoreDeleted(id, !restore);

  /// Scores on a track, oldest first.
  List<PrepScoreRow> scoresOf(String? trackId) => [for (final s in scores) if (trackId == null || s.trackId == trackId) s];

  /// The facts for a post about a track.
  String summaryFor(String trackId) {
    final t = trackById(trackId)!;
    final items = itemsOf(trackId);
    final sessions = focus.where((f) => f.trackId == trackId && f.endedAt != null).toList();
    return journeySummary(
      trackName: t.name,
      modules: [
        for (final m in modulesOf(trackId))
          if (lessonsOf(m.id).isNotEmpty && lessonsOf(m.id).every((l) => l.doneAt != null)) m.title,
      ],
      lessons: items.where((l) => l.doneAt != null).length,
      minutes: minutesForTrack(trackId),
      sessions: sessions.length,
      started: sessions.firstOrNull?.startedAt ?? t.createdAt,
      now: _clock.now,
      projects: [
        for (final l in items)
          if (l.kind == LessonKind.project && l.doneAt != null) (l.title, l.link),
      ],
      scores: [
        for (final s in scoresOf(trackId)) '${s.title} ${_num(s.score)}/${_num(s.maxScore)}',
      ],
    );
  }

  static String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  void dispose() {
    _clock.minutes.removeListener(_onMinute);
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

class PrepScope extends InheritedNotifier<PrepController> {
  const PrepScope({super.key, required PrepController controller, required super.child})
      : super(notifier: controller);

  /// Returns the controller without rebuilding on changes; listen explicitly.
  static PrepController of(BuildContext context) => context.getInheritedWidgetOfExactType<PrepScope>()!.notifier!;
}
