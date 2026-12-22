/// Word documents (.docx) as Markdown, for importing roadmaps and notes.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'import_problem.dart';

/// The text of a .docx file as Markdown: heading styles become `#` headings
/// (shifted so the highest level used is `#`), bulleted and numbered lists
/// become `-` and `1.` items with their nesting, Word and Google Docs
/// checkboxes become `[ ]` / `[x]`, bold, italic and code runs keep their
/// marks, code paragraphs become fenced blocks, and tables become Markdown
/// tables.
String docxToMarkdown(Uint8List bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const ImportProblem('That Word file looks damaged, so it can’t be opened.');
  }
  if (zip.isEmpty) throw const ImportProblem('That Word file looks damaged, so it can’t be opened.');
  String? part(String name) {
    final f = zip.findFile(name);
    if (f == null) return null;
    return utf8.decode(f.content, allowMalformed: true);
  }

  final doc = part('word/document.xml');
  if (doc == null) {
    throw const ImportProblem('That file is packed like a Word document but has no text in it.');
  }
  final XmlDocument xml;
  try {
    xml = XmlDocument.parse(doc);
  } catch (_) {
    throw const ImportProblem('That Word file looks damaged, so it can’t be opened.');
  }
  final w = _Docx(
    styles: _Styles.parse(part('word/styles.xml')),
    numbering: _Numbering.parse(part('word/numbering.xml')),
    links: _links(part('word/_rels/document.xml.rels')),
  );
  final body = xml.rootElement.childElements.where((e) => e.name.local == 'body').firstOrNull;
  if (body == null) return '';
  w.walk(body);
  return w.markdown();
}

// ---- XML helpers ----

Iterable<XmlElement> _kids(XmlElement e, String local) => e.childElements.where((c) => c.name.local == local);
XmlElement? _kid(XmlElement e, String local) => _kids(e, local).firstOrNull;

/// The `w:val` (or any `*:val`) attribute.
String? _val(XmlElement? e, [String local = 'val']) {
  if (e == null) return null;
  for (final a in e.attributes) {
    if (a.name.local == local) return a.value;
  }
  return null;
}

/// An on/off property such as `<w:b/>` or `<w:b w:val="0"/>`.
bool _on(XmlElement? props, String local) {
  final e = props == null ? null : _kid(props, local);
  if (e == null) return false;
  final v = _val(e);
  return v == null || !(v == '0' || v == 'false' || v == 'none');
}

final _monoFont = RegExp(r'mono|courier|consol|menlo|code|inconsolata|fira|jetbrains|lucida console', caseSensitive: false);

Map<String, String> _links(String? rels) {
  if (rels == null) return const {};
  try {
    return {
      for (final r in XmlDocument.parse(rels).rootElement.childElements)
        if (_val(r, 'TargetMode') == 'External' && _val(r, 'Id') != null && _val(r, 'Target') != null)
          _val(r, 'Id')!: _val(r, 'Target')!,
    };
  } catch (_) {
    return const {};
  }
}

// ---- Styles and numbering ----

class _Style {
  _Style({this.basedOn, this.heading, this.code = false, this.list = false});
  final String? basedOn;

  /// 0 for Title, 1–9 for Heading 1–9.
  final int? heading;
  final bool code;
  final bool list;
}

class _Styles {
  _Styles(this._byId);
  final Map<String, _Style> _byId;

  static _Styles parse(String? xml) {
    final out = <String, _Style>{};
    if (xml == null) return _Styles(out);
    try {
      for (final s in XmlDocument.parse(xml).rootElement.childElements.where((e) => e.name.local == 'style')) {
        final id = _val(s, 'styleId');
        if (id == null) continue;
        final name = (_val(_kid(s, 'name')) ?? id).toLowerCase();
        final outline = int.tryParse(_val(_kid(_kid(s, 'pPr') ?? s, 'outlineLvl')) ?? '');
        final h = RegExp(r'^heading ?(\d)$').firstMatch(name);
        final heading = name == 'title'
            ? 0
            : h != null
                ? int.parse(h.group(1)!)
                : outline != null && outline < 9
                    ? outline + 1
                    : null;
        final font = _val(_kid(_kid(s, 'rPr') ?? s, 'rFonts'), 'ascii') ?? '';
        out[id] = _Style(
          basedOn: _val(_kid(s, 'basedOn')),
          heading: heading,
          code: name.contains('code') || name.contains('preformatted') || name.contains('source') || _monoFont.hasMatch(font),
          list: name.startsWith('list bullet') || name.startsWith('list number'),
        );
      }
    } catch (_) {}
    return _Styles(out);
  }

  T? _follow<T>(String? id, T? Function(_Style) get) {
    for (var i = 0; id != null && i < 10; i++) {
      final s = _byId[id];
      if (s == null) return null;
      final v = get(s);
      if (v != null) return v;
      id = s.basedOn;
    }
    return null;
  }

  int? heading(String? id) => _follow(id, (s) => s.heading);
  bool code(String? id) => _follow(id, (s) => s.code ? true : null) ?? false;
  bool list(String? id) => _follow(id, (s) => s.list ? true : null) ?? false;
}

class _Level {
  const _Level(this.format, this.text);
  final String format;
  final String text;
}

class _Numbering {
  _Numbering(this._levels);

  /// numId → ilvl → level.
  final Map<String, Map<int, _Level>> _levels;

  static _Numbering parse(String? xml) {
    final out = <String, Map<int, _Level>>{};
    if (xml == null) return _Numbering(out);
    try {
      final root = XmlDocument.parse(xml).rootElement;
      final abstract = <String, Map<int, _Level>>{};
      for (final a in _kids(root, 'abstractNum')) {
        abstract[_val(a, 'abstractNumId') ?? ''] = {
          for (final l in _kids(a, 'lvl'))
            int.tryParse(_val(l, 'ilvl') ?? '') ?? 0: _Level(_val(_kid(l, 'numFmt')) ?? 'bullet', _val(_kid(l, 'lvlText')) ?? ''),
        };
      }
      for (final n in _kids(root, 'num')) {
        final levels = abstract[_val(_kid(n, 'abstractNumId'))];
        if (levels != null) out[_val(n, 'numId') ?? ''] = levels;
      }
    } catch (_) {}
    return _Numbering(out);
  }

  _Level? level(String numId, int ilvl) => _levels[numId]?[ilvl];
}

// ---- The document ----

enum _Kind { text, heading, item, code, table, blank }

class _Block {
  _Block(this.kind, this.text, {this.level = 0, this.marker = '- '});
  final _Kind kind;
  String text;

  /// Heading level, or list nesting.
  int level;
  final String marker;
}

const _unchecked = {'☐', '❏', '❑', '□', '◻', '\uF0A8', '\uF06F', '\uF071'};
const _checked = {'☑', '☒', '✓', '✔', '✅', '\uF0FE', '\uF078', '\uF0FC'};

class _Docx {
  _Docx({required this.styles, required this.numbering, required this.links});

  final _Styles styles;
  final _Numbering numbering;
  final Map<String, String> links;
  final blocks = <_Block>[];

  void walk(XmlElement parent) {
    for (final e in parent.childElements) {
      switch (e.name.local) {
        case 'p':
          _paragraph(e);
        case 'tbl':
          _table(e);
        case 'sdt':
          final content = _kid(e, 'sdtContent');
          if (content != null) walk(content);
        case 'customXml' || 'smartTag' || 'ins':
          walk(e);
      }
    }
  }

  void _paragraph(XmlElement p) {
    final props = _kid(p, 'pPr');
    final styleId = _val(_kid(props ?? p, 'pStyle'));
    final text = _Runs(links).read(p);
    final plain = text.plain.trim();

    var heading = styles.heading(styleId);
    final outline = int.tryParse(_val(_kid(props ?? p, 'outlineLvl')) ?? '');
    if (outline != null && outline < 9) heading = outline + 1;
    if (heading != null && plain.isNotEmpty) {
      blocks.add(_Block(_Kind.heading, plain, level: heading));
      return;
    }

    if (styles.code(styleId) || text.allMono) {
      blocks.add(_Block(_Kind.code, text.plain.replaceAll('\t', '    ')));
      return;
    }

    if (plain.isEmpty) {
      blocks.add(_Block(_Kind.blank, ''));
      return;
    }

    final num = _kid(props ?? p, 'numPr');
    final numId = _val(_kid(num ?? p, 'numId'));
    final ilvl = int.tryParse(_val(_kid(num ?? p, 'ilvl')) ?? '') ?? 0;
    var md = text.markdown.trim();
    // A checkbox drawn in the text: ☐ Variables, ☒ Constants.
    String? box;
    final first = String.fromCharCode(md.runes.first);
    if (_unchecked.contains(first) || _checked.contains(first) || text.box != null) {
      box = text.box ?? (_checked.contains(first) ? 'x' : ' ');
      if (_unchecked.contains(first) || _checked.contains(first)) md = md.substring(first.length).trim();
    }

    if ((numId != null && numId != '0') || styles.list(styleId) || box != null) {
      final level = numId == null ? null : numbering.level(numId, ilvl);
      if (level != null && (_unchecked.contains(level.text) || _checked.contains(level.text))) {
        box ??= _checked.contains(level.text) ? 'x' : ' ';
      }
      final ordered = level != null && level.format != 'bullet' && level.format != 'none';
      final marker = '${ordered ? '1.' : '-'} ${box == null ? '' : '[$box] '}';
      blocks.add(_Block(_Kind.item, md, level: ilvl, marker: marker));
      return;
    }
    blocks.add(_Block(_Kind.text, md));
  }

  void _table(XmlElement t) {
    final rows = <List<String>>[];
    for (final tr in _kids(t, 'tr')) {
      rows.add([
        for (final tc in _kids(tr, 'tc'))
          [
            for (final p in tc.descendantElements.where((e) => e.name.local == 'p')) _Runs(links).read(p).markdown.trim(),
          ].where((s) => s.isNotEmpty).join(' ').replaceAll('|', r'\|'),
      ]);
    }
    rows.removeWhere((r) => r.every((c) => c.isEmpty));
    if (rows.isEmpty) return;
    final cols = rows.fold(0, (n, r) => r.length > n ? r.length : n);
    String line(List<String> r) => '| ${[for (var i = 0; i < cols; i++) i < r.length ? r[i] : ''].join(' | ')} |';
    blocks.add(_Block(
      _Kind.table,
      [line(rows.first), '| ${List.filled(cols, '---').join(' | ')} |', for (final r in rows.skip(1)) line(r)].join('\n'),
    ));
  }

  String markdown() {
    // Shift headings so the highest level used becomes #.
    final levels = [for (final b in blocks) if (b.kind == _Kind.heading) b.level];
    final top = levels.isEmpty ? 1 : levels.reduce((a, b) => a < b ? a : b);
    final out = StringBuffer();
    _Kind? last;
    var codeOpen = false;
    for (final b in blocks) {
      if (b.kind == _Kind.code) {
        if (!codeOpen) {
          if (out.isNotEmpty) out.write('\n');
          out.write('```\n');
          codeOpen = true;
        }
        out.write('${b.text}\n');
        last = b.kind;
        continue;
      }
      if (codeOpen) {
        out.write('```\n');
        codeOpen = false;
      }
      if (b.kind == _Kind.blank) {
        last = b.kind;
        continue;
      }
      // List items run on; everything else is its own block.
      if (out.isNotEmpty && !(b.kind == _Kind.item && last == _Kind.item)) out.write('\n');
      switch (b.kind) {
        case _Kind.heading:
          final n = (b.level - top + 1).clamp(1, 6);
          out.write('${'#' * n} ${b.text}\n');
        case _Kind.item:
          out.write('${'  ' * b.level}${b.marker}${b.text}\n');
        case _Kind.text || _Kind.table:
          out.write('${b.text}\n');
        case _Kind.code || _Kind.blank:
          break;
      }
      last = b.kind;
    }
    if (codeOpen) out.write('```\n');
    return out.toString();
  }
}

/// A paragraph's runs, as plain text and as Markdown.
class _Runs {
  _Runs(this.links);

  final Map<String, String> links;
  final _plain = StringBuffer();

  /// Text with its style: bit 1 bold, 2 italic, 4 struck, 8 code; -1 for
  /// Markdown that is already written (a link).
  final _segments = <(String, int)>[];
  var _chars = 0, _monoChars = 0;

  /// A Word checkbox control in the paragraph: 'x' or ' '.
  String? box;

  String get plain => _plain.toString();
  bool get allMono => _chars > 0 && _monoChars == _chars;

  /// Runs with the same style are merged first, so "Top" + "ics" in bold
  /// is **Topics**, not **Top****ics**.
  String get markdown {
    final merged = <(String, int)>[];
    for (final (t, style) in _segments) {
      if (merged.isNotEmpty && style >= 0 && merged.last.$2 == style) {
        merged.last = (merged.last.$1 + t, style);
      } else {
        merged.add((t, style));
      }
    }
    final out = StringBuffer();
    for (final (t, style) in merged) {
      if (style <= 0 || t.trim().isEmpty) {
        out.write(t);
        continue;
      }
      final lead = t.substring(0, t.length - t.trimLeft().length);
      final trail = t.substring(t.trimRight().length);
      var core = t.trim();
      if (style & 8 != 0) {
        core = '`$core`';
      } else {
        if (style & 2 != 0) core = '*$core*';
        if (style & 1 != 0) core = '**$core**';
        if (style & 4 != 0) core = '~~$core~~';
      }
      out.write('$lead$core$trail');
    }
    return out.toString();
  }

  _Runs read(XmlElement p) {
    _walk(p);
    return this;
  }

  void _walk(XmlElement e) {
    for (final c in e.childElements) {
      switch (c.name.local) {
        case 'r':
          _run(c);
        case 'hyperlink':
          final url = links[_val(c, 'id')];
          final inner = _Runs(links)..read(c);
          final t = inner.markdown;
          _plain.write(inner.plain);
          _chars += inner._chars;
          _monoChars += inner._monoChars;
          _segments.add((url == null || t.trim().isEmpty ? t : '[${t.trim()}]($url)', -1));
        case 'sdt':
          final pr = _kid(c, 'sdtPr');
          final checkbox = pr == null ? null : _kid(pr, 'checkbox');
          if (checkbox != null) {
            final v = _val(_kid(checkbox, 'checked'));
            box = v == '1' || v == 'true' ? 'x' : ' ';
            continue; // its ☐ / ☒ glyph is the box itself
          }
          final content = _kid(c, 'sdtContent');
          if (content != null) _walk(content);
        case 'ins' || 'smartTag' || 'customXml' || 'fldSimple':
          _walk(c);
        // Deleted text, field codes and the like are left out.
      }
    }
  }

  void _run(XmlElement r) {
    final props = _kid(r, 'rPr');
    final buf = StringBuffer();
    for (final c in r.childElements) {
      switch (c.name.local) {
        case 't':
          buf.write(c.innerText);
        case 'tab':
          buf.write('\t');
        case 'br' || 'cr':
          buf.write(' ');
        case 'noBreakHyphen':
          buf.write('-');
        case 'sym':
          final code = int.tryParse(_val(c, 'char') ?? '', radix: 16);
          if (code != null) buf.write(String.fromCharCode(code < 0xF000 ? code + 0xF000 : code));
      }
    }
    final text = buf.toString().replaceAll('\u00A0', ' ');
    if (text.isEmpty) return;
    _plain.write(text);
    final visible = text.trim().length;
    _chars += visible;
    final font = '${_val(_kid(props ?? r, 'rFonts'), 'ascii') ?? ''} ${_val(_kid(props ?? r, 'rStyle')) ?? ''}';
    final mono = _monoFont.hasMatch(font);
    if (mono) _monoChars += visible;
    // Spaces take the style before them, so "a" + " " + "b" in bold merge.
    final style = visible == 0
        ? (_segments.isEmpty ? 0 : _segments.last.$2)
        : (mono ? 8 : 0) | (_on(props, 'b') ? 1 : 0) | (_on(props, 'i') ? 2 : 0) | (_on(props, 'strike') ? 4 : 0);
    _segments.add((text, style));
  }
}
