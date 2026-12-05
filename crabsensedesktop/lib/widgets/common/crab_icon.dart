import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/crab_icon_kind.dart';

/// 2026-12-05 12:25 (+07): icon nét (stroke) vẽ bằng code, kích thước 24x24 giống lucide trên FE web.
/// Thay các file PNG icon_tab do AI tạo; không cần file ảnh.
class CrabIcon extends StatelessWidget {
  const CrabIcon({
    super.key,
    required this.kind,
    this.size = 20,
    this.color,
  });

  final CrabIconKind kind;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? IconTheme.of(context).color ?? const Color(0xFF1F2937);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _CrabIconPainter(kind, fg)),
    );
  }
}

class _CrabIconPainter extends CustomPainter {
  _CrabIconPainter(this.kind, this.color);

  final CrabIconKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.scale(scale);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    switch (kind) {
      case CrabIconKind.dashboard:
        canvas.drawRRect(_r(3, 3, 7, 9, 1), stroke);
        canvas.drawRRect(_r(14, 3, 7, 5, 1), stroke);
        canvas.drawRRect(_r(14, 12, 7, 9, 1), stroke);
        canvas.drawRRect(_r(3, 16, 7, 5, 1), stroke);
      case CrabIconKind.farmMap:
        final pin = Path()
          ..moveTo(20, 10)
          ..cubicTo(20, 16, 12, 22, 12, 22)
          ..cubicTo(12, 22, 4, 16, 4, 10)
          ..arcToPoint(const Offset(20, 10), radius: const Radius.circular(8))
          ..close();
        canvas.drawPath(pin, stroke);
        canvas.drawCircle(const Offset(12, 10), 3, stroke);
      case CrabIconKind.realtime:
        final wave = Path()
          ..moveTo(22, 12)
          ..lineTo(18, 12)
          ..lineTo(15, 21)
          ..lineTo(9, 3)
          ..lineTo(6, 12)
          ..lineTo(2, 12);
        canvas.drawPath(wave, stroke);
      case CrabIconKind.waterAnalysis:
        final drop = Path()
          ..moveTo(12, 22)
          ..cubicTo(16, 22, 19, 19, 19, 15)
          ..cubicTo(19, 12, 17, 10, 15, 8)
          ..cubicTo(14, 6.5, 13, 4.5, 12, 2)
          ..cubicTo(11, 4.5, 10, 6.5, 9, 8)
          ..cubicTo(7, 10, 5, 12, 5, 15)
          ..cubicTo(5, 19, 8, 22, 12, 22)
          ..close();
        canvas.drawPath(drop, stroke);
      case CrabIconKind.warningSystem:
      case CrabIconKind.crabWarning:
        _drawWarning(canvas, stroke);
      case CrabIconKind.rasControl:
        // Ba thanh trượt với núm tròn, như lucide "sliders-horizontal".
        canvas.drawLine(const Offset(21, 4), const Offset(14, 4), stroke);
        canvas.drawLine(const Offset(10, 4), const Offset(3, 4), stroke);
        canvas.drawLine(const Offset(21, 12), const Offset(12, 12), stroke);
        canvas.drawLine(const Offset(8, 12), const Offset(3, 12), stroke);
        canvas.drawLine(const Offset(21, 20), const Offset(16, 20), stroke);
        canvas.drawLine(const Offset(12, 20), const Offset(3, 20), stroke);
        canvas.drawCircle(const Offset(12, 4), 2, stroke);
        canvas.drawCircle(const Offset(10, 12), 2, stroke);
        canvas.drawCircle(const Offset(14, 20), 2, stroke);
      case CrabIconKind.controller:
        canvas.drawRRect(_r(4, 4, 16, 16, 2), stroke);
        canvas.drawRRect(_r(9, 9, 6, 6, 1), stroke);
        for (final x in [9.0, 15.0]) {
          canvas.drawLine(Offset(x, 1), Offset(x, 4), stroke);
          canvas.drawLine(Offset(x, 20), Offset(x, 23), stroke);
        }
        for (final y in [9.0, 15.0]) {
          canvas.drawLine(Offset(1, y), Offset(4, y), stroke);
          canvas.drawLine(Offset(20, y), Offset(23, y), stroke);
        }
      case CrabIconKind.boxEmpty:
        canvas.drawRRect(_r(3, 5, 18, 14, 2), stroke);
        canvas.drawLine(const Offset(3, 10), const Offset(21, 10), stroke);
      case CrabIconKind.crabManagement:
      case CrabIconKind.crabNormal:
        _drawCrab(canvas, stroke, fill);
      case CrabIconKind.crabMolting:
        // Cua lột: cua cùng dấu chấm quanh thân, như lớp vỏ đang tách.
        _drawCrab(canvas, stroke, fill);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          canvas.drawCircle(
            Offset(12 + 10.5 * math.cos(a), 12 + 10.5 * math.sin(a)),
            0.9,
            fill,
          );
        }
    }
  }

  void _drawCrab(Canvas canvas, Paint stroke, Paint fill) {
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(12, 13), width: 12, height: 9),
      stroke,
    );
    canvas.drawCircle(const Offset(9.5, 9.5), 0.8, fill);
    canvas.drawCircle(const Offset(14.5, 9.5), 0.8, fill);
    // Càng.
    canvas.drawPath(
      Path()
        ..moveTo(6, 12)
        ..lineTo(3, 8)
        ..moveTo(18, 12)
        ..lineTo(21, 8),
      stroke,
    );
    // Chân.
    canvas.drawPath(
      Path()
        ..moveTo(7.5, 15.5)
        ..lineTo(4, 18)
        ..moveTo(9, 17)
        ..lineTo(6.5, 20.5)
        ..moveTo(16.5, 15.5)
        ..lineTo(20, 18)
        ..moveTo(15, 17)
        ..lineTo(17.5, 20.5),
      stroke,
    );
  }

  void _drawWarning(Canvas canvas, Paint stroke) {
    final tri = Path()
      ..moveTo(10.3, 3.9)
      ..lineTo(1.8, 18)
      ..cubicTo(1.2, 19, 1.9, 20.2, 3.1, 20.2)
      ..lineTo(20.9, 20.2)
      ..cubicTo(22.1, 20.2, 22.8, 19, 22.2, 18)
      ..lineTo(13.7, 3.9)
      ..cubicTo(13.1, 2.9, 10.9, 2.9, 10.3, 3.9)
      ..close();
    canvas.drawPath(tri, stroke);
    canvas.drawLine(const Offset(12, 9), const Offset(12, 13), stroke);
    canvas.drawCircle(
      const Offset(12, 17),
      1.1,
      Paint()..color = stroke.color..style = PaintingStyle.fill,
    );
  }

  static RRect _r(double x, double y, double w, double h, double r) =>
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));

  @override
  bool shouldRepaint(covariant _CrabIconPainter old) =>
      old.kind != kind || old.color != color;
}
