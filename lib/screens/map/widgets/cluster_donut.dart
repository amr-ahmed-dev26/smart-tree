import 'dart:math' as math;

import 'package:flutter/material.dart';

/// مجموعة أشجار على الخريطة: دايرة بيضا فيها العدد، وحواليها حلقة
/// ملونة بنسبة كل حالة (سليمة / متابعة / حرجة / مفيش داتا).
class ClusterDonut extends StatelessWidget {
  final String label;
  final double size;

  /// (العدد، اللون) لكل حالة.
  final List<MapEntry<int, Color>> parts;

  const ClusterDonut({
    super.key,
    required this.label,
    required this.size,
    required this.parts,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _ClusterPainter(parts),
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Text(label,
              style: TextStyle(
                  color: const Color(0xFF13211A),
                  fontWeight: FontWeight.w800,
                  fontSize: size < 44 ? 12.5 : 14)),
        ),
      ),
    );
  }
}

class _ClusterPainter extends CustomPainter {
  final List<MapEntry<int, Color>> parts;
  _ClusterPainter(this.parts);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 1;
    canvas.drawCircle(
        c + const Offset(0, 1.5),
        r,
        Paint()
          ..color = Colors.black.withOpacity(.32)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawCircle(c, r, Paint()..color = Colors.white);

    final stroke = size.width * .13;
    final ring = Rect.fromCircle(center: c, radius: r - stroke / 2 - 2);
    final total = parts.fold<int>(0, (s, e) => s + e.key);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    if (total == 0) {
      canvas.drawArc(ring, 0, math.pi * 2, false,
          paint..color = const Color(0xFFB9C4BF));
      return;
    }
    final nonZero = parts.where((e) => e.key > 0).length;
    final gap = nonZero > 1 ? 0.06 : 0.0;
    var start = -math.pi / 2;
    for (final e in parts) {
      if (e.key == 0) continue;
      final sweep = math.pi * 2 * e.key / total;
      canvas.drawArc(ring, start + gap / 2, math.max(0.0, sweep - gap), false,
          paint..color = e.value);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_ClusterPainter old) => true;
}
