import 'dart:math' as math;

import 'package:flutter/material.dart';

/// FoodLens marka amblemi: Midnight Health karanlık/aydınlık uyumlu büyüteç ve
/// nane yaprağı simgesi.
typedef FoodLensLogoMark = FoodWiseLogoMark;

class FoodWiseLogoMark extends StatelessWidget {
  const FoodWiseLogoMark({
    super.key,
    this.size = 40,
    this.showShadow = false,
  });

  final double size;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.28;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1F2937),
            Color(0xFF111827),
          ],
        ),
        border: Border.all(
          color: const Color(0xFF5EEAD4).withValues(alpha: 0.45),
          width: size >= 48 ? 1.5 : 1.0,
        ),
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: const Color(0xFF5EEAD4).withValues(alpha: 0.18),
                  blurRadius: size * 0.34,
                  offset: Offset(0, size * 0.08),
                ),
              ]
            : null,
      ),
      child: CustomPaint(
        size: Size.square(size),
        painter: _FoodWiseMarkPainter(),
      ),
    );
  }
}

class _FoodWiseMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final lensCenter = Offset(w * 0.45, h * 0.44);
    final lensRadius = w * 0.25;
    final ringPaint = Paint()
      ..color = const Color(0xFF5EEAD4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.085
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(lensCenter, lensRadius, ringPaint);

    final handleStart = Offset(
      lensCenter.dx + lensRadius * math.cos(math.pi / 4) * 0.96,
      lensCenter.dy + lensRadius * math.sin(math.pi / 4) * 0.96,
    );
    final handleEnd = Offset(w * 0.785, h * 0.785);
    final handlePaint = Paint()
      ..color = const Color(0xFF5EEAD4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.092
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(handleStart, handleEnd, handlePaint);

    final leafPath = Path()
      ..moveTo(
        lensCenter.dx - lensRadius * 0.42,
        lensCenter.dy + lensRadius * 0.34,
      )
      ..quadraticBezierTo(
        lensCenter.dx - lensRadius * 0.46,
        lensCenter.dy - lensRadius * 0.38,
        lensCenter.dx + lensRadius * 0.44,
        lensCenter.dy - lensRadius * 0.40,
      )
      ..quadraticBezierTo(
        lensCenter.dx + lensRadius * 0.46,
        lensCenter.dy + lensRadius * 0.36,
        lensCenter.dx - lensRadius * 0.42,
        lensCenter.dy + lensRadius * 0.34,
      )
      ..close();

    final leafPaint = Paint()
      ..color = const Color(0xFF34D399).withValues(alpha: 0.9)
      ..style = PaintingStyle.fill;
    canvas.drawPath(leafPath, leafPaint);

    final veinPaint = Paint()
      ..color = const Color(0xFF111827)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.032
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(
        lensCenter.dx - lensRadius * 0.28,
        lensCenter.dy + lensRadius * 0.22,
      ),
      Offset(
        lensCenter.dx + lensRadius * 0.22,
        lensCenter.dy - lensRadius * 0.22,
      ),
      veinPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
