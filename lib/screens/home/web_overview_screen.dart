import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/app_nav.dart';
import '../../data/irrigation_hub.dart';
import '../../data/mock_data.dart';
import '../../models/alert_model.dart';
import '../../models/compound_model.dart';
import '../../models/irrigation_event_model.dart';
import '../../models/irrigation_model.dart';
import '../../models/sensor_node_model.dart';
import '../../models/tree_model.dart';
import '../../widgets/water_dashboard.dart';
import '../irrigation/irrigation_screen.dart';

/// لوحة التحكم (Overview). بتجاوب على 3 أسئلة بالترتيب:
///   1) الحديقة كويسة؟            ← الشريط الملوّن فوق
///   2) أعمل إيه دلوقتي؟          ← "What to do now"
///   3) التفاصيل والسجل           ← باقي اللوحات
/// وكل رقم مكتوب جنبه مصدره (Measured / Estimated / Simulated).
class WebOverviewScreen extends StatelessWidget {
  const WebOverviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final hub = IrrigationHub.instance;
    return ListenableBuilder(
      listenable: data, // AppData بيعيد إرسال تغييرات الـ hub
      builder: (context, _) {
        final s = _Summary.of(data, hub);
        return ColoredBox(
          color: AppColors.bg,
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(34, 28, 34, 42),
              children: [
                _Header(data: data, summary: s),
                const SizedBox(height: 22),
                _StatusBanner(summary: s),
                const SizedBox(height: 22),
                _Stats(data: data, hub: hub, summary: s),
                const SizedBox(height: 26),
                _twoColumns(
                  wideFrom: 940,
                  left: _ActionsPanel(hub: hub),
                  right: _SmartIrrigationPanel(data: data, hub: hub),
                ),
                const SizedBox(height: 22),
                _twoColumns(
                  wideFrom: 1050,
                  left: const WaterNeedCard(),
                  right: const ScheduleTodayCard(),
                ),
                const SizedBox(height: 22),
                _twoColumns(
                  wideFrom: 1050,
                  left: _SensorsPanel(hub: hub),
                  right: _AlertsPanel(data: data),
                ),
                const SizedBox(height: 22),
                _twoColumns(
                  wideFrom: 1050,
                  left: _RecentIrrigationPanel(hub: hub),
                  right: _TreesHealthPanel(data: data),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _twoColumns(
      {required double wideFrom, required Widget left, required Widget right}) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= wideFrom) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 7, child: left),
            const SizedBox(width: 22),
            Expanded(flex: 4, child: right),
          ],
        );
      }
      return Column(children: [left, const SizedBox(height: 22), right]);
    });
  }
}

// ───────────────────────── helpers ─────────────────────────

String _two(int n) => n.toString().padLeft(2, '0');
String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

String _when(DateTime t) {
  final now = DateTime.now();
  final today = t.year == now.year && t.month == now.month && t.day == now.day;
  return today ? 'Today ${_clock(t)}' : '${t.day}/${t.month} ${_clock(t)}';
}

void _openIrrigation(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const IrrigationScreen()));
}

enum _Health { noData, good, needsWater, critical }

/// أرقام اللوحة كلها بتتحسب مرة واحدة من هنا.
class _Summary {
  final double? avgMoisture;
  final int freshSensors;
  final int zonesTotal;
  final int zonesThirsty;
  final int zonesVeryDry;
  final int criticalAlerts;
  final int attentionAlerts;
  final DateTime? lastUpdate;

  const _Summary({
    required this.avgMoisture,
    required this.freshSensors,
    required this.zonesTotal,
    required this.zonesThirsty,
    required this.zonesVeryDry,
    required this.criticalAlerts,
    required this.attentionAlerts,
    required this.lastUpdate,
  });

  factory _Summary.of(AppData data, IrrigationHub hub) {
    final fresh = hub.nodes.where((n) => n.isFresh).toList();
    final avg = fresh.isEmpty
        ? null
        : fresh.fold<double>(0, (s, n) => s + n.soilMoisture!) / fresh.length;

    int thirsty = 0, veryDry = 0;
    for (final z in hub.zones) {
      final m = hub.zoneStatus(z).moisture;
      if (m == null) continue;
      if (m < IrrigationHub.moistureTarget) thirsty++;
      if (m < kSoilCritical) veryDry++;
    }

    DateTime? last;
    for (final n in hub.nodes) {
      final t = n.updatedAt;
      if (t != null && (last == null || t.isAfter(last))) last = t;
    }

    return _Summary(
      avgMoisture: avg,
      freshSensors: fresh.length,
      zonesTotal: hub.zones.length,
      zonesThirsty: thirsty,
      zonesVeryDry: veryDry,
      criticalAlerts:
      data.alerts.where((a) => a.severity == AlertSeverity.critical).length,
      attentionAlerts: data.alerts
          .where((a) => a.severity == AlertSeverity.attention)
          .length,
      lastUpdate: last,
    );
  }

  _Health get health {
    if (freshSensors == 0) return _Health.noData;
    if (criticalAlerts > 0 || zonesVeryDry > 0) return _Health.critical;
    if (zonesThirsty > 0) return _Health.needsWater;
    return _Health.good;
  }
}

// ───────────────────────── Header + status ─────────────────────────

class _Header extends StatelessWidget {
  final AppData data;
  final _Summary summary;
  const _Header({required this.data, required this.summary});

  @override
  Widget build(BuildContext context) {
    final last = summary.lastUpdate;
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Garden overview',
              style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark)),
          const SizedBox(height: 6),
          Text(
            last == null
                ? 'Hi ${data.userName} · no sensor readings yet'
                : 'Hi ${data.userName} · last sensor update ${_clock(last)}',
            style: const TextStyle(color: AppColors.textGrey, fontSize: 14),
          ),
        ]),
      ),
      IconButton(
        onPressed: () => AppNav.instance.goTo(AppTab.alerts),
        icon: Badge(
          isLabelVisible: data.unreadAlerts.isNotEmpty,
          label: Text('${data.unreadAlerts.length}'),
          child:
          const Icon(Icons.notifications_none_rounded, color: AppColors.textDark),
        ),
      ),
      const SizedBox(width: 10),
      const CircleAvatar(
          backgroundColor: Color(0xFFE1F2E7),
          child: Icon(Icons.person_rounded, color: AppColors.primary)),
    ]);
  }
}

class _StatusBanner extends StatelessWidget {
  final _Summary summary;
  const _StatusBanner({required this.summary});

  @override
  Widget build(BuildContext context) {
    final s = summary;
    late final Color color;
    late final IconData icon;
    late final String title;
    late final String subtitle;
    String? button;

    switch (s.health) {
      case _Health.noData:
        color = AppColors.offline;
        icon = Icons.sensors_off_rounded;
        title = 'No sensor data yet';
        subtitle =
        'Add sensors, or turn on the simulator, to start monitoring your garden.';
        button = 'Set up sensors';
        break;
      case _Health.good:
        color = AppColors.healthy;
        icon = Icons.check_circle_rounded;
        title = 'Everything looks good';
        subtitle =
        'All zones are at or above the moisture target (${IrrigationHub.moistureTarget.round()}%).';
        break;
      case _Health.needsWater:
        color = AppColors.attention;
        icon = Icons.water_drop_rounded;
        title =
        '${s.zonesThirsty} of ${s.zonesTotal} zone${s.zonesTotal == 1 ? '' : 's'} need${s.zonesThirsty == 1 ? 's' : ''} water';
        subtitle = 'See "What to do now" below and start irrigation.';
        button = 'Open controls';
        break;
      case _Health.critical:
        color = AppColors.critical;
        icon = Icons.warning_amber_rounded;
        title = s.zonesVeryDry > 0
            ? '${s.zonesVeryDry} zone${s.zonesVeryDry == 1 ? ' is' : 's are'} critically dry'
            : '${s.criticalAlerts} critical alert${s.criticalAlerts == 1 ? '' : 's'}';
        subtitle = 'Soil moisture is below ${kSoilCritical.round()}%. Irrigate as soon as possible.';
        button = 'Open controls';
        break;
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color.withOpacity(.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withOpacity(.35)),
      ),
      child: Row(children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
              color: color.withOpacity(.18), shape: BoxShape.circle),
          child: Icon(icon, color: color, size: 28),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textDark)),
            const SizedBox(height: 3),
            Text(subtitle,
                style:
                const TextStyle(fontSize: 13.5, color: AppColors.textGrey)),
          ]),
        ),
        if (button != null)
          ElevatedButton(
            onPressed: () => _openIrrigation(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            ),
            child: Text(button),
          ),
      ]),
    );
  }
}

// ───────────────────────── KPI cards ─────────────────────────

class _Stats extends StatelessWidget {
  final AppData data;
  final IrrigationHub hub;
  final _Summary summary;
  const _Stats({required this.data, required this.hub, required this.summary});

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final avg = s.avgMoisture;
    final moistureNote = avg == null
        ? 'No sensors reporting'
        : '${avg < kSoilCritical ? 'Very dry' : avg < kSoilLow ? 'Dry' : avg < 60 ? 'Good' : 'Wet'}'
        ' · measured by ${s.freshSensors} sensor${s.freshSensors == 1 ? '' : 's'}';

    return LayoutBuilder(builder: (context, c) {
      final columns = c.maxWidth >= 1000 ? 4 : 2;
      return GridView.count(
        crossAxisCount: columns,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
        childAspectRatio: columns == 4 ? 2.15 : 2.4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _StatCard(
            icon: Icons.water_drop_rounded,
            label: 'Soil moisture (average)',
            value: avg == null ? '—' : '${avg.round()}%',
            note: moistureNote,
            color: avg == null ? AppColors.offline : moistureColor(avg),
            onTap: () => _openIrrigation(context),
          ),
          _StatCard(
            icon: Icons.grid_view_rounded,
            label: 'Zones needing water',
            value: s.zonesTotal == 0 ? '—' : '${s.zonesThirsty} of ${s.zonesTotal}',
            note: s.zonesTotal == 0
                ? 'No zones yet'
                : 'Target: ${IrrigationHub.moistureTarget.round()}% or more',
            color: s.zonesThirsty > 0 ? AppColors.attention : AppColors.healthy,
            onTap: () => _openIrrigation(context),
          ),
          _StatCard(
            icon: Icons.water_rounded,
            label: 'Water used today',
            value: '${hub.litersToday.round()} L',
            note: '${hub.percentToday.round()}% of ${hub.dailyTargetLiters.round()} L target'
                '${hub.todayIncludesSimulated ? ' · simulated' : ''}',
            color: const Color(0xFF4979C8),
            onTap: () => _openIrrigation(context),
          ),
          _StatCard(
            icon: Icons.notifications_active_outlined,
            label: 'Alerts',
            value: '${data.alerts.length}',
            note: '${s.criticalAlerts} critical · ${s.attentionAlerts} attention',
            color: s.criticalAlerts > 0 ? AppColors.critical : AppColors.attention,
            onTap: () => AppNav.instance.goTo(AppTab.alerts),
          ),
        ],
      );
    });
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label, value, note;
  final Color color;
  final VoidCallback? onTap;
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.note,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
                color: color.withOpacity(.12),
                borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 12.5, color: AppColors.textGrey)),
                const SizedBox(height: 2),
                Text(value,
                    style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark)),
                Text(note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11.5,
                        color: color,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ]),
      ),
    ),
  );
}

// ───────────────────────── What to do now ─────────────────────────

class _ActionsPanel extends StatelessWidget {
  final IrrigationHub hub;
  const _ActionsPanel({required this.hub});

  @override
  Widget build(BuildContext context) {
    final zones = [...hub.zones]..sort((a, b) {
      final ma = hub.zoneStatus(a).moisture ?? 999;
      final mb = hub.zoneStatus(b).moisture ?? 999;
      return ma.compareTo(mb);
    });

    return _Panel(
      title: 'What to do now',
      subtitle:
      'Each bar is a zone\'s soil moisture. The line marks the ${IrrigationHub.moistureTarget.round()}% target.',
      action: 'Open controls',
      onAction: () => _openIrrigation(context),
      child: zones.isEmpty
          ? _EmptyHint(
        icon: Icons.grid_view_rounded,
        text:
        'No irrigation zones yet. A zone is an area that one valve waters. Create zones to get watering advice.',
        button: 'Set up zones',
        onTap: () => _openIrrigation(context),
      )
          : Column(
        children: [
          for (var i = 0; i < zones.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.divider),
            _ZoneRow(key: ValueKey(zones[i].id), zone: zones[i]),
          ],
        ],
      ),
    );
  }
}

class _ZoneRow extends StatefulWidget {
  final CompoundModel zone;
  const _ZoneRow({super.key, required this.zone});

  @override
  State<_ZoneRow> createState() => _ZoneRowState();
}

class _ZoneRowState extends State<_ZoneRow> {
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

  Future<void> _irrigate(int minutes) async {
    await _hub.requestIrrigation(widget.zone, minutes,
        source: 'recommendation');
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(_hub.simulatorOn && _hub.simulateValve
              ? 'Irrigation started (simulated valve).'
              : 'Command sent. Waiting for the valve controller.')));
  }

  @override
  Widget build(BuildContext context) {
    final a = _advice;
    final st = a?.status ?? _hub.zoneStatus(widget.zone);
    final m = st.moisture;
    final active = _hub.activeEventFor(widget.zone.id);

    Widget action;
    if (active != null) {
      action = _Chip(
        active.status == IrrigationStatus.running
            ? 'Watering…'
            : 'Waiting for valve',
        AppColors.primary,
      );
    } else if (a == null) {
      action = const _Chip('Checking…', AppColors.offline);
    } else if (a.kind == AdviceKind.irrigate && a.minutes != null) {
      action = ElevatedButton(
        onPressed: () => _irrigate(a.minutes!),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
        ),
        child: Text('Irrigate ${a.minutes} min'),
      );
    } else if (a.kind == AdviceKind.skipRain) {
      action = const _Chip('Wait: rain expected', AppColors.moisture);
    } else if (a.kind == AdviceKind.ok) {
      action = const _Chip('OK', AppColors.healthy);
    } else {
      action = const _Chip('No data', AppColors.offline);
    }

    final String note;
    if (a != null && a.kind == AdviceKind.skipRain) {
      note = a.reason;
    } else if (m == null) {
      note = 'No fresh sensor readings for this zone.';
    } else if (st.measured) {
      note =
      'Measured by ${st.sensors} sensor${st.sensors == 1 ? '' : 's'} inside the zone';
    } else {
      note =
      'Estimated from ${st.sensors} nearby sensor${st.sensors == 1 ? '' : 's'}';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          SizedBox(
            width: 120,
            child: Text(widget.zone.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, color: AppColors.textDark)),
          ),
          Expanded(
              child: _MoistureBar(
                  value: m, target: IrrigationHub.moistureTarget)),
          const SizedBox(width: 12),
          SizedBox(
            width: 168,
            child: Align(alignment: Alignment.centerRight, child: action),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(left: 120, top: 2),
          child: Text(note,
              style: const TextStyle(fontSize: 11.5, color: AppColors.textGrey)),
        ),
      ]),
    );
  }
}

class _MoistureBar extends StatelessWidget {
  final double? value;
  final double target;
  const _MoistureBar({required this.value, required this.target});

  @override
  Widget build(BuildContext context) {
    final v = value;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth - 46; // مكان الرقم على اليمين
      return SizedBox(
        height: 30,
        child: Stack(children: [
          Positioned(
            top: 11,
            left: 0,
            width: w,
            child: Container(
              height: 8,
              decoration: BoxDecoration(
                  color: AppColors.divider,
                  borderRadius: BorderRadius.circular(8)),
            ),
          ),
          if (v != null)
            Positioned(
              top: 11,
              left: 0,
              width: w * (v / 100).clamp(0.0, 1.0),
              child: Container(
                height: 8,
                decoration: BoxDecoration(
                    color: moistureColor(v),
                    borderRadius: BorderRadius.circular(8)),
              ),
            ),
          Positioned(
            top: 5,
            left: w * (target / 100) - 1,
            child: Container(
                width: 2,
                height: 20,
                color: AppColors.textDark.withOpacity(.55)),
          ),
          Positioned(
            top: 5,
            right: 0,
            child: Text(v == null ? '—' : '${v.round()}%',
                style: const TextStyle(
                    fontWeight: FontWeight.w800, color: AppColors.textDark)),
          ),
        ]),
      );
    });
  }
}

// ───────────────────────── Smart irrigation ─────────────────────────

class _SmartIrrigationPanel extends StatelessWidget {
  final AppData data;
  final IrrigationHub hub;
  const _SmartIrrigationPanel({required this.data, required this.hub});

  @override
  Widget build(BuildContext context) {
    final i = data.irrigation;
    final auto = i.isOn && i.mode == IrrigationMode.auto;

    final String title;
    final String explain;
    if (auto) {
      title = 'Auto irrigation is ON';
      explain =
      'Starts watering by itself when a zone with sensors drops below '
          '${IrrigationHub.moistureTarget.round()}% (at most once every '
          '${IrrigationHub.autoCooldown.inHours} hours per zone). Works while the app is open.';
    } else if (i.isOn) {
      title = 'Manual mode';
      explain = 'Automatic watering is off. You decide when to irrigate.';
    } else {
      title = 'Smart irrigation is OFF';
      explain = 'Nothing is watered automatically.';
    }

    final latest = hub.events.isEmpty ? null : hub.events.first;
    IrrigationEvent? active;
    for (final e in hub.events) {
      if (e.isActive) {
        active = e;
        break;
      }
    }

    return _Panel(
      title: 'Smart irrigation',
      action: 'Open controls',
      onAction: () => _openIrrigation(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: auto ? const Color(0xFFE7F5EC) : const Color(0xFFF1F3F2),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(children: [
            Icon(auto ? Icons.water_drop_rounded : Icons.water_drop_outlined,
                color: auto ? AppColors.primary : AppColors.offline, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: AppColors.textDark)),
            ),
            Switch(value: i.isOn, onChanged: (_) => data.toggleIrrigation()),
          ]),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<IrrigationMode>(
            segments: const [
              ButtonSegment(
                  value: IrrigationMode.auto,
                  label: Text('Auto'),
                  icon: Icon(Icons.auto_mode_rounded)),
              ButtonSegment(
                  value: IrrigationMode.manual,
                  label: Text('Manual'),
                  icon: Icon(Icons.touch_app_outlined)),
            ],
            selected: {i.mode},
            onSelectionChanged: (s) => data.setIrrigationMode(s.first),
          ),
        ),
        const SizedBox(height: 10),
        Text(explain,
            style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
        const Divider(height: 28, color: AppColors.divider),
        _kv('Now',
            active == null ? 'Idle' : 'Watering ${active.zoneName} · ${active.status.label}'),
        const SizedBox(height: 8),
        _kv(
            'Last',
            latest == null
                ? 'No irrigation yet'
                : '${latest.zoneName} · ${latest.durationMinutes} min · ${_when(latest.requestedAt)} · ${latest.status.label}'
                '${latest.source == 'auto' ? ' (auto)' : ''}'),
      ]),
    );
  }

  Widget _kv(String k, String v) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 44,
        child: Text(k,
            style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
      ),
      Expanded(
        child: Text(v,
            style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textDark)),
      ),
    ],
  );
}

// ───────────────────────── Sensors ─────────────────────────

class _SensorsPanel extends StatelessWidget {
  final IrrigationHub hub;
  const _SensorsPanel({required this.hub});

  @override
  Widget build(BuildContext context) {
    final nodes = hub.nodes;
    return _Panel(
      title: 'Sensors',
      subtitle: nodes.isEmpty
          ? null
          : '${nodes.where((n) => n.isFresh).length} of ${nodes.length} reporting recently',
      action: 'Manage',
      onAction: () => _openIrrigation(context),
      child: nodes.isEmpty
          ? _EmptyHint(
        icon: Icons.sensors_rounded,
        text:
        'No sensors yet. Add a sensor on the Map, or add simulated ones from the irrigation controls.',
        button: 'Add sensors',
        onTap: () => _openIrrigation(context),
      )
          : Column(
        children: [
          for (final n in nodes.take(6)) _SensorLine(node: n),
          if (nodes.length > 6)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('+${nodes.length - 6} more',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textGrey)),
            ),
        ],
      ),
    );
  }
}

class _SensorLine extends StatelessWidget {
  final SensorNode node;
  const _SensorLine({required this.node});

  @override
  Widget build(BuildContext context) {
    final m = node.soilMoisture;
    final color =
    (m != null && node.isFresh) ? moistureColor(m) : AppColors.offline;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
              color: color.withOpacity(.16), shape: BoxShape.circle),
          child: Icon(Icons.sensors_rounded, color: color, size: 19),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                child: Text(node.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, color: AppColors.textDark)),
              ),
              if (node.simulated) const _Tag('SIMULATED', AppColors.moisture),
              if (node.hasReading && !node.isFresh)
                const _Tag('STALE', AppColors.attention),
            ]),
            Text(node.ageLabel,
                style:
                const TextStyle(fontSize: 11.5, color: AppColors.textGrey)),
          ]),
        ),
        Text(m == null ? '—' : '${m.round()}%',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: color)),
        if (node.temperature != null) ...[
          const SizedBox(width: 14),
          Text('${node.temperature!.round()}°C',
              style: const TextStyle(fontSize: 13, color: AppColors.textGrey)),
        ],
      ]),
    );
  }
}

// ───────────────────────── Alerts / recent irrigation / trees ─────────────────────────

class _AlertsPanel extends StatelessWidget {
  final AppData data;
  const _AlertsPanel({required this.data});

  @override
  Widget build(BuildContext context) {
    final alerts = data.alerts.take(4).toList();
    return _Panel(
      title: 'Priority alerts',
      action: 'All alerts',
      onAction: () => AppNav.instance.goTo(AppTab.alerts),
      child: alerts.isEmpty
          ? const _EmptyHint(
          icon: Icons.check_circle_outline_rounded,
          text: 'No alerts. Everything is within the safe range.')
          : Column(children: [for (final a in alerts) _AlertItem(alert: a)]),
    );
  }
}

class _AlertItem extends StatelessWidget {
  final AlertModel alert;
  const _AlertItem({required this.alert});

  @override
  Widget build(BuildContext context) {
    final color = alert.severity == AlertSeverity.critical
        ? AppColors.critical
        : alert.severity == AlertSeverity.attention
        ? AppColors.attention
        : AppColors.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          margin: const EdgeInsets.only(top: 5),
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(alert.title,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, color: AppColors.textDark)),
            const SizedBox(height: 2),
            Text('${alert.treeName} · ${alert.message}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                const TextStyle(fontSize: 12, color: AppColors.textGrey)),
          ]),
        ),
      ]),
    );
  }
}

class _RecentIrrigationPanel extends StatelessWidget {
  final IrrigationHub hub;
  const _RecentIrrigationPanel({required this.hub});

  @override
  Widget build(BuildContext context) {
    final events = hub.events.take(5).toList();
    return _Panel(
      title: 'Recent irrigation',
      action: 'Full log',
      onAction: () => _openIrrigation(context),
      child: events.isEmpty
          ? const _EmptyHint(
          icon: Icons.water_drop_outlined, text: 'No irrigation yet.')
          : Column(
        children: [
          for (final e in events)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(children: [
                Icon(Icons.water_drop_rounded,
                    size: 20,
                    color: e.status == IrrigationStatus.done
                        ? AppColors.healthy
                        : e.status == IrrigationStatus.cancelled ||
                        e.status == IrrigationStatus.failed
                        ? AppColors.offline
                        : AppColors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Flexible(
                            child: Text(
                                '${e.zoneName} · ${e.durationMinutes} min',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textDark)),
                          ),
                          if (e.source == 'auto')
                            const _Tag('AUTO', AppColors.primary),
                          if (e.simulated)
                            const _Tag('SIMULATED', AppColors.moisture),
                        ]),
                        Text('${_when(e.requestedAt)} · ${e.status.label}',
                            style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textGrey)),
                      ]),
                ),
                if (e.countsForWater)
                  Text(
                      '${e.litersAreMeasured ? '' : '≈ '}${e.liters(hub.flowLitersPerMinute).round()} L',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textDark)),
              ]),
            ),
        ],
      ),
    );
  }
}

class _TreesHealthPanel extends StatelessWidget {
  final AppData data;
  const _TreesHealthPanel({required this.data});

  @override
  Widget build(BuildContext context) {
    final total = data.trees.length;
    final needAttention = data.countByStatus(TreeStatus.attention) +
        data.countByStatus(TreeStatus.critical);
    return _Panel(
      title: 'My trees',
      subtitle: 'Trees you added in the Trees tab',
      action: 'View trees',
      onAction: () => AppNav.instance.showTrees(),
      child: total == 0
          ? const _EmptyHint(
          icon: Icons.park_outlined,
          text: 'No trees yet. Add one from the Trees tab.')
          : Row(children: [
        SizedBox(
          width: 110,
          height: 110,
          child: CustomPaint(
              painter: _HealthRing(data.healthyCount / total)),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final status in TreeStatus.values)
                _StatusLine(
                    status: status, count: data.countByStatus(status)),
              const SizedBox(height: 8),
              Text(
                needAttention == 0
                    ? 'All monitored trees are fine.'
                    : '$needAttention tree${needAttention == 1 ? '' : 's'} need attention.',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: needAttention == 0
                        ? AppColors.healthy
                        : AppColors.attention),
              ),
            ],
          ),
        ),
      ]),
    );
  }
}

class _HealthRing extends CustomPainter {
  final double value;
  _HealthRing(this.value);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2 - 10;
    final base = Paint()
      ..color = const Color(0xFFE4EEE8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    final active = Paint()
      ..color = AppColors.healthy
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, r, base);
    canvas.drawArc(Rect.fromCircle(center: center, radius: r), -1.57,
        6.283 * value, false, active);
    final p = TextPainter(
      text: TextSpan(
          text: '${(value * 100).round()}%',
          style: const TextStyle(
              color: AppColors.textDark,
              fontWeight: FontWeight.w800,
              fontSize: 22)),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, center - Offset(p.width / 2, p.height / 2));
  }

  @override
  bool shouldRepaint(covariant _HealthRing old) => old.value != value;
}

class _StatusLine extends StatelessWidget {
  final TreeStatus status;
  final int count;
  const _StatusLine({required this.status, required this.count});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(children: [
      Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
              color: AppColors.statusColor(status), shape: BoxShape.circle)),
      const SizedBox(width: 8),
      Expanded(
          child: Text(status.label,
              style: const TextStyle(color: AppColors.textGrey))),
      Text('$count',
          style: const TextStyle(
              fontWeight: FontWeight.w800, color: AppColors.textDark)),
    ]),
  );
}

// ───────────────────────── shared small widgets ─────────────────────────

class _Panel extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onAction;
  final Widget child;
  const _Panel({
    required this.title,
    required this.child,
    this.subtitle,
    this.action,
    this.onAction,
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
        if (action != null)
          TextButton(onPressed: onAction, child: Text(action!)),
      ]),
      if (subtitle != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(subtitle!,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textGrey)),
        ),
      const SizedBox(height: 10),
      child,
    ]),
  );
}

class _EmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? button;
  final VoidCallback? onTap;
  const _EmptyHint(
      {required this.icon, required this.text, this.button, this.onTap});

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
            style:
            const TextStyle(fontSize: 13, color: AppColors.textGrey)),
      ),
      if (button != null) ...[
        const SizedBox(width: 12),
        OutlinedButton(onPressed: onTap, child: Text(button!)),
      ],
    ]),
  );
}

class _Chip extends StatelessWidget {
  final String text;
  final Color color;
  const _Chip(this.text, this.color);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
        color: color.withOpacity(.13),
        borderRadius: BorderRadius.circular(10)),
    child: Text(text,
        style: TextStyle(
            fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
  );
}

class _Tag extends StatelessWidget {
  final String text;
  final Color color;
  const _Tag(this.text, this.color);

  @override
  Widget build(BuildContext context) => Container(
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