import 'package:flutter/material.dart';

/// Cùng path/gradient với CrabSenseFE `src/pages/LoginWaves.jsx` (viewBox 1672×941).
const loginWaveBase = Color(0xFFF7FBFB);

class LoginWaves extends StatelessWidget {
  const LoginWaves({super.key});

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: CustomPaint(
        painter: _LoginWavesPainter(),
        size: Size.infinite,
      ),
    );
  }
}

class _LoginWavesPainter extends CustomPainter {
  const _LoginWavesPainter();

  static const _vb = Size(1672, 941);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _vb.width, size.height / _vb.height);

    canvas.drawRect(Offset.zero & _vb, Paint()..color = loginWaveBase);

    canvas.drawPath(
      _tl(),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [Color(0xFFD2F1E7), Color(0xFFE6F7F2), Color(0xFFF5FBFA)],
          stops: [0, 0.6, 1],
        ).createShader(const Rect.fromLTWH(0, 0, 460, 310)),
    );
    canvas.drawPath(
      _tl2(),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [Color(0xFFC2EBDE), Color(0xFFDCF3EC), Color(0xFFEEFAF7)],
          stops: [0, 0.6, 1],
        ).createShader(const Rect.fromLTWH(0, 0, 330, 250)),
    );
    canvas.drawPath(
      _b1(),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF3FBF9), Color(0xFFE2F6F0), Color(0xFFC6ECE0)],
          stops: [0, 0.5, 1],
        ).createShader(const Rect.fromLTWH(300, 640, 1200, 301)),
    );
    canvas.drawPath(
      _b2(),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFEAF8F3), Color(0xFFCDEEE3), Color(0xFFA3DFCD)],
          stops: [0, 0.5, 1],
        ).createShader(const Rect.fromLTWH(200, 760, 1300, 181)),
    );
    canvas.drawPath(
      _b3(),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFDBF3EC), Color(0xFFB5E6D7), Color(0xFF7FD3BC)],
          stops: [0, 0.5, 1],
        ).createShader(const Rect.fromLTWH(0, 850, 1672, 91)),
    );
    canvas.restore();
  }

  // M0 0 H560 C470 110 360 190 220 250 C130 288 60 300 0 304 Z
  Path _tl() => Path()
    ..moveTo(0, 0)
    ..lineTo(560, 0)
    ..cubicTo(470, 110, 360, 190, 220, 250)
    ..cubicTo(130, 288, 60, 300, 0, 304)
    ..close();

  // M0 0 H400 C340 100 250 170 130 215 C80 233 40 240 0 244 Z
  Path _tl2() => Path()
    ..moveTo(0, 0)
    ..lineTo(400, 0)
    ..cubicTo(340, 100, 250, 170, 130, 215)
    ..cubicTo(80, 233, 40, 240, 0, 244)
    ..close();

  // M0 740 C380 700 760 880 1150 850 C1420 828 1580 740 1672 600 V941 H0 Z
  Path _b1() => Path()
    ..moveTo(0, 740)
    ..cubicTo(380, 700, 760, 880, 1150, 850)
    ..cubicTo(1420, 828, 1580, 740, 1672, 600)
    ..lineTo(1672, 941)
    ..lineTo(0, 941)
    ..close();

  // M0 800 C300 780 560 915 920 905 C1250 895 1500 800 1672 700 V941 H0 Z
  Path _b2() => Path()
    ..moveTo(0, 800)
    ..cubicTo(300, 780, 560, 915, 920, 905)
    ..cubicTo(1250, 895, 1500, 800, 1672, 700)
    ..lineTo(1672, 941)
    ..lineTo(0, 941)
    ..close();

  // M0 890 C400 865 800 930 1100 915 C1400 898 1560 840 1672 790 V941 H0 Z
  Path _b3() => Path()
    ..moveTo(0, 890)
    ..cubicTo(400, 865, 800, 930, 1100, 915)
    ..cubicTo(1400, 898, 1560, 840, 1672, 790)
    ..lineTo(1672, 941)
    ..lineTo(0, 941)
    ..close();

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
