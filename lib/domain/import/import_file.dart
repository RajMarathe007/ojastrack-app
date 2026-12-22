/// Reading a picked file as Markdown: Markdown and plain text as they are,
/// Word documents and PDFs converted.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'docx_markdown.dart';
import 'import_problem.dart';
import 'pdf_markdown.dart';

export 'import_problem.dart';

/// The kind of file an import came from.
enum ImportSource {
  text('Text'),
  word('Word'),
  pdf('PDF');

  const ImportSource(this.label);
  final String label;
}

/// A file's text, as Markdown.
class ImportedText {
  const ImportedText(this.markdown, this.source);

  final String markdown;
  final ImportSource source;
}

/// Files bigger than this aren't read.
const maxImportBytes = 30 * 1024 * 1024;

/// Whether [sig] is in the first [within] bytes.
bool _has(Uint8List b, List<int> sig, int within) {
  outer:
  for (var i = 0; i + sig.length <= b.length && i < within; i++) {
    for (var k = 0; k < sig.length; k++) {
      if (b[i + k] != sig[k]) continue outer;
    }
    return true;
  }
  return false;
}

bool _startsWith(Uint8List b, List<int> sig) {
  if (b.length < sig.length) return false;
  for (var i = 0; i < sig.length; i++) {
    if (b[i] != sig[i]) return false;
  }
  return true;
}

const _saveAs = 'Save it as a Word document (.docx), PDF, Markdown (.md) or plain text (.txt) and open that, '
    'or copy its text and use Paste.';

/// [bytes] of the file called [fileName], as Markdown. The contents decide
/// how it is read, not the name: Markdown or any UTF-8 (or UTF-16) text,
/// a Word document (.docx) or a PDF. Throws an [ImportProblem] for anything
/// else, and for files that can't be read.
ImportedText readImportFile(String fileName, Uint8List bytes) {
  final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
  if (bytes.length > maxImportBytes) {
    throw const ImportProblem('That file is over 30 MB. Split it, or copy the part you need and use Paste.');
  }
  // A PDF may have a few bytes before its "%PDF" header.
  if (_has(bytes, '%PDF-'.codeUnits, 1024)) {
    return ImportedText(pdfToMarkdown(bytes), ImportSource.pdf);
  }
  if (_startsWith(bytes, const [0x50, 0x4B, 0x03, 0x04])) {
    if (const {'xlsx', 'pptx', 'odt', 'ods', 'odp', 'zip', 'epub'}.contains(ext)) {
      throw const ImportProblem('Only Word documents, PDFs and text files can be imported. $_saveAs');
    }
    return ImportedText(docxToMarkdown(bytes), ImportSource.word);
  }
  // Old binary Office files (.doc, .xls, .ppt).
  if (_startsWith(bytes, const [0xD0, 0xCF, 0x11, 0xE0])) {
    throw const ImportProblem('That’s an older Word file (.doc). In Word, use Save As and pick Word Document (.docx).');
  }
  if (_startsWith(bytes, '{\\rtf'.codeUnits)) {
    throw const ImportProblem('That’s a Rich Text file (.rtf). $_saveAs');
  }
  // UTF-16, as Windows Notepad sometimes saves.
  if (_startsWith(bytes, const [0xFF, 0xFE]) || _startsWith(bytes, const [0xFE, 0xFF])) {
    final le = bytes[0] == 0xFF;
    final units = [
      for (var i = 2; i + 1 < bytes.length; i += 2) le ? bytes[i] | bytes[i + 1] << 8 : bytes[i] << 8 | bytes[i + 1],
    ];
    return ImportedText(String.fromCharCodes(units), ImportSource.text);
  }
  final head = bytes.length > 4096 ? bytes.sublist(0, 4096) : bytes;
  if (head.contains(0)) {
    throw ImportProblem(
        const {'png', 'jpg', 'jpeg', 'gif', 'webp', 'heic'}.contains(ext) ? 'Pictures can’t be read as text. $_saveAs' : 'That isn’t a document the app can read. $_saveAs');
  }
  var text = utf8.decode(bytes, allowMalformed: true);
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  return ImportedText(text, ImportSource.text);
}
