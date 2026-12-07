import 'package:flutter/material.dart';
import '../../core/app_colors.dart';
import '../../core/time_format.dart';
import '../../models/sensor_model.dart';
import '../../models/tree_model.dart';
import '../../data/mock_data.dart';
import '../../widgets/tree_card.dart';
import '../../widgets/alert_card.dart';
import '../../widgets/sensor_card.dart';
import '../sensor_details/sensor_details_screen.dart';
import '../irrigation/irrigation_screen.dart';

/// أهم شاشة بعد الـ Home: كل بيانات شجرة واحدة —
/// الحساسات، رسم بياني بسيط لآخر 7 قراءات، الري، آخر سقاية، والتنبيهات المرتبطة بيها.
class TreeDetailsScreen extends StatelessWidget {
  final String treeId;
  const TreeDetailsScreen({super.key, required this.treeId});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;

    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final tree = data.treeById(treeId);
        final relatedAlerts = data.alertsForTree(treeId);
        final statusColor = AppColors.statusColor(tree.status);
        final sensors = data.sensorsForTree(treeId);

        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: AppBar(title: Text(tree.name)),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              // ── Header image + status ──
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: SizedBox(
                  height: 160,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _HeaderImage(tree: tree),
                      // تدرج غامق خفيف فوق الصورة عشان الـ badge يفضل مقروء
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withOpacity(.35),
                              Colors.transparent,
                            ],
                            stops: const [0.0, 0.5],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 12,
                        left: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(.35),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                      color: statusColor,
                                      shape: BoxShape.circle)),
                              const SizedBox(width: 6),
                              Text(AppColors.statusLabel(tree.status),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.location_on_outlined,
                      size: 16, color: AppColors.textGrey),
                  const SizedBox(width: 4),
                  Text('${tree.zone} • Garden',
                      style: const TextStyle(color: AppColors.textGrey)),
                  const Spacer(),
                  const Icon(Icons.water_drop_outlined,
                      size: 16, color: AppColors.textGrey),
                  const SizedBox(width: 4),
                  Text('Last watered: ${timeAgo(tree.lastWatered)}',
                      style: const TextStyle(
                          color: AppColors.textGrey, fontSize: 12.5)),
                ],
              ),
              const SizedBox(height: 20),

              // ── Sensors grid ──
              const Text('Sensors',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark)),
              const SizedBox(height: 12),
              if (sensors.isEmpty)
                const Text('No readings — this tree\'s sensor node is offline.',
                    style: TextStyle(color: AppColors.textGrey))
              else
              // Grid متجاوب: كارت عرضه وارتفاعه ثابتين تقريبًا (مش نسبة
              // عرض-لطول بتتضخّم على الشاشات العريضة زي Chrome desktop) —
              // ده اللي كان بيسبب الفراغات البيضاء الضخمة قبل كده.
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: sensors.length,
                  gridDelegate:
                  const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 260,
                    mainAxisExtent: 64,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                  ),
                  itemBuilder: (_, i) {
                    final sensor = sensors[i];
                    return _sensorTile(
                      sensor,
                      // 📊 Sensor (تابع للشجرة دي) → Sensor Details
                          () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => SensorDetailsScreen.sensor(
                                sensorId: sensor.id)),
                      ),
                    );
                  },
                ),
              const SizedBox(height: 22),

              // ── Chart (آخر 7 قراءات رطوبة) ──
              const Text('Moisture — Last 7 Readings',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark)),
              const SizedBox(height: 12),
              Container(
                height: 140,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _LineChartPainter(tree.moistureHistory, statusColor),
                ),
              ),
              const SizedBox(height: 22),

              // ── Irrigation shortcut ──
              GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const IrrigationScreen()),
                ),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: const BoxDecoration(
                            color: AppColors.healthyBg,
                            shape: BoxShape.circle),
                        child: const Icon(Icons.water_drop_rounded,
                            color: AppColors.primary),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text('Manage Irrigation for this tree',
                            style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textDark)),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          color: AppColors.textGrey),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),

              // ── Alerts مرتبطة بالشجرة دي ──
              if (relatedAlerts.isNotEmpty) ...[
                const Text('Alerts for this tree',
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark)),
                const SizedBox(height: 12),
                ...relatedAlerts.map((a) => AlertCard(
                  alert: a,
                  onTap: () => data.markAlertRead(a.id),
                )),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _sensorTile(SensorModel sensor, VoidCallback onTap) {
    final color = sensorColorFor(sensor.type);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(sensorIconFor(sensor.type),
                  color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(sensor.label,
                      style: const TextStyle(
                          fontSize: 11.5, color: AppColors.textGrey)),
                  Text('${sensor.value.toInt()}${sensor.unit}',
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textDark)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                size: 18, color: AppColors.textGrey),
          ],
        ),
      ),
    );
  }
}

/// صورة هيدر الشجرة — بتعرض tree.imageUrl لو موجودة، وتدرج + أيقونة
/// النوع (olive/lemon/...) لو مفيش صورة أو لسه بتتحمّل أو فشلت.
class _HeaderImage extends StatelessWidget {
  final TreeModel tree;
  const _HeaderImage({required this.tree});

  Widget _fallback() => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.primary.withOpacity(.85), AppColors.dark],
      ),
    ),
    child: Center(
      child: Icon(treeIconFor(tree.species),
          color: Colors.white.withOpacity(.85), size: 64),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final url = tree.imageUrl;
    if (url == null || url.isEmpty) return _fallback();

    return Image.network(
      url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      loadingBuilder: (context, child, progress) =>
      progress == null ? child : _fallback(),
      errorBuilder: (context, error, stackTrace) => _fallback(),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  _LineChartPainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxV = values.reduce((a, b) => a > b ? a : b).clamp(1, 100);
    final minV = values.reduce((a, b) => a < b ? a : b);
    final range = (maxV - minV).abs() < 1 ? 1 : (maxV - minV);

    final path = Path();
    final dx = size.width / (values.length - 1);
    for (int i = 0; i < values.length; i++) {
      final x = dx * i;
      final y = size.height - ((values[i] - minV) / range) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final linePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, linePaint);

    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
        fillPath,
        Paint()
          ..color = color.withOpacity(.12)
          ..style = PaintingStyle.fill);

    for (int i = 0; i < values.length; i++) {
      final x = dx * i;
      final y = size.height - ((values[i] - minV) / range) * size.height;
      canvas.drawCircle(Offset(x, y), 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}