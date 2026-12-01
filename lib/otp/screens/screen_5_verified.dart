
import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/blur_overlay.dart';

class VerifiedOverlay extends StatelessWidget {
  const VerifiedOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return const BlurOverlay(
      child: OverlayBody(
        key: ValueKey('verified'),
        icon: _CheckBadge(),
        label: 'Verified',
      ),
    );
  }
}

class _CheckBadge extends StatelessWidget {
  const _CheckBadge();

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.6, end: 1.0),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Container(
        width: 112,
        height: 112,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.green,
        ),
        child: const Icon(
          Icons.check_rounded,
          size: 68,
          color: Colors.white,
        ),
      ),
    );
  }
}
