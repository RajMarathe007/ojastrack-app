import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/domain/import/import_file.dart';
import 'package:ojastrack/domain/prep_import.dart';

// ---- Made-up Word documents ----

const _ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml"';

Uint8List docx(String body, {String styles = '', String numbering = '', String rels = ''}) {
  final a = Archive()
    ..add(ArchiveFile.string('[Content_Types].xml', '<?xml version="1.0"?><Types/>'))
    ..add(ArchiveFile.string('word/document.xml', '<?xml version="1.0" encoding="UTF-8"?><w:document $_ns><w:body>$body</w:body></w:document>'));
  if (styles.isNotEmpty) a.add(ArchiveFile.string('word/styles.xml', '<w:styles $_ns>$styles</w:styles>'));
  if (numbering.isNotEmpty) a.add(ArchiveFile.string('word/numbering.xml', '<w:numbering $_ns>$numbering</w:numbering>'));
  if (rels.isNotEmpty) {
    a.add(ArchiveFile.string('word/_rels/document.xml.rels',
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">$rels</Relationships>'));
  }
  return ZipEncoder().encodeBytes(a);
}

String p(String runs, {String props = ''}) => '<w:p>${props.isEmpty ? '' : '<w:pPr>$props</w:pPr>'}$runs</w:p>';
String r(String text, {String props = ''}) =>
    '<w:r>${props.isEmpty ? '' : '<w:rPr>$props</w:rPr>'}<w:t xml:space="preserve">$text</w:t></w:r>';
String style(String id) => '<w:pStyle w:val="$id"/>';
String list(int numId, [int level = 0]) => '<w:numPr><w:ilvl w:val="$level"/><w:numId w:val="$numId"/></w:numPr>';

const styles = '''
<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/></w:style>
<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/></w:style>
<w:style w:type="paragraph" w:styleId="Code"><w:name w:val="Code"/></w:style>''';

const numbering = '''
<w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/><w:lvlText w:val="●"/></w:lvl><w:lvl w:ilvl="1"><w:numFmt w:val="bullet"/><w:lvlText w:val="○"/></w:lvl></w:abstractNum>
<w:abstractNum w:abstractNumId="2"><w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/></w:lvl></w:abstractNum>
<w:abstractNum w:abstractNumId="3"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/><w:lvlText w:val="☐"/></w:lvl></w:abstractNum>
<w:num w:numId="1"><w:abstractNumId w:val="1"/></w:num>
<w:num w:numId="2"><w:abstractNumId w:val="2"/></w:num>
<w:num w:numId="3"><w:abstractNumId w:val="3"/></w:num>''';

// ---- Made-up PDFs ----

/// Bytes of a PDF whose objects are numbered from 1 in order; object 1 is
/// the catalog. Each object is its text, its bytes for a stream, or null
/// for a number kept in an object stream instead.
Uint8List pdf(List<Object?> objects, {String trailer = ''}) {
  final out = BytesBuilder();
  void w(String s) => out.add(latin1.encode(s));
  w('%PDF-1.7\n%\xE2\xE3\xCF\xD3\n');
  final offsets = <int>[];
  for (final (i, o) in objects.indexed) {
    offsets.add(o == null ? 0 : out.length);
    if (o == null) continue;
    w('${i + 1} 0 obj\n');
    o is String ? w(o) : out.add(o as List<int>);
    w('\nendobj\n');
  }
  final xref = out.length;
  w('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    w('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  w('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R $trailer>>\nstartxref\n$xref\n%%EOF\n');
  return out.takeBytes();
}

/// A stream object; compressed with Flate when [flate].
List<int> stream(String dict, List<int> data, {bool flate = false}) {
  final body = flate ? const ZLibEncoder().encodeBytes(data) : data;
  return [
    ...latin1.encode('<< $dict ${flate ? '/Filter /FlateDecode ' : ''}/Length ${body.length} >>\nstream\n'),
    ...body,
    ...latin1.encode('\nendstream'),
  ];
}

const pages3 = '<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R] /Count 3 >>';

/// Text in the composite font below: each character's code is its
/// Unicode value + 100, two bytes; ☐ and ☒ are 0300 and 0301.
String hex(String s) => '<${[
      for (final c in s.runes) (c == 0x2610 ? 0x300 : (c == 0x2612 ? 0x301 : c + 100)).toRadixString(16).padLeft(4, '0'),
    ].join()}>';

void main() {
  group('reading files', () {
    test('text is read as it is, in UTF-8 or UTF-16', () {
      final md = readImportFile('roadmap.md', utf8.encode('# Go\n- [x] Variables'));
      expect((md.source, md.markdown), (ImportSource.text, '# Go\n- [x] Variables'));
      expect(readImportFile('notes', Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('Hi')])).markdown, 'Hi');
      final utf16 = Uint8List.fromList([0xFF, 0xFE, for (final c in 'Hé ☐'.codeUnits) ...[c & 0xFF, c >> 8]]);
      expect(readImportFile('notes.txt', utf16).markdown, 'Hé ☐');
    });

    test('other files are turned away with what to do instead', () {
      String why(String name, List<int> bytes) {
        try {
          readImportFile(name, Uint8List.fromList(bytes));
          return 'read';
        } on ImportProblem catch (e) {
          return e.message;
        }
      }

      expect(why('old.doc', [0xD0, 0xCF, 0x11, 0xE0, 0, 0]), startsWith('That’s an older Word file'));
      expect(why('notes.rtf', '{\\rtf1 hello}'.codeUnits), startsWith('That’s a Rich Text file'));
      expect(why('photo.png', [0x89, 0x50, 0x4E, 0x47, 0, 0]), startsWith('Pictures can’t be read'));
      expect(why('data.bin', [1, 2, 0, 3]), startsWith('That isn’t a document'));
      final zip = ZipEncoder().encodeBytes(Archive()..add(ArchiveFile.string('a.txt', 'x')));
      expect(why('sheet.xlsx', zip), startsWith('Only Word documents, PDFs and text files'));
      expect(why('notes.docx', zip), contains('has no text'));
      expect(why('notes.docx', [0x50, 0x4B, 0x03, 0x04, 9, 9, 9]), contains('looks damaged'));
      expect(why('huge.md', Uint8List(maxImportBytes + 1)), contains('over 30 MB'));
    });
  });

  group('Word documents', () {
    test('headings, lists, checkboxes, marks, links, code and tables', () {
      final body = [
        p(r('Go Roadmap'), props: style('Title')),
        p(r('Module 1 — Basics'), props: style('Heading1')),
        // Runs split mid-word, as Google Docs writes them.
        p('${r('Vari', props: '<w:b/>')}${r('ables', props: '<w:b/>')}${r(' and ')}${r('consts', props: '<w:rFonts w:ascii="Consolas"/>')}',
            props: list(1)),
        p(r('Shadowing'), props: list(1, 1)),
        p(r('Pointers'), props: list(3)), // a Google Docs checklist
        p('<w:sdt><w:sdtPr><w14:checkbox><w14:checked w14:val="1"/></w14:checkbox></w:sdtPr>'
            '<w:sdtContent>${r('☒')}</w:sdtContent></w:sdt>${r(' Structs')}'), // a Word checkbox
        p(r('Arrays'), props: list(2)),
        p('${r('Learn more at ')}<w:hyperlink r:id="rId5">${r('go.dev')}</w:hyperlink>'),
        p(r('func main() {'), props: style('Code')),
        p('<w:r><w:tab/><w:t>fmt.Println()</w:t></w:r>', props: style('Code')),
        p(r('}'), props: style('Code')),
        '<w:tbl><w:tr><w:tc>${p(r('Topic'))}</w:tc><w:tc>${p(r('Done'))}</w:tc></w:tr>'
            '<w:tr><w:tc>${p(r('Maps'))}</w:tc><w:tc>${p(r('yes'))}</w:tc></w:tr></w:tbl>',
        p(''),
        // Tracked changes and field codes: only what shows is kept.
        p('<w:del><w:r><w:delText>removed</w:delText></w:r></w:del><w:ins>${r('added')}</w:ins>'),
        p('<w:r><w:instrText>HYPERLINK "x"</w:instrText></w:r>${r('Shown')}'),
      ].join();
      final read = readImportFile(
        'Roadmap.docx',
        docx(body,
            styles: styles,
            numbering: numbering,
            rels: '<Relationship Id="rId5" Type="hyperlink" Target="https://go.dev" TargetMode="External"/>'),
      );
      expect(read.source, ImportSource.word);
      expect(read.markdown, '''
# Go Roadmap

## Module 1 — Basics

- **Variables** and `consts`
  - Shadowing
- [ ] Pointers
- [x] Structs
1. Arrays

Learn more at [go.dev](https://go.dev)

```
func main() {
    fmt.Println()
}
```

| Topic | Done |
| --- | --- |
| Maps | yes |

added

Shown
''');
      final roadmap = parseRoadmap(read.markdown);
      expect(roadmap.title, 'Go Roadmap');
      expect(roadmap.modules.single.items.map((i) => (i.title, i.done)), [
        ('Variables and consts', false),
        ('Pointers', false),
        ('Structs', true),
        ('Arrays', false),
      ]);
    });

    test('headings start at # whatever level the document uses', () {
      final read = readImportFile(
          'r.docx',
          docx(p(r('Plan'), props: '<w:outlineLvl w:val="1"/>') + p(r('Week 1'), props: '<w:outlineLvl w:val="2"/>') + p(r('Read'), props: list(1)),
              numbering: numbering));
      expect(read.markdown, '# Plan\n\n## Week 1\n\n- Read\n');
    });
  });

  group('PDFs', () {
    test('simple fonts: headings by size, bullets, a wrapped item, paragraphs and code', () {
      const content = r'''
BT /F2 20 Tf 72 720 Td (Go Roadmap) Tj ET
BT /F2 15 Tf 72 680 Td (Module 1: Basics) Tj ET
BT /F1 12 Tf 72 655 Td (\225 Variables and constants) Tj ET
BT /F1 12 Tf 72 640 Td (\225 Functions with named returns and) Tj ET
BT /F1 12 Tf 84 625 Td (variadic arguments) Tj ET
BT /F1 12 Tf 72 600 Td (Go is a compiled language. It is) Tj 0 -15 Td (simple and fast.) Tj ET
BT /F3 10 Tf 72 570 Td (func main\(\) {) Tj ET
BT /F3 10 Tf 96 558 Td (fmt.Println\("hi"\)) Tj ET
BT /F3 10 Tf 72 546 Td (}) Tj ET
BT /F2 15 Tf 72 510 Td (Module 2: Collections) Tj ET
BT /F1 12 Tf 72 485 Td (1. Arrays) Tj ET
BT /F1 12 Tf 72 470 Td (2. Slices) Tj ET
BT /F1 10 Tf 300 40 Td (1) Tj ET
''';
      final bytes = pdf([
        '<< /Type /Catalog /Pages 2 0 R >>',
        '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
            '/Resources << /Font << /F1 4 0 R /F2 5 0 R /F3 6 0 R >> >> /Contents 7 0 R >>',
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
        '<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>',
        stream('', latin1.encode(content)),
      ]);
      final read = readImportFile('roadmap.pdf', bytes);
      expect(read.source, ImportSource.pdf);
      expect(read.markdown, '''
# Go Roadmap

## Module 1: Basics

- Variables and constants
- Functions with named returns and variadic arguments

Go is a compiled language. It is simple and fast.

```
func main() {
    fmt.Println("hi")
}
```

## Module 2: Collections

1. Arrays
1. Slices
''');
      final roadmap = parseRoadmap(read.markdown);
      expect(roadmap.title, 'Go Roadmap');
      expect(roadmap.modules.map((m) => m.items.length), [2, 2]);
    });

    test('composite fonts, compression, packed objects, drawn bullets and running headers', () {
      // Three pages under a repeated header and footer. Page 1 has bullets
      // drawn as small squares, kerned text and checkboxes; its last
      // sentence runs on to page 2; page 3 has a bold question.
      String header(int page) => 'BT /F1 9 Tf 72 760 Td ${hex('Go Notes')} Tj ET\n'
          'BT /F1 9 Tf 280 30 Td ${hex('Page $page of 3')} Tj ET\n';
      final page1 = '${header(1)}'
          'BT /F1 18 Tf 72 700 Td ${hex('Slices')} Tj ET\n'
          '68 655 3 3 re f\n'
          'BT /F1 12 Tf 80 652 Td [${hex('Var')} 20 ${hex('iables')} -500 ${hex('hold')} -500 ${hex('values')}] TJ ET\n'
          '68 640 3 3 re f\n'
          'BT /F1 12 Tf 80 637 Td ${hex('Append grows them')} Tj ET\n'
          'BT /F1 12 Tf 72 610 Td ${hex('☒ Read the spec')} Tj ET\n'
          'BT /F1 12 Tf 72 595 Td ${hex('☐ Write a benchmark')} Tj ET\n'
          'BT /F1 12 Tf 72 570 Td ${hex('Capacity doubles while the slice is small, so this sentence carries')} Tj ET\n';
      final page2 = '${header(2)}'
          'BT /F1 12 Tf 72 720 Td ${hex('on to the next page.')} Tj ET\n'
          'BT /F1 12 Tf 72 670 Td ${hex('A second paragraph.')} Tj ET\n';
      final page3 = '${header(3)}'
          'BT /F1 18 Tf 72 700 Td ${hex('Maps')} Tj ET\n'
          'BT /F2 12 Tf 72 670 Td (Q1. What is a map?) Tj ET\n'
          'BT /F1 12 Tf 72 645 Td ${hex('A hash table from keys to values.')} Tj ET\n';
      const cmap = '''
/CIDInit /ProcSet findresource begin 12 dict begin begincmap
1 begincodespacerange <0000> <FFFF> endcodespacerange
2 beginbfchar <0300> <2610> <0301> <2612> endbfchar
1 beginbfrange <0084> <00E2> <0020> endbfrange
endcmap CMapName currentdict /CMap defineresource pop end end''';
      // The fonts live in a compressed object stream, as PDF 1.5 allows.
      const font = '<< /Type /Font /Subtype /Type0 /BaseFont /ABCDEF+NotoSans /Encoding /Identity-H '
          '/DescendantFonts [10 0 R] /ToUnicode 11 0 R >>';
      const cid = '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /ABCDEF+NotoSans /DW 500 >>';
      const packed = '9 0 10 ${font.length + 1} ';
      final objStm = latin1.encode('$packed$font $cid');
      final bytes = pdf([
        '<< /Type /Catalog /Pages 2 0 R >>',
        pages3,
        '<< /Type /Page /Parent 2 0 R /Resources 6 0 R /Contents 7 0 R >>',
        '<< /Type /Page /Parent 2 0 R /Resources 6 0 R /Contents 8 0 R >>',
        '<< /Type /Page /Parent 2 0 R /Resources 6 0 R /Contents 13 0 R >>',
        '<< /Font << /F1 9 0 R /F2 14 0 R >> >>',
        stream('', latin1.encode(page1), flate: true),
        stream('', latin1.encode(page2), flate: true),
        null, // 9 and 10 are packed in 12
        null,
        stream('', latin1.encode(cmap), flate: true),
        stream('/Type /ObjStm /N 2 /First ${packed.length}', objStm, flate: true),
        stream('', latin1.encode(page3), flate: true),
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>',
      ]);
      final read = readImportFile('notes.pdf', bytes);
      expect(read.markdown, '''
# Slices

- Variables hold values
- Append grows them
- [x] Read the spec
- [ ] Write a benchmark

Capacity doubles while the slice is small, so this sentence carries on to the next page.

A second paragraph.

# Maps

**Q1. What is a map?**

A hash table from keys to values.
''');
      expect(extractCards(read.markdown).map((c) => (c.question, c.answer)), [('What is a map?', 'A hash table from keys to values.')]);
    });

    test('code inside a line is marked', () {
      const content = '''
BT /F1 12 Tf 72 700 Td (Use the) Tj ET
BT /F2 12 Tf 120 700 Td (append) Tj ET
BT /F1 12 Tf 160 700 Td (function.) Tj ET
BT /F1 12 Tf 72 685 Td (Another line of text here.) Tj ET
''';
      final bytes = pdf([
        '<< /Type /Catalog /Pages 2 0 R >>',
        '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        '<< /Type /Page /Parent 2 0 R /Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >>',
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        '<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>',
        stream('', latin1.encode(content)),
      ]);
      expect(readImportFile('a.pdf', bytes).markdown, 'Use the `append` function. Another line of text here.\n');
    });

    test('locked and scanned PDFs say why they can’t be read', () {
      String why(Uint8List bytes) {
        try {
          readImportFile('x.pdf', bytes);
          return 'read';
        } on ImportProblem catch (e) {
          return e.message;
        }
      }

      final page = ['<< /Type /Catalog /Pages 2 0 R >>', '<< /Type /Pages /Kids [3 0 R] /Count 1 >>'];
      expect(
        why(pdf([...page, '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>', stream('', latin1.encode('BT ET'))],
            trailer: '/Encrypt 9 0 R ')),
        contains('locked'),
      );
      expect(
        why(pdf([...page, '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>', stream('', latin1.encode('0 0 100 100 re f'))])),
        contains('scanned'),
      );
      // A few stray bytes before the header are allowed.
      final shifted = Uint8List.fromList([0x0A, 0x0A, ...pdf([...page, '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>', stream('', latin1.encode('0 0 1 1 re f'))])]);
      expect(why(shifted), contains('scanned'));
    });
  });
}
