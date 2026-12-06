import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

// 2026-12-06 14:30 (+07): thêm base/blur để login khớp web (#F7FBFB, không mờ). 2026-12-06 13:58 (+07): thêm nền mint + sóng nhẹ đồng bộ CrabSenseFE (thay ảnh nền AI trước đây).
/// Nền FE web: mint #EDF6F5 + sóng nhẹ, path lấy từ `CrabSenseFE/src/pages/LoginWaves.jsx`.
const feMintBase = Color(0xFFEDF6F5);

class FeWaveBackground extends StatelessWidget {
  const FeWaveBackground({
    super.key,
    this.opacity = 0.5,
    this.base = feMintBase,
    this.blur = true,
  });

  /// Độ đậm của sóng (0–1). Mặc định 0.5 như nền dashboard FE.
  final double opacity;

  /// Màu nền phía sau sóng. Màn đăng nhập web dùng #F7FBFB.
  final Color base;

  /// Làm mờ mép sóng. Màn đăng nhập web không mờ.
  final bool blur;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: base,
      child: IgnorePointer(
        child: CustomPaint(
          painter: _FeWavesPainter(opacity: opacity, blur: blur),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _FeWavesPainter extends CustomPainter {
  const _FeWavesPainter({required this.opacity, required this.blur});

  final double opacity;
  final bool blur;

  static const _vb = Size(1672, 941);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _vb.width, size.height / _vb.height);
    // Làm mềm mép sóng bằng blur nhẹ, cùng cách với nền desktop.
    canvas.saveLayer(
      Offset.zero & _vb,
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, opacity)
        ..imageFilter = blur ? ImageFilter.blur(sigmaX: 6, sigmaY: 6) : null,
    );

    _fill(canvas, _tl(), const [Color(0xFFD2F1E7), Color(0xFFE6F7F2), Color(0xFFF5FBFA)],
        const Rect.fromLTWH(0, 0, 460, 310), Alignment.bottomLeft, Alignment.topRight, const <double>[0, .6, 1]);
    _fill(canvas, _tl2(), const [Color(0xFFC2EBDE), Color(0xFFDCF3EC), Color(0xFFEEFAF7)],
        const Rect.fromLTWH(0, 0, 330, 250), Alignment.bottomLeft, Alignment.topRight, const <double>[0, .6, 1]);
    _fill(canvas, _b1(), const [Color(0xFFF3FBF9), Color(0xFFE2F6F0), Color(0xFFC6ECE0)],
        const Rect.fromLTWH(300, 640, 1200, 301), Alignment.topLeft, Alignment.bottomRight, const <double>[0, .5, 1]);
    _fill(canvas, _b2(), const [Color(0xFFEAF8F3), Color(0xFFCDEEE3), Color(0xFFA3DFCD)],
        const Rect.fromLTWH(200, 760, 1300, 181), Alignment.topLeft, Alignment.bottomRight, const <double>[0, .5, 1]);
    _fill(canvas, _b3(), const [Color(0xFFDBF3EC), Color(0xFFB5E6D7), Color(0xFF7FD3BC)],
        const Rect.fromLTWH(0, 850, 1672, 91), Alignment.topLeft, Alignment.bottomRight, const <double>[0, .5, 1]);

    canvas.restore();
    canvas.restore();
  }

  void _fill(Canvas canvas, Path path, List<Color> colors, Rect rect, Alignment begin, Alignment end, List<double> stops) {
    canvas.drawPath(
      path,
      Paint()..shader = LinearGradient(begin: begin, end: end, colors: colors, stops: stops).createShader(rect),
    );
  }

  // Các path khớp với LoginWaves.jsx (viewBox 1672×941).
  Path _tl() => Path()
    ..moveTo(0, 0)
    ..lineTo(560, 0)
    ..cubicTo(470, 110, 360, 190, 220, 250)
    ..cubicTo(130, 288, 60, 300, 0, 304)
    ..close();

  Path _tl2() => Path()
    ..moveTo(0, 0)
    ..lineTo(400, 0)
    ..cubicTo(340, 100, 250, 170, 130, 215)
    ..cubicTo(80, 233, 40, 240, 0, 244)
    ..close();

  Path _b1() => Path()
    ..moveTo(0, 740)
    ..cubicTo(380, 700, 760, 880, 1150, 850)
    ..cubicTo(1420, 828, 1580, 740, 1672, 600)
    ..lineTo(1672, 941)
    ..lineTo(0, 941)
    ..close();

  Path _b2() => Path()
    ..moveTo(0, 800)
    ..cubicTo(300, 780, 560, 915, 920, 905)
    ..cubicTo(1250, 895, 1500, 800, 1672, 700)
    ..lineTo(1672, 941)
    ..lineTo(0, 941)
    ..close();

  Path _b3() => Path()
    ..moveTo(0, 890)
    ..cubicTo(400, 865, 800, 930, 1100, 915)
    ..cubicTo(1400, 898, 1560, 840, 1672, 790)
    ..lineTo(1672, 941)
    ..lineTo(0, 941)
    ..close();

  @override
  bool shouldRepaint(covariant _FeWavesPainter oldDelegate) =>
      oldDelegate.opacity != opacity || oldDelegate.blur != blur;
}
