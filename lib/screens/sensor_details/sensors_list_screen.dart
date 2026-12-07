import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/time_format.dart';
import '../../data/irrigation_hub.dart';
import '../../models/sensor_model.dart';
import '../../models/sensor_node_model.dart';
import '../../widgets/sensor_card.dart';
import '../irrigation/irrigation_screen.dart';
import 'sensor_details_screen.dart';

/// "All Sensors": متوسط كل نوع قياس + قايمة كل سينسور مركّب.
/// الأرقام جاية من السينسورات الفعلية (IrrigationHub)، ومكتوب جنبها لو محاكاة.
class SensorsListScreen extends StatelessWidget {
  /// true = بيتعرض جوه الشل (من غير AppBar).
  final bool embedded;
  const SensorsListScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final hub = IrrigationHub.instance;
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final summaries = hub.metricSummaries;
        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: embedded ? null : AppBar(title: const Text('All Sensors')),
          body: hub.nodes.isEmpty
              ? _Empty(onAdd: () => _openIrrigation(context))
              : ListView(
            padding: EdgeInsets.fromLTRB(
                embedded ? 34 : 20, embedded ? 28 : 8, embedded ? 34 : 20, 28),
            children: [
              if (embedded)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('Sensors',
                      style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textDark)),
                ),
              const _Heading('Garden averages'),
              for (final s in summaries) _SummaryRow(summary: s),
              const SizedBox(height: 22),
              _Heading('Sensors (${hub.nodes.length})'),
              for (final n in hub.nodes) _NodeRow(node: n),
            ],
          ),
        );
      },
    );
  }

  void _openIrrigation(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const IrrigationScreen()));
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 6),
    child: Text(text,
        style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.textDark)),
  );
}

class _Empty extends StatelessWidget {
  final VoidCallback onAdd;
  const _Empty({required this.onAdd});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sensors_off_rounded,
              size: 54, color: AppColors.offline),
          const SizedBox(height: 14),
          const Text('No sensors yet',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark)),
          const SizedBox(height: 6),
          const Text(
              'Add a sensor on the Map, or add simulated sensors from the irrigation controls.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textGrey)),
          const SizedBox(height: 16),
          ElevatedButton(
              onPressed: onAdd, child: const Text('Open irrigation controls')),
        ],
      ),
    ),
  );
}

class _SummaryRow extends StatelessWidget {
  final NodeMetricSummary summary;
  const _SummaryRow({required this.summary});

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final color = sensorColorFor(s.type);
    final avg = s.average;
    final status = s.status;
    final subtitle = avg == null
        ? 'No sensor is reporting'
        : '${s.nodes.length} of ${s.totalNodes} sensors'
        '${s.anySimulated ? ' · simulated' : ''}'
        ' · ${status == null ? '' : status.label}';
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
            builder: (_) => SensorDetailsScreen.garden(type: s.type)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          Icon(sensorIconFor(s.type), color: color),
          const SizedBox(width: 14),
          Expanded(
            child:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.label,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, color: AppColors.textDark)),
              Text(subtitle,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textGrey)),
            ]),
          ),
          Text(avg == null ? '—' : '${avg.round()}${s.unit}',
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w700, color: color)),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textGrey),
        ]),
      ),
    );
  }
}

class _NodeRow extends StatelessWidget {
  final SensorNode node;
  const _NodeRow({required this.node});

  @override
  Widget build(BuildContext context) {
    final m = node.soilMoisture;
    final fresh = node.isFresh;
    final color = (m != null && fresh) ? moistureColor(m) : AppColors.offline;
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
            builder: (_) => SensorDetailsScreen.node(
                nodeId: node.id, type: SensorType.soilMoisture)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
                color: color.withOpacity(.16), shape: BoxShape.circle),
            child: Icon(Icons.sensors_rounded, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(node.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textDark)),
                ),
                if (node.simulated) _badge('SIMULATED', AppColors.moisture),
                if (node.hasReading && !fresh)
                  _badge('STALE', AppColors.attention),
              ]),
              Text(
                  node.hasReading
                      ? '${node.temperature != null ? '${node.temperature!.round()}°C · ' : ''}'
                      '${node.humidity != null ? '${node.humidity!.round()}% humidity · ' : ''}'
                      '${timeAgo(node.updatedAt)}'
                      : 'No readings yet',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textGrey)),
            ]),
          ),
          Text(m == null ? '—' : '${m.round()}%',
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w700, color: color)),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textGrey),
        ]),
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
    margin: const EdgeInsets.only(left: 6),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
        color: color.withOpacity(.14),
        borderRadius: BorderRadius.circular(7)),
    child: Text(text,
        style: TextStyle(
            fontSize: 10, fontWeight: FontWeight.w700, color: color)),
  );
}