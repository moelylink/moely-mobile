import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Lightweight zero-dependency Markdown rich-text renderer.
/// Supports headings (#-####), bold (**), italic (*), inline code (`),
/// links ([text](url)), blockquotes (>), unordered/ordered lists,
/// fenced code blocks (```), and horizontal rules (---).
class MarkdownRichText extends StatefulWidget {
  final String data;
  final TextStyle? baseStyle;

  const MarkdownRichText({
    super.key,
    required this.data,
    this.baseStyle,
  });

  @override
  State<MarkdownRichText> createState() => _MarkdownRichTextState();
}

class _MarkdownRichTextState extends State<MarkdownRichText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  Future<void> _openUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final theme = Theme.of(context);
    final baseStyle = widget.baseStyle ??
        theme.textTheme.bodyMedium?.copyWith(
          height: 1.6,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.88),
        ) ??
        TextStyle(
          fontSize: 14,
          height: 1.6,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.88),
        );

    final lines = widget.data.replaceAll('\r\n', '\n').split('\n');
    final List<Widget> blocks = [];
    int i = 0;

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      // Fenced code block
      if (trimmed.startsWith('```')) {
        final codeLines = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              codeLines.join('\n'),
              style: baseStyle.copyWith(
                fontFamily: 'monospace',
                fontSize: (baseStyle.fontSize ?? 14) - 1,
                height: 1.45,
              ),
            ),
          ),
        );
        continue;
      }

      // Horizontal rule
      if (RegExp(r'^(\-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(
              height: 1,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
        );
        i++;
        continue;
      }

      // Headings (# to ####)
      final headingMatch = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        final level = headingMatch.group(1)!.length;
        final text = headingMatch.group(2)!;
        final double fontSize = switch (level) {
          1 => (baseStyle.fontSize ?? 14) + 6,
          2 => (baseStyle.fontSize ?? 14) + 4,
          3 => (baseStyle.fontSize ?? 14) + 2,
          _ => (baseStyle.fontSize ?? 14) + 1,
        };
        blocks.add(
          Padding(
            padding: EdgeInsets.only(top: blocks.isEmpty ? 0 : 10, bottom: 4),
            child: Text.rich(
              _parseInline(
                text,
                baseStyle.copyWith(
                  fontSize: fontSize,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                  height: 1.35,
                ),
                theme,
              ),
            ),
          ),
        );
        i++;
        continue;
      }

      // Blockquote (>)
      if (trimmed.startsWith('>')) {
        final quoteLines = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          quoteLines.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        blocks.add(
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.06),
              border: Border(
                left: BorderSide(
                  color: theme.colorScheme.primary,
                  width: 3,
                ),
              ),
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(8),
                bottomRight: Radius.circular(8),
              ),
            ),
            child: Text.rich(
              _parseInline(quoteLines.join('\n'), baseStyle, theme),
            ),
          ),
        );
        continue;
      }

      // Unordered list (- or *)
      final ulMatch = RegExp(r'^[\-\*]\s+(.+)$').firstMatch(trimmed);
      if (ulMatch != null) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '•  ',
                  style: baseStyle.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _parseInline(ulMatch.group(1)!, baseStyle, theme),
                  ),
                ),
              ],
            ),
          ),
        );
        i++;
        continue;
      }

      // Ordered list (1. )
      final olMatch = RegExp(r'^(\d+)\.\s+(.+)$').firstMatch(trimmed);
      if (olMatch != null) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${olMatch.group(1)}. ',
                  style: baseStyle.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _parseInline(olMatch.group(2)!, baseStyle, theme),
                  ),
                ),
              ],
            ),
          ),
        );
        i++;
        continue;
      }

      // Normal paragraph (merge consecutive plain lines)
      final paraLines = <String>[trimmed];
      i++;
      while (i < lines.length) {
        final nextTrimmed = lines[i].trim();
        if (nextTrimmed.isEmpty ||
            nextTrimmed.startsWith('#') ||
            nextTrimmed.startsWith('>') ||
            nextTrimmed.startsWith('```') ||
            RegExp(r'^(\-{3,}|\*{3,}|_{3,})$').hasMatch(nextTrimmed) ||
            RegExp(r'^[\-\*]\s+').hasMatch(nextTrimmed) ||
            RegExp(r'^\d+\.\s+').hasMatch(nextTrimmed)) {
          break;
        }
        paraLines.add(nextTrimmed);
        i++;
      }
      blocks.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text.rich(
            _parseInline(paraLines.join('\n'), baseStyle, theme),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: blocks,
    );
  }

  TextSpan _parseInline(String text, TextStyle style, ThemeData theme) {
    final List<InlineSpan> spans = [];
    final pattern = RegExp(
      r'\[([^\]]+)\]\(([^)]+)\)|\*\*([^*]+)\*\*|__([^_]+)__|\*([^*]+)\*|_([^_]+)_|`([^`]+)`',
    );
    int lastEnd = 0;

    for (final match in pattern.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, match.start), style: style));
      }

      if (match.group(1) != null && match.group(2) != null) {
        // [label](url)
        final label = match.group(1)!;
        final url = match.group(2)!;
        final recognizer = TapGestureRecognizer()..onTap = () => _openUrl(url);
        _recognizers.add(recognizer);
        spans.add(
          TextSpan(
            text: label,
            style: style.copyWith(
              color: theme.colorScheme.primary,
              decoration: TextDecoration.underline,
              decorationColor: theme.colorScheme.primary,
            ),
            recognizer: recognizer,
          ),
        );
      } else if (match.group(3) != null || match.group(4) != null) {
        // **bold** or __bold__
        final content = match.group(3) ?? match.group(4)!;
        spans.add(
          _parseInline(content, style.copyWith(fontWeight: FontWeight.bold), theme),
        );
      } else if (match.group(5) != null || match.group(6) != null) {
        // *italic* or _italic_
        final content = match.group(5) ?? match.group(6)!;
        spans.add(
          _parseInline(content, style.copyWith(fontStyle: FontStyle.italic), theme),
        );
      } else if (match.group(7) != null) {
        // `code`
        spans.add(
          TextSpan(
            text: ' ${match.group(7)!} ',
            style: style.copyWith(
              fontFamily: 'monospace',
              fontSize: (style.fontSize ?? 14) - 1,
              backgroundColor:
                  theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
            ),
          ),
        );
      }
      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd), style: style));
    }

    return TextSpan(children: spans, style: style);
  }
}
