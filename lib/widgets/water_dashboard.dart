import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/app_nav.dart';
import '../data/irrigation_hub.dart';
import '../data/mock_data.dart';
import '../data/water_ops.dart';
import '../models/irrigation_event_model.dart';
import '../screens/map/map_screen.dart' show gShowDemoInventory;
import '../screens/map/map_tools.dart' show crownDiameterFor;

/// كروت المرحلة 2 في الداشبورد:
///   - احتياج المية لكل منطقة النهارده مقابل اللي اتروى (ET).
///   - مواعيد الري النهارده (الجدول) + المحابس المفتوحة.
class WaterNeedCard extends StatefulWidget {
  const WaterNeedCard({super.key});

  @override
  State<WaterNeedCard> createState() => _WaterNeedCardState();
}

class _WaterNeedCardState extends State<WaterNeedCard> {
  List<DemandTree> _trees = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await WaterOps.instance
        .inventory(includeDemo: gShowDemoInventory, crownFor: crownDiameterFor);
    if (mounted) setState(() => _trees = t);
  }

  @override
  Widget build(BuildContext context) {
    final ops = WaterOps.instance;
    final hub = IrrigationHub.instance;
    return ListenableBuilder(
      listenable: AppData.instance,
      builder: (context, _) {
        final demand = ops.demandByZone(_trees);
        final zones = hub.zones.where((z) => (demand[z.id]?.trees ?? 0) > 0);
        final need = demand.values.fold<double>(0, (s, d) => s + d.needLiters);
        final got = demand.values.fold<double>(0, (s, d) => s + d.gotLiters);
        return _Card(
          title: 'Water need vs delivered',
          subtitle:
              'ET today ${ops.et0Mm.toStringAsFixed(1)} mm${ops.et0IsMeasured ? ' (Open-Meteo)' : ' (monthly average)'}'
              ' · need ${need.round()} L · delivered ${got.round()} L',
          action: 'Open map',
          onAction: () => AppNav.instance.goTo(AppTab.map),
          child: zones.isEmpty
              ? const _Hint(
                  icon: Icons.water_drop_outlined,
                  text:
                      'Draw irrigation zones on the map to see how much water each one needs today.')
              : Column(children: [
                  for (final z in zones)
                    _NeedRow(name: z.name, d: demand[z.id]!),
                ]),
        );
      },
    );
  }
}

class _NeedRow extends StatelessWidget {
  final String name;
  final ZoneDemand d;
  const _NeedRow({required this.name, required this.d});

  @override
  Widget build(BuildContext context) {
    final r = d.deficitRatio;
    final c = r > .5
        ? AppColors.critical
        : (r > .2 ? AppColors.attention : AppColors.healthy);
    final pct = d.needLiters <= 0
        ? 1.0
        : (d.gotLiters / d.needLiters).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('$name · ${d.trees} trees',
                style: const TextStyle(
                    fontWeight: FontWeight.w700, color: AppColors.textDark)),
          ),
          Text(
            d.deficitLiters < 1
                ? 'Need met'
                : 'Short ${d.deficitLiters.round()} L',
            style: TextStyle(color: c, fontWeight: FontWeight.w700),
          ),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 8,
            color: c,
            backgroundColor: AppColors.bg,
          ),
        ),
        const SizedBox(height: 4),
        Text('${d.gotLiters.round()} of ${d.needLiters.round()} L today',
            style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
      ]),
    );
  }
}

class ScheduleTodayCard extends StatelessWidget {
  const ScheduleTodayCard({super.key});

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final ops = WaterOps.instance;
    final hub = IrrigationHub.instance;
    return ListenableBuilder(
      listenable: AppData.instance,
      builder: (context, _) {
        final now = DateTime.now();
        final rows = <({DateTime at, IrrigationSchedule s})>[];
        for (final s in ops.schedules.where((s) => s.enabled)) {
          if (!s.days.contains(now.weekday)) continue;
          for (final t in s.times) {
            final p = IrrigationSchedule.parseTime(t);
            if (p == null) continue;
            rows.add((
              at: DateTime(now.year, now.month, now.day, p.h, p.m),
              s: s
            ));
          }
        }
        rows.sort((a, b) => a.at.compareTo(b.at));
        final open = ops.valves.where((v) =>
            ops.activeFor(v)?.status == IrrigationStatus.running).length;

        String statusOf(({DateTime at, IrrigationSchedule s}) r) {
          if (r.at.isAfter(now)) {
            final d = r.at.difference(now);
            return d.inMinutes < 60
                ? 'in ${d.inMinutes} min'
                : 'in ${d.inHours} h ${d.inMinutes % 60} min';
          }
          final id =
              'sch_${r.s.id}_${r.at.year}${_2(r.at.month)}${_2(r.at.day)}${_2(r.at.hour)}${_2(r.at.minute)}';
          for (final e in hub.events) {
            if (e.id == id) return e.status.label;
          }
          final skip = ops.lastSkip[r.s.id];
          return skip == null ? 'Not run' : 'Skipped: $skip';
        }

        return _Card(
          title: "Today's irrigation",
          subtitle:
              '${ops.valves.length} valves · $open open now · ${ops.schedules.where((s) => s.enabled).length} active schedules',
          action: 'Open map',
          onAction: () => AppNav.instance.goTo(AppTab.map),
          child: rows.isEmpty
              ? const _Hint(
                  icon: Icons.schedule_rounded,
                  text:
                      'No irrigation scheduled today. Add schedules from Map → Layers → Schedules.')
              : Column(children: [
                  for (final r in rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(children: [
                        SizedBox(
                          width: 52,
                          child: Text(_clock(r.at),
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: r.at.isAfter(now)
                                      ? AppColors.textDark
                                      : AppColors.textGrey)),
                        ),
                        Expanded(
                          child: Text(
                              '${r.s.zoneName} · ${r.s.durationMinutes} min${r.s.smartEt ? ' · smart' : ''}',
                              style: const TextStyle(color: AppColors.textDark)),
                        ),
                        Text(statusOf(r),
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.textGrey)),
                      ]),
                    ),
                ]),
        );
      },
    );
  }

  static String _2(int v) => v.toString().padLeft(2, '0');
}

class _Card extends StatelessWidget {
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback onAction;
  final Widget child;
  const _Card({
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onAction,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.textDark,
                      fontSize: 16)),
            ),
            TextButton(onPressed: onAction, child: Text(action)),
          ]),
          Text(subtitle,
              style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
          const SizedBox(height: 12),
          child,
        ]),
      );
}

class _Hint extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Hint({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(icon, color: AppColors.offline, size: 26),
          const SizedBox(width: 12),
          Expanded(
              child: Text(text,
                  style: const TextStyle(color: AppColors.textGrey))),
        ]),
      );
}
