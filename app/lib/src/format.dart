// Text formatting helpers.

String signed(num? n) {
  if (n == null) return '—';
  final v = n % 1 == 0 ? n.toInt() : n;
  return v >= 0 ? '+$v' : '$v';
}

String plain(num? n) {
  if (n == null) return '—';
  return (n % 1 == 0 ? n.toInt() : n).toString();
}

/// FGU "formattedtext" is a small XML dialect (`<p>`, `<list><li>`, `<h>`, `<b>`,
/// `<table>`...). Devices show it as plain text with paragraphs and bullets.
String formattedToPlain(String s) {
  if (!s.contains('<')) return s.trim();
  var out = s
      .replaceAll(RegExp(r'<li>\s*', caseSensitive: false), '\n• ')
      .replaceAll(RegExp(r'</(p|h|tr|frame)>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<(br|p|h|tr)\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</td>', caseSensitive: false), '  ')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");
  out = out.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return out.trim();
}

String capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// "Ruven [via Tablet 1]" -> strip FGU's roll tags for compact display.
String cleanRollText(String s) => s.replaceAll(RegExp(r'\s*\[via [^\]]*\]'), '');

/// Die sizes in a dice text: "2d6+1d4+3" -> [6, 6, 4]; "d20" -> [20];
/// "1d100" -> [10, 10] (two percentile dice). At most 8 dice; "DC 13" and
/// other text are ignored.
List<int> parseDiceSizes(String text) {
  final out = <int>[];
  for (final m in RegExp(r'(?<![A-Za-z])(\d*)[dD](\d+)').allMatches(text)) {
    final count = int.tryParse(m.group(1) ?? '') ?? 1;
    final size = int.tryParse(m.group(2)!) ?? 0;
    if (size < 2) continue;
    for (var i = 0; i < count && out.length < 8; i++) {
      if (size == 100) {
        out.addAll([10, 10]);
      } else {
        out.add(size);
      }
    }
  }
  return out.length > 8 ? out.sublist(0, 8) : out;
}
