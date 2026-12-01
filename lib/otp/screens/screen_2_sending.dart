
import 'package:flutter/material.dart';

import '../widgets/blur_overlay.dart';

class SendingOverlay extends StatelessWidget {
  const SendingOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return const BlurOverlay(
      child: OverlayBody(
        key: ValueKey('sending'),
        icon: DotsLoader(),
        label: 'Sending code...',
      ),
    );
  }
}

class DotsLoader extends StatefulWidget {
  const DotsLoader({super.key});

  @override
  State<DotsLoader> createState() => _DotsLoaderState();
}

class _DotsLoaderState extends State<DotsLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
  AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();

  static const _colors = [
    Color(0xFFE84B3C),
    Color(0xFF3B82F6),
    Color(0xFF34A853),
    Color(0xFFFBBC05),
    Color(0xFFF28B2E),
  ];

  static const _drops = [22.0, 15.0, 0.0, 5.0, 21.0];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _opacity(int i) {
    final phase = (_controller.value + i / _colors.length) % 1.0;
    return 0.3 + 0.7 * (1 - (phase - 0.5).abs() * 2);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return SizedBox(
          width: 150,
          height: 55,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < _colors.length; i++)
                Padding(
                  padding: EdgeInsets.only(
                    top: _drops[i],
                    right: 5,
                    left: 5,
                  ),
                  child: Opacity(
                    opacity: _opacity(i),
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: _colors[i],
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
