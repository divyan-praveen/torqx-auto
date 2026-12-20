import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Fast 60 FPS animated TorqX Navy Blue muscle car loader matching
/// `assets/images/muscle_car_animated_clean_70kmh.svg`.
class TorqxMuscleCarLoader extends StatefulWidget {
  final String? message;
  final String? subtitle;
  final double? height;
  final bool showCard;
  final bool compact;
  final Color? textColor;

  const TorqxMuscleCarLoader({
    super.key,
    this.message,
    this.subtitle,
    this.height,
    this.showCard = false,
    this.compact = false,
    this.textColor,
  });

  static bool _modalOpen = false;

  /// Shows a non-dismissible modal overlay with the animated muscle car loader.
  static void showModal(
    BuildContext context, {
    required String title,
    String? subtitle,
  }) {
    if (_modalOpen) return;
    _modalOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (dialogCtx) {
        return PopScope(
          canPop: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Material(
                color: Colors.transparent,
                child: TorqxMuscleCarLoader(
                  message: title,
                  subtitle: subtitle,
                  showCard: true,
                ),
              ),
            ),
          ),
        );
      },
    ).whenComplete(() {
      _modalOpen = false;
    });
  }

  /// Dismisses the active modal loader if open.
  static void hideModal(BuildContext context) {
    if (!_modalOpen) return;
    _modalOpen = false;
    final nav = Navigator.of(context, rootNavigator: true);
    if (nav.canPop()) {
      nav.pop();
    }
  }

  @override
  State<TorqxMuscleCarLoader> createState() => _TorqxMuscleCarLoaderState();
}

class _TorqxMuscleCarLoaderState extends State<TorqxMuscleCarLoader>
    with TickerProviderStateMixin {
  late final AnimationController _wheelController;
  late final AnimationController _roadController;
  late final AnimationController _suspensionController;

  @override
  void initState() {
    super.initState();
    _wheelController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    )..repeat();
    _roadController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    )..repeat();
    _suspensionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _wheelController.dispose();
    _roadController.dispose();
    _suspensionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveHeight = widget.height ?? (widget.compact ? 56.0 : 115.0);
    final effectiveWidth = effectiveHeight * (1000.0 / 550.0);
    final hasText =
        !widget.compact &&
        ((widget.message != null && widget.message!.trim().isNotEmpty) ||
            (widget.subtitle != null && widget.subtitle!.trim().isNotEmpty));

    final carGraphic = SizedBox(
      width: effectiveWidth,
      height: effectiveHeight,
      child: AnimatedBuilder(
        animation: Listenable.merge([
          _wheelController,
          _roadController,
          _suspensionController,
        ]),
        builder: (_, _) {
          return CustomPaint(
            size: Size(effectiveWidth, effectiveHeight),
            painter: _TorqxMuscleCarPainter(
              wheelAngle: _wheelController.value * 2 * math.pi,
              roadProgress: _roadController.value,
              suspensionProgress: _suspensionController.value,
            ),
          );
        },
      ),
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        carGraphic,
        if (hasText) ...[
          const SizedBox(height: 10),
          if (widget.message != null && widget.message!.trim().isNotEmpty)
            Text(
              widget.message!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: widget.textColor ?? const Color(0xFF1E293B),
              ),
            ),
          if (widget.subtitle != null && widget.subtitle!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              widget.subtitle!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: (widget.textColor ?? const Color(0xFF64748B)).withValues(
                  alpha: widget.textColor != null ? 0.78 : 1.0,
                ),
              ),
            ),
          ],
        ],
      ],
    );

    if (widget.showCard) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: content,
      );
    }

    return content;
  }
}

class _TorqxMuscleCarPainter extends CustomPainter {
  final double wheelAngle;
  final double roadProgress;
  final double suspensionProgress;

  const _TorqxMuscleCarPainter({
    required this.wheelAngle,
    required this.roadProgress,
    required this.suspensionProgress,
  });

  static const double _vw = 1000.0;
  static const double _vh = 550.0;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / _vw, size.height / _vh);
    final dx = (size.width - _vw * scale) / 2;
    final dy = (size.height - _vh * scale) / 2;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    _drawWindTrails(canvas);
    _drawExhaustSmoke(canvas);
    _drawGroundShadow(canvas);

    // Subtle 1.4px chassis bounce (scaled in 1000x550 space)
    final bounceY = math.sin(suspensionProgress * math.pi) * 2.4;
    canvas.save();
    canvas.translate(0, bounceY);
    _drawChassis(canvas);
    canvas.restore();

    _drawWheel(canvas, const Offset(288, 395));
    _drawWheel(canvas, const Offset(765, 395));
    _drawRoad(canvas);

    canvas.restore();
  }

  void _drawWindTrails(Canvas canvas) {
    final shift = roadProgress * 240.0;

    void drawStreak(double x1, double x2, double y, Color color, double width) {
      final paint = Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      const period = 240.0;
      const dashLen = 90.0;
      for (double x = x1 - shift; x > x2 - period; x -= period) {
        final start = x.clamp(x2, x1);
        final end = (x - dashLen).clamp(x2, x1);
        if (start > end + 4) {
          canvas.drawLine(Offset(start, y), Offset(end, y), paint);
        }
      }
    }

    drawStreak(960, 40, 178, const Color(0xFFD1D5DB).withValues(alpha: 0.45), 2.5);
    drawStreak(980, 80, 266, const Color(0xFFD1D5DB).withValues(alpha: 0.78), 2.2);
    drawStreak(920, 60, 376, Colors.white.withValues(alpha: 0.42), 1.8);
  }

  void _drawExhaustSmoke(Canvas canvas) {
    final puffs = [0.0, 0.33, 0.66];
    for (final offset in puffs) {
      final t = (roadProgress + offset) % 1.0;
      final cx = 142.0 - t * 76.0;
      final cy = 408.0 - t * 18.0;
      final radius = 9.0 + t * 14.0;
      final alpha = (1.0 - t) * 0.52;
      canvas.drawCircle(
        Offset(cx, cy),
        radius,
        Paint()..color = const Color(0xFF94A3B8).withValues(alpha: alpha),
      );
    }
  }

  void _drawGroundShadow(Canvas canvas) {
    const rect = Rect.fromLTWH(105, 401, 840, 48);
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        const Offset(525, 425),
        420,
        [
          Colors.black.withValues(alpha: 0.55),
          const Color(0xFF020617).withValues(alpha: 0.25),
          Colors.transparent,
        ],
        const [0.0, 0.65, 1.0],
      );
    canvas.drawOval(rect, paint);
  }

  void _drawChassis(Canvas canvas) {
    // Wheel well inner fender liners
    final linerPaint = Paint()..color = const Color(0xFF090D14);
    canvas.drawArc(
      const Rect.fromLTWH(210, 319, 156, 152),
      math.pi,
      math.pi,
      true,
      linerPaint,
    );
    canvas.drawArc(
      const Rect.fromLTWH(686, 319, 156, 152),
      math.pi,
      math.pi,
      true,
      linerPaint,
    );

    // Undercarriage frame
    final framePath = Path()
      ..moveTo(364, 402)
      ..lineTo(688, 402)
      ..lineTo(675, 414)
      ..lineTo(378, 414)
      ..close();
    canvas.drawPath(framePath, Paint()..color = const Color(0xFF0A0E17));

    // Chrome gradient
    final chromeShader = ui.Gradient.linear(
      const Offset(0, 0),
      const Offset(0, 420),
      const [
        Color(0xFFFFFFFF),
        Color(0xFFE2E8F0),
        Color(0xFF94A3B8),
        Color(0xFFF8FAFC),
        Color(0xFF475569),
      ],
      const [0.0, 0.25, 0.55, 0.85, 1.0],
    );

    // Dual exhaust chrome tip
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(130, 402, 28, 6.5),
        const Radius.circular(2),
      ),
      Paint()..shader = chromeShader,
    );

    // Main fastback muscle body shell
    final bodyPath = Path()
      ..moveTo(112, 344)
      ..cubicTo(110, 324, 118, 312, 132, 308)
      ..cubicTo(145, 305, 160, 307, 185, 304)
      ..cubicTo(215, 300, 255, 294, 295, 274)
      ..cubicTo(335, 252, 380, 216, 440, 202)
      ..cubicTo(490, 192, 555, 192, 610, 195)
      ..cubicTo(628, 196, 642, 208, 652, 225)
      ..lineTo(700, 292)
      ..cubicTo(715, 294, 760, 295, 800, 296)
      ..lineTo(890, 304)
      ..cubicTo(920, 308, 936, 320, 938, 338)
      ..lineTo(932, 368)
      ..cubicTo(928, 376, 915, 382, 895, 385)
      ..lineTo(842, 385)
      ..cubicTo(838, 348, 816, 332, 764, 332)
      ..cubicTo(712, 332, 690, 348, 686, 385)
      ..lineTo(366, 385)
      ..cubicTo(362, 348, 340, 332, 288, 332)
      ..cubicTo(236, 332, 214, 348, 210, 385)
      ..lineTo(132, 385)
      ..cubicTo(118, 382, 114, 365, 112, 344)
      ..close();

    final bodyShader = ui.Gradient.linear(
      const Offset(0, 192),
      const Offset(0, 385),
      const [
        Color(0xFF2563EB),
        Color(0xFF0038A8),
        Color(0xFF0038A8),
        Color(0xFF0A235C),
      ],
      const [0.0, 0.25, 0.78, 1.0],
    );

    canvas.drawPath(bodyPath, Paint()..shader = bodyShader);
    canvas.drawPath(
      bodyPath,
      Paint()
        ..color = const Color(0xFF0A235C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Rear ducktail spoiler lip
    final spoilerPath = Path()
      ..moveTo(112, 322)
      ..cubicTo(105, 305, 115, 292, 138, 296)
      ..cubicTo(160, 300, 180, 304, 210, 304)
      ..cubicTo(180, 308, 150, 312, 112, 322)
      ..close();
    canvas.drawPath(spoilerPath, Paint()..color = const Color(0xFF0038A8));
    canvas.drawPath(
      spoilerPath,
      Paint()
        ..color = const Color(0xFF0A235C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Front hood air scoop
    final scoopPath = Path()
      ..moveTo(760, 294)
      ..lineTo(772, 276)
      ..lineTo(832, 276)
      ..lineTo(845, 294)
      ..close();
    canvas.drawPath(scoopPath, Paint()..color = const Color(0xFF0A235C));
    canvas.drawPath(
      scoopPath,
      Paint()
        ..color = const Color(0xFF0A235C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.drawLine(
      const Offset(774, 279),
      const Offset(828, 279),
      Paint()
        ..color = const Color(0xFFD1D5DB).withValues(alpha: 0.85)
        ..strokeWidth = 1.4,
    );

    // Character swage & reflection lines
    canvas.drawPath(
      Path()
        ..moveTo(125, 315)
        ..cubicTo(220, 315, 340, 308, 480, 308)
        ..cubicTo(640, 308, 780, 304, 915, 315),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    // White rocker panel pinstripes
    final rockerPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.95)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(370, 381), const Offset(680, 381), rockerPaint);
    canvas.drawLine(const Offset(134, 381), const Offset(206, 381), rockerPaint);
    canvas.drawLine(const Offset(846, 381), const Offset(896, 381), rockerPaint);

    // Side marker lights
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(888, 342, 14, 6),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFFF59E0B),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(135, 340, 14, 6),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFFEF4444),
    );

    // Tinted cabin glasshouse & chrome frame
    final windowOuter = Path()
      ..moveTo(380, 270)
      ..cubicTo(415, 228, 455, 208, 510, 203)
      ..lineTo(610, 203)
      ..lineTo(675, 282)
      ..lineTo(448, 282)
      ..close();
    canvas.drawPath(windowOuter, Paint()..color = Colors.white);

    final glassShader = ui.Gradient.linear(
      const Offset(388, 211),
      const Offset(662, 277),
      const [Color(0xFF1E293B), Color(0xFF0F172A), Color(0xFF020617)],
      const [0.0, 0.5, 1.0],
    );

    final quarterGlass = Path()
      ..moveTo(388, 268)
      ..cubicTo(420, 234, 450, 216, 498, 211)
      ..lineTo(498, 277)
      ..lineTo(448, 277)
      ..close();
    canvas.drawPath(quarterGlass, Paint()..shader = glassShader);

    final mainGlass = Path()
      ..moveTo(508, 211)
      ..lineTo(604, 211)
      ..lineTo(662, 277)
      ..lineTo(508, 277)
      ..close();
    canvas.drawPath(mainGlass, Paint()..shader = glassShader);

    // Chrome B-pillar divider & driver silhouette
    canvas.drawLine(
      const Offset(503, 208),
      const Offset(503, 280),
      Paint()
        ..color = const Color(0xFFCBD5E1)
        ..strokeWidth = 3.0,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(535, 245), width: 16, height: 24),
      Paint()..color = const Color(0xFF020617).withValues(alpha: 0.85),
    );

    // Glass reflection slats
    final slatPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(455, 220), const Offset(425, 272), slatPaint);
    canvas.drawLine(const Offset(565, 214), const Offset(535, 274), slatPaint);
    canvas.drawLine(const Offset(600, 216), const Offset(565, 275), slatPaint);

    // Chrome door handle
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(450, 316, 22, 6),
        const Radius.circular(2.5),
      ),
      Paint()..shader = chromeShader,
    );

    // Rear & Front chrome bumpers
    final rearBumper = Path()
      ..moveTo(108, 348)
      ..cubicTo(104, 365, 110, 380, 130, 382)
      ..lineTo(132, 370)
      ..cubicTo(122, 368, 120, 358, 120, 348)
      ..close();
    canvas.drawPath(rearBumper, Paint()..shader = chromeShader);

    final frontBumper = Path()
      ..moveTo(922, 342)
      ..cubicTo(938, 344, 946, 355, 942, 372)
      ..lineTo(918, 376)
      ..cubicTo(922, 365, 922, 355, 915, 348)
      ..close();
    canvas.drawPath(frontBumper, Paint()..shader = chromeShader);

    // Front headlight & amber turn signal
    canvas.drawCircle(
      const Offset(925, 336),
      8,
      Paint()..color = const Color(0xFFF8FAFC),
    );
    canvas.drawCircle(
      const Offset(925, 336),
      6,
      Paint()..color = const Color(0xFFE2E8F0),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(918, 348, 12, 4),
        const Radius.circular(1.5),
      ),
      Paint()..color = const Color(0xFFF59E0B),
    );
  }

  void _drawWheel(Canvas canvas, Offset center) {
    canvas.save();
    canvas.translate(center.dx, center.dy);

    // Stationary tire rubber
    canvas.drawCircle(
      Offset.zero,
      68,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          68,
          const [
            Color(0xFF334155),
            Color(0xFF1E293B),
            Color(0xFF0F172A),
            Color(0xFF020617),
          ],
          const [0.68, 0.84, 0.95, 1.0],
        ),
    );
    canvas.drawCircle(
      Offset.zero,
      54,
      Paint()
        ..color = const Color(0xFFE2E8F0).withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(
      Offset.zero,
      48,
      Paint()..color = const Color(0xFF0F172A),
    );
    canvas.drawCircle(
      Offset.zero,
      48,
      Paint()
        ..color = const Color(0xFFCBD5E1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );

    // Rotating 5-spoke Cragar mag alloy rim
    canvas.rotate(wheelAngle);
    canvas.drawCircle(
      Offset.zero,
      44,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          44,
          const [
            Color(0xFFFFFFFF),
            Color(0xFFCBD5E1),
            Color(0xFF94A3B8),
            Color(0xFF475569),
          ],
          const [0.0, 0.45, 0.8, 1.0],
        ),
    );
    canvas.drawCircle(
      Offset.zero,
      41,
      Paint()..color = const Color(0xFF1E293B).withValues(alpha: 0.3),
    );

    final spokePath = Path()
      ..moveTo(-8, -15)
      ..lineTo(0, -44)
      ..lineTo(8, -15)
      ..lineTo(6, 0)
      ..lineTo(-6, 0)
      ..close();
    final spokeFill = Paint()..color = const Color(0xFFF8FAFC);
    final spokeBorder = Paint()
      ..color = const Color(0xFF1E293B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;

    for (int i = 0; i < 5; i++) {
      canvas.save();
      canvas.rotate((i * 72) * math.pi / 180);
      canvas.drawPath(spokePath, spokeFill);
      canvas.drawPath(spokePath, spokeBorder);
      canvas.restore();
    }

    // Deep dish chrome lip & center hub
    canvas.drawCircle(
      Offset.zero,
      44,
      Paint()
        ..color = const Color(0xFFE2E8F0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0,
    );
    canvas.drawCircle(
      Offset.zero,
      16,
      Paint()..color = const Color(0xFF0F172A),
    );
    canvas.drawCircle(
      Offset.zero,
      11,
      Paint()..color = const Color(0xFFE2E8F0),
    );

    // 5 chrome lug nuts
    final lugPaint = Paint()..color = Colors.white;
    for (int i = 0; i < 5; i++) {
      final a = (-90 + i * 72) * math.pi / 180;
      canvas.drawCircle(
        Offset(math.cos(a) * 9, math.sin(a) * 9),
        2.0,
        lugPaint,
      );
    }

    // Cyan center cone accent
    canvas.drawCircle(
      Offset.zero,
      4,
      Paint()..color = const Color(0xFFD1D5DB),
    );

    canvas.restore();
  }

  void _drawRoad(Canvas canvas) {
    // Solid road base lines
    canvas.drawLine(
      const Offset(20, 463),
      const Offset(980, 463),
      Paint()
        ..color = const Color(0xFF475569)
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      const Offset(20, 469),
      const Offset(980, 469),
      Paint()
        ..color = const Color(0xFF64748B)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );

    // Streaming amber road dashes
    const dashPeriod = 120.0;
    const dashLen = 45.0;
    final offset = roadProgress * dashPeriod;
    final amberPaint = Paint()
      ..color = const Color(0xFFF59E0B)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;

    for (double x = 980 - offset; x > 20 - dashPeriod; x -= dashPeriod) {
      final start = x.clamp(20.0, 980.0);
      final end = (x - dashLen).clamp(20.0, 980.0);
      if (start > end + 2) {
        canvas.drawLine(Offset(start, 463), Offset(end, 463), amberPaint);
      }
    }

    // Streaming slate asphalt streaks
    const streakPeriod = 145.0;
    const streakLen = 25.0;
    final streakOffset = ((roadProgress * 1.4) % 1.0) * streakPeriod;
    final streakPaint = Paint()
      ..color = const Color(0xFF94A3B8).withValues(alpha: 0.7)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    for (double x = 950 - streakOffset; x > 50 - streakPeriod; x -= streakPeriod) {
      final start = x.clamp(50.0, 950.0);
      final end = (x - streakLen).clamp(50.0, 950.0);
      if (start > end + 2) {
        canvas.drawLine(Offset(start, 482), Offset(end, 482), streakPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TorqxMuscleCarPainter oldDelegate) {
    return oldDelegate.wheelAngle != wheelAngle ||
        oldDelegate.roadProgress != roadProgress ||
        oldDelegate.suspensionProgress != suspensionProgress;
  }
}
