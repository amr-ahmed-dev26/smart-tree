import 'package:flutter/material.dart';
import '../../core/app_colors.dart';
import '../../data/mock_data.dart';
import '../../models/irrigation_model.dart';
import '../../widgets/zone_irrigation_panel.dart';

/// التحكم الكامل في الري: ON/OFF حقيقي، Manual، Schedule، Duration، Water usage.
class IrrigationScreen extends StatelessWidget {
  const IrrigationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;

    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final irrigation = data.irrigation;

        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: AppBar(title: const Text('Irrigation Control')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // ── Main ON/OFF card ──
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: irrigation.isOn
                        ? [AppColors.dark, AppColors.primary]
                        : [AppColors.offline, AppColors.offline.withOpacity(.7)],
                  ),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  children: [
                    Icon(
                        irrigation.isOn
                            ? Icons.water_drop_rounded
                            : Icons.water_drop_outlined,
                        color: Colors.white,
                        size: 48),
                    const SizedBox(height: 10),
                    Text(irrigation.isOn ? 'Irrigation is ON' : 'Irrigation is OFF',
                        style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                    const SizedBox(height: 4),
                    Text(
                        irrigation.isOn
                            ? (irrigation.mode == IrrigationMode.auto
                            ? 'Running automatically'
                            : 'Running manually')
                            : 'Tap below to start watering',
                        style: TextStyle(
                            fontSize: 13, color: Colors.white.withOpacity(.85))),
                    const SizedBox(height: 18),
                    Switch(
                      value: irrigation.isOn,
                      activeColor: Colors.white,
                      activeTrackColor: Colors.white.withOpacity(.4),
                      onChanged: (_) => data.toggleIrrigation(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // ── Mode: Auto / Manual ──
              const Text('Mode',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                      child: _modeTile(
                          IrrigationMode.auto, irrigation.mode, data)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _modeTile(
                          IrrigationMode.manual, irrigation.mode, data)),
                ],
              ),
              const SizedBox(height: 22),

              // ── Duration ──
              const Text('Duration',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark)),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('${irrigation.durationMinutes} minutes',
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textDark)),
                    ),
                    IconButton(
                      onPressed: irrigation.durationMinutes <= 5
                          ? null
                          : () => data.setIrrigationDuration(
                          irrigation.durationMinutes - 5),
                      icon: const Icon(Icons.remove_circle_outline_rounded,
                          color: AppColors.primary),
                    ),
                    IconButton(
                      onPressed: irrigation.durationMinutes >= 60
                          ? null
                          : () => data.setIrrigationDuration(
                          irrigation.durationMinutes + 5),
                      icon: const Icon(Icons.add_circle_outline_rounded,
                          color: AppColors.primary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: Text('Automatic decisions use live zone readings while the app is open. Fixed schedules are not shown because no background controller is connected yet.', style: TextStyle(fontSize: 12, color: AppColors.textGrey)),
              ),
              const SizedBox(height: 18),

              // ── Water usage (حقيقي من سجل الري) ──
              const Text('Water Usage Today',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark)),
              const SizedBox(height: 10),
              const WaterUsageCard(),

              // ── مناطق الري + السينسورات + المحاكي + سجل الري ──
              const ZoneIrrigationPanel(),
            ],
          ),
        );
      },
    );
  }

  Widget _modeTile(
      IrrigationMode value, IrrigationMode current, AppData data) {
    final active = value == current;
    return GestureDetector(
      onTap: () => data.setIrrigationMode(value),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.card,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(value.label,
            style: TextStyle(
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : AppColors.textDark)),
      ),
    );
  }
}