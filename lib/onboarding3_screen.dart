import 'package:flutter/material.dart';

import 'onboarding_common.dart';
import 'greensense_auth.dart';

class OnboardingScreen3 extends StatelessWidget {
  const OnboardingScreen3({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    final double w = size.width;
    final double h = size.height;

    return OnbScaffold(
      index: 2,

      // الصورة الثالثة
      image: 'assets/onboarding/onb_3.png',

      // الصورة غامقة
      light: false,

      title: 'A Greener Future\n',
      highlight: 'Together',

      body:
      'Built for farmers, researchers\n'
          'and communities — working\n'
          'to build a more sustainable planet.',

      // Get Started / Next → Login
      onNext: () {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => const LoginScreen(),
          ),
              (route) => false,
        );
      },

      // Back
      onBack: () {
        Navigator.of(context).pop();
      },

      // Skip → Login
      onSkip: () {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => const LoginScreen(),
          ),
              (route) => false,
        );
      },

      overlays: [
        // Farmer
        Positioned(
          top: h * 0.32,
          left: w * 0.08,
          child: const _FutureNode(
            icon: Icons.agriculture_outlined,
            title: 'Farmers',
          ),
        ),

        // Researchers
        Positioned(
          top: h * 0.42,
          right: w * 0.08,
          child: const _FutureNode(
            icon: Icons.science_outlined,
            title: 'Researchers',
          ),
        ),

        // Sustainable Future
        Positioned(
          top: h * 0.53,
          left: w * 0.22,
          child: const _FutureNode(
            icon: Icons.eco_outlined,
            title: 'Sustainable Future',
          ),
        ),
      ],
    );
  }
}

class _FutureNode extends StatelessWidget {
  final IconData icon;
  final String title;

  const _FutureNode({
    required this.icon,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.30),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFF63D894).withOpacity(0.55),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF63D894).withOpacity(0.12),
            blurRadius: 18,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF63D894).withOpacity(0.18),
            ),
            child: Icon(
              icon,
              color: Colors.white,
              size: 21,
            ),
          ),

          const SizedBox(width: 9),

          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
