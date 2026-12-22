import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';

/// A small Markdown renderer for study notes and answers: headings, lists,
/// code blocks, quotes, tables, rules, **bold**, *italic*, `code` and links.
class MarkdownText extends StatelessWidget {
  const MarkdownText(this.md, {super.key});

  final String md;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: markdownBlocks(context, md),
      );
}

final _heading = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$');
final _fence = RegExp(r'^\s*(```|~~~)');
final _listItem = RegExp(r'^(\s*)([-*+]|\d+[.)])\s+(?:\[([ xX])\]\s+)?(.*)$');
final _rule = RegExp(r'^\s*(-{3,}|\*{3,}|_{3,})\s*$');

/// The blocks of [md] as widgets, for a long scrolling list.
List<Widget> markdownBlocks(BuildContext context, String md) {
  final k = context.k;
  final text = context.text;
  final body = text.bodyMedium?.copyWith(height: 1.45);
  final mono = text.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.4, color: k.ink);
  final out = <Widget>[];
  final para = <String>[];

  void flushPara() {
    if (para.isEmpty) return;
    // A trailing backslash (or two spaces) is a line break.
    final joined = para
        .map((l) => l.endsWith(r'\') ? '${l.substring(0, l.length - 1)}\n' : l.endsWith('  ') ? '${l.trimRight()}\n' : '$l ')
        .join()
        .trim();
    out.add(Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text.rich(inlineMarkdown(joined, body, k.ink)),
    ));
    para.clear();
  }

  Widget codeBox(String code) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: k.track, borderRadius: BorderRadius.circular(12)),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Text(code, style: mono),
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
      out.add(codeBox(code.join('\n')));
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
      final style = switch (level) {
        1 => text.titleLarge,
        2 => text.titleMedium,
        3 => text.titleSmall,
        _ => text.labelLarge,
      }
          ?.copyWith(fontWeight: FontWeight.w800, color: level <= 2 ? KColors.study : k.ink);
      out.add(Padding(
        padding: EdgeInsets.only(top: out.isEmpty ? 0 : 8, bottom: 6),
        child: Text.rich(inlineMarkdown(h.group(2)!, style, k.ink)),
      ));
      continue;
    }
    if (_rule.hasMatch(l)) {
      flushPara();
      out.add(Divider(color: k.glassBorder, height: 20));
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
      out.add(codeBox(rows.join('\n').replaceAll('**', '').replaceAll('`', '')));
      continue;
    }
    if (l.trimLeft().startsWith('>')) {
      flushPara();
      final quote = <String>[];
      for (; i < lines.length && lines[i].trimLeft().startsWith('>'); i++) {
        quote.add(lines[i].trimLeft().replaceFirst(RegExp(r'^>\s?'), ''));
      }
      i--;
      out.add(Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: KColors.study.withValues(alpha: 0.6), width: 3))),
        child: Text.rich(inlineMarkdown(quote.join(' '), body?.copyWith(color: k.inkMuted), k.ink)),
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
      out.add(Padding(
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
            Expanded(child: Text.rich(inlineMarkdown(content, body, k.ink))),
          ],
        ),
      ));
      continue;
    }
    para.add(l.trim());
  }
  flushPara();
  return out;
}

final _inline = RegExp(r'(\*\*[^*]+\*\*|__[^_]+__|`[^`]+`|\*[^*\s][^*]*\*|\[[^\]]+\]\([^)]+\))');

/// **bold**, *italic*, `code` and [links](…) (shown as their text).
TextSpan inlineMarkdown(String s, TextStyle? style, Color ink) {
  final spans = <InlineSpan>[];
  var at = 0;
  for (final m in _inline.allMatches(s)) {
    if (m.start > at) spans.add(TextSpan(text: s.substring(at, m.start)));
    final t = m.group(0)!;
    if (t.startsWith('**') || t.startsWith('__')) {
      spans.add(TextSpan(text: t.substring(2, t.length - 2), style: const TextStyle(fontWeight: FontWeight.w800)));
    } else if (t.startsWith('`')) {
      spans.add(TextSpan(
        text: t.substring(1, t.length - 1),
        style: TextStyle(fontFamily: 'monospace', backgroundColor: ink.withValues(alpha: 0.08)),
      ));
    } else if (t.startsWith('[')) {
      spans.add(TextSpan(
        text: t.substring(1, t.indexOf(']')),
        style: const TextStyle(color: KColors.study, decoration: TextDecoration.underline),
      ));
    } else {
      spans.add(TextSpan(text: t.substring(1, t.length - 1), style: const TextStyle(fontStyle: FontStyle.italic)));
    }
    at = m.end;
  }
  if (at < s.length) spans.add(TextSpan(text: s.substring(at)));
  return TextSpan(style: style, children: spans);
}
