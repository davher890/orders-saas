import 'package:material_ui/material_ui.dart';

import '../table_qr.dart';

/// A QR on screen, in black on white and with its margin whatever is around it.
class QrView extends StatelessWidget {
  const QrView({super.key, required this.text, required this.label});

  final String text;

  /// What it is, for screen readers.
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: label,
    child: AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(painter: QrPainter(text)),
    ),
  );
}

class QrPainter extends CustomPainter {
  QrPainter(this.text) : _squares = QrSquares(text);

  final String text;
  final QrSquares _squares;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, paint..color = const Color(0xFFFFFFFF));
    // Whole pixels, or some squares would look wider than others.
    final exact = size.shortestSide / _squares.size;
    final side = exact >= 2 ? exact.floorToDouble() : exact;
    final start = (size.shortestSide - side * _squares.size) / 2;
    paint.color = const Color(0xFF000000);
    for (final (row, column, length) in _squares.strips) {
      canvas.drawRect(
        Rect.fromLTWH(
          start + column * side,
          start + row * side,
          length * side,
          side,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(QrPainter old) => old.text != text;
}
