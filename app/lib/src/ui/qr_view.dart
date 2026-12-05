import 'package:flutter/material.dart';

import '../qr.dart';

/// A QR code, black on white with its quiet zone, whatever the theme.
class QrCode extends StatelessWidget {
  const QrCode({super.key, required this.text, this.size = 240});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _QrPainter(qrMatrix(text))),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.grid);
  final List<List<bool>> grid;
  static const quiet = 4;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final n = grid.length + 2 * quiet;
    final cell = size.shortestSide / n;
    final dark = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < grid.length; y++) {
      for (var x = 0; x < grid.length; x++) {
        if (grid[y][x]) {
          // A hair larger, so neighbouring modules leave no seams.
          canvas.drawRect(Rect.fromLTWH((x + quiet) * cell, (y + quiet) * cell, cell + 0.5, cell + 0.5), dark);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.grid != grid;
}

/// Lets a player show the GM's share link so others join from a browser.
Future<void> showJoinQr(BuildContext context, String url) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Join from a browser'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        QrCode(key: const ValueKey('join-qr'), text: url),
        const SizedBox(height: 12),
        SelectableText(url, textAlign: TextAlign.center),
        const SizedBox(height: 4),
        const Text('Scan with a phone camera on the same Wi-Fi.', textAlign: TextAlign.center),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    ),
  );
}
