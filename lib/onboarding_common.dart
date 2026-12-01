import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class OnbColors {
  static const primary = Color(0xFF2E7D5B);
  static const dark = Color(0xFF1F5A42);
  static const bg = Color(0xFFF7F9F7);
  static const accent = Color(0xFF4FB477);
  static const night = Color(0xFF06231A);
}

Route<T> onbRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 450),
    reverseTransitionDuration: const Duration(milliseconds: 350),
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (_, animation, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    ),
  );
}

/// Works with the ORIGINAL images (onb_1.png, onb_2.png, onb_3.png).
/// The whole screen is filled with a blurred, darkened copy of the photo and
/// the sharp 2:3 artwork is shown in the middle at full height — on a wide
/// browser window it looks like a full-screen page, on a phone it fills the
/// width. Touch areas are fractions of the artwork itself.
class OnbScaffold extends StatelessWidget {
  final int index; // 0, 1, 2 -> picks the right Skip/Next positions
  final String image;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  // Optional: override the default touch areas (fractions of the artwork).
  final Rect? skipRect;
  final Rect? nextRect;

  // Kept so older code that passes them still compiles. Not used.
  final bool light;
  final String title;
  final String highlight;
  final String body;
  final List<Widget> overlays;
  final VoidCallback? onBack;
  final bool showSkip;

  const OnbScaffold({
    super.key,
    required this.image,
    required this.onNext,
    required this.onSkip,
    this.index = 0,
    this.skipRect,
    this.nextRect,
    this.light = false,
    this.title = '',
    this.highlight = '',
    this.body = '',
    this.overlays = const [],
    this.onBack,
    this.showSkip = false,
  });

  static const _skipByIndex = [
    Rect.fromLTRB(0.84, 0.05, 0.98, 0.11), // image 1: top right
    Rect.fromLTRB(0.06, 0.89, 0.18, 0.95), // image 2: bottom left
    Rect.fromLTRB(0.86, 0.08, 0.97, 0.12), // image 3: top right
  ];
  static const _nextByIndex = [
    Rect.fromLTRB(0.80, 0.865, 0.93, 0.945),
    Rect.fromLTRB(0.80, 0.895, 0.94, 0.95),
    Rect.fromLTRB(0.80, 0.865, 0.93, 0.945),
  ];

  Widget _zone(Rect r, double w, double h, VoidCallback onTap) {
    return Positioned(
      left: w * r.left,
      top: h * r.top,
      width: w * r.width,
      height: h * r.height,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: onTap,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = index.clamp(0, 2);
    final skip = skipRect ?? _skipByIndex[i];
    final next = nextRect ?? _nextByIndex[i];

    return Scaffold(
      backgroundColor: OnbColors.night,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: LayoutBuilder(
          builder: (context, c) {
            // The artwork was designed for a phone.  Keeping it at a fixed
            // 2:3 ratio in the middle of a browser creates the "mobile inside
            // a web page" effect.  On desktop it is instead used as a visual
            // panel beside a real, responsive onboarding experience.
            if (c.maxWidth >= 800) {
              return _DesktopOnboarding(
                index: i,
                image: image,
                title: title,
                highlight: highlight,
                body: body,
                onNext: onNext,
                onSkip: onSkip,
                onBack: onBack,
              );
            }

            const ratio = 2 / 3; // artwork width / height
            double iw, ih;
            if (c.maxWidth / c.maxHeight > ratio) {
              ih = c.maxHeight; // wide screen (browser): fit the height
              iw = ih * ratio;
            } else {
              iw = c.maxWidth; // tall screen (phone): fit the width
              ih = iw / ratio;
            }

            return Stack(
              fit: StackFit.expand,
              children: [
                // Full-screen blurred backdrop made from the same photo
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                  child: Image.asset(image, fit: BoxFit.cover),
                ),
                Container(color: Colors.black.withOpacity(0.35)),
                Center(
                  child: Container(
                    width: iw,
                    height: ih,
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.5),
                          blurRadius: 40,
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Image.asset(
                            image,
                            fit: BoxFit.fill,
                            errorBuilder: (_, __, ___) => Center(
                              child: Text(
                                'Unable to load image\n$image',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ),
                          ),
                        ),
                        _zone(skip, iw, ih, onSkip),
                        _zone(next, iw, ih, onNext),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DesktopOnboarding extends StatelessWidget {
  final int index;
  final String image;
  final String title;
  final String highlight;
  final String body;
  final VoidCallback onNext;
  final VoidCallback onSkip;
  final VoidCallback? onBack;

  const _DesktopOnboarding({
    required this.index,
    required this.image,
    required this.title,
    required this.highlight,
    required this.body,
    required this.onNext,
    required this.onSkip,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final isLast = index == 2;
    final action = isLast ? 'Get started' : 'Continue';
    final feature = switch (index) {
      0 => (Icons.sensors_rounded, 'Live sensor readings'),
      1 => (Icons.insights_rounded, 'Actionable insights'),
      _ => (Icons.eco_rounded, 'Built for greener spaces'),
    };

    return ColoredBox(
      color: const Color(0xFFF4F8F5),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              flex: 11,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(56, 32, 56, 40),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 650),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: const BoxDecoration(
                              color: OnbColors.primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.eco_rounded,
                                color: Colors.white, size: 27),
                          ),
                          const SizedBox(width: 12),
                          const Text('GreenSense',
                              style: TextStyle(
                                  color: Color(0xFF153C2C),
                                  fontSize: 25,
                                  fontWeight: FontWeight.w800)),
                          const Spacer(),
                          TextButton(
                            onPressed: onSkip,
                            child: const Text('Skip intro'),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE1F3E8),
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(feature.$1, size: 18, color: OnbColors.primary),
                          const SizedBox(width: 8),
                          Text(feature.$2,
                              style: const TextStyle(
                                  color: Color(0xFF286247),
                                  fontWeight: FontWeight.w600)),
                        ]),
                      ),
                      const SizedBox(height: 24),
                      RichText(
                        text: TextSpan(
                          style: const TextStyle(
                            color: Color(0xFF122A20),
                            fontSize: 48,
                            height: 1.08,
                            fontWeight: FontWeight.w800,
                          ),
                          children: [
                            TextSpan(text: title),
                            TextSpan(
                              text: highlight,
                              style: const TextStyle(color: OnbColors.accent),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(body.replaceAll('\n', ' '),
                          style: const TextStyle(
                              color: Color(0xFF587066),
                              fontSize: 18,
                              height: 1.6)),
                      const SizedBox(height: 34),
                      Wrap(spacing: 12, runSpacing: 12, children: [
                        ElevatedButton.icon(
                          onPressed: onNext,
                          icon: const Icon(Icons.arrow_forward_rounded),
                          label: Text(action),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: OnbColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 24, vertical: 18),
                            shape: const StadiumBorder(),
                          ),
                        ),
                        if (index > 0)
                          OutlinedButton(
                            onPressed: onBack,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: OnbColors.dark,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 24, vertical: 18),
                              shape: const StadiumBorder(),
                            ),
                            child: const Text('Back'),
                          ),
                      ]),
                      const Spacer(),
                      Row(children: List.generate(3, (dot) => AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        margin: const EdgeInsets.only(right: 8),
                        width: dot == index ? 28 : 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: dot == index ? OnbColors.accent : const Color(0xFFC4D8CE),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ))),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 9,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 24, 24, 24),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(32),
                  child: Stack(fit: StackFit.expand, children: [
                    Image.asset(image, fit: BoxFit.cover, alignment: Alignment.topCenter),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.center,
                          colors: [Color(0x5200160D), Color(0x0000160D)],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: 24,
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(.86),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: const Row(children: [
                          Icon(Icons.cloud_done_rounded, color: OnbColors.primary),
                          SizedBox(width: 10),
                          Expanded(child: Text('Monitor, understand, and care for every tree.',
                              style: TextStyle(fontWeight: FontWeight.w700,
                                  color: Color(0xFF153C2C)))),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
