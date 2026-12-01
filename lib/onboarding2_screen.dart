import 'package:flutter/material.dart';

import 'onboarding_common.dart';
import 'onboarding3_screen.dart';

class OnboardingScreen2 extends StatelessWidget {
  const OnboardingScreen2({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    final double w = size.width;
    final double h = size.height;

    return OnbScaffold(
      index: 1,

      // الصورة الثانية
      image: 'assets/onboarding/onb_2.png',

      // لو الصورة فاتحة
      light: true,

      title: 'Real-Time Insights\nfor ',
      highlight: 'Healthier Plants',

      body:
      'Get instant data on soil moisture,\n'
          'temperature and plant health —\n'
          'all in one place.',

      // زر Next
      onNext: () {
        Navigator.of(context).push(
          onbRoute(
            const OnboardingScreen3(),
          ),
        );
      },

      // Bottom-left control is Back on this step, on both mobile artwork and
      // desktop layout. It must return to step 1, never exit onboarding.
      onBack: () {
        Navigator.of(context).pop();
      },

      // The mobile image uses the same bottom-left hit area for Back.
      onSkip: () {
        Navigator.of(context).pop();
      },

      overlays: [
        // Sensor card
        Positioned(
          top: h * 0.29,
          left: w * 0.08,
          child: const _InfoCard(
            icon: Icons.water_drop_outlined,
            title: 'Soil Moisture',
            value: '72%',
          ),
        ),

        // Temperature
        Positioned(
          top: h * 0.40,
          right: w * 0.08,
          child: const _InfoCard(
            icon: Icons.thermostat_outlined,
            title: 'Temperature',
            value: '26°C',
          ),
        ),

        // Plant Health
        Positioned(
          top: h * 0.52,
          left: w * 0.18,
          child: const _InfoCard(
            icon: Icons.eco_outlined,
            title: 'Plant Health',
            value: 'Good',
          ),
        ),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;

  const _InfoCard({
    required this.icon,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 155,
      padding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.82),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFF4CCB83).withOpacity(0.35),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.10),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF4CCB83).withOpacity(0.14),
            ),
            child: Icon(
              icon,
              color: const Color(0xFF198754),
              size: 23,
            ),
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF315447),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),

                const SizedBox(height: 3),

                Text(
                  value,
                  style: const TextStyle(
                    color: Color(0xFF123D2C),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
