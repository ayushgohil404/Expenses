import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lightweight, dependency-free Markdown viewer built on `package:material_ui`
/// for rendering bundled Privacy Policy, Terms & Conditions, and User Guide docs.
class SimpleMarkdownAssetScreen extends StatefulWidget {
  final String title;
  final String assetPath;

  const SimpleMarkdownAssetScreen({
    super.key,
    required this.title,
    required this.assetPath,
  });

  @override
  State<SimpleMarkdownAssetScreen> createState() =>
      _SimpleMarkdownAssetScreenState();
}

class _SimpleMarkdownAssetScreenState extends State<SimpleMarkdownAssetScreen> {
  late final Future<String> _contentFuture;

  @override
  void initState() {
    super.initState();
    _contentFuture = rootBundle.loadString(widget.assetPath);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        systemOverlayStyle: theme.brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        title: Text(widget.title),
      ),
      body: FutureBuilder<String>(
        future: _contentFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Could not load document (${widget.assetPath}).',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: SelectionArea(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
                    children: _parseMarkdownBlocks(snapshot.data!, theme),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _parseMarkdownBlocks(String markdown, ThemeData theme) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final widgets = <Widget>[];
    final paragraphLines = <String>[];

    void flushParagraph() {
      if (paragraphLines.isEmpty) return;
      final joined = paragraphLines.join(' ').trim();
      paragraphLines.clear();
      if (joined.isEmpty) return;
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _buildRichText(joined, theme.textTheme.bodyMedium, theme),
        ),
      );
    }

    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      final trimmed = line.trim();

      if (trimmed.isEmpty) {
        flushParagraph();
        continue;
      }

      if (trimmed == '---' || trimmed == '***') {
        flushParagraph();
        widgets.add(const Divider(height: 24));
        continue;
      }

      if (trimmed.startsWith('# ')) {
        flushParagraph();
        widgets.add(
          Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 10),
              child: Text(
                _stripInlineFormatting(trimmed.substring(2)),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        );
        continue;
      }

      if (trimmed.startsWith('## ')) {
        flushParagraph();
        widgets.add(
          Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 6),
              child: Text(
                _stripInlineFormatting(trimmed.substring(3)),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        );
        continue;
      }

      if (trimmed.startsWith('### ')) {
        flushParagraph();
        widgets.add(
          Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Text(
                _stripInlineFormatting(trimmed.substring(4)),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        );
        continue;
      }

      if (trimmed.startsWith('> ')) {
        flushParagraph();
        widgets.add(
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
              border: Border(
                left: BorderSide(color: theme.colorScheme.primary, width: 3.5),
              ),
            ),
            child: _buildRichText(
              trimmed.substring(2),
              theme.textTheme.bodyMedium,
              theme,
            ),
          ),
        );
        continue;
      }

      final bulletMatch = RegExp(r'^([-*]|\d+\.)\s+(.*)$').firstMatch(trimmed);
      if (bulletMatch != null) {
        flushParagraph();
        final marker = bulletMatch.group(1)!;
        final content = bulletMatch.group(2)!;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    marker == '-' || marker == '*' ? '•' : marker,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                Expanded(
                  child: _buildRichText(
                    content,
                    theme.textTheme.bodyMedium,
                    theme,
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }

      if (trimmed.startsWith('|')) {
        flushParagraph();
        if (RegExp(r'^\|[\s\-:|]+\|$').hasMatch(trimmed)) {
          continue;
        }
        final cells = trimmed
            .split('|')
            .map((c) => c.trim())
            .where((c) => c.isNotEmpty)
            .toList();
        if (cells.isNotEmpty) {
          widgets.add(
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                cells.map(_stripInlineFormatting).join('  •  '),
                style: theme.textTheme.bodySmall,
              ),
            ),
          );
        }
        continue;
      }

      paragraphLines.add(trimmed);
    }

    flushParagraph();
    return widgets;
  }

  Text _buildRichText(String text, TextStyle? baseStyle, ThemeData theme) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`|\[([^\]]+)\]\(([^)]+)\))');
    var cursor = 0;

    for (final match in pattern.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('**') && token.endsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: TextStyle(
              fontFamily: 'monospace',
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
        );
      } else if (match.group(2) != null) {
        spans.add(
          TextSpan(
            text: match.group(2)!,
            style: TextStyle(
              color: theme.colorScheme.primary,
              decoration: TextDecoration.underline,
            ),
          ),
        );
      }
      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }

  String _stripInlineFormatting(String raw) {
    return raw
        .replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (match) => match[1]!)
        .replaceAllMapped(RegExp(r'`([^`]+)`'), (match) => match[1]!);
  }
}
