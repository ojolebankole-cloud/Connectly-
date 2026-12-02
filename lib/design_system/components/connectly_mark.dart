import 'package:flutter/material.dart';

/// Temporary in-app placeholder mark. It is deliberately not an approved logo.
class ConnectlyMark extends StatelessWidget {
  const ConnectlyMark({super.key, this.size = 44, this.color, this.backgroundColor});
  final double size;
  final Color? color;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final Color markColor = color ?? Theme.of(context).colorScheme.primary;
    return Semantics(
      label: 'Connectly temporary speech bubble placeholder mark',
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: backgroundColor ?? markColor.withValues(alpha: .12), borderRadius: BorderRadius.circular(size * .34)),
        child: CustomPaint(painter: _BubblePainter(markColor)),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = size.width * .075..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    final Rect rect = Rect.fromLTWH(size.width * .19, size.height * .20, size.width * .62, size.height * .52);
    final RRect bubble = RRect.fromRectAndRadius(rect, Radius.circular(size.width * .17));
    canvas.drawRRect(bubble, paint);
    final Path tail = Path()..moveTo(size.width * .38, size.height * .71)..lineTo(size.width * .31, size.height * .83)..lineTo(size.width * .52, size.height * .72);
    canvas.drawPath(tail, paint);
    final Paint dot = Paint()..color = color..style = PaintingStyle.fill;
    for (final double x in <double>[.37, .50, .63]) {
      canvas.drawCircle(Offset(size.width * x, size.height * .46), size.width * .035, dot);
    }
  }

  @override
  bool shouldRepaint(_BubblePainter oldDelegate) => oldDelegate.color != color;
}
