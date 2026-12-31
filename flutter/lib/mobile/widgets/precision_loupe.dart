import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Lightweight circular precision magnifier loupe rendered above the touch point
/// during fine remote cursor positioning on mobile Touch/Cursor modes.
class PrecisionLoupeOverlay extends StatelessWidget {
  final Offset touchLocalPosition;
  final ui.Image? remoteImage;
  final Rect? remoteRect;
  final double canvasScale;
  final Offset canvasOffset;

  const PrecisionLoupeOverlay({
    super.key,
    required this.touchLocalPosition,
    required this.remoteImage,
    required this.remoteRect,
    required this.canvasScale,
    required this.canvasOffset,
  });

  static const double kLoupeDiameter = 108.0;
  static const double kLoupeMagnification = 2.2;

  @override
  Widget build(BuildContext context) {
    if (remoteImage == null || remoteRect == null || remoteRect!.isEmpty) {
      return const SizedBox.shrink();
    }
    final media = MediaQuery.of(context);
    final screenSize = media.size;
    const radius = kLoupeDiameter / 2.0;
    const fingerOffset = 76.0;

    double cx = touchLocalPosition.dx.clamp(radius + 8, screenSize.width - radius - 8);
    double cy = touchLocalPosition.dy - fingerOffset;
    if (cy < media.padding.top + radius + 8) {
      cy = touchLocalPosition.dy + fingerOffset;
    }
    cy = cy.clamp(media.padding.top + radius + 8,
        screenSize.height - media.padding.bottom - radius - 8);

    return Positioned(
      left: cx - radius,
      top: cy - radius,
      width: kLoupeDiameter,
      height: kLoupeDiameter,
      child: IgnorePointer(
        child: CustomPaint(
          painter: _PrecisionLoupePainter(
            touchLocalPosition: touchLocalPosition,
            remoteImage: remoteImage!,
            remoteRect: remoteRect!,
            canvasScale: canvasScale,
            canvasOffset: canvasOffset,
          ),
        ),
      ),
    );
  }
}

class _PrecisionLoupePainter extends CustomPainter {
  final Offset touchLocalPosition;
  final ui.Image remoteImage;
  final Rect remoteRect;
  final double canvasScale;
  final Offset canvasOffset;

  _PrecisionLoupePainter({
    required this.touchLocalPosition,
    required this.remoteImage,
    required this.remoteRect,
    required this.canvasScale,
    required this.canvasOffset,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Map the touch point back into remote image coordinates.
    final imgX = ((touchLocalPosition.dx - canvasOffset.dx) / canvasScale)
        .clamp(0.0, remoteImage.width.toDouble());
    final imgY = ((touchLocalPosition.dy - canvasOffset.dy) / canvasScale)
        .clamp(0.0, remoteImage.height.toDouble());

    canvas.save();
    final clipPath = Path()..addOval(Rect.fromCircle(center: center, radius: radius));
    canvas.clipPath(clipPath);

    // Dark backing circle.
    canvas.drawCircle(center, radius, Paint()..color = const Color(0xFF12151C));

    final srcHalfW = (radius / (canvasScale * PrecisionLoupeOverlay.kLoupeMagnification))
        .clamp(8.0, remoteImage.width * 0.45);
    final srcHalfH = (radius / (canvasScale * PrecisionLoupeOverlay.kLoupeMagnification))
        .clamp(8.0, remoteImage.height * 0.45);
    final srcRect = Rect.fromCenter(center: Offset(imgX, imgY), width: srcHalfW * 2, height: srcHalfH * 2);
    final dstRect = Rect.fromCircle(center: center, radius: radius);

    final paint = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(remoteImage, srcRect, dstRect, paint);

    // Subtle center crosshair for crisp target alignment.
    final crossPaint = Paint()
      ..color = const Color(0xFFE8B94A).withOpacity(0.85)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(center.dx - 10, center.dy), Offset(center.dx - 3, center.dy), crossPaint);
    canvas.drawLine(Offset(center.dx + 3, center.dy), Offset(center.dx + 10, center.dy), crossPaint);
    canvas.drawLine(Offset(center.dx, center.dy - 10), Offset(center.dx, center.dy - 3), crossPaint);
    canvas.drawLine(Offset(center.dx, center.dy + 3), Offset(center.dx, center.dy + 10), crossPaint);

    canvas.restore();

    // Outer brushed-gold rim.
    final rimPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFF6D782), Color(0xFFD4952A)],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawCircle(center, radius - 1.1, rimPaint);
  }

  @override
  bool shouldRepaint(covariant _PrecisionLoupePainter oldDelegate) {
    return oldDelegate.touchLocalPosition != touchLocalPosition ||
        oldDelegate.remoteImage != remoteImage ||
        oldDelegate.remoteRect != remoteRect ||
        oldDelegate.canvasScale != canvasScale ||
        oldDelegate.canvasOffset != canvasOffset;
  }
}
