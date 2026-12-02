import 'package:flutter/material.dart';

/// Renders FGU "formattedtext": `<p>`, `<h>`, `<b>`, `<i>`, `<u>`,
/// `<list><li>`, `<table><tr><td colspan>`, `<frame>`, `<linklist><link>`.
/// Tables get borders like FGU's.
class FormattedText extends StatelessWidget {
  const FormattedText(this.source, {super.key, this.style, this.onLink});
  final String source;
  final TextStyle? style;

  /// Called for a tapped `<link recordname="...">` in a `<linklist>`.
  final void Function(String path, String name)? onLink;

  @override
  Widget build(BuildContext context) {
    final root = parseFormatted(source);
    final blocks = _blocks(context, root.children);
    if (blocks.isEmpty) return const SizedBox.shrink();
    return SelectionArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: blocks),
    );
  }

  TextStyle _base(BuildContext context) => style ?? Theme.of(context).textTheme.bodyMedium ?? const TextStyle();

  List<Widget> _blocks(BuildContext context, List<FNode> nodes) {
    final out = <Widget>[];
    final inline = <FNode>[];
    void flushInline() {
      if (inline.isEmpty) return;
      final spans = _spans(context, inline, _base(context));
      inline.clear();
      if (_isBlank(spans)) return;
      out.add(_para(Text.rich(TextSpan(children: spans))));
    }

    for (final n in nodes) {
      switch (n.tag) {
        case 'p':
          flushInline();
          final spans = _spans(context, n.children, _base(context));
          if (!_isBlank(spans)) out.add(_para(Text.rich(TextSpan(children: spans))));
        case 'h':
          flushInline();
          final theme = Theme.of(context);
          out.add(Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Text.rich(TextSpan(
                children: _spans(context, n.children,
                    (theme.textTheme.titleMedium ?? _base(context)).copyWith(fontWeight: FontWeight.bold)))),
          ));
        case 'list':
          flushInline();
          for (final li in n.children.where((c) => c.tag == 'li')) {
            out.add(Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('•  ', style: _base(context)),
                Expanded(child: Text.rich(TextSpan(children: _spans(context, li.children, _base(context))))),
              ]),
            ));
          }
          out.add(const SizedBox(height: 4));
        case 'table':
          flushInline();
          out.add(_para(_table(context, n)));
        case 'frame':
          flushInline();
          final scheme = Theme.of(context).colorScheme;
          out.add(_para(Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              border: Border.all(color: scheme.outlineVariant),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _blocks(context, n.children)),
          )));
        case 'linklist':
          flushInline();
          for (final l in n.children.where((c) => c.tag == 'link')) {
            final name = l.allText.trim();
            final path = l.attrs['recordname'] ?? '';
            final scheme = Theme.of(context).colorScheme;
            out.add(Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 2),
              child: onLink == null || path.isEmpty
                  ? Text('→ $name', style: _base(context))
                  : InkWell(
                      onTap: () => onLink!(path, name),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.menu_book_outlined, size: 16, color: scheme.primary),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(name,
                              style: _base(context).copyWith(color: scheme.primary, decoration: TextDecoration.underline)),
                        ),
                      ]),
                    ),
            ));
          }
        case 'br':
          inline.add(FNode.text('\n'));
        default:
          inline.add(n);
      }
    }
    flushInline();
    return out;
  }

  Widget _para(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 8), child: w);

  bool _isBlank(List<InlineSpan> spans) =>
      spans.every((s) => s is TextSpan && (s.text ?? '').trim().isEmpty && (s.children ?? const []).isEmpty);

  List<InlineSpan> _spans(BuildContext context, List<FNode> nodes, TextStyle style) {
    final out = <InlineSpan>[];
    for (final n in nodes) {
      if (n.tag == null) {
        out.add(TextSpan(text: n.text, style: style));
        continue;
      }
      final s = switch (n.tag) {
        'b' || 'strong' => style.copyWith(fontWeight: FontWeight.bold),
        'i' || 'em' => style.copyWith(fontStyle: FontStyle.italic),
        'u' => style.copyWith(decoration: TextDecoration.underline),
        _ => style,
      };
      if (n.tag == 'br') {
        out.add(TextSpan(text: '\n', style: style));
      } else {
        out.addAll(_spans(context, n.children, s));
      }
    }
    return out;
  }

  Widget _table(BuildContext context, FNode table) {
    final scheme = Theme.of(context).colorScheme;
    final rows = <List<(FNode, int)>>[];
    void collect(FNode n) {
      for (final c in n.children) {
        if (c.tag == 'tr') {
          rows.add([
            for (final td in c.children.where((x) => x.tag == 'td' || x.tag == 'th'))
              (td, (int.tryParse(td.attrs['colspan'] ?? '') ?? 1).clamp(1, 20))
          ]);
        } else if (c.tag != null) {
          collect(c);   // <thead>/<tbody> if present
        }
      }
    }

    collect(table);
    rows.removeWhere((r) => r.isEmpty);
    if (rows.isEmpty) return const SizedBox.shrink();
    final cols = rows.map((r) => r.fold<int>(0, (a, c) => a + c.$2)).reduce((a, b) => a > b ? a : b);
    final base = _base(context);

    Widget cell(FNode td, bool header) {
      final spans = _spans(context, td.children.expand((c) => c.tag == 'p' ? [...c.children, FNode.text(' ')] : [c]).toList(),
          header || td.tag == 'th' ? base.copyWith(fontWeight: FontWeight.bold) : base);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text.rich(TextSpan(children: spans)),
      );
    }

    // Flutter tables have no colspan: a spanning row is drawn as one wide
    // bordered box; other rows go in a bordered grid.
    final border = BorderSide(color: scheme.outline);
    final out = <Widget>[];
    var grid = <TableRow>[];
    var firstRow = true;
    void flushGrid() {
      if (grid.isEmpty) return;
      out.add(Table(
        border: TableBorder(
          left: border, right: border, bottom: border, top: out.isEmpty ? border : BorderSide.none,
          horizontalInside: border, verticalInside: border,
        ),
        defaultVerticalAlignment: TableCellVerticalAlignment.top,
        children: grid,
      ));
      grid = [];
    }

    for (final r in rows) {
      final spanning = r.length == 1 && r.first.$2 >= cols && cols > 1;
      if (spanning) {
        flushGrid();
        out.add(Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            border: Border(left: border, right: border, bottom: border, top: out.isEmpty ? border : BorderSide.none),
          ),
          child: cell(r.first.$1, true),
        ));
      } else {
        final cells = <Widget>[];
        for (final (td, span) in r) {
          cells.add(cell(td, false));
          for (var i = 1; i < span; i++) {
            cells.add(const SizedBox.shrink());
          }
        }
        while (cells.length < cols) {
          cells.add(const SizedBox.shrink());
        }
        grid.add(TableRow(
          decoration: firstRow ? BoxDecoration(color: scheme.surfaceContainerHighest) : null,
          children: cells,
        ));
      }
      firstRow = false;
    }
    flushGrid();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}

/// A parsed formattedtext node: an element (tag, attrs, children) or text.
class FNode {
  FNode(this.tag, [Map<String, String>? attrs]) : attrs = attrs ?? {}, text = '';
  FNode.text(this.text) : tag = null, attrs = const {};
  final String? tag;
  final Map<String, String> attrs;
  final List<FNode> children = [];
  String text;

  /// All text inside (for links and plain fallbacks).
  String get allText => tag == null ? text : children.map((c) => c.allText).join();
}

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&');

/// A forgiving parser for FGU's formattedtext (it's XML-like, but text from
/// users can be messy, so unknown or unclosed tags never fail).
FNode parseFormatted(String s) {
  final root = FNode('root');
  final stack = <FNode>[root];
  final tagRe = RegExp(r'<(/?)([a-zA-Z][\w:-]*)([^>]*?)(/?)>');
  final attrRe = RegExp(r'''([\w:-]+)\s*=\s*("([^"]*)"|'([^']*)'|(\S+))''');
  var pos = 0;
  if (!s.contains('<')) {
    for (final para in s.split(RegExp(r'\n\s*\n'))) {
      final p = FNode('p');
      p.children.add(FNode.text(para.trim()));
      root.children.add(p);
    }
    return root;
  }
  for (final m in tagRe.allMatches(s)) {
    if (m.start > pos) {
      final t = _unescape(s.substring(pos, m.start)).replaceAll(RegExp(r'\s+'), ' ');
      if (t.isNotEmpty) stack.last.children.add(FNode.text(t));
    }
    pos = m.end;
    final closing = m.group(1) == '/';
    final tag = m.group(2)!.toLowerCase();
    final selfClosing = m.group(4) == '/' || tag == 'br';
    if (closing) {
      final i = stack.lastIndexWhere((n) => n.tag == tag);
      if (i > 0) stack.removeRange(i, stack.length);
      continue;
    }
    final attrs = <String, String>{
      for (final a in attrRe.allMatches(m.group(3) ?? ''))
        a.group(1)!.toLowerCase(): a.group(3) ?? a.group(4) ?? a.group(5) ?? ''
    };
    final node = FNode(tag, attrs);
    stack.last.children.add(node);
    if (!selfClosing) stack.add(node);
  }
  if (pos < s.length) {
    final t = _unescape(s.substring(pos)).replaceAll(RegExp(r'\s+'), ' ');
    if (t.trim().isNotEmpty) stack.last.children.add(FNode.text(t));
  }
  return root;
}
