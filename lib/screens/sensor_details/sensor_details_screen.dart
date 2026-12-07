import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/app_nav.dart';
import '../../core/time_format.dart';
import '../../data/irrigation_hub.dart';
import '../../data/mock_data.dart';
import '../../models/sensor_model.dart';
import '../../models/sensor_node_model.dart';
import '../../widgets/sensor_card.dart';
import '../tree_details/tree_details_screen.dart';

/// تفاصيل حساس. له 3 أوضاع:
///  • [SensorDetailsScreen.garden]: متوسط نوع قياس على كل السينسورات + قراءة كل سينسور.
///  • [SensorDetailsScreen.node]: سينسور واحد مركّب (رطوبة/حرارة/رطوبة هوا) + تاريخه.
///  • [SensorDetailsScreen.sensor]: حساس تابع لشجرة (من Tree Details).
class SensorDetailsScreen extends StatelessWidget {
  final String? sensorId;
  final SensorType? gardenType;
  final String? nodeId;
  final SensorType? nodeType;

  const SensorDetailsScreen.sensor({super.key, required String this.sensorId})
      : gardenType = null,
        nodeId = null,
        nodeType = null;

  const SensorDetailsScreen.garden({super.key, required SensorType type})
      : sensorId = null,
        gardenType = type,
        nodeId = null,
        nodeType = null;

  const SensorDetailsScreen.node(
      {super.key, required String this.nodeId, required SensorType type})
      : sensorId = null,
        gardenType = null,
        nodeType = type;

  @override
  Widget build(BuildContext context) {
    if (gardenType != null) return _GardenView(type: gardenType!);
    if (nodeId != null) return _NodeView(nodeId: nodeId!, type: nodeType!);
    return _TreeSensorView(sensorId: sensorId!);
  }
}

// ═══════════════════════ متوسط الحديقة ═══════════════════════
class _GardenView extends StatelessWidget {
  final SensorType type;
  const _GardenView({required this.type});

  @override
  Widget build(BuildContext context) {
    final hub = IrrigationHub.instance;
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final s = hub.metricSummary(type);
        final avg = s.average;
        final status = s.status;
        final subtitle = avg == null
            ? 'No sensor is reporting right now'
            : 'Average of ${s.nodes.length} sensor${s.nodes.length == 1 ? '' : 's'}'
            '${s.anySimulated ? ' · simulated' : ''}'
            ' · updated ${timeAgo(s.updatedAt)}';
        return _SensorScaffold(
          title: type.label,
          type: type,
          valueText: avg == null ? '—' : '${avg.round()}${type.unit}',
          subtitle: subtitle,
          status: status,
          history: hub.hourlyHistory(type),
          children: [
            const _SectionTitle('Readings by sensor'),
            const SizedBox(height: 12),
            if (hub.nodes.isEmpty)
              const _InfoCard('No sensors yet. Add sensors from the irrigation controls.')
            else
              for (final n in hub.nodes) _NodeTile(node: n, type: type),
          ],
        );
      },
    );
  }
}

// ═══════════════════════ سينسور واحد ═══════════════════════
class _NodeView extends StatelessWidget {
  final String nodeId;
  final SensorType type;
  const _NodeView({required this.nodeId, required this.type});

  @override
  Widget build(BuildContext context) {
    final hub = IrrigationHub.instance;
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        SensorNode? node;
        for (final n in hub.nodes) {
          if (n.id == nodeId) node = n;
        }
        if (node == null) {
          return Scaffold(
            backgroundColor: AppColors.bg,
            appBar: AppBar(title: const Text('Sensor')),
            body: const Center(child: Text('This sensor no longer exists.')),
          );
        }
        final v = IrrigationHub.valueOf(node, type);
        final status = v == null ? null : IrrigationHub.statusFor(type, v);
        final n = node;
        return _SensorScaffold(
          title: '${n.name} • ${type.label}',
          type: type,
          valueText: v == null ? '—' : '${v.round()}${type.unit}',
          subtitle:
          'Updated ${n.ageLabel}${n.simulated ? ' · simulated' : ''}${n.hasReading && !n.isFresh ? ' · stale' : ''}',
          status: status,
          history: hub.hourlyHistory(type, nodeId: n.id),
          children: [
            const _SectionTitle('All readings from this sensor'),
            const SizedBox(height: 12),
            Row(children: [
              for (final t in IrrigationHub.measuredTypes)
                Expanded(
                  child: _MetricChip(
                    node: n,
                    type: t,
                    selected: t == type,
                    onTap: () => Navigator.of(context).pushReplacement(
                      MaterialPageRoute(
                          builder: (_) =>
                              SensorDetailsScreen.node(nodeId: n.id, type: t)),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 14),
            _InfoCard('Sensor ID: ${n.id}\nLocation: '
                '${n.lat.toStringAsFixed(5)}, ${n.lon.toStringAsFixed(5)}'),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).popUntil((r) => r.isFirst);
                AppNav.instance.goTo(AppTab.map);
              },
              icon: const Icon(Icons.map_outlined),
              label: const Text('Open the map'),
            ),
          ],
        );
      },
    );
  }
}

// ═══════════════════════ حساس تابع لشجرة (النسخة القديمة) ═══════════════════════
class _TreeSensorView extends StatelessWidget {
  final String sensorId;
  const _TreeSensorView({required this.sensorId});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final sensor = data.sensorById(sensorId);
    final tree = data.treeById(sensor.treeId);
    return _SensorScaffold(
      title: '${tree.name} • ${sensor.label}',
      type: sensor.type,
      valueText: '${sensor.value.round()}${sensor.type.unit}',
      subtitle: 'Updated ${timeAgo(sensor.updatedAt)}',
      status: sensor.status,
      history: sensor.history,
      historyTitle: 'Last 7 Readings',
      children: [
        const SizedBox(height: 22),
        GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
                builder: (_) => TreeDetailsScreen(treeId: sensor.treeId)),
          ),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(children: [
              const Icon(Icons.park_rounded, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Open ${tree.name}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textDark)),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: AppColors.textGrey),
            ]),
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════ أجزاء مشتركة ═══════════════════════
class _SensorScaffold extends StatelessWidget {
  final String title;
  final SensorType type;
  final String valueText;
  final String subtitle;
  final SensorStatus? status;
  final List<double> history;
  final String historyTitle;
  final List<Widget> children;

  const _SensorScaffold({
    required this.title,
    required this.type,
    required this.valueText,
    required this.subtitle,
    required this.status,
    required this.history,
    required this.children,
    this.historyTitle = 'Last 12 hours (hourly average)',
  });

  @override
  Widget build(BuildContext context) {
    final color = sensorColorFor(type);
    final st = status;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(sensorIconFor(type), color: Colors.white, size: 30),
              ),
              const SizedBox(height: 14),
              Text(valueText,
                  style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark)),
              const SizedBox(height: 4),
              Text(subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 12.5, color: AppColors.textGrey)),
              if (st != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: sensorStatusBg(st),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                      st == SensorStatus.normal ? 'Normal range' : st.label,
                      style: TextStyle(
                          color: sensorStatusColor(st),
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5)),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 22),
          _SectionTitle(historyTitle),
          const SizedBox(height: 12),
          Container(
            height: 140,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
            ),
            child: history.length < 2
                ? const Center(
              child: Text(
                  'Collecting data… the chart fills up as the sensors report.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12.5, color: AppColors.textGrey)),
            )
                : CustomPaint(
              size: Size.infinite,
              painter: _BarsPainter(history, color),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: AppColors.textDark));
}

class _InfoCard extends StatelessWidget {
  final String text;
  const _InfoCard(this.text);

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(text,
        style: const TextStyle(fontSize: 13, color: AppColors.textGrey)),
  );
}

class _NodeTile extends StatelessWidget {
  final SensorNode node;
  final SensorType type;
  const _NodeTile({required this.node, required this.type});

  @override
  Widget build(BuildContext context) {
    final color = sensorColorFor(type);
    final v = IrrigationHub.valueOf(node, type);
    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
            builder: (_) =>
                SensorDetailsScreen.node(nodeId: node.id, type: type)),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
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
                if (node.simulated) _tag('SIMULATED', AppColors.moisture),
                if (node.hasReading && !node.isFresh)
                  _tag('STALE', AppColors.attention),
              ]),
              Text(node.ageLabel,
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.textGrey)),
            ]),
          ),
          Text(v == null ? '—' : '${v.round()}${type.unit}',
              style: TextStyle(fontWeight: FontWeight.w700, color: color)),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textGrey),
        ]),
      ),
    );
  }

  Widget _tag(String text, Color color) => Container(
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

class _MetricChip extends StatelessWidget {
  final SensorNode node;
  final SensorType type;
  final bool selected;
  final VoidCallback onTap;
  const _MetricChip(
      {required this.node,
        required this.type,
        required this.selected,
        required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = sensorColorFor(type);
    final v = IrrigationHub.valueOf(node, type);
    return GestureDetector(
      onTap: selected ? null : onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(.14) : AppColors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: selected ? color : Colors.transparent, width: 1.5),
        ),
        child: Column(children: [
          Icon(sensorIconFor(type), color: color, size: 20),
          const SizedBox(height: 4),
          Text(v == null ? '—' : '${v.round()}${type.unit}',
              style: const TextStyle(
                  fontWeight: FontWeight.w700, color: AppColors.textDark)),
          Text(type.label,
              style:
              const TextStyle(fontSize: 10.5, color: AppColors.textGrey)),
        ]),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  _BarsPainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxV = values.reduce((a, b) => a > b ? a : b).clamp(1, 1000);
    final barW = size.width / (values.length * 1.6);
    final gap = (size.width - barW * values.length) /
        (values.length > 1 ? values.length - 1 : 1);

    for (int i = 0; i < values.length; i++) {
      final h = (values[i] / maxV) * size.height;
      final x = i * (barW + gap);
      final rect = Rect.fromLTWH(x, size.height - h, barW, h);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = color.withOpacity(0.35 + 0.65 * (i / values.length)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter old) =>
      old.values != values || old.color != color;
}