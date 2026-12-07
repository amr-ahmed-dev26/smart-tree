import 'package:flutter/material.dart';
import '../core/app_colors.dart';
import '../models/sensor_model.dart';

IconData sensorIconFor(SensorType type) {
  switch (type) {
    case SensorType.soilMoisture:
      return Icons.water_drop_rounded;
    case SensorType.temperature:
      return Icons.thermostat_rounded;
    case SensorType.waterLevel:
      return Icons.water_rounded;
    case SensorType.humidity:
      return Icons.wb_sunny_rounded;
  }
}

Color sensorColorFor(SensorType type) {
  switch (type) {
    case SensorType.soilMoisture:
      return AppColors.moisture;
    case SensorType.temperature:
      return AppColors.temperature;
    case SensorType.waterLevel:
      return AppColors.water;
    case SensorType.humidity:
      return AppColors.humidity;
  }
}

Color sensorStatusColor(SensorStatus status) =>
    status == SensorStatus.normal ? AppColors.healthy : AppColors.attention;

Color sensorStatusBg(SensorStatus status) =>
    status == SensorStatus.normal ? AppColors.healthyBg : AppColors.attentionBg;

/// كارت حساس واحد — مستخدم في Home (Live Sensor Data) وشاشة All Sensors.
class SensorCard extends StatelessWidget {
  final SensorModel sensor;
  final VoidCallback onTap;

  const SensorCard({super.key, required this.sensor, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = sensorColorFor(sensor.type);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration:
                  BoxDecoration(color: color, shape: BoxShape.circle),
                  child: Icon(sensorIconFor(sensor.type),
                      color: Colors.white, size: 19),
                ),
                Icon(Icons.show_chart_rounded,
                    size: 18, color: color.withOpacity(.6)),
              ],
            ),
            const SizedBox(height: 12),
            Text(sensor.label,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textGrey)),
            const SizedBox(height: 2),
            Text('${sensor.value.toInt()}${sensor.unit}',
                style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textDark)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.healthyBg,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(sensor.status.label,
                  style: TextStyle(
                      fontSize: 11,
                      color: AppColors.healthy,
                      fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }
}
