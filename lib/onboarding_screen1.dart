
import 'package:flutter/material.dart';

import 'onboarding_common.dart';
import 'onboarding2_screen.dart';
import 'greensense_auth.dart';

// أول شاشة Onboarding — Next → Onboarding 2 ، Skip → Login
class OnboardingScreen1 extends StatelessWidget {
const OnboardingScreen1({super.key});

@override
Widget build(BuildContext context) {
return OnbScaffold(
index: 0,
image: 'assets/onboarding/onb_1.png',
light: false,
title: 'Smarter Care\nfor ',
highlight: 'Greener Spaces',
body: 'Monitor your trees, soil and irrigation\n'
'in real-time using IoT technology\n'
'and smart sensors.',
onNext: () {
Navigator.of(context).push(
onbRoute(const OnboardingScreen2()),
);
},
onSkip: () {
Navigator.of(context).pushAndRemoveUntil(
MaterialPageRoute<void>(
builder: (_) => LoginScreen(),
),
(route) => false,
);
},
);
}
}
