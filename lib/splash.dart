import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'data/mock_data.dart' show AppData;
import 'onboarding_screen1.dart';
import 'root_shell.dart' show RootShell;

class AppColors {
  static const bg = Color(0xFFF1F7F3);
  static const darkGreen = Color(0xFF0B4B34);
  static const teal = Color(0xFF238B72);
  static const green = Color(0xFF2E9E4F);
  static const lightGreen = Color(0xFF5CC46A);
  static const track = Color(0xFFDCEBE3);
  static const textGrey = Color(0xFF6E8B80);
}

// ───────────────────────── Splash ─────────────────────────

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..forward().whenComplete(() async {
      if (!mounted) return;

      // لو المستخدم لسه داخل: على الـ Home علطول (من غير Onboarding/Login).
      final auth = FirebaseAuth.instance;
      final user = await auth
          .authStateChanges()
          .first
          .timeout(const Duration(seconds: 3), onTimeout: () => auth.currentUser);
      if (user != null) {
        await AppData.instance.bind(user.uid);
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const RootShell()),
        );
        return;
      }
      if (!mounted) return;

      // Splash → Onboarding 1 → 2 → 3 → Login → Home
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const OnboardingScreen1(),
        ),
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _bubble(double d, Color c) => Container(
    width: d,
    height: d,
    decoration: BoxDecoration(
      color: c,
      shape: BoxShape.circle,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          // ───────────────────────── Background Circles ─────────────────────────

          Positioned(
            top: -110,
            left: -90,
            child: _bubble(
              280,
              AppColors.lightGreen.withOpacity(0.16),
            ),
          ),

          Positioned(
            top: -60,
            left: -120,
            child: _bubble(
              200,
              AppColors.lightGreen.withOpacity(0.14),
            ),
          ),

          Positioned(
            bottom: -90,
            right: -70,
            child: _bubble(
              230,
              AppColors.lightGreen.withOpacity(0.15),
            ),
          ),

          Positioned(
            bottom: -130,
            right: -20,
            child: _bubble(
              230,
              AppColors.teal.withOpacity(0.08),
            ),
          ),

          // ───────────────────────── Content ─────────────────────────

          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      children: [
                        SizedBox(
                          height: size.height * 0.03,
                        ),

                        // Logo
                        CustomPaint(
                          size: const Size(96, 132),
                          painter: _LogoPainter(),
                        ),

                        const SizedBox(height: 20),

                        // GreenSense Title
                        ShaderMask(
                          shaderCallback: (r) => const LinearGradient(
                            colors: [
                              AppColors.darkGreen,
                              AppColors.darkGreen,
                              AppColors.teal,
                            ],
                            stops: [0.0, 0.48, 0.62],
                          ).createShader(r),
                          child: const Text(
                            'GreenSense',
                            style: TextStyle(
                              fontSize: 46,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              color: Colors.white,
                            ),
                          ),
                        ),

                        const SizedBox(height: 10),

                        const Text(
                          'Smart Tree Monitoring &\nIrrigation System',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            height: 1.45,
                            letterSpacing: 1.2,
                            color: AppColors.darkGreen,
                          ),
                        ),

                        const Spacer(),

                        // Tree Section
                        const _TreeSection(),

                        const SizedBox(height: 8),

                        // Progress Bar
                        _ProgressBar(
                          animation: _controller,
                        ),

                        const SizedBox(height: 18),

                        const Text(
                          'Connecting nature with technology...',
                          style: TextStyle(
                            fontSize: 14,
                            letterSpacing: 0.6,
                            color: AppColors.textGrey,
                          ),
                        ),

                        SizedBox(
                          height: size.height * 0.04,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Progress Bar ─────────────────────────

class _ProgressBar extends StatelessWidget {
  final Animation<double> animation;

  const _ProgressBar({
    required this.animation,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 260,
      height: 5,
      child: AnimatedBuilder(
        animation: animation,
        builder: (_, __) {
          final value = 0.32 + 0.68 * animation.value;

          return ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              children: [
                Container(
                  color: AppColors.track,
                ),

                FractionallySizedBox(
                  widthFactor: value,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.teal,
                          AppColors.green,
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ───────────────────────── Tree + Hill + Orbit ─────────────────────────

class _TreeSection extends StatelessWidget {
  const _TreeSection();

  @override
  Widget build(BuildContext context) {
    const h = 320.0;
    const orbitW = 320.0;
    const center = Offset(orbitW / 2, 150);
    const radius = 135.0;

    Widget icon(
        double angle,
        IconData data,
        Color color,
        ) {
      const s = 46.0;

      final x =
          center.dx + radius * math.cos(angle) - s / 2;

      final y =
          center.dy + radius * math.sin(angle) - s / 2;

      return Positioned(
        left: x,
        top: y,
        child: Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            color: const Color(0xFFEAF5EF),
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0xFFCFE7DB),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.teal.withOpacity(0.10),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Icon(
            data,
            size: 24,
            color: color,
          ),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // ───────────────────────── Mountains / Hill ─────────────────────────

          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 170,
            child: CustomPaint(
              painter: _HillPainter(),
            ),
          ),

          // Fade under hill
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 90,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x00F1F7F3),
                    AppColors.bg,
                  ],
                ),
              ),
            ),
          ),

          // ───────────────────────── Floating Leaves ─────────────────────────

          const Positioned(
            top: 20,
            right: 34,
            child: _FloatingLeaf(
              angle: 0.6,
              size: 32,
            ),
          ),

          const Positioned(
            top: 170,
            left: 14,
            child: _FloatingLeaf(
              angle: -0.5,
              size: 28,
            ),
          ),

          const Positioned(
            bottom: 70,
            right: -16,
            child: _FloatingLeaf(
              angle: 2.3,
              size: 70,
            ),
          ),

          const Positioned(
            bottom: 10,
            left: -20,
            child: _FloatingLeaf(
              angle: -2.4,
              size: 64,
            ),
          ),

          // ───────────────────────── Orbit + Tree ─────────────────────────

          Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: orbitW,
              height: 300,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Glow
                  Positioned(
                    left: center.dx - radius - 12,
                    top: center.dy - radius - 12,
                    child: Container(
                      width: (radius + 12) * 2,
                      height: (radius + 12) * 2,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            AppColors.lightGreen.withOpacity(0.12),
                            AppColors.lightGreen.withOpacity(0.0),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Orbit
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _ArcPainter(
                        center,
                        radius,
                      ),
                    ),
                  ),

                  // Tree
                  Positioned(
                    left: center.dx - 97,
                    top: 22,
                    width: 194,
                    height: 210,
                    child: CustomPaint(
                      painter: _TreePainter(),
                    ),
                  ),

                  // Water
                  icon(
                    math.pi * 1.30,
                    Icons.water_drop_rounded,
                    const Color(0xFF2A8FA0),
                  ),

                  // Temperature
                  icon(
                    math.pi * 1.70,
                    Icons.thermostat_rounded,
                    AppColors.teal,
                  ),

                  // Eco
                  icon(
                    math.pi * 0.99,
                    Icons.eco_rounded,
                    AppColors.teal,
                  ),

                  // WiFi
                  icon(
                    math.pi * 0.01,
                    Icons.wifi_rounded,
                    AppColors.teal,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Arc ─────────────────────────

class _ArcPainter extends CustomPainter {
  final Offset center;
  final double radius;

  _ArcPainter(
      this.center,
      this.radius,
      );

  @override
  void paint(
      Canvas canvas,
      Size size,
      ) {
    final rect = Rect.fromCircle(
      center: center,
      radius: radius,
    );

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..shader = SweepGradient(
        colors: [
          AppColors.teal.withOpacity(0.0),
          AppColors.teal.withOpacity(0.35),
          AppColors.teal.withOpacity(0.35),
          AppColors.teal.withOpacity(0.0),
        ],
        stops: const [
          0.0,
          0.15,
          0.85,
          1.0,
        ],
        startAngle: math.pi * 0.85,
        endAngle: math.pi * 2.15,
      ).createShader(rect);

    canvas.drawArc(
      rect,
      math.pi * 0.85,
      math.pi * 1.3,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(
      covariant CustomPainter old,
      ) =>
      false;
}

// ───────────────────────── Tree ─────────────────────────

class _TreePainter extends CustomPainter {
  @override
  void paint(
      Canvas canvas,
      Size size,
      ) {
    canvas.scale(
      size.width / 240,
      size.height / 260,
    );

    // Shadow under tree
    canvas.drawOval(
      const Rect.fromLTWH(
        70,
        246,
        100,
        14,
      ),
      Paint()
        ..color =
        const Color(0xFF2E6B2A).withOpacity(0.35),
    );

    // Trunk
    final trunk = Path()
      ..moveTo(104, 256)
      ..cubicTo(
        112,
        240,
        114,
        216,
        108,
        180,
      )
      ..lineTo(134, 180)
      ..cubicTo(
        126,
        216,
        128,
        240,
        138,
        256,
      )
      ..close();

    canvas.drawPath(
      trunk,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFF7A5230),
            Color(0xFF3F2A16),
          ],
        ).createShader(
          const Rect.fromLTWH(
            100,
            180,
            40,
            80,
          ),
        ),
    );

    // Branches
    final branch = Paint()
      ..color = const Color(0xFF5A3B20)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6;

    void br(
        double x1,
        double y1,
        double cx,
        double cy,
        double x2,
        double y2, [
          double w = 6,
        ]) {
      branch.strokeWidth = w;

      canvas.drawPath(
        Path()
          ..moveTo(x1, y1)
          ..quadraticBezierTo(
            cx,
            cy,
            x2,
            y2,
          ),
        branch,
      );
    }

    br(
      120,
      190,
      118,
      160,
      120,
      120,
      8,
    );

    br(
      118,
      195,
      90,
      175,
      62,
      140,
    );

    br(
      122,
      195,
      150,
      175,
      180,
      138,
    );

    br(
      119,
      165,
      100,
      140,
      82,
      108,
      5,
    );

    br(
      121,
      165,
      142,
      140,
      160,
      106,
      5,
    );

    // Leaves
    final rnd = math.Random(11);

    const c = Offset(
      120,
      100,
    );

    final layers = [
      (
      const Color(0xFF2B7A2F),
      70,
      15.0,
      0.0,
      ),
      (
      const Color(0xFF3E9A3F),
      90,
      12.0,
      1.0,
      ),
      (
      const Color(0xFF5DB552),
      90,
      9.5,
      2.0,
      ),
      (
      const Color(0xFF86CC63),
      70,
      7.0,
      3.0,
      ),
      (
      const Color(0xFFB4E38A),
      40,
      5.0,
      4.0,
      ),
    ];

    for (final l in layers) {
      final color = l.$1;
      final count = l.$2;
      final r = l.$3;
      final shift = l.$4;

      final p = Paint()..color = color;

      for (int i = 0; i < count; i++) {
        final a =
            rnd.nextDouble() * math.pi * 2;

        final d =
        math.sqrt(rnd.nextDouble());

        final rx =
            (104 - shift * 6) * d;

        final ry =
            (82 - shift * 5) * d;

        final pos = Offset(
          c.dx +
              math.cos(a) * rx -
              shift * 5,
          c.dy +
              math.sin(a) * ry -
              shift * 4,
        );

        canvas.drawCircle(
          pos,
          r *
              (0.7 +
                  rnd.nextDouble() * 0.6),
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(
      covariant CustomPainter old,
      ) =>
      false;
}

// ───────────────────────── Hill ─────────────────────────

class _HillPainter extends CustomPainter {
  @override
  void paint(
      Canvas canvas,
      Size size,
      ) {
    final w = size.width;
    final h = size.height;

    // Distant mountains
    final mountains = Path()
      ..moveTo(
        0,
        h * 0.55,
      )
      ..quadraticBezierTo(
        w * 0.18,
        h * 0.18,
        w * 0.4,
        h * 0.42,
      )
      ..quadraticBezierTo(
        w * 0.62,
        h * 0.05,
        w * 0.85,
        h * 0.28,
      )
      ..quadraticBezierTo(
        w * 0.95,
        h * 0.2,
        w,
        h * 0.3,
      )
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(
      mountains,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFA9D6CF)
                .withOpacity(0.7),
            const Color(0xFFD4EBDD)
                .withOpacity(0.5),
          ],
        ).createShader(
          Offset.zero & size,
        ),
    );

    // Front hill
    final hill = Path()
      ..moveTo(
        0,
        h * 0.62,
      )
      ..quadraticBezierTo(
        w * 0.22,
        h * 0.42,
        w * 0.5,
        h * 0.36,
      )
      ..quadraticBezierTo(
        w * 0.8,
        h * 0.34,
        w,
        h * 0.55,
      )
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(
      hill,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF6DBB4A),
            Color(0xFF9CD27F),
          ],
        ).createShader(
          Offset.zero & size,
        ),
    );
  }

  @override
  bool shouldRepaint(
      covariant CustomPainter old,
      ) =>
      false;
}

// ───────────────────────── Floating Leaf ─────────────────────────

class _FloatingLeaf extends StatelessWidget {
  final double angle;
  final double size;

  const _FloatingLeaf({
    required this.angle,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: angle,
      child: CustomPaint(
        size: Size(
          size,
          size * 0.6,
        ),
        painter: _LeafPainter(),
      ),
    );
  }
}

// ───────────────────────── Leaf ─────────────────────────

class _LeafPainter extends CustomPainter {
  @override
  void paint(
      Canvas canvas,
      Size s,
      ) {
    final path = Path()
      ..moveTo(
        0,
        s.height / 2,
      )
      ..quadraticBezierTo(
        s.width * 0.4,
        -s.height * 0.2,
        s.width,
        s.height / 2,
      )
      ..quadraticBezierTo(
        s.width * 0.4,
        s.height * 1.2,
        0,
        s.height / 2,
      )
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFF3E9E4C),
            Color(0xFF8FD37A),
          ],
        ).createShader(
          Offset.zero & s,
        ),
    );
  }

  @override
  bool shouldRepaint(
      covariant CustomPainter old,
      ) =>
      false;
}

// ───────────────────────── Logo ─────────────────────────

class _LogoPainter extends CustomPainter {
  @override
  void paint(
      Canvas canvas,
      Size size,
      ) {
    canvas.scale(
      size.width / 100,
      size.height / 138,
    );

    // WiFi arcs
    const arcCenter = Offset(
      50,
      44,
    );

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        colors: [
          AppColors.lightGreen,
          AppColors.green,
        ],
      ).createShader(
        const Rect.fromLTWH(
          10,
          0,
          80,
          50,
        ),
      );

    for (final r in [
      32.0,
      20.0,
      8.5,
    ]) {
      arcPaint.strokeWidth =
      r > 25
          ? 6
          : (r > 15 ? 5.5 : 5);

      canvas.drawArc(
        Rect.fromCircle(
          center: arcCenter,
          radius: r,
        ),
        -math.pi * 0.78,
        math.pi * 0.56,
        false,
        arcPaint,
      );
    }

    canvas.drawCircle(
      arcCenter,
      4.2,
      Paint()
        ..color = AppColors.lightGreen,
    );

    // Leaves
    final leafPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          Color(0xFF4CB556),
          Color(0xFF0E5A3B),
        ],
      ).createShader(
        const Rect.fromLTWH(
          0,
          58,
          50,
          80,
        ),
      );

    Path leaf() => Path()
      ..moveTo(
        47,
        138,
      )
      ..cubicTo(
        14,
        138,
        -2,
        112,
        0,
        62,
      )
      ..cubicTo(
        24,
        62,
        44,
        76,
        47,
        100,
      )
      ..close();

    canvas.drawPath(
      leaf(),
      leafPaint,
    );

    canvas.save();

    canvas.translate(
      100,
      0,
    );

    canvas.scale(
      -1,
      1,
    );

    canvas.drawPath(
      leaf(),
      leafPaint,
    );

    canvas.restore();

    // Stem + white branches
    final white = Paint()
      ..color = const Color(0xFFF1F7F3)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5.5;

    canvas.drawLine(
      const Offset(50, 136),
      const Offset(50, 60),
      white,
    );

    canvas.drawLine(
      const Offset(50, 112),
      const Offset(32, 88),
      white,
    );

    canvas.drawLine(
      const Offset(50, 112),
      const Offset(68, 88),
      white,
    );
  }

  @override
  bool shouldRepaint(
      covariant CustomPainter old,
      ) =>
      false;
}