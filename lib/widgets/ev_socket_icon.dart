import 'dart:math' as math;

import 'package:flutter/material.dart';

class EvSocketIcon extends StatelessWidget {
  final double size;
  final Color color;

  const EvSocketIcon({
    super.key,
    this.size = 18,
    this.color = const Color(0xFFD97706),
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _EvSocketPainter(color: color),
    );
  }
}

class _EvSocketPainter extends CustomPainter {
  final Color color;

  const _EvSocketPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = s * 0.43;

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.11
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    // IEC 62196 Type-2 socket housing: circle with a subtle flat top edge
    const halfFlat = 0.56;
    final housing = Path()
      ..arcTo(
        Rect.fromCircle(center: Offset(cx, cy), radius: r),
        -math.pi / 2 + halfFlat,
        2 * math.pi - (halfFlat * 2),
        false,
      )
      ..close();
    canvas.drawPath(housing, strokePaint);

    final pinPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final pilotRadius = s * 0.065;
    final powerRadius = s * 0.08;

    // 2 small top pilot/proximity pin holes (PP, CP)
    canvas.drawCircle(Offset(cx - r * 0.34, cy - r * 0.40), pilotRadius, pinPaint);
    canvas.drawCircle(Offset(cx + r * 0.34, cy - r * 0.40), pilotRadius, pinPaint);

    // 3 middle power pin holes (L1, PE/N, L2/N)
    canvas.drawCircle(Offset(cx - r * 0.48, cy + r * 0.02), powerRadius, pinPaint);
    canvas.drawCircle(Offset(cx, cy - r * 0.02), powerRadius, pinPaint);
    canvas.drawCircle(Offset(cx + r * 0.48, cy + r * 0.02), powerRadius, pinPaint);

    // 2 bottom power pin holes (L2, L3)
    canvas.drawCircle(Offset(cx - r * 0.28, cy + r * 0.46), powerRadius, pinPaint);
    canvas.drawCircle(Offset(cx + r * 0.28, cy + r * 0.46), powerRadius, pinPaint);
  }

  @override
  bool shouldRepaint(covariant _EvSocketPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
