import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_colors.dart';
import '../data/default_compounds.dart' show kDefaultCompoundId;
import '../data/irrigation_hub.dart';
import '../data/mock_data.dart';
import '../models/compound_model.dart';
import '../models/irrigation_event_model.dart';
import '../models/sensor_node_model.dart';

String _fmtArea(double m2) => m2 >= 10000
    ? '${(m2 / 10000).toStringAsFixed(2)} ha'
    : '${m2.toStringAsFixed(0)} m²';

String _two(int n) => n.toString().padLeft(2, '0');

String _fmtClock(DateTime t) =>
    '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

String _fmtTime(DateTime t) {
  final now = DateTime.now();
  final sameDay = t.year == now.year && t.month == now.month && t.day == now.day;
  final hm = '${_two(t.hour)}:${_two(t.minute)}';
  return sameDay ? 'Today $hm' : '${t.day}/${t.month} $hm';
}

void _toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

Widget _title(String text) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 10),
  child: Text(text,
      style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AppColors.textDark)),
);

Widget _box({required Widget child, Color? color}) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: color ?? AppColors.card,
    borderRadius: BorderRadius.circular(16),
  ),
  child: child,
);

Widget _tag(String text, Color color) => Container(
  margin: const EdgeInsets.only(left: 6),
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
  decoration: BoxDecoration(
    color: color.withOpacity(.14),
    borderRadius: BorderRadius.circular(8),
  ),
  child: Text(text,
      style: TextStyle(
          fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
);

// ════════════════════════════════════════════════════════════
// استهلاك المية النهارده (حقيقي من سجل الري)
// ════════════════════════════════════════════════════════════
class WaterUsageCard extends StatelessWidget {
  const WaterUsageCard({super.key});

  Future<void> _editSettings(BuildContext context) async {
    final hub = IrrigationHub.instance;
    final flow =
    TextEditingController(text: hub.flowLitersPerMinute.toStringAsFixed(0));
    final target =
    TextEditingController(text: hub.dailyTargetLiters.toStringAsFixed(0));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Water settings'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: flow,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Valve flow (liters per minute)',
                  helperText: 'Measure it once with a bucket and a timer.'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: target,
              keyboardType: TextInputType.number,
              decoration:
              const InputDecoration(labelText: 'Daily target (liters)'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    final f = double.tryParse(flow.text.trim());
    final t = double.tryParse(target.text.trim());
    flow.dispose();
    target.dispose();
    if (ok == true && f != null && f > 0 && t != null && t > 0) {
      hub.saveWaterSettings(flow: f, target: t);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: IrrigationHub.instance,
      builder: (context, _) {
        final hub = IrrigationHub.instance;
        return _box(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('${hub.litersToday.round()} L',
                      style: const TextStyle(
                          fontSize: 24, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 8),
                  Text('of ${hub.dailyTargetLiters.round()} L target',
                      style: const TextStyle(
                          fontSize: 13, color: AppColors.textGrey)),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Water settings',
                    icon: const Icon(Icons.tune_rounded,
                        color: AppColors.primary),
                    onPressed: () => _editSettings(context),
                  ),
                ],
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: hub.percentToday / 100,
                  minHeight: 10,
                  backgroundColor: AppColors.divider,
                  valueColor: const AlwaysStoppedAnimation(AppColors.primary),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'From the irrigation log: duration × valve flow '
                    '(${hub.flowLitersPerMinute.round()} L/min), unless the controller '
                    'reports liters.${hub.todayIncludesSimulated ? ' Includes simulated cycles.' : ''}',
                style:
                const TextStyle(fontSize: 11.5, color: AppColors.textGrey),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ════════════════════════════════════════════════════════════
// توصية الري لمنطقة (بتتستخدم في الخريطة وفي شاشة الري)
// ════════════════════════════════════════════════════════════
class ZoneAdviceView extends StatefulWidget {
  final CompoundModel zone;
  const ZoneAdviceView({super.key, required this.zone});

  @override
  State<ZoneAdviceView> createState() => _ZoneAdviceViewState();
}

class _ZoneAdviceViewState extends State<ZoneAdviceView> {
  final IrrigationHub _hub = IrrigationHub.instance;
  ZoneAdvice? _advice;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _hub.addListener(_recompute);
    _recompute();
  }

  @override
  void didUpdateWidget(ZoneAdviceView old) {
    super.didUpdateWidget(old);
    if (old.zone.id != widget.zone.id) _recompute();
  }

  @override
  void dispose() {
    _hub.removeListener(_recompute);
    super.dispose();
  }

  Future<void> _recompute() async {
    final gen = ++_gen;
    final a = await _hub.adviceFor(widget.zone);
    if (!mounted || gen != _gen) return;
    setState(() => _advice = a);
  }

  Future<void> _send(int minutes, String source) async {
    await _hub.requestIrrigation(widget.zone, minutes, source: source);
    if (!mounted) return;
    _toast(
        context,
        _hub.simulatorOn && _hub.simulateValve
            ? 'Command sent (simulated valve).'
            : 'Command sent. Waiting for the valve controller (ESP32).');
  }

  Future<void> _manual() async {
    double minutes = (_advice?.minutes ?? 15).toDouble();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Irrigate ${widget.zone.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${minutes.round()} minutes',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              Slider(
                value: minutes,
                min: 5,
                max: 60,
                divisions: 11,
                onChanged: (v) => setLocal(() => minutes = v),
              ),
              Text(
                  '≈ ${(minutes * _hub.flowLitersPerMinute).round()} L '
                      '(at ${_hub.flowLitersPerMinute.round()} L/min)',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textGrey)),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Start')),
          ],
        ),
      ),
    );
    if (ok == true) await _send(minutes.round(), 'manual');
  }

  Color _color(AdviceKind k) {
    switch (k) {
      case AdviceKind.irrigate:
        return AppColors.attention;
      case AdviceKind.skipRain:
        return AppColors.moisture;
      case AdviceKind.ok:
        return AppColors.healthy;
      case AdviceKind.noData:
        return AppColors.offline;
    }
  }

  IconData _icon(AdviceKind k) {
    switch (k) {
      case AdviceKind.irrigate:
        return Icons.water_drop_rounded;
      case AdviceKind.skipRain:
        return Icons.umbrella_rounded;
      case AdviceKind.ok:
        return Icons.check_circle_rounded;
      case AdviceKind.noData:
        return Icons.sensors_off_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _advice;
    if (a == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Text('Checking moisture and weather…',
            style: TextStyle(fontSize: 12.5, color: AppColors.textGrey)),
      );
    }
    final s = a.status;
    final active = _hub.activeEventFor(widget.zone.id);
    final w = a.weather;
    final color = _color(a.kind);

    String moistureLine;
    if (s.moisture == null) {
      moistureLine = 'Soil moisture: no data';
    } else if (s.measured) {
      moistureLine =
      'Soil moisture ${s.moisture!.round()}% · Measured (${s.sensors} sensor${s.sensors == 1 ? '' : 's'} inside)';
    } else {
      moistureLine =
      'Soil moisture ${s.moisture!.round()}% · Estimated from ${s.sensors} sensor${s.sensors == 1 ? '' : 's'}, nearest ${s.nearestMeters?.round() ?? '?'} m';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(moistureLine,
            style: const TextStyle(fontSize: 12.5, color: AppColors.textGrey)),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withOpacity(.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_icon(a.kind), color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(a.reason,
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.textDark)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          w == null
              ? 'Weather unavailable'
              : 'Today: ${w.precipitationMm.toStringAsFixed(1)} mm rain · '
              '${w.precipitationProbability}% chance'
              '${w.maxTempC != null ? ' · max ${w.maxTempC!.round()}°C' : ''}',
          style: const TextStyle(fontSize: 11.5, color: AppColors.textGrey),
        ),
        const SizedBox(height: 10),
        if (active != null)
          Row(
            children: [
              Icon(
                  active.status == IrrigationStatus.running
                      ? Icons.autorenew_rounded
                      : Icons.hourglass_top_rounded,
                  size: 18,
                  color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    '${active.status.label} · ${active.durationMinutes} min',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              TextButton(
                  onPressed: () => _hub.cancelEvent(active.id),
                  child: const Text('Cancel')),
            ],
          )
        else
          Row(
            children: [
              if (a.kind == AdviceKind.irrigate && a.minutes != null) ...[
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _send(a.minutes!, 'recommendation'),
                    icon: const Icon(Icons.water_drop_rounded, size: 18),
                    label: Text('Irrigate ${a.minutes} min'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: OutlinedButton(
                  onPressed: _manual,
                  child: const Text('Irrigate…'),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

// ════════════════════════════════════════════════════════════
// لوحة الري بالمناطق (تتحط في شاشة الري)
// ════════════════════════════════════════════════════════════
class ZoneIrrigationPanel extends StatelessWidget {
  const ZoneIrrigationPanel({super.key});

  CompoundModel? _baseCompound() {
    final list = AppData.instance.compounds;
    if (list.isEmpty) return null;
    for (final c in list) {
      if (c.id == kDefaultCompoundId) return c;
    }
    return list.first;
  }

  Future<void> _split(BuildContext context) async {
    final base = _baseCompound();
    if (base == null) return;
    final hub = IrrigationHub.instance;
    final created = hub.splitIntoZones(base, 2, 2);
    if (created.isEmpty) {
      _toast(context, 'Could not split this area.');
      return;
    }
    await hub.addZones(created);
    if (context.mounted) {
      _toast(context, 'Created ${created.length} zones inside ${base.name}.');
    }
  }

  Future<void> _demoSensors(BuildContext context) async {
    final base = _baseCompound();
    if (base == null) return;
    if (IrrigationHub.instance.simulatedNodeCount > 0) {
      _toast(context, 'Simulated sensors already exist.');
      return;
    }
    final n = await IrrigationHub.instance.createDemoSensors(base);
    if (context.mounted) {
      _toast(context,
          n == 0 ? 'Could not create sensors.' : 'Added $n simulated sensors in ${base.name}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: IrrigationHub.instance,
      builder: (context, _) {
        final hub = IrrigationHub.instance;
        final base = _baseCompound();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!hub.isBound)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _box(
                  color: AppColors.criticalBg,
                  child: const Text(
                      'Not connected to your data. Log out and sign in again.',
                      style: TextStyle(
                          fontSize: 12.5, color: AppColors.critical)),
                ),
              ),
            if (hub.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _box(
                  color: AppColors.criticalBg,
                  child: Text(hub.error!,
                      style: const TextStyle(
                          fontSize: 12.5, color: AppColors.critical)),
                ),
              ),

            // ── المناطق ──
            _title('Irrigation zones'),
            if (hub.zones.isEmpty)
              _box(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                        'No zones yet. A zone is an area that one valve waters. '
                            'Draw zones on the Map (Zones menu), or split a compound automatically.',
                        style: TextStyle(
                            fontSize: 13, color: AppColors.textGrey)),
                    const SizedBox(height: 10),
                    if (base != null)
                      OutlinedButton.icon(
                        onPressed: () => _split(context),
                        icon: const Icon(Icons.grid_view_rounded, size: 18),
                        label: Text('Split ${base.name} into 4 zones'),
                      ),
                  ],
                ),
              )
            else
              for (final z in hub.zones)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _box(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.grid_view_rounded,
                                color: AppColors.primary, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(z.name,
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700)),
                            ),
                            Text(_fmtArea(z.areaSquareMeters),
                                style: const TextStyle(
                                    fontSize: 12, color: AppColors.textGrey)),
                            IconButton(
                              tooltip: 'Delete zone',
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 20, color: AppColors.critical),
                              onPressed: () => hub.deleteZone(z.id),
                            ),
                          ],
                        ),
                        ZoneAdviceView(key: ValueKey(z.id), zone: z),
                      ],
                    ),
                  ),
                ),

            // ── السينسورات ──
            _title('Sensors'),
            if (hub.nodes.isEmpty)
              _box(
                child: const Text(
                    'No sensors yet. Add one on the Map (the sensor button), '
                        'or add simulated demo sensors below.',
                    style: TextStyle(fontSize: 13, color: AppColors.textGrey)),
              )
            else
              _box(
                child: Column(
                  children: [
                    for (final n in hub.nodes) _SensorRow(node: n),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (base != null && hub.simulatedNodeCount == 0)
                  OutlinedButton.icon(
                    onPressed: () => _demoSensors(context),
                    icon: const Icon(Icons.science_outlined, size: 18),
                    label: Text('Add 6 simulated sensors in ${base.name}'),
                  ),
                if (hub.simulatedNodeCount > 0)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final n = await hub.generateDemoHistory();
                      if (context.mounted) {
                        _toast(
                            context,
                            n == 0
                                ? 'Could not create history.'
                                : 'Added $n simulated readings (last 12 hours).');
                      }
                    },
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: const Text('Generate demo history'),
                  ),
                if (hub.simulatedNodeCount > 0)
                  OutlinedButton.icon(
                    onPressed: () => hub.deleteSimulatedNodes(),
                    icon: const Icon(Icons.delete_sweep_outlined,
                        size: 18, color: AppColors.critical),
                    label: const Text('Remove simulated sensors',
                        style: TextStyle(color: AppColors.critical)),
                  ),
              ],
            ),

            // ── المحاكي ──
            _title('Simulator'),
            _box(
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Simulate sensor readings'),
                    subtitle: Text(
                        hub.simulatorOn
                            ? (hub.lastSimAt == null
                            ? 'Starting…'
                            : 'Running · last update ${_fmtClock(hub.lastSimAt!)} · '
                            '${hub.simulatedNodeCount} simulated sensors · '
                            '${hub.lastSimWrites} writes')
                            : (hub.simulatedNodeCount == 0
                            ? 'No simulated sensors yet. Turning this on adds 6 inside the compound first.'
                            : 'Off. Updates ${hub.simulatedNodeCount} simulated sensors every 20 s '
                            '(each update is a Firestore write). Keep it on only while demoing.')),
                    value: hub.simulatorOn,
                    onChanged: (v) async {
                      if (v && hub.simulatedNodeCount == 0) {
                        await _demoSensors(context);
                      }
                      hub.setSimulator(v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Simulate the valve'),
                    subtitle: const Text(
                        'Pending commands run automatically (1 min = 3 s). '
                            'Turn off when a real controller handles commands.'),
                    value: hub.simulateValve,
                    onChanged: hub.setSimulateValve,
                  ),
                ],
              ),
            ),

            // ── السجل ──
            _title('Irrigation log'),
            if (hub.events.isEmpty)
              _box(
                child: const Text('No irrigation yet.',
                    style: TextStyle(fontSize: 13, color: AppColors.textGrey)),
              )
            else
              _box(
                child: Column(
                  children: [
                    for (final e in hub.events.take(15))
                      _EventRow(event: e, flow: hub.flowLitersPerMinute),
                  ],
                ),
              ),
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}

class _SensorRow extends StatelessWidget {
  final SensorNode node;
  const _SensorRow({required this.node});

  @override
  Widget build(BuildContext context) {
    final m = node.soilMoisture;
    final color = (m == null || !node.isFresh)
        ? AppColors.offline
        : moistureColor(m);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: color.withOpacity(.18),
        child: Icon(Icons.sensors_rounded, color: color, size: 20),
      ),
      title: Row(
        children: [
          Flexible(
              child: Text(node.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          if (node.simulated) _tag('SIMULATED', AppColors.moisture),
          if (node.hasReading && !node.isFresh)
            _tag('STALE', AppColors.attention),
        ],
      ),
      subtitle: Text(
        node.hasReading
            ? '${m!.round()}% moisture'
            '${node.temperature != null ? ' · ${node.temperature!.round()}°C' : ''}'
            ' · ${node.ageLabel}\nID: ${node.id}'
            : 'No readings yet\nID: ${node.id}',
        style: const TextStyle(fontSize: 11.5),
      ),
      isThreeLine: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Copy ID',
            icon: const Icon(Icons.copy_rounded, size: 18),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: node.id));
              _toast(context, 'Sensor ID copied.');
            },
          ),
          IconButton(
            tooltip: 'Delete sensor',
            icon: const Icon(Icons.delete_outline_rounded,
                size: 18, color: AppColors.critical),
            onPressed: () => IrrigationHub.instance.deleteNode(node.id),
          ),
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  final IrrigationEvent event;
  final double flow;
  const _EventRow({required this.event, required this.flow});

  Color get _color {
    switch (event.status) {
      case IrrigationStatus.done:
        return AppColors.healthy;
      case IrrigationStatus.running:
        return AppColors.primary;
      case IrrigationStatus.pending:
        return AppColors.attention;
      case IrrigationStatus.cancelled:
        return AppColors.offline;
      case IrrigationStatus.failed:
        return AppColors.critical;
    }
  }

  @override
  Widget build(BuildContext context) {
    final liters = event.liters(flow).round();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(Icons.water_drop_rounded, color: _color),
      title: Row(
        children: [
          Flexible(
              child: Text('${event.zoneName} · ${event.durationMinutes} min',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          if (event.source == 'auto') _tag('AUTO', AppColors.primary),
          if (event.simulated) _tag('SIMULATED', AppColors.moisture),
        ],
      ),
      subtitle: Text(
        '${_fmtTime(event.requestedAt)} · ${event.status.label}'
            '${event.countsForWater ? ' · ${event.litersAreMeasured ? '' : '≈ '}$liters L' : ''}',
        style: const TextStyle(fontSize: 11.5),
      ),
      trailing: event.isActive
          ? TextButton(
          onPressed: () => IrrigationHub.instance.cancelEvent(event.id),
          child: const Text('Cancel'))
          : null,
    );
  }
}