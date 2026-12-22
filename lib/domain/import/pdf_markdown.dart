/// PDFs as Markdown, for importing roadmaps and notes.
///
/// Reads the text a PDF carries (not pictures of text): every piece of text
/// with its position, size and font, put back into lines, then into
/// headings (larger type), list items (bullets, checkboxes, numbers), code
/// blocks (monospaced type) and paragraphs. Page numbers and headers that
/// repeat on every page are left out.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'import_problem.dart';

/// The text of a PDF as Markdown.
String pdfToMarkdown(Uint8List bytes) {
  final pdf = _Pdf(bytes);
  if (pdf.encrypted) {
    throw const ImportProblem('That PDF is locked, so its text can’t be read. Open it, copy the text and use Paste.');
  }
  final pages = pdf.pages();
  if (pages.isEmpty) throw const ImportProblem('That PDF looks damaged, so it can’t be read.');
  final lines = [for (final (i, p) in pages.indexed) _PageReader(pdf, p, i).lines()];
  final chars = lines.expand((l) => l).fold(0, (n, l) => n + l.text.trim().length);
  if (chars < 10) {
    throw const ImportProblem('That PDF has no text in it; it looks like scanned pages. '
        'Copy the text from another copy, or type it, and use Paste.');
  }
  return _Layout(lines).markdown();
}

// ---- Objects ----

class _Name {
  const _Name(this.v);
  final String v;

  @override
  bool operator ==(Object other) => other is _Name && other.v == v;

  @override
  int get hashCode => v.hashCode;
}

class _Ref {
  const _Ref(this.n);
  final int n;
}

/// An operator or delimiter in the token stream.
class _Op {
  const _Op(this.v);
  final String v;
}

class _Stream {
  _Stream(this.dict, this.data);
  final Map<String, Object?> dict;
  final Uint8List data;
}

// ---- Tokens ----

bool _isWs(int c) => c == 0 || c == 9 || c == 10 || c == 12 || c == 13 || c == 32;
bool _isDelim(int c) =>
    c == 0x28 || c == 0x29 || c == 0x3C || c == 0x3E || c == 0x5B || c == 0x5D || c == 0x7B || c == 0x7D || c == 0x2F || c == 0x25;

class _Lexer {
  _Lexer(this.b, [this.i = 0]);
  final Uint8List b;
  int i;

  void skip() {
    while (i < b.length) {
      final c = b[i];
      if (_isWs(c)) {
        i++;
      } else if (c == 0x25) {
        while (i < b.length && b[i] != 10 && b[i] != 13) {
          i++;
        }
      } else {
        break;
      }
    }
  }

  /// A number, [_Name], string (bytes), [_Op], or null at the end.
  Object? token() {
    skip();
    if (i >= b.length) return null;
    final c = b[i];
    switch (c) {
      case 0x2F:
        i++;
        final s = i;
        while (i < b.length && !_isWs(b[i]) && !_isDelim(b[i])) {
          i++;
        }
        return _Name(_name(s, i));
      case 0x28:
        return _literal();
      case 0x3C:
        if (i + 1 < b.length && b[i + 1] == 0x3C) {
          i += 2;
          return const _Op('<<');
        }
        return _hex();
      case 0x3E:
        i += i + 1 < b.length && b[i + 1] == 0x3E ? 2 : 1;
        return const _Op('>>');
      case 0x5B:
        i++;
        return const _Op('[');
      case 0x5D:
        i++;
        return const _Op(']');
      case 0x7B || 0x7D || 0x29:
        i++;
        return _Op(String.fromCharCode(c));
    }
    final s = i;
    while (i < b.length && !_isWs(b[i]) && !_isDelim(b[i])) {
      i++;
    }
    return _number(s, i) ?? _Op(String.fromCharCodes(b, s, i));
  }

  num? _number(int s, int e) {
    var dot = false, digits = false;
    for (var k = s; k < e; k++) {
      final c = b[k];
      if (c >= 0x30 && c <= 0x39) {
        digits = true;
      } else if (c == 0x2E && !dot) {
        dot = true;
      } else if (!((c == 0x2B || c == 0x2D) && k == s)) {
        return null;
      }
    }
    if (!digits) return null;
    final t = String.fromCharCodes(b, s, e);
    return dot ? double.tryParse(t.endsWith('.') ? '${t}0' : t) : int.tryParse(t);
  }

  String _name(int s, int e) {
    final out = StringBuffer();
    for (var k = s; k < e; k++) {
      if (b[k] == 0x23 && k + 2 < e) {
        final v = int.tryParse(String.fromCharCodes(b, k + 1, k + 3), radix: 16);
        if (v != null) {
          out.writeCharCode(v);
          k += 2;
          continue;
        }
      }
      out.writeCharCode(b[k]);
    }
    return out.toString();
  }

  Uint8List _literal() {
    i++; // (
    final out = BytesBuilder(copy: false);
    var depth = 1;
    while (i < b.length) {
      final c = b[i++];
      if (c == 0x5C && i < b.length) {
        final e = b[i++];
        switch (e) {
          case 0x6E:
            out.addByte(10);
          case 0x72:
            out.addByte(13);
          case 0x74:
            out.addByte(9);
          case 0x62:
            out.addByte(8);
          case 0x66:
            out.addByte(12);
          case 0x0D:
            if (i < b.length && b[i] == 0x0A) i++;
          case 0x0A:
            break;
          default:
            if (e >= 0x30 && e <= 0x37) {
              var v = e - 0x30;
              for (var k = 0; k < 2 && i < b.length && b[i] >= 0x30 && b[i] <= 0x37; k++) {
                v = v * 8 + b[i++] - 0x30;
              }
              out.addByte(v & 0xFF);
            } else {
              out.addByte(e);
            }
        }
        continue;
      }
      if (c == 0x28) depth++;
      if (c == 0x29 && --depth == 0) break;
      out.addByte(c);
    }
    return out.takeBytes();
  }

  Uint8List _hex() {
    i++; // <
    final out = BytesBuilder(copy: false);
    int? high;
    while (i < b.length && b[i] != 0x3E) {
      final v = _hexValue(b[i++]);
      if (v < 0) continue;
      if (high == null) {
        high = v;
      } else {
        out.addByte(high << 4 | v);
        high = null;
      }
    }
    i++; // >
    if (high != null) out.addByte(high << 4);
    return out.takeBytes();
  }
}

int _hexValue(int c) => c >= 0x30 && c <= 0x39
    ? c - 0x30
    : c >= 0x41 && c <= 0x46
        ? c - 0x37
        : c >= 0x61 && c <= 0x66
            ? c - 0x57
            : -1;

/// Values from tokens: arrays, dictionaries, and `n g R` references.
Object? _value(_Lexer lx, {Object? first, bool refs = true}) {
  final t = first ?? lx.token();
  if (t is _Op) {
    switch (t.v) {
      case '[':
        final list = <Object?>[];
        while (true) {
          final x = lx.token();
          if (x == null || (x is _Op && x.v == ']')) return list;
          list.add(_value(lx, first: x, refs: refs));
        }
      case '<<':
        final map = <String, Object?>{};
        while (true) {
          final k = lx.token();
          if (k == null || (k is _Op && k.v == '>>')) return map;
          if (k is _Name) map[k.v] = _value(lx, refs: refs);
        }
      case 'true':
        return true;
      case 'false':
        return false;
      case 'null':
        return null;
    }
    return t;
  }
  if (refs && t is int) {
    final save = lx.i;
    final g = lx.token();
    if (g is int) {
      final r = lx.token();
      if (r is _Op && r.v == 'R') return _Ref(t);
    }
    lx.i = save;
  }
  return t;
}

// ---- The file ----

class _Page {
  const _Page(this.dict, this.resources);
  final Map<String, Object?> dict;
  final Map<String, Object?>? resources;
}

class _Pdf {
  _Pdf(this.bytes) : _text = String.fromCharCodes(bytes) {
    for (final m in RegExp(r'(\d+)\s+\d+\s+obj\b').allMatches(_text)) {
      _offsets[int.parse(m.group(1)!)] = m.end;
    }
    encrypted = RegExp(r'/Encrypt\s*(\d+\s+\d+\s+R|<<)').hasMatch(_text);
  }

  final Uint8List bytes;

  /// The file as Latin-1, for finding things in it.
  final String _text;
  final _offsets = <int, int>{};
  final _cache = <int, Object?>{};
  var encrypted = false;
  var _streamsLoaded = false;

  Object? get(int n) {
    if (_cache.containsKey(n)) return _cache[n];
    final at = _offsets[n];
    if (at == null) {
      if (!_streamsLoaded) {
        _streamsLoaded = true;
        _loadObjectStreams();
        return get(n);
      }
      return null;
    }
    _cache[n] = null; // guards against loops
    final lx = _Lexer(bytes, at);
    Object? v;
    try {
      v = _value(lx);
      if (v is Map<String, Object?>) {
        final save = lx.i;
        final t = lx.token();
        if (t is _Op && t.v == 'stream') {
          v = _Stream(v, _streamData(v, lx.i));
        } else {
          lx.i = save;
        }
      }
    } catch (_) {
      v = null;
    }
    return _cache[n] = v;
  }

  Uint8List _streamData(Map<String, Object?> dict, int i) {
    if (i < bytes.length && bytes[i] == 13) i++;
    if (i < bytes.length && bytes[i] == 10) i++;
    final length = resolve(dict['Length']);
    if (length is int && length >= 0 && i + length <= bytes.length) {
      var k = i + length;
      while (k < bytes.length && _isWs(bytes[k])) {
        k++;
      }
      if (_text.startsWith('endstream', k)) return Uint8List.sublistView(bytes, i, i + length);
    }
    var end = _text.indexOf('endstream', i);
    if (end < 0) end = bytes.length;
    var e = end;
    if (e > i && bytes[e - 1] == 10) e--;
    if (e > i && bytes[e - 1] == 13) e--;
    return Uint8List.sublistView(bytes, i, e);
  }

  /// Objects packed into object streams (PDF 1.5 and later).
  void _loadObjectStreams() {
    final starts = _offsets.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    for (final m in RegExp(r'/Type\s*/ObjStm').allMatches(_text)) {
      // The object this dictionary belongs to: the last one starting before it.
      var lo = 0, hi = starts.length - 1, found = -1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        if (starts[mid].value <= m.start) {
          found = mid;
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }
      if (found < 0) continue;
      final s = get(starts[found].key);
      if (s is! _Stream) continue;
      final data = decode(s);
      final n = resolve(s.dict['N']), first = resolve(s.dict['First']);
      if (data == null || n is! int || first is! int) continue;
      final lx = _Lexer(data);
      final pairs = <(int, int)>[];
      for (var k = 0; k < n; k++) {
        final num = lx.token(), off = lx.token();
        if (num is int && off is int) pairs.add((num, off));
      }
      for (final (num, off) in pairs) {
        if (_offsets.containsKey(num) || _cache.containsKey(num)) continue;
        try {
          _cache[num] = _value(_Lexer(data, first + off));
        } catch (_) {}
      }
    }
  }

  Object? resolve(Object? o) {
    for (var i = 0; o is _Ref && i < 20; i++) {
      o = get(o.n);
    }
    return o;
  }

  Map<String, Object?>? dict(Object? o) {
    final v = resolve(o);
    return v is Map<String, Object?> ? v : (v is _Stream ? v.dict : null);
  }

  /// Pages in order, each with the resources it inherits.
  List<_Page> pages() {
    final out = <_Page>[];
    final seen = <int>{};
    void walk(Object? ref, Map<String, Object?>? inherited, int depth) {
      if (depth > 40) return;
      if (ref is _Ref && !seen.add(ref.n)) return;
      final node = dict(ref);
      if (node == null) return;
      final res = dict(node['Resources']) ?? inherited;
      final kids = resolve(node['Kids']);
      if (kids is List && node['Contents'] == null) {
        for (final k in kids) {
          walk(k, res, depth + 1);
        }
      } else {
        out.add(_Page(node, res));
      }
    }

    final roots = RegExp(r'/Root\s+(\d+)\s+\d+\s+R').allMatches(_text).toList();
    if (roots.isNotEmpty) {
      final root = dict(_Ref(int.parse(roots.last.group(1)!)));
      if (root != null) walk(root['Pages'], null, 0);
    }
    if (out.isEmpty) {
      // No usable catalog: every page object, in order.
      for (final n in _offsets.keys.toList()..sort()) {
        final d = dict(_Ref(n));
        if (d != null && resolve(d['Type']) == const _Name('Page')) out.add(_Page(d, dict(d['Resources'])));
      }
    }
    return out;
  }

  /// A stream's data with its filters undone, or null if one isn't supported.
  Uint8List? decode(_Stream s) {
    var data = s.data;
    final f = resolve(s.dict['Filter']);
    final p = resolve(s.dict['DecodeParms'] ?? s.dict['DP']);
    final filters = f == null ? const [] : (f is List ? f.map(resolve).toList() : [f]);
    final parms = p is List ? p.map(resolve).toList() : [p];
    for (var i = 0; i < filters.length; i++) {
      final name = filters[i] is _Name ? (filters[i] as _Name).v : '';
      final parm = dict(i < parms.length ? parms[i] : null);
      switch (name) {
        case 'FlateDecode' || 'Fl':
          final inflated = _inflate(data);
          if (inflated == null) return null;
          data = _unpredict(inflated, parm);
        case 'LZWDecode' || 'LZW':
          data = _unpredict(_lzw(data, (resolve(parm?['EarlyChange']) ?? 1) == 1), parm);
        case 'ASCIIHexDecode' || 'AHx':
          data = _Lexer(Uint8List.fromList([0x3C, ...data, 0x3E]))._hex();
        case 'ASCII85Decode' || 'A85':
          data = _ascii85(data);
        default:
          return null;
      }
    }
    return data;
  }
}

Uint8List? _inflate(Uint8List data) {
  try {
    return const ZLibDecoder().decodeBytes(data);
  } catch (_) {}
  try {
    return const ZLibDecoder().decodeBytes(data.length > 2 ? Uint8List.sublistView(data, 2) : data, raw: true);
  } catch (_) {
    return null;
  }
}

/// PNG and TIFF predictors after Flate or LZW.
Uint8List _unpredict(Uint8List data, Map<String, Object?>? parm) {
  final predictor = parm?['Predictor'];
  if (predictor is! int || predictor < 10) return data;
  final colors = (parm?['Colors'] as int?) ?? 1;
  final bpc = (parm?['BitsPerComponent'] as int?) ?? 8;
  final columns = (parm?['Columns'] as int?) ?? 1;
  final bpp = math.max(1, colors * bpc ~/ 8);
  final rowLen = (columns * colors * bpc + 7) ~/ 8;
  final out = BytesBuilder(copy: false);
  var prev = Uint8List(rowLen);
  for (var i = 0; i + rowLen < data.length + 1 && i < data.length; i += rowLen + 1) {
    final type = data[i];
    final row = Uint8List(rowLen);
    for (var k = 0; k < rowLen && i + 1 + k < data.length; k++) {
      final raw = data[i + 1 + k];
      final left = k >= bpp ? row[k - bpp] : 0;
      final up = prev[k];
      final upLeft = k >= bpp ? prev[k - bpp] : 0;
      row[k] = switch (type) {
        1 => raw + left,
        2 => raw + up,
        3 => raw + ((left + up) >> 1),
        4 => raw + _paeth(left, up, upLeft),
        _ => raw,
      };
    }
    out.add(row);
    prev = row;
  }
  return out.takeBytes();
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs(), pb = (p - b).abs(), pc = (p - c).abs();
  return pa <= pb && pa <= pc ? a : (pb <= pc ? b : c);
}

Uint8List _lzw(Uint8List data, bool early) {
  final out = BytesBuilder(copy: false);
  var table = <List<int>>[];
  void reset() => table = [for (var i = 0; i < 256; i++) [i], [], []];
  reset();
  var bits = 9, buf = 0, have = 0;
  List<int>? prev;
  for (final byte in data) {
    buf = (buf << 8) | byte;
    have += 8;
    while (have >= bits) {
      final code = (buf >> (have - bits)) & ((1 << bits) - 1);
      have -= bits;
      if (code == 256) {
        reset();
        bits = 9;
        prev = null;
        continue;
      }
      if (code == 257) return out.takeBytes();
      List<int> entry;
      if (code < table.length && table[code].isNotEmpty) {
        entry = table[code];
      } else if (prev != null) {
        entry = [...prev, prev.first];
      } else {
        continue;
      }
      out.add(entry);
      if (prev != null) table.add([...prev, entry.first]);
      prev = entry;
      final limit = early ? table.length + 1 : table.length;
      if (limit >= (1 << bits) && bits < 12) bits++;
    }
  }
  return out.takeBytes();
}

Uint8List _ascii85(Uint8List data) {
  final out = BytesBuilder(copy: false);
  final group = <int>[];
  for (var i = 0; i < data.length; i++) {
    final c = data[i];
    if (c == 0x7E) break; // ~>
    if (_isWs(c)) continue;
    if (c == 0x7A && group.isEmpty) {
      out.add(const [0, 0, 0, 0]);
      continue;
    }
    group.add(c - 33);
    if (group.length == 5) {
      var v = 0;
      for (final g in group) {
        v = v * 85 + g;
      }
      out.add([v >> 24 & 0xFF, v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF]);
      group.clear();
    }
  }
  if (group.isNotEmpty) {
    final n = group.length;
    while (group.length < 5) {
      group.add(84);
    }
    var v = 0;
    for (final g in group) {
      v = v * 85 + g;
    }
    out.add([v >> 24 & 0xFF, v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF].sublist(0, n - 1));
  }
  return out.takeBytes();
}

// ---- Fonts ----

final _monoFont = RegExp(r'mono|courier|consol|menlo|code|inconsolata|fira ?code|jetbrains|lucida ?console', caseSensitive: false);
final _boldFont = RegExp(r'bold|black|heavy|semibold|demi', caseSensitive: false);

/// One shown glyph: its text, its width (in thousandths of the font size),
/// and whether word spacing applies to it.
typedef _Glyph = (String, double, bool);

class _Font {
  _Font(this.pdf, Map<String, Object?> d) {
    final subtype = (pdf.resolve(d['Subtype']) as _Name?)?.v ?? '';
    final base = ((pdf.resolve(d['BaseFont']) as _Name?)?.v ?? '').replaceFirst(RegExp(r'^[A-Z]{6}\+'), '');
    composite = subtype == 'Type0';
    var descriptor = pdf.dict(d['FontDescriptor']);
    final encoding = pdf.resolve(d['Encoding']);

    if (composite) {
      final kids = pdf.resolve(d['DescendantFonts']);
      final cid = kids is List && kids.isNotEmpty ? pdf.dict(kids.first) : null;
      descriptor ??= pdf.dict(cid?['FontDescriptor']);
      final dw = pdf.resolve(cid?['DW']);
      defaultWidth = dw is num ? dw.toDouble() : 1000;
      final w = pdf.resolve(cid?['W']);
      if (w is List) _cidWidths(w);
      _ucs2 = encoding is _Name && RegExp('UCS2|UTF16').hasMatch(encoding.v);
    } else {
      final first = pdf.resolve(d['FirstChar']);
      final ws = pdf.resolve(d['Widths']);
      if (first is int && ws is List) {
        for (var i = 0; i < ws.length; i++) {
          final v = pdf.resolve(ws[i]);
          if (v is num) widths[first + i] = v.toDouble();
        }
      }
      final missing = pdf.resolve(descriptor?['MissingWidth']);
      defaultWidth = missing is num && missing > 0 ? missing.toDouble() : (widths.isEmpty ? 500 : 0);
      _simpleEncoding(base, encoding);
    }

    final flags = pdf.resolve(descriptor?['Flags']);
    final weight = pdf.resolve(descriptor?['FontWeight']);
    bold = _boldFont.hasMatch(base) || (flags is int && flags & (1 << 18) != 0) || (weight is num && weight >= 600);
    mono = _monoFont.hasMatch(base) || (flags is int && flags & 1 != 0);

    final tu = pdf.resolve(d['ToUnicode']);
    if (tu is _Stream) {
      final data = pdf.decode(tu);
      if (data != null) _cmap(data);
    }
  }

  final _Pdf pdf;
  late final bool composite;
  bool bold = false, mono = false;
  bool _ucs2 = false;
  final widths = <int, double>{};
  double defaultWidth = 1000;
  final toUnicode = <int, String>{};

  /// Code lengths in bytes, from the ToUnicode code space.
  final _ranges = <(int, int, int)>[];
  List<String?>? _encoding;

  void _cidWidths(List w) {
    var i = 0;
    while (i < w.length) {
      final c = pdf.resolve(w[i]);
      final next = i + 1 < w.length ? pdf.resolve(w[i + 1]) : null;
      if (c is int && next is List) {
        for (var k = 0; k < next.length; k++) {
          final v = pdf.resolve(next[k]);
          if (v is num) widths[c + k] = v.toDouble();
        }
        i += 2;
      } else if (c is int && next is int && i + 2 < w.length) {
        final v = pdf.resolve(w[i + 2]);
        if (v is num && next - c < 65536) {
          for (var k = c; k <= next; k++) {
            widths[k] = v.toDouble();
          }
        }
        i += 3;
      } else {
        i++;
      }
    }
  }

  void _simpleEncoding(String base, Object? encoding) {
    final table = List<String?>.of(_winAnsi);
    if (base.startsWith('Symbol')) {
      table[0xB7] = '•';
    } else if (base.startsWith('ZapfDingbats')) {
      table[0x33] = '✓';
      table[0x34] = '✔';
      table[0x6C] = '●';
      table[0x6E] = '■';
      table[0x6F] = '❏';
      table[0x71] = '❑';
    }
    Object? diffs;
    if (encoding is _Name) {
      if (encoding.v == 'MacRomanEncoding') _macRoman(table);
    } else if (encoding is Map<String, Object?>) {
      final be = pdf.resolve(encoding['BaseEncoding']);
      if (be is _Name && be.v == 'MacRomanEncoding') _macRoman(table);
      diffs = pdf.resolve(encoding['Differences']);
    }
    if (diffs is List) {
      var code = 0;
      for (final x in diffs) {
        final v = pdf.resolve(x);
        if (v is int) {
          code = v;
        } else if (v is _Name) {
          if (code < 256) table[code] = _glyphName(v.v);
          code++;
        }
      }
    }
    _encoding = table;
  }

  void _cmap(Uint8List data) {
    final lx = _Lexer(data);
    final tokens = <Object?>[];
    while (true) {
      final t = lx.token();
      if (t == null) break;
      tokens.add(_value(lx, first: t, refs: false));
    }
    int code(Object? v) {
      if (v is! Uint8List) return -1;
      var c = 0;
      for (final b in v) {
        c = c << 8 | b;
      }
      return c;
    }

    String text(Uint8List v) {
      final units = [for (var i = 0; i + 1 < v.length; i += 2) v[i] << 8 | v[i + 1]];
      return String.fromCharCodes(units.isEmpty && v.isNotEmpty ? v : units);
    }

    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (t is! _Op) continue;
      switch (t.v) {
        case 'begincodespacerange':
          for (i++; i + 1 < tokens.length && tokens[i] is Uint8List; i += 2) {
            final lo = tokens[i] as Uint8List;
            _ranges.add((lo.length, code(lo), code(tokens[i + 1])));
          }
        case 'beginbfchar':
          for (i++; i + 1 < tokens.length && tokens[i] is Uint8List; i += 2) {
            final dst = tokens[i + 1];
            if (dst is Uint8List) toUnicode[code(tokens[i])] = text(dst);
          }
        case 'beginbfrange':
          for (i++; i + 2 < tokens.length && tokens[i] is Uint8List; i += 3) {
            final lo = code(tokens[i]), hi = code(tokens[i + 1]);
            final dst = tokens[i + 2];
            if (hi < lo || hi - lo > 65535) continue;
            if (dst is Uint8List) {
              final units = [for (var k = 0; k + 1 < dst.length; k += 2) dst[k] << 8 | dst[k + 1]];
              if (units.isEmpty) continue;
              for (var c = lo; c <= hi; c++) {
                final u = [...units];
                u[u.length - 1] += c - lo;
                toUnicode[c] = String.fromCharCodes(u);
              }
            } else if (dst is List) {
              for (var k = 0; k < dst.length && lo + k <= hi; k++) {
                final d = dst[k];
                if (d is Uint8List) toUnicode[lo + k] = text(d);
              }
            }
          }
      }
    }
  }

  /// The glyphs a shown string draws.
  List<_Glyph> glyphs(Uint8List s) {
    final out = <_Glyph>[];
    var i = 0;
    while (i < s.length) {
      var len = composite ? 2 : 1;
      if (_ranges.isNotEmpty) {
        for (var n = 1; n <= 4 && i + n <= s.length; n++) {
          var c = 0;
          for (var k = 0; k < n; k++) {
            c = c << 8 | s[i + k];
          }
          if (_ranges.any((r) => r.$1 == n && c >= r.$2 && c <= r.$3)) {
            len = n;
            break;
          }
        }
      }
      if (i + len > s.length) len = s.length - i;
      var c = 0;
      for (var k = 0; k < len; k++) {
        c = c << 8 | s[i + k];
      }
      i += len;
      final text = toUnicode[c] ?? (composite ? (_ucs2 ? String.fromCharCode(c) : '') : (_encoding?[c & 0xFF] ?? ''));
      out.add((text, widths[c] ?? defaultWidth, len == 1 && c == 32));
    }
    return out;
  }
}

/// Windows-1252, which most simple fonts use.
final List<String?> _winAnsi = [
  for (var i = 0; i < 256; i++)
    i < 32
        ? null
        : i >= 0x80 && i < 0xA0
            ? const {
                0x80: '€', 0x82: '‚', 0x83: 'ƒ', 0x84: '„', 0x85: '…', 0x86: '†', 0x87: '‡', 0x88: 'ˆ', //
                0x89: '‰', 0x8A: 'Š', 0x8B: '‹', 0x8C: 'Œ', 0x8E: 'Ž', 0x91: '‘', 0x92: '’', 0x93: '“', //
                0x94: '”', 0x95: '•', 0x96: '–', 0x97: '—', 0x98: '˜', 0x99: '™', 0x9A: 'š', 0x9B: '›', //
                0x9C: 'œ', 0x9E: 'ž', 0x9F: 'Ÿ',
              }[i]
            : String.fromCharCode(i),
];

void _macRoman(List<String?> t) {
  const high = 'ÄÅÇÉÑÖÜáàâäãåçéèêëíìîïñóòôöõúùûü†°¢£§•¶ß®©™´¨≠ÆØ∞±≤≥¥µ∂∑∏π∫ªºΩæø¿¡¬√ƒ≈∆«»… ÀÃÕŒœ–—“”‘’÷◊ÿŸ⁄€‹›ﬁﬂ‡·‚„‰ÂÊÁËÈÍÎÏÌÓÔ'
      'ÒÚÛÙıˆ˜¯˘˙˚¸˝˛ˇ';
  for (var i = 0; i < high.length && 0x80 + i < 256; i++) {
    t[0x80 + i] = high[i];
  }
}

/// Unicode for a glyph name in an encoding's Differences.
String _glyphName(String n) {
  if (n.length == 1) return n;
  final uni = RegExp(r'^uni([0-9A-Fa-f]{4})').firstMatch(n) ?? RegExp(r'^u([0-9A-Fa-f]{4,6})$').firstMatch(n);
  if (uni != null) return String.fromCharCode(int.parse(uni.group(1)!, radix: 16));
  final base = n.split('.').first;
  if (base.length == 1) return base;
  return const {
        'space': ' ', 'exclam': '!', 'quotedbl': '"', 'numbersign': '#', 'dollar': r'$', 'percent': '%', //
        'ampersand': '&', 'quotesingle': "'", 'quoteright': '’', 'quoteleft': '‘', 'parenleft': '(', //
        'parenright': ')', 'asterisk': '*', 'plus': '+', 'comma': ',', 'hyphen': '-', 'minus': '−', //
        'period': '.', 'slash': '/', 'zero': '0', 'one': '1', 'two': '2', 'three': '3', 'four': '4', //
        'five': '5', 'six': '6', 'seven': '7', 'eight': '8', 'nine': '9', 'colon': ':', 'semicolon': ';', //
        'less': '<', 'equal': '=', 'greater': '>', 'question': '?', 'at': '@', 'bracketleft': '[', //
        'backslash': r'\', 'bracketright': ']', 'asciicircum': '^', 'underscore': '_', 'grave': '`', //
        'braceleft': '{', 'bar': '|', 'braceright': '}', 'asciitilde': '~', 'bullet': '•', //
        'endash': '–', 'emdash': '—', 'quotedblleft': '“', 'quotedblright': '”', 'ellipsis': '…', //
        'fi': 'fi', 'fl': 'fl', 'ff': 'ff', 'ffi': 'ffi', 'ffl': 'ffl', 'nbspace': ' ', 'periodcentered': '·', //
        'checkmark': '✓', 'copyright': '©', 'registered': '®', 'trademark': '™', 'degree': '°', //
        'multiply': '×', 'divide': '÷', 'arrowright': '→', 'arrowleft': '←',
      }[base] ??
      '';
}

// ---- Reading a page ----

/// A piece of text where it was drawn.
class _Frag {
  _Frag(this.text, this.x, this.y, this.endX, this.size, this.bold, this.mono);
  final String text;
  final double x, y, endX, size;
  final bool bold, mono;
}

/// One line of a page.
class _Line {
  _Line(this.page, this.y, this.size);
  final int page;
  final double y;
  double size;
  final frags = <_Frag>[];
  String text = '';
  double x = 0;
  bool bold = false, mono = false;
}

typedef _M = List<double>;
_M _mul(_M m, _M n) => [
      m[0] * n[0] + m[1] * n[2],
      m[0] * n[1] + m[1] * n[3],
      m[2] * n[0] + m[3] * n[2],
      m[2] * n[1] + m[3] * n[3],
      m[4] * n[0] + m[5] * n[2] + n[4],
      m[4] * n[1] + m[5] * n[3] + n[5],
    ];
const _identity = [1.0, 0.0, 0.0, 1.0, 0.0, 0.0];

class _State {
  _M ctm = _identity;
  _Font? font;
  double size = 12, charSpace = 0, wordSpace = 0, scale = 1, leading = 0, rise = 0;

  _State copy() => _State()
    ..ctm = ctm
    ..font = font
    ..size = size
    ..charSpace = charSpace
    ..wordSpace = wordSpace
    ..scale = scale
    ..leading = leading
    ..rise = rise;
}

class _PageReader {
  _PageReader(this.pdf, this.page, this.index);
  final _Pdf pdf;
  final _Page page;
  final int index;
  final frags = <_Frag>[];
  final _fonts = <Object, _Font?>{};

  /// Small round or square shapes, which may be list bullets drawn as
  /// graphics (as browsers print them): centre x, centre y, size.
  final dots = <(double, double, double)>[];

  List<_Line> lines() {
    final contents = pdf.resolve(page.dict['Contents']);
    final parts = contents is List ? contents.map(pdf.resolve).toList() : [contents];
    final data = BytesBuilder(copy: false);
    for (final p in parts) {
      if (p is _Stream) {
        final d = pdf.decode(p);
        if (d != null) {
          data.add(d);
          data.addByte(10);
        }
      }
    }
    _run(data.takeBytes(), page.resources, _State(), 0);
    return _group();
  }

  _Font? _font(Map<String, Object?>? resources, String name) {
    final fonts = pdf.dict(resources?['Font']);
    final ref = fonts?[name];
    if (ref == null) return null;
    final key = ref is _Ref ? ref.n : ref;
    return _fonts.putIfAbsent(key, () {
      final d = pdf.dict(ref);
      try {
        return d == null ? null : _Font(pdf, d);
      } catch (_) {
        return null;
      }
    });
  }

  void _run(Uint8List content, Map<String, Object?>? res, _State gs, int depth) {
    final lx = _Lexer(content);
    final stack = <_State>[];
    final args = <Object?>[];
    var tm = _identity, tlm = _identity;

    void show(Uint8List s) {
      final font = gs.font;
      if (font == null) return;
      final m = _mul(tm, gs.ctm);
      final size = gs.size * math.sqrt(m[2] * m[2] + m[3] * m[3]);
      final x0 = m[4], y0 = m[5] + gs.rise;
      final text = StringBuffer();
      for (final (t, w, space) in font.glyphs(s)) {
        text.write(t);
        final tx = (w / 1000 * gs.size + gs.charSpace + (space ? gs.wordSpace : 0)) * gs.scale;
        tm = [tm[0], tm[1], tm[2], tm[3], tm[4] + tx * tm[0], tm[5] + tx * tm[1]];
      }
      final end = _mul(tm, gs.ctm);
      if (text.isNotEmpty) frags.add(_Frag(text.toString(), x0, y0, end[4], size, font.bold, font.mono));
    }

    void move(double tx, double ty) {
      tlm = _mul([1, 0, 0, 1, tx, ty], tlm);
      tm = tlm;
    }

    double n(int i) => i < args.length && args[i] is num ? (args[i] as num).toDouble() : 0;

    // The current path's bounds, on the page.
    var x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
    void point(double x, double y) {
      final m = gs.ctm;
      final px = x * m[0] + y * m[2] + m[4], py = x * m[1] + y * m[3] + m[5];
      x0 = math.min(x0, px);
      x1 = math.max(x1, px);
      y0 = math.min(y0, py);
      y1 = math.max(y1, py);
    }

    void paint() {
      final w = x1 - x0, h = y1 - y0;
      if (w >= 1.2 && h >= 1.2 && w <= 9 && h <= 9 && w / h > 0.6 && w / h < 1.6) dots.add(((x0 + x1) / 2, (y0 + y1) / 2, math.max(w, h)));
      x0 = y0 = double.infinity;
      x1 = y1 = -double.infinity;
    }

    while (true) {
      final t = lx.token();
      if (t == null) break;
      if (t is! _Op || t.v == '[' || t.v == '<<') {
        args.add(t is _Op ? _value(lx, first: t, refs: false) : t);
        continue;
      }
      switch (t.v) {
        case 'q':
          stack.add(gs.copy());
        case 'Q':
          if (stack.isNotEmpty) gs = stack.removeLast();
        case 'cm':
          if (args.length >= 6) gs.ctm = _mul([n(0), n(1), n(2), n(3), n(4), n(5)], gs.ctm);
        case 'BT':
          tm = tlm = _identity;
        case 'Tf':
          if (args.length >= 2 && args[0] is _Name) {
            gs.font = _font(res, (args[0] as _Name).v);
            gs.size = n(1);
          }
        case 'Tc':
          gs.charSpace = n(0);
        case 'Tw':
          gs.wordSpace = n(0);
        case 'Tz':
          gs.scale = n(0) / 100;
        case 'TL':
          gs.leading = n(0);
        case 'Ts':
          gs.rise = n(0);
        case 'Td':
          move(n(0), n(1));
        case 'TD':
          gs.leading = -n(1);
          move(n(0), n(1));
        case 'Tm':
          if (args.length >= 6) tm = tlm = [n(0), n(1), n(2), n(3), n(4), n(5)];
        case 'T*':
          move(0, -gs.leading);
        case 'Tj':
          if (args.isNotEmpty && args.last is Uint8List) show(args.last as Uint8List);
        case "'":
          move(0, -gs.leading);
          if (args.isNotEmpty && args.last is Uint8List) show(args.last as Uint8List);
        case '"':
          if (args.length >= 3) {
            gs.wordSpace = n(0);
            gs.charSpace = n(1);
          }
          move(0, -gs.leading);
          if (args.isNotEmpty && args.last is Uint8List) show(args.last as Uint8List);
        case 'TJ':
          final items = args.isNotEmpty && args.last is List ? args.last as List : const [];
          for (final it in items) {
            if (it is Uint8List) {
              show(it);
            } else if (it is num) {
              final tx = -it / 1000 * gs.size * gs.scale;
              tm = [tm[0], tm[1], tm[2], tm[3], tm[4] + tx * tm[0], tm[5] + tx * tm[1]];
            }
          }
        case 'Do':
          if (depth < 4 && args.isNotEmpty && args.last is _Name) {
            final xo = pdf.resolve(pdf.dict(res?['XObject'])?[(args.last as _Name).v]);
            if (xo is _Stream && pdf.resolve(xo.dict['Subtype']) == const _Name('Form')) {
              final data = pdf.decode(xo);
              if (data != null) {
                final mx = pdf.resolve(xo.dict['Matrix']);
                final inner = gs.copy();
                if (mx is List && mx.length == 6 && mx.every((v) => v is num)) {
                  inner.ctm = _mul([for (final v in mx) (v as num).toDouble()], gs.ctm);
                }
                _run(data, pdf.dict(xo.dict['Resources']) ?? res, inner, depth + 1);
              }
            }
          }
        case 'm' || 'l':
          point(n(0), n(1));
        case 'c':
          point(n(0), n(1));
          point(n(2), n(3));
          point(n(4), n(5));
        case 'v' || 'y':
          point(n(0), n(1));
          point(n(2), n(3));
        case 're':
          point(n(0), n(1));
          point(n(0) + n(2), n(1) + n(3));
        case 'f' || 'F' || 'f*' || 'B' || 'B*' || 'b' || 'b*' || 'S' || 's':
          paint();
        case 'n':
          x0 = y0 = double.infinity;
          x1 = y1 = -double.infinity;
        case 'BI':
          // An inline image: skip its data.
          while (true) {
            final x = lx.token();
            if (x == null || (x is _Op && x.v == 'ID')) break;
          }
          lx.i++;
          final end = _findEI(content, lx.i);
          lx.i = end;
      }
      args.clear();
    }
  }

  static int _findEI(Uint8List b, int from) {
    for (var i = from; i + 2 < b.length; i++) {
      if (_isWs(b[i]) && b[i + 1] == 0x45 && b[i + 2] == 0x49 && (i + 3 >= b.length || _isWs(b[i + 3]))) return i + 3;
    }
    return b.length;
  }

  /// Pieces of text into lines, top to bottom, left to right.
  List<_Line> _group() {
    final lines = <_Line>[];
    for (final f in frags) {
      if (f.size <= 0.5) continue;
      _Line? line;
      for (var i = lines.length - 1; i >= 0 && i >= lines.length - 40; i--) {
        final l = lines[i];
        if ((l.y - f.y).abs() <= 0.45 * math.min(l.size, f.size)) {
          line = l;
          break;
        }
      }
      line ??= () {
        final l = _Line(index, f.y, f.size);
        lines.add(l);
        return l;
      }();
      line.frags.add(f);
      if (f.text.trim().isNotEmpty && f.size > line.size) line.size = f.size;
    }
    for (final l in lines) {
      l.frags.sort((a, b) => a.x.compareTo(b.x));
      var chars = 0, bold = 0, mono = 0;
      final sizes = <double, int>{};
      for (final f in l.frags) {
        final visible = f.text.trim().length;
        chars += visible;
        if (f.bold) bold += visible;
        if (f.mono) mono += visible;
        final key = (f.size * 2).round() / 2;
        if (visible > 0) sizes[key] = (sizes[key] ?? 0) + visible;
      }
      l.bold = chars > 0 && bold >= chars * 0.7;
      l.mono = chars > 0 && mono >= chars * 0.9;
      if (sizes.isNotEmpty) l.size = sizes.entries.reduce((a, b) => b.value > a.value ? b : a).key;

      // The text, with bold and code marked where only part of the line has it.
      final out = StringBuffer();
      _Frag? prev;
      var style = 0; // 1 bold, 8 code
      void mark(int next) {
        if (next == style) return;
        final text = out.toString();
        final trail = text.length - text.trimRight().length;
        final body = text.substring(0, text.length - trail);
        out
          ..clear()
          ..write(body)
          ..write(style == 8 ? '`' : (style == 1 ? '**' : ''))
          ..write(' ' * trail)
          ..write(next == 8 ? '`' : (next == 1 ? '**' : ''));
        style = next;
      }

      for (final f in l.frags) {
        if (prev != null) {
          final gap = f.x - prev.endX;
          final spaced = out.toString().endsWith(' ') || f.text.startsWith(' ');
          if (!spaced && gap > 0.15 * math.max(f.size, prev.size)) out.write(' ');
        }
        if (out.isEmpty) l.x = f.x;
        final t = f.text.trim();
        if (t.isNotEmpty && !_bullet.hasMatch(t)) {
          final lead = f.text.length - f.text.trimLeft().length;
          out.write(f.text.substring(0, lead));
          mark(f.mono && !l.mono ? 8 : (f.bold && !l.bold ? 1 : 0));
          out.write(f.text.substring(lead));
        } else {
          out.write(f.text);
        }
        prev = f;
      }
      mark(0);
      l.text = _clean(out.toString());
      // A bullet drawn as a shape just left of the line, level with its letters.
      if (!_bullet.hasMatch(l.text.trim())) {
        for (final (cx, cy, d) in dots) {
          if (cx < l.x && l.x - cx <= l.size * 2.5 && (cy - (l.y + l.size * 0.3)).abs() <= l.size * 0.4 && d <= l.size * 0.7) {
            l.text = '• ${l.text.trim()}';
            l.x = cx;
            break;
          }
        }
      }
    }
    lines.removeWhere((l) => l.text.trim().isEmpty);
    lines.sort((a, b) => b.y.compareTo(a.y));
    return lines;
  }
}

String _clean(String s) => s
    .replaceAll('ﬁ', 'fi')
    .replaceAll('ﬂ', 'fl')
    .replaceAll('ﬀ', 'ff')
    .replaceAll('ﬃ', 'ffi')
    .replaceAll('ﬄ', 'ffl')
    .replaceAll('\u00AD', '')
    .replaceAll(RegExp('[\u00A0\u2000-\u200A\u202F]'), ' ')
    .replaceAll(RegExp('[\u0000-\u0008\u000B-\u001F]'), '');

// ---- Lines into Markdown ----

const _uncheckedBoxes = '☐❏❑□◻\uF0A8\uF06F\uF071';
const _checkedBoxes = '☑☒✓✔✅\uF0FE\uF0FC\uF078';
final _bullet = RegExp('^([•●○◦▪▫■‣⁃∙·◆◇❖➢➤►▶$_uncheckedBoxes$_checkedBoxes]|[\uF000-\uF0FF])');
final _dashBullet = RegExp(r'^[-–—*](?=\s)');
final _numbered = RegExp(r'^(\d{1,3})[.)](?=\s)');
final _pageNumber = RegExp(r'^(page\s*)?\d{1,4}(\s*(of|/)\s*\d{1,4})?$', caseSensitive: false);

enum _K { heading, item, code, text }

class _Block {
  _Block(this.kind, this.text, {this.level = 0, this.marker = '', required this.last});
  final _K kind;
  String text;
  int level;
  final String marker;
  _Line last;
  final code = <_Line>[];
}

class _Layout {
  _Layout(this.pages);
  final List<List<_Line>> pages;

  List<_Line> _content() {
    // Running headers and footers: the same text in the same place on most pages.
    final counts = <String, int>{};
    String key(_Line l) => '${l.text.replaceAll(RegExp(r'\d+'), '#')}@${(l.y / 3).round()}';
    for (final p in pages) {
      for (final k in {for (final l in p) key(l)}) {
        counts[k] = (counts[k] ?? 0) + 1;
      }
    }
    final repeated = pages.length >= 3 ? {for (final e in counts.entries) if (e.value >= pages.length * 0.6) e.key} : <String>{};
    final out = <_Line>[];
    for (final p in pages) {
      for (final (i, l) in p.indexed) {
        if (repeated.contains(key(l))) continue;
        if ((i == 0 || i == p.length - 1) && _pageNumber.hasMatch(l.text.trim())) continue;
        out.add(l);
      }
    }
    return out;
  }

  String markdown() {
    final lines = _content();
    if (lines.isEmpty) return '';

    // Body text is the size with the most characters; bigger sizes are headings.
    final bySize = <double, int>{};
    for (final l in lines) {
      bySize[l.size] = (bySize[l.size] ?? 0) + l.text.length;
    }
    final body = bySize.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    final headingSizes = [for (final s in bySize.keys) if (s >= body * 1.15 && s >= body + 1) s]..sort((a, b) => b.compareTo(a));
    int? headingLevel(_Line l) {
      final i = headingSizes.indexOf(l.size);
      return i < 0 ? null : math.min(i + 1, 4);
    }

    // The usual gap between lines of a paragraph.
    final gaps = <double>[];
    for (var i = 1; i < lines.length; i++) {
      final a = lines[i - 1], b = lines[i];
      final g = a.y - b.y;
      if (a.page == b.page && a.size == body && b.size == body && g > 0 && g < body * 3) gaps.add(g);
    }
    gaps.sort();
    final lead = gaps.isEmpty ? body * 1.3 : gaps[gaps.length ~/ 2];

    final blocks = <_Block>[];
    final listXs = <double>[];
    for (final l in lines) {
      final prev = blocks.isEmpty ? null : blocks.last;
      final samePage = prev != null && prev.last.page == l.page;
      final gap = samePage ? prev.last.y - l.y : double.infinity;
      final close = gap <= lead * 1.35 * math.max(1, l.size / body);
      final text = l.text.trim();

      final level = headingLevel(l);
      if (level != null) {
        listXs.clear();
        if (prev != null && prev.kind == _K.heading && prev.level == level && samePage && gap <= l.size * 1.8) {
          prev.text = '${prev.text} $text';
          prev.last = l;
        } else {
          blocks.add(_Block(_K.heading, text, level: level, last: l));
        }
        continue;
      }

      if (l.mono) {
        if (prev != null && prev.kind == _K.code && (samePage ? gap <= lead * 3 : true)) {
          prev.code.add(l);
          prev.last = l;
        } else {
          blocks.add(_Block(_K.code, '', last: l)..code.add(l));
        }
        continue;
      }

      final bullet = _bullet.firstMatch(text) ?? _dashBullet.firstMatch(text);
      final number = _numbered.firstMatch(text);
      if (bullet != null || number != null) {
        final glyph = bullet?.group(0) ?? '';
        final box = _uncheckedBoxes.contains(glyph) && glyph.isNotEmpty
            ? '[ ] '
            : (_checkedBoxes.contains(glyph) && glyph.isNotEmpty ? '[x] ' : '');
        final rest = text.substring((bullet ?? number)!.end).trim();
        if (rest.isEmpty) continue;
        var at = listXs.indexWhere((x) => (x - l.x).abs() <= 4);
        if (at < 0) {
          listXs
            ..add(l.x)
            ..sort();
          at = listXs.indexOf(l.x);
        }
        blocks.add(_Block(_K.item, rest, level: at, marker: '${number != null ? '1.' : '-'} $box', last: l));
        continue;
      }

      // A wrapped list item continues, indented under its text.
      if (prev != null && prev.kind == _K.item && samePage && close && l.x > prev.last.x + 3) {
        prev.text = '${prev.text} $text';
        prev.last = l;
        continue;
      }

      if (listXs.isNotEmpty && l.x <= listXs.first + 2) listXs.clear();
      if (prev != null && prev.kind == _K.text && prev.last.bold == l.bold && (l.x - prev.last.x).abs() < 40) {
        // The same paragraph: on the next line, or over a page break mid-sentence.
        final carriesOn = samePage ? close : !RegExp(r'[.!?:]$').hasMatch(prev.text) && prev.last.page == l.page - 1;
        if (carriesOn) {
          prev.text = '${prev.text} $text';
          prev.last = l;
          continue;
        }
      }
      blocks.add(_Block(_K.text, text, last: l));
    }

    final out = StringBuffer();
    _K? last;
    for (final b in blocks) {
      if (out.isNotEmpty && !(b.kind == _K.item && last == _K.item)) out.write('\n');
      switch (b.kind) {
        case _K.heading:
          out.write('${'#' * b.level} ${b.text}\n');
        case _K.item:
          out.write('${'  ' * b.level}${b.marker}${b.text}\n');
        case _K.text:
          var t = b.text.replaceAll(RegExp(r' {2,}'), ' ');
          // Prose that starts with ``` or ~~~ mustn't open a code block.
          if (t.startsWith('```') || t.startsWith('~~~')) t = '\u200B$t';
          out.write('${b.last.bold && t.length < 300 ? '**$t**' : t}\n');
        case _K.code:
          final left = b.code.map((l) => l.x).reduce(math.min);
          final char = b.code.first.size * 0.6;
          out.write('```\n');
          for (var i = 0; i < b.code.length; i++) {
            final l = b.code[i];
            if (i > 0 && l.page == b.code[i - 1].page && b.code[i - 1].y - l.y > lead * 1.7) out.write('\n');
            out.write('${' ' * ((l.x - left) / char).round()}${l.text.trimRight()}\n');
          }
          out.write('```\n');
      }
      last = b.kind;
    }
    return out.toString();
  }
}
