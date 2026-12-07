import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// ألوان واجهة الخريطة (الثيم الغامق فوق صورة القمر الصناعي).
class MapPalette {
  static const bg = Color(0xFF06140E);
  static const glass = Color(0xB8081811);
  static const glassStrong = Color(0xD6081811);
  static const stroke = Color(0x1FFFFFFF);
  static const tile = Color(0x0FFFFFFF);
  static const text = Color(0xFFECF5F0);
  static const textMuted = Color(0xFFA9C4B6);
  static const textFaint = Color(0xFF8FAE9F);
  static const accent = Color(0xFF34C77B);
  static const accentSoft = Color(0xFF6EE7A8);
  static const attention = Color(0xFFFBBF4E);
  static const critical = Color(0xFFF0565B);
  static const water = Color(0xFF5CC8F5);
  static const noData = Color(0xFF7FA3B0);
}

/// لوحة شفافة (زجاج) بتطلع فوق الخريطة.
class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool strong;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
    this.strong = false,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: strong ? MapPalette.glassStrong : MapPalette.glass,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: MapPalette.stroke),
          ),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: MapPalette.text),
            child: IconTheme.merge(
              data: const IconThemeData(color: MapPalette.text),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// زرار أيقونة مربع جوه لوحة زجاج.
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final Color? color;

  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 46,
            height: 46,
            child: Icon(icon,
                size: 20,
                color: color ??
                    (active ? MapPalette.accentSoft : MapPalette.text)),
          ),
        ),
      ),
    );
  }
}

/// نقطة لون + اسم (للـ legend).
class LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const LegendDot(this.color, this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
        ),
      ),
      const SizedBox(width: 7),
      Text(label,
          style: const TextStyle(fontSize: 12.5, color: MapPalette.text)),
    ]);
  }
}

/// دايرة نسبة (رطوبة / صحة) والرقم في النص.
class RingGauge extends StatelessWidget {
  final double? value; // 0..100 أو null = مفيش قراءة
  final Color color;
  final double size;
  final String label;
  final String? caption;

  const RingGauge({
    super.key,
    required this.value,
    required this.color,
    required this.label,
    this.caption,
    this.size = 84,
  });

  @override
  Widget build(BuildContext context) {
    final v = value;
    final p = v == null ? 0.0 : (v.clamp(0, 100) / 100).toDouble();
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GaugePainter(p, color),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(label,
                style: TextStyle(
                    fontSize: size * .22,
                    fontWeight: FontWeight.w800,
                    color: MapPalette.text)),
            if (caption != null)
              Text(caption!,
                  style: const TextStyle(
                      fontSize: 10, color: MapPalette.textFaint)),
          ]),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double progress;
  final Color color;
  _GaugePainter(this.progress, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * .095;
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(
        r,
        0,
        math.pi * 2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = Colors.white.withOpacity(.10));
    if (progress <= 0) return;
    canvas.drawArc(
        r,
        -math.pi / 2,
        math.pi * 2 * progress,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = color);
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.progress != progress || old.color != color;
}

/// خط بياني بسيط (تاريخ الرطوبة مثلاً).
class SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;
  SparklinePainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final grid = Paint()
      ..color = Colors.white.withOpacity(.06)
      ..strokeWidth = 1;
    for (final f in [0.0, .5, 1.0]) {
      final y = size.height * f;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final lo = values.reduce(math.min);
    final hi = values.reduce(math.max);
    final span = (hi - lo).abs() < 1 ? 1.0 : hi - lo;
    final pts = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(
          size.width * i / (values.length - 1),
          size.height - 6 - (size.height - 12) * (values[i] - lo) / span,
        ),
    ];
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withOpacity(.32), color.withOpacity(0)],
          ).createShader(Offset.zero & size));
    canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..color = color);
    canvas.drawCircle(pts.last, 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(SparklinePainter old) =>
      old.color != color || old.values != values;
}
