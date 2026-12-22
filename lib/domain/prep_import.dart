/// Reading roadmaps and study notes written in Markdown.
library;

import 'prep.dart';
import 'prep_types.dart';

// ---- Shared ----

/// Why a picked file can't be imported, or null if it reads as text.
/// Imports take Markdown or plain text (.md, .txt, any UTF-8 text file);
/// [head] is the file's first bytes.
String? notTextReason(String fileName, List<int> head) {
  final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
  bool startsWith(List<int> sig) => head.length >= sig.length && [for (var i = 0; i < sig.length; i++) head[i]].join(',') == sig.join(',');
  const word = 'In Word or Google Docs, save it as Markdown (.md) or plain text (.txt) and open that, or copy its text and use Paste.';
  if (const {'docx', 'doc', 'odt', 'rtf', 'pages'}.contains(ext)) return 'That’s a Word document. $word';
  if (ext == 'pdf' || startsWith('%PDF'.codeUnits)) return 'PDFs can’t be read here. Copy the text and use Paste, or open a .md or .txt file.';
  // Word files are zip archives inside.
  if (startsWith(const [0x50, 0x4B, 0x03, 0x04])) return 'That file is packed (a Word document or an archive). $word';
  if (head.take(4096).contains(0)) return 'That isn’t a text file. Open a Markdown (.md) or plain text (.txt) file.';
  return null;
}

final _heading = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$');
final _fence = RegExp(r'^\s*(```|~~~)');

/// Pandoc writes dashes as "---"; titles read better with real ones.
String _tidy(String s) => s
    .replaceAll(RegExp(r'\s+-{2,3}\s+'), ' — ')
    .replaceAll('**', '')
    .replaceAll('`', '')
    .replaceAll(r'\', '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Drops emoji and other symbols at the start ("🚀 Roadmap" → "Roadmap").
String _stripLeadingSymbols(String s) => s.replaceFirst(RegExp(r'^[^\p{L}\p{N}]+', unicode: true), '');

/// "1. Go Program Structure" → "Go Program Structure".
String _stripNumbering(String s) => s.replaceFirst(RegExp(r'^\d+[.)]\s+'), '');

String _cleanTitle(String raw) => _stripNumbering(_stripLeadingSymbols(_tidy(raw)));

/// Removes a "Module 3 —" or "Lesson 4 —" prefix.
String _withoutPlace(String s) =>
    s.replaceFirst(RegExp(r'^(module|lesson|week|phase|part|unit|chapter|stage|step|day)\s*\d+\s*[—:.\-]*\s*', caseSensitive: false), '');

// ---- Roadmaps ----

class ParsedItem {
  const ParsedItem(this.title, this.done, this.kind);

  final String title;
  final bool done;
  final LessonKind kind;
}

class ParsedModule {
  const ParsedModule(this.title, this.items, {required this.likely});

  final String title;
  final List<ParsedItem> items;

  /// Looks like part of the roadmap (a "Module 3" heading or a checklist);
  /// other sections start unselected in the import preview.
  final bool likely;
}

class ParsedRoadmap {
  const ParsedRoadmap(this.title, this.modules);

  final String? title;
  final List<ParsedModule> modules;

  int get itemCount => modules.fold(0, (n, m) => n + m.items.length);
}

final _moduleWords = RegExp(r'\b(module|week|phase|part|unit|chapter|stage|level|step|day|track|milestone)\b', caseSensitive: false);
final _item = RegExp(r'^(\s*)(?:[-*+]|\d+[.)])\s+(?:\[([ xX])\]\s+)?(.+)$');

/// Reads a roadmap: each heading starts a module and its list lines become
/// items, ticked when they are `- [x]`. Indented detail lines are skipped.
ParsedRoadmap parseRoadmap(String md) {
  String? title;
  final modules = <ParsedModule>[];
  String? moduleTitle;
  var moduleHeading = '';
  var items = <ParsedItem>[];
  var checkboxes = false;
  int? baseIndent;
  var inCode = false;
  var lastWasItem = false;

  void close() {
    final t = moduleTitle;
    if (t != null && items.isNotEmpty) {
      modules.add(ParsedModule(t, items, likely: checkboxes || _moduleWords.hasMatch(moduleHeading)));
    }
    items = [];
    checkboxes = false;
    baseIndent = null;
  }

  for (final raw in md.replaceAll('\r\n', '\n').split('\n')) {
    if (_fence.hasMatch(raw)) {
      inCode = !inCode;
      continue;
    }
    if (inCode) continue;
    final h = _heading.firstMatch(raw);
    if (h != null) {
      close();
      final text = _cleanTitle(h.group(2)!);
      if (h.group(1)!.length == 1 && title == null) title = text;
      moduleHeading = text;
      moduleTitle = _withoutPlace(text).isEmpty ? text : _withoutPlace(text);
      lastWasItem = false;
      continue;
    }
    final m = _item.firstMatch(raw);
    if (m != null && moduleTitle != null) {
      final indent = m.group(1)!.replaceAll('\t', '    ').length;
      baseIndent ??= indent;
      if (indent > baseIndent! + 1) {
        lastWasItem = false;
        continue; // a detail under the item above
      }
      final text = _withoutPlace(_cleanTitle(m.group(3)!));
      if (text.isEmpty) continue;
      if (m.group(2) != null) checkboxes = true;
      items.add(ParsedItem(text, (m.group(2) ?? ' ').toLowerCase() == 'x', guessLessonKind(text)));
      lastWasItem = true;
      continue;
    }
    // A wrapped item continues on an indented line.
    if (lastWasItem && raw.startsWith('  ') && raw.trim().isNotEmpty && items.isNotEmpty) {
      final last = items.removeLast();
      final text = '${last.title} ${_tidy(raw)}';
      items.add(ParsedItem(text, last.done, guessLessonKind(text)));
      continue;
    }
    lastWasItem = false;
  }
  close();
  return ParsedRoadmap(title, modules);
}

// ---- Notes and interview cards ----

class NoteCard {
  const NoteCard(this.question, this.answer);

  final String question;
  final String answer;
}

enum NoteUnitKind {
  /// Under a "LESSON 4" heading.
  lesson,

  /// A section of a module without lesson headings ("4. Data Types").
  topic,

  /// About the whole module ("MODULE 1 — INTERVIEW QUESTIONS").
  module,
}

/// A stretch of notes about one lesson, topic or module, with its cards.
class NoteUnit {
  NoteUnit(this.kind, this.module, this.lesson, this.title);

  final NoteUnitKind kind;
  final int module;
  final int? lesson;
  final String title;
  final lines = <String>[];

  String get body => lines.join('\n').trim();
  List<NoteCard> get cards => extractCards(body);
}

final _moduleHead = RegExp(r'^module\s*(\d+)\b', caseSensitive: false);
final _lessonHead = RegExp(r'^lesson\s*(\d+)\b', caseSensitive: false);

/// Splits a master notes file into lessons, topics and module sections.
/// "MODULE 2" and "LESSON 1" headings set the levels: lessons split at
/// their own level (the same as modules', or one below).
List<NoteUnit> parseNotes(String md) {
  final lines = md.replaceAll('\r\n', '\n').split('\n');
  // Find the heading levels that structure the file.
  var moduleLevel = 7, lessonLevel = 7;
  var inCode = false;
  for (final l in lines) {
    if (_fence.hasMatch(l)) inCode = !inCode;
    if (inCode) continue;
    final h = _heading.firstMatch(l);
    if (h == null) continue;
    final t = _cleanTitle(h.group(2)!);
    final level = h.group(1)!.length;
    if (_moduleHead.hasMatch(t) && level < moduleLevel) moduleLevel = level;
    if (_lessonHead.hasMatch(t) && level < lessonLevel) lessonLevel = level;
  }
  // Lessons and topics split at this level.
  final unitLevel = lessonLevel < 7 ? lessonLevel : (moduleLevel < 7 ? moduleLevel : 1);

  final units = <NoteUnit>[];
  int? module;
  int? lesson;
  NoteUnit? current;
  inCode = false;
  for (final l in lines) {
    if (_fence.hasMatch(l)) inCode = !inCode;
    final h = inCode ? null : _heading.firstMatch(l);
    if (h != null && h.group(1)!.length <= unitLevel) {
      final t = _cleanTitle(h.group(2)!);
      final mm = _moduleHead.firstMatch(t);
      final lm = _lessonHead.firstMatch(t);
      if (mm != null) {
        // The module's intro, or a part about all of it ("MODULE 1 — INTERVIEW QUESTIONS").
        module = int.parse(mm.group(1)!);
        lesson = null;
        current = NoteUnit(NoteUnitKind.module, module, null, _withoutPlace(t));
        units.add(current);
      } else if (lm != null && module != null) {
        lesson = int.parse(lm.group(1)!);
        current = NoteUnit(NoteUnitKind.lesson, module, lesson, _withoutPlace(t));
        units.add(current);
      } else if (module != null && lesson == null) {
        current = NoteUnit(NoteUnitKind.topic, module, null, t);
        units.add(current);
      }
      // Other headings inside a lesson ("1. What is an Array?") stay in it.
      current?.lines.add(l);
      continue;
    }
    current?.lines.add(l);
  }
  // A heading with nothing under it has nothing to import.
  return [for (final u in units) if (u.lines.skip(1).any((l) => l.trim().isNotEmpty)) u];
}

final _qText = RegExp(r'^Q\d*\s*[.:)]\s*(.+)$');

/// Interview questions with their answers, written as "### Q1. Question"
/// headings or "**Q: Question**" lines, each followed by its answer.
List<NoteCard> extractCards(String md) {
  final lines = md.split('\n');
  final cards = <NoteCard>[];
  String? question;
  int qLevel = 7;
  var answer = <String>[];
  var inCode = false;

  void flush() {
    final q = question;
    if (q != null) {
      final a = _cleanAnswer(answer);
      if (a.isNotEmpty) cards.add(NoteCard(q, a));
    }
    question = null;
    answer = [];
  }

  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (_fence.hasMatch(l)) inCode = !inCode;
    if (!inCode && !_fence.hasMatch(l)) {
      final h = _heading.firstMatch(l);
      if (h != null) {
        final q = _qText.firstMatch(_cleanTitle(h.group(2)!));
        if (q != null) {
          flush();
          question = q.group(1)!.trim();
          qLevel = h.group(1)!.length;
          continue;
        }
        if (h.group(1)!.length <= qLevel) {
          flush();
          continue;
        }
      }
      final t = l.trim();
      if (t.startsWith('**Q')) {
        // "**Q: Why ...?**\" — the question may wrap onto the next lines.
        var text = t;
        while (!RegExp(r'\*\*.*\*\*').hasMatch(text) && i + 1 < lines.length) {
          text = '$text ${lines[++i].trim()}';
        }
        final q = _qText.firstMatch(_tidy(text));
        if (q != null) {
          flush();
          question = q.group(1)!.trim();
          qLevel = 7;
          // An answer can follow on the same line after the bold question.
          final rest = text.substring(text.indexOf('**', 2) + 2).replaceAll(RegExp(r'\\\s*$'), '').trim();
          if (rest.isNotEmpty) answer.add(rest);
          continue;
        }
      }
      if (RegExp(r'^\s*(-{3,}|\*{3,}|_{3,})\s*$').hasMatch(l)) {
        flush();
        continue;
      }
    }
    if (question != null) answer.add(l);
  }
  flush();
  return cards;
}

String _cleanAnswer(List<String> lines) {
  // Pandoc ends hard line breaks with a backslash.
  final out = [for (final l in lines) l.endsWith(r'\') ? l.substring(0, l.length - 1) : l];
  while (out.isNotEmpty && out.first.trim().isEmpty) {
    out.removeAt(0);
  }
  while (out.isNotEmpty && out.last.trim().isEmpty) {
    out.removeLast();
  }
  if (out.isEmpty) return '';
  // "**Answer:**" or "A:" before the answer itself.
  out[0] = out[0].replaceFirst(RegExp(r'^\s*(\*\*Answer:?\*\*:?|Answer:|A:)\s*'), '');
  if (out[0].trim().isEmpty) return _cleanAnswer(out.sublist(1));
  return out.join('\n').trim();
}

// ---- Matching notes to lessons ----

const _stop = {
  'a', 'an', 'the', 'and', 'or', 'of', 'to', 'in', 'with', 'for', 'on', 'vs', 'is', 'are', 'what', 'deeper',
  'understanding', 'lesson', 'module', 'its', 'how',
};

Set<String> _words(String s) => {
      for (var w in s.toLowerCase().replaceAll('&', ' and ').split(RegExp(r'[^a-z0-9]+')))
        if (w.isNotEmpty && !_stop.contains(w)) (w.length > 3 && w.endsWith('s') && !w.endsWith('ss')) ? w.substring(0, w.length - 1) : w,
    };

/// How alike two titles are, 0–1 (shared words over the shorter title).
double titleSimilarity(String a, String b) {
  final x = _words(a), y = _words(b);
  if (x.isEmpty || y.isEmpty) return 0;
  final shared = x.intersection(y).length;
  return shared / (x.length < y.length ? x.length : y.length);
}

/// A module's items in order, as the matcher sees them.
class OutlineModule {
  const OutlineModule(this.items);

  /// (id, title, kind) in order.
  final List<(String, String, LessonKind)> items;

  /// Where module-wide notes go: its assessment, or else its last item.
  String? get reviewItem =>
      items.where((i) => i.$3 == LessonKind.assessment).lastOrNull?.$1 ?? items.lastOrNull?.$1;
}

class NotesMatch {
  NotesMatch();

  /// Lesson id → its notes, in file order.
  final notes = <String, List<String>>{};

  /// Lesson id → its interview cards.
  final cards = <String, List<NoteCard>>{};

  /// Titles of sections that found no module.
  final unmatched = <String>[];

  int get cardCount => cards.values.fold(0, (n, c) => n + c.length);
}

/// Places each part of a notes file on a lesson: "LESSON 3" by its title or
/// else its number, a topic by its title, module-wide parts on the module's
/// assessment. Modules are matched by number.
NotesMatch matchNotes(List<NoteUnit> units, List<OutlineModule> modules) {
  final out = NotesMatch();
  String? best(OutlineModule m, String title, {int? preferIndex}) {
    String? id;
    var score = 0.6 - 1e-9;
    for (final (i, item) in m.items.indexed) {
      final s = titleSimilarity(title, item.$2) + (i == preferIndex ? 1e-6 : 0);
      if (s > score) {
        score = s;
        id = item.$1;
      }
    }
    return id;
  }

  for (final u in units) {
    if (u.module < 1 || u.module > modules.length) {
      out.unmatched.add(u.title);
      continue;
    }
    final m = modules[u.module - 1];
    final id = switch (u.kind) {
      NoteUnitKind.lesson => best(m, u.title, preferIndex: u.lesson! - 1) ??
          (u.lesson! <= m.items.length ? m.items[u.lesson! - 1].$1 : m.reviewItem),
      NoteUnitKind.topic => best(m, u.title) ?? m.reviewItem,
      NoteUnitKind.module => m.reviewItem,
    };
    if (id == null) {
      out.unmatched.add(u.title);
      continue;
    }
    if (u.body.isNotEmpty) (out.notes[id] ??= []).add(u.body);
    final cards = u.cards;
    if (cards.isNotEmpty) (out.cards[id] ??= []).addAll(cards);
  }
  return out;
}

/// Questions compare without case, spacing or punctuation.
String questionKey(String q) => q.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
