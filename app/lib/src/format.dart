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
