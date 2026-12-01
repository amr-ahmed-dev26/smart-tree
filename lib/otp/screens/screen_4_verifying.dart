
import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/blur_overlay.dart';

class VerifyingOverlay extends StatelessWidget {
  const VerifyingOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return const BlurOverlay(
      child: OverlayBody(
        key: ValueKey('verifying'),
        icon: _KeyBadge(),
        label: 'Verified',
      ),
    );
  }
}

class _KeyBadge extends StatelessWidget {
  const _KeyBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 94,
      height: 94,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.amber,
      ),
      child: Center(
        child: CustomPaint(
          size: const Size(44, 44),
          painter: _KeyholePainter(),
        ),
      ),
    );
  }
}

class _KeyholePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF1D2B3A);
    final w = size.width;

    canvas.drawCircle(
      Offset(w * 0.5, w * 0.396),
      w * 0.142,
      paint,
    );

    final stem = Path()
      ..moveTo(w * 0.433, w * 0.517)
      ..lineTo(w * 0.567, w * 0.517)
      ..lineTo(w * 0.608, w * 0.792)
      ..lineTo(w * 0.392, w * 0.792)
      ..close();

    canvas.drawPath(stem, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
