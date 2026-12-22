import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';

/// A small Markdown renderer for study notes and answers: headings, lists,
/// code blocks, quotes, tables, rules, **bold**, *italic*, `code` and links.
///
/// With [hideAnswers], each interview question's answer stays covered until
/// tapped. [highlight] marks matches of a search, and [hitKey] goes on the
/// first block that has one, so the page can scroll to it.
class MarkdownText extends StatelessWidget {
  const MarkdownText(this.md, {super.key, this.hideAnswers = false, this.highlight, this.hitKey});

  final String md;
  final bool hideAnswers;
  final String? highlight;
  final GlobalKey? hitKey;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: markdownBlocks(context, md, hideAnswers: hideAnswers, highlight: highlight, hitKey: hitKey),
      );
}

final _heading = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$');
final _fence = RegExp(r'^\s*(```|~~~)');
final _listItem = RegExp(r'^(\s*)([-*+]|\d+[.)])\s+(?:\[([ xX])\]\s+)?(.*)$');
final _rule = RegExp(r'^\s*(-{3,}|\*{3,}|_{3,})\s*$');
final _question = RegExp(r'^Q\d*\s*[.:)]\s*\S');

/// One rendered block, with its text for search and what it is.
class _Block {
  _Block(this.widget, this.text, {this.heading = 0, this.question = false, this.rule = false});

  final Widget widget;
  final String text;
  final int heading;
  final bool question;
  final bool rule;
}

/// The blocks of [md] as widgets, for a long scrolling list.
List<Widget> markdownBlocks(
  BuildContext context,
  String md, {
  bool hideAnswers = false,
  String? highlight,
  GlobalKey? hitKey,
}) {
  final k = context.k;
  final text = context.text;
  final body = text.bodyMedium?.copyWith(height: 1.45);
  final mono = text.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.4, color: k.ink);
  final q = highlight?.trim().toLowerCase();
  final mark = q == null || q.isEmpty ? null : q;
  final blocks = <_Block>[];
  final para = <String>[];

  TextSpan inline(String s, TextStyle? style) => inlineMarkdown(s, style, k.ink, highlight: mark);

  void flushPara() {
    if (para.isEmpty) return;
    // A trailing backslash (or two spaces) is a line break.
    final joined = para
        .map((l) => l.endsWith(r'\') ? '${l.substring(0, l.length - 1)}\n' : l.endsWith('  ') ? '${l.trimRight()}\n' : '$l ')
        .join()
        .trim();
    para.clear();
    // "**Q: Question?**" opens a question; an answer may follow on the same line.
    if (joined.startsWith('**Q') && _question.hasMatch(joined.substring(2))) {
      final end = joined.indexOf('**', 2);
      if (end > 0) {
        final question = joined.substring(0, end + 2);
        final rest = joined.substring(end + 2).trim();
        blocks.add(_Block(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text.rich(inline(question, body)),
          ),
          question,
          question: true,
        ));
        if (rest.isNotEmpty) {
          blocks.add(_Block(
            Padding(padding: const EdgeInsets.only(bottom: 10), child: Text.rich(inline(rest, body))),
            rest,
          ));
        }
        return;
      }
    }
    blocks.add(_Block(
      Padding(padding: const EdgeInsets.only(bottom: 10), child: Text.rich(inline(joined, body))),
      joined,
    ));
  }

  Widget codeBox(String code) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: k.track, borderRadius: BorderRadius.circular(12)),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Text.rich(TextSpan(children: markMatches(code, mono, mark))),
        ),
      );

  final lines = md.replaceAll('\r\n', '\n').split('\n');
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (_fence.hasMatch(l)) {
      flushPara();
      final code = <String>[];
      while (++i < lines.length && !_fence.hasMatch(lines[i])) {
        code.add(lines[i]);
      }
      final c = code.join('\n');
      blocks.add(_Block(codeBox(c), c));
      continue;
    }
    if (l.trim().isEmpty) {
      flushPara();
      continue;
    }
    final h = _heading.firstMatch(l);
    if (h != null) {
      flushPara();
      final level = h.group(1)!.length;
      final title = h.group(2)!;
      final question = _question.hasMatch(title.replaceAll('*', '').trim());
      final style = switch (level) {
        1 => text.titleLarge,
        2 => text.titleMedium,
        3 => text.titleSmall,
        _ => text.labelLarge,
      }
          ?.copyWith(fontWeight: FontWeight.w800, color: level <= 2 && !question ? KColors.study : k.ink);
      blocks.add(_Block(
        Padding(
          padding: EdgeInsets.only(top: blocks.isEmpty ? 0 : 8, bottom: 6),
          child: Text.rich(inline(title, style)),
        ),
        title,
        heading: level,
        question: question,
      ));
      continue;
    }
    if (_rule.hasMatch(l)) {
      flushPara();
      blocks.add(_Block(Divider(color: k.glassBorder, height: 20), '', rule: true));
      continue;
    }
    if (l.trimLeft().startsWith('|')) {
      flushPara();
      final rows = <String>[];
      for (; i < lines.length && lines[i].trimLeft().startsWith('|'); i++) {
        if (!RegExp(r'^\s*\|[\s:|-]+\|\s*$').hasMatch(lines[i])) {
          rows.add(lines[i].trim().replaceAll(RegExp(r'^\||\|$'), '').split('|').map((c) => c.trim()).join('  │  '));
        }
      }
      i--;
      final table = rows.join('\n').replaceAll('**', '').replaceAll('`', '');
      blocks.add(_Block(codeBox(table), table));
      continue;
    }
    if (l.trimLeft().startsWith('>')) {
      flushPara();
      final quote = <String>[];
      for (; i < lines.length && lines[i].trimLeft().startsWith('>'); i++) {
        quote.add(lines[i].trimLeft().replaceFirst(RegExp(r'^>\s?'), ''));
      }
      i--;
      final t = quote.join(' ');
      blocks.add(_Block(
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: KColors.study.withValues(alpha: 0.6), width: 3))),
          child: Text.rich(inline(t, body?.copyWith(color: k.inkMuted))),
        ),
        t,
      ));
      continue;
    }
    final item = _listItem.firstMatch(l);
    if (item != null) {
      flushPara();
      final indent = item.group(1)!.replaceAll('\t', '    ').length;
      final marker = item.group(2)!;
      final check = item.group(3);
      var content = item.group(4)!;
      // A wrapped item continues on the indented lines below it.
      while (i + 1 < lines.length &&
          lines[i + 1].startsWith('  ') &&
          lines[i + 1].trim().isNotEmpty &&
          !_listItem.hasMatch(lines[i + 1]) &&
          !_fence.hasMatch(lines[i + 1])) {
        content = '$content ${lines[++i].trim()}';
      }
      blocks.add(_Block(
        Padding(
          padding: EdgeInsets.only(left: 6.0 + (indent ~/ 2) * 14, bottom: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 22,
                child: check != null
                    ? Icon(check == ' ' ? Icons.check_box_outline_blank_rounded : Icons.check_box_rounded,
                        size: 16, color: KColors.study)
                    : Text(marker.length > 1 ? marker : '•',
                        style: body?.copyWith(color: KColors.study, fontWeight: FontWeight.w800)),
              ),
              Expanded(child: Text.rich(inline(content, body))),
            ],
          ),
        ),
        content,
      ));
      continue;
    }
    para.add(l.trim());
  }
  flushPara();

  // Put the search key on the first match, and in quiz mode cover each
  // question's answer: what follows it up to the next heading at its level,
  // the next question or a rule.
  final out = <Widget>[];
  var keyed = false;
  List<Widget>? answer;
  var answerHit = false;
  var qLevel = 7;
  void closeAnswer() {
    final a = answer;
    if (a != null && a.isNotEmpty) out.add(HiddenAnswer(open: answerHit, children: a));
    answer = null;
    answerHit = false;
  }

  for (final b in blocks) {
    final hit = mark != null && plainMarkdown(b.text).toLowerCase().contains(mark);
    var w = b.widget;
    if (hit && hitKey != null && !keyed) {
      keyed = true;
      w = KeyedSubtree(key: hitKey, child: w);
    }
    if (hideAnswers) {
      if (b.question) {
        closeAnswer();
        out.add(w);
        answer = [];
        qLevel = b.heading == 0 ? 7 : b.heading;
        continue;
      }
      if (b.rule || (b.heading > 0 && b.heading <= qLevel)) closeAnswer();
      if (answer case final a?) {
        a.add(w);
        answerHit |= hit;
        continue;
      }
    }
    out.add(w);
  }
  closeAnswer();
  return out;
}

/// An answer covered until tapped, for testing yourself while reading.
class HiddenAnswer extends StatefulWidget {
  const HiddenAnswer({super.key, required this.children, this.open = false});

  final List<Widget> children;
  final bool open;

  @override
  State<HiddenAnswer> createState() => _HiddenAnswerState();
}

class _HiddenAnswerState extends State<HiddenAnswer> {
  late bool _open = widget.open;

  @override
  void didUpdateWidget(HiddenAnswer old) {
    super.didUpdateWidget(old);
    if (widget.open && !old.open) _open = true;
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: _open
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children)
          : Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: KColors.study.withValues(alpha: 0.10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: KColors.study.withValues(alpha: 0.35)),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _open = true);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    child: Row(
                      children: [
                        const Icon(Icons.visibility_rounded, size: 18, color: KColors.study),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('Answer it in your head, then tap to check',
                              style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

const _markStyle = TextStyle(backgroundColor: Color(0x66FACC15));

/// [text] as spans, with matches of [q] (lower case) marked.
List<InlineSpan> markMatches(String text, TextStyle? style, String? q) {
  final lower = text.toLowerCase();
  if (q == null || q.isEmpty || lower.length != text.length) return [TextSpan(text: text, style: style)];
  final out = <InlineSpan>[];
  var at = 0;
  for (var i = lower.indexOf(q); i >= 0; i = lower.indexOf(q, at)) {
    if (i > at) out.add(TextSpan(text: text.substring(at, i), style: style));
    out.add(TextSpan(text: text.substring(i, i + q.length), style: (style ?? const TextStyle()).merge(_markStyle)));
    at = i + q.length;
  }
  if (at < text.length) out.add(TextSpan(text: text.substring(at), style: style));
  return out;
}

final _inline = RegExp(r'(\*\*[^*]+\*\*|__[^_]+__|`[^`]+`|\*[^*\s][^*]*\*|\[[^\]]+\]\([^)]+\))');

/// **bold**, *italic*, `code` and [links](…) (shown as their text), with
/// matches of [highlight] (lower case) marked.
TextSpan inlineMarkdown(String s, TextStyle? style, Color ink, {String? highlight}) {
  final spans = <InlineSpan>[];
  void add(String t, [TextStyle? own]) {
    if (highlight == null) {
      spans.add(TextSpan(text: t, style: own));
    } else {
      spans.addAll(markMatches(t, own, highlight));
    }
  }

  var at = 0;
  for (final m in _inline.allMatches(s)) {
    if (m.start > at) add(s.substring(at, m.start));
    final t = m.group(0)!;
    if (t.startsWith('**') || t.startsWith('__')) {
      add(t.substring(2, t.length - 2), const TextStyle(fontWeight: FontWeight.w800));
    } else if (t.startsWith('`')) {
      add(t.substring(1, t.length - 1), TextStyle(fontFamily: 'monospace', backgroundColor: ink.withValues(alpha: 0.08)));
    } else if (t.startsWith('[')) {
      add(t.substring(1, t.indexOf(']')), const TextStyle(color: KColors.study, decoration: TextDecoration.underline));
    } else {
      add(t.substring(1, t.length - 1), const TextStyle(fontStyle: FontStyle.italic));
    }
    at = m.end;
  }
  if (at < s.length) add(s.substring(at));
  return TextSpan(style: style, children: spans);
}

/// [md] without its marks, for searching: what you see on the page.
String plainMarkdown(String md) => md
    .replaceAll(RegExp(r'^\s*(```|~~~).*$', multiLine: true), '')
    .replaceAll(RegExp(r'^#{1,6}\s+', multiLine: true), '')
    .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1)!)
    .replaceAll('**', '')
    .replaceAll('__', '')
    .replaceAll('`', '')
    .replaceAll(RegExp(r'\\$', multiLine: true), '');

/// A line of [text] around its first match of [q] (lower case), for search
/// results: "…the zero value of a slice is nil…".
String? snippetAround(String text, String q, {int radius = 48}) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ');
  final i = flat.toLowerCase().indexOf(q);
  if (i < 0) return null;
  final start = (i - radius).clamp(0, flat.length);
  final end = (i + q.length + radius).clamp(0, flat.length);
  return '${start > 0 ? '…' : ''}${flat.substring(start, end).trim()}${end < flat.length ? '…' : ''}';
}
