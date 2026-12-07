import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_colors.dart';
import '../../core/file_download.dart';
import '../../data/irrigation_hub.dart';
import '../../data/mock_data.dart';
import '../../models/alert_model.dart';
import '../../models/irrigation_event_model.dart';
import '../../models/sensor_node_model.dart';
import '../../models/sensor_reading_model.dart';
import '../../models/tree_model.dart';

/// Reports: تقارير مبنية على الداتا الفعلية بس (الأشجار، الري، الحساسات،
/// التنبيهات). مفيش أي رقم متخترع: لو مفيش داتا بنقول كده.
///
/// المصادر:
///  • الأشجار والتنبيهات: AppData.instance
///  • الري والحساسات والقراءات: IrrigationHub.instance
enum _Period { day, week, month }

extension on _Period {
  String get label => switch (this) {
    _Period.day => 'Last 24 h',
    _Period.week => 'Last 7 days',
    _Period.month => 'Last 30 days',
  };

  Duration get span => switch (this) {
    _Period.day => const Duration(hours: 24),
    _Period.week => const Duration(days: 7),
    _Period.month => const Duration(days: 30),
  };
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final AppData _data = AppData.instance;
  final IrrigationHub _hub = IrrigationHub.instance;
  _Period _period = _Period.week;

  DateTime get _since => DateTime.now().subtract(_period.span);

  // ───────────────────────── Helpers ─────────────────────────
  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _fmt(DateTime? d) => d == null
      ? '—'
      : '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';

  static String _num(double? v, {int d = 0, String unit = ''}) =>
      v == null ? '—' : '${v.toStringAsFixed(d)}$unit';

  String _nodeStatus(SensorNode n) =>
      !n.hasReading ? 'No data' : (n.isFresh ? 'Online' : 'Stale');

  // ───────────────────────── Export ─────────────────────────
  String _csv() {
    final b = StringBuffer();
    String q(Object? v) {
      final s = '${v ?? ''}';
      return RegExp(r'[",\n]').hasMatch(s)
          ? '"${s.replaceAll('"', '""')}"'
          : s;
    }

    void row(List<Object?> r) => b.writeln(r.map(q).join(','));

    row(['GreenSense report', _period.label, 'Generated', _fmt(DateTime.now())]);
    b.writeln();

    row(['TREE HEALTH']);
    row(['id', 'name', 'species', 'zone', 'status', 'soil moisture %',
      'temperature C', 'last watered']);
    for (final t in _data.trees) {
      row([t.id, t.name, t.species.label, t.zone, t.status.label,
        t.soilMoisture, t.temperature, _fmt(t.lastWatered)]);
    }
    b.writeln();

    row(['IRRIGATION']);
    row(['zone', 'status', 'minutes', 'liters', 'liters measured',
      'source', 'simulated', 'requested at']);
    for (final e in _hub.events.where((e) => e.requestedAt.isAfter(_since))) {
      row([e.zoneName, e.status.label, e.durationMinutes,
        e.liters(_hub.flowLitersPerMinute).toStringAsFixed(0),
        e.litersAreMeasured, e.source, e.simulated, _fmt(e.requestedAt)]);
    }
    b.writeln();

    row(['SENSORS']);
    row(['name', 'status', 'soil moisture %', 'temperature C', 'humidity %',
      'last reading', 'simulated']);
    for (final n in _hub.nodes) {
      row([n.name, _nodeStatus(n), n.soilMoisture, n.temperature, n.humidity,
        _fmt(n.updatedAt), n.simulated]);
    }
    b.writeln();

    row(['ALERTS']);
    row(['severity', 'tree', 'title', 'message', 'read']);
    for (final a in _data.alerts) {
      row([a.severity.name, a.treeName, a.title, a.message, a.isRead]);
    }
    return b.toString();
  }

  Future<void> _export() async {
    final csv = _csv();
    final d = DateTime.now();
    final name =
        'greensense_report_${d.year}${_two(d.month)}${_two(d.day)}.csv';
    final ok = await downloadTextFile(name, csv);
    if (!mounted) return;
    if (!ok) await Clipboard.setData(ClipboardData(text: csv));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? 'Downloaded $name'
          : 'Download is not available here. CSV copied to clipboard.'),
    ));
  }

  // ───────────────────────── Build ─────────────────────────
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_data, _hub]),
      builder: (context, _) {
        final since = _since;
        final events =
        _hub.events.where((e) => e.requestedAt.isAfter(since)).toList();
        final readings =
        _hub.readings.where((r) => r.at.isAfter(since)).toList();
        final anySimulated = events.any((e) => e.simulated) ||
            readings.any((r) => r.simulated) ||
            _hub.nodes.any((n) => n.simulated);

        return Container(
          color: AppColors.bg,
          child: LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth >= 980;
            const gap = 18.0;
            final pad = wide ? 28.0 : 16.0;
            final colW = wide ? (c.maxWidth - pad * 2 - gap) / 2 : double.infinity;

            Widget col(Widget w) => SizedBox(width: colW, child: w);

            return SingleChildScrollView(
              padding: EdgeInsets.all(pad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _header(),
                  if (anySimulated) ...[
                    const SizedBox(height: 12),
                    _banner(
                        'Some of this data comes from the simulator, not from '
                            'real devices. It is marked as simulated in the export.'),
                  ],
                  const SizedBox(height: 18),
                  Wrap(spacing: gap, runSpacing: gap, children: [
                    col(_healthCard()),
                    col(_irrigationCard(events)),
                    col(_sensorsCard(readings)),
                    col(_alertsCard()),
                  ]),
                ],
              ),
            );
          }),
        );
      },
    );
  }

  Widget _header() {
    return Wrap(
      spacing: 16,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Reports',
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textDark)),
            SizedBox(height: 2),
            Text('Tree health, irrigation, sensors and alerts from live data',
                style: TextStyle(color: AppColors.textGrey)),
          ],
        ),
        SegmentedButton<_Period>(
          showSelectedIcon: false,
          segments: [
            for (final p in _Period.values)
              ButtonSegment(value: p, label: Text(p.label)),
          ],
          selected: {_period},
          onSelectionChanged: (s) => setState(() => _period = s.first),
        ),
        FilledButton.icon(
          onPressed: _export,
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text('Export CSV'),
        ),
      ],
    );
  }

  Widget _banner(String text) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.attentionBg,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(children: [
      const Icon(Icons.info_outline_rounded,
          color: AppColors.attention, size: 20),
      const SizedBox(width: 10),
      Expanded(
          child: Text(text,
              style: const TextStyle(color: AppColors.textDark, fontSize: 13))),
    ]),
  );

  // ───────────────────────── 1) Tree health ─────────────────────────
  Widget _healthCard() {
    final trees = _data.trees;
    int count(TreeStatus s) => trees.where((t) => t.status == s).length;

    if (trees.isEmpty) {
      return _ReportCard(
        icon: Icons.park_rounded,
        title: 'Tree health',
        child: const _Empty(
            'No monitored trees yet. Trees appear here once they are added '
                'with a sensor record.'),
      );
    }

    final byZone = <String, List<TreeModel>>{};
    for (final t in trees) {
      (byZone[t.zone] ??= []).add(t);
    }
    final needs = trees
        .where((t) =>
    t.status == TreeStatus.attention || t.status == TreeStatus.critical)
        .toList()
      ..sort((a, b) => b.status.index.compareTo(a.status.index));

    return _ReportCard(
      icon: Icons.park_rounded,
      title: 'Tree health',
      subtitle: '${trees.length} monitored trees (current state)',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _Stat('Healthy', '${count(TreeStatus.healthy)}', AppColors.healthy),
          _Stat('Attention', '${count(TreeStatus.attention)}',
              AppColors.attention),
          _Stat('Critical', '${count(TreeStatus.critical)}',
              AppColors.critical),
          _Stat('Offline', '${count(TreeStatus.offline)}', AppColors.offline),
        ]),
        const SizedBox(height: 14),
        _bar([
          (AppColors.healthy, count(TreeStatus.healthy)),
          (AppColors.attention, count(TreeStatus.attention)),
          (AppColors.critical, count(TreeStatus.critical)),
          (AppColors.offline, count(TreeStatus.offline)),
        ]),
        const SizedBox(height: 18),
        const _Sub('By zone'),
        _table(
          ['Zone', 'Trees', 'Need care'],
          [
            for (final e in byZone.entries)
              [
                e.key,
                '${e.value.length}',
                '${e.value.where((t) => t.status == TreeStatus.attention || t.status == TreeStatus.critical).length}',
              ],
          ],
        ),
        if (needs.isNotEmpty) ...[
          const SizedBox(height: 18),
          const _Sub('Needs attention'),
          _table(
            ['Tree', 'Zone', 'Status', 'Moisture'],
            [
              for (final t in needs.take(10))
                [t.name, t.zone, t.status.label, _num(t.soilMoisture, unit: '%')],
            ],
          ),
        ],
      ]),
    );
  }

  // ───────────────────────── 2) Irrigation ─────────────────────────
  Widget _irrigationCard(List<IrrigationEvent> events) {
    final flow = _hub.flowLitersPerMinute;
    if (events.isEmpty) {
      return _ReportCard(
        icon: Icons.water_drop_rounded,
        title: 'Irrigation and water',
        subtitle: _period.label,
        child: const _Empty('No irrigation events in this period.'),
      );
    }

    final counted = events.where((e) => e.countsForWater).toList();
    final liters = counted.fold<double>(0, (s, e) => s + e.liters(flow));
    final estimated = counted.any((e) => !e.litersAreMeasured);
    int n(IrrigationStatus s) => events.where((e) => e.status == s).length;

    final zones = <String, List<IrrigationEvent>>{};
    for (final e in counted) {
      (zones[e.zoneName] ??= []).add(e);
    }

    return _ReportCard(
      icon: Icons.water_drop_rounded,
      title: 'Irrigation and water',
      subtitle: _period.label,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _Stat('Runs', '${counted.length}', AppColors.primary),
          _Stat('Water', '${liters.toStringAsFixed(0)} L', AppColors.moisture),
          _Stat('Failed', '${n(IrrigationStatus.failed)}', AppColors.critical),
          _Stat('Cancelled', '${n(IrrigationStatus.cancelled)}',
              AppColors.offline),
        ]),
        const SizedBox(height: 8),
        Text(
          estimated
              ? 'Water is an estimate: duration × valve flow (${flow.toStringAsFixed(0)} L/min). '
              'It is exact only when the device reports measured liters.'
              : 'Water is measured by the device flow sensor.',
          style: const TextStyle(color: AppColors.textGrey, fontSize: 12),
        ),
        const SizedBox(height: 4),
        Text(
          'Today: ${_hub.litersToday.toStringAsFixed(0)} L of '
              '${_hub.dailyTargetLiters.toStringAsFixed(0)} L daily target',
          style: const TextStyle(color: AppColors.textGrey, fontSize: 12),
        ),
        const SizedBox(height: 18),
        const _Sub('By zone'),
        _table(
          ['Zone', 'Runs', 'Minutes', 'Liters'],
          [
            for (final e in zones.entries)
              [
                e.key,
                '${e.value.length}',
                '${e.value.fold<int>(0, (s, x) => s + x.durationMinutes)}',
                e.value
                    .fold<double>(0, (s, x) => s + x.liters(flow))
                    .toStringAsFixed(0),
              ],
          ],
        ),
        const SizedBox(height: 18),
        const _Sub('Latest runs'),
        _table(
          ['When', 'Zone', 'Status', 'Min'],
          [
            for (final e in (List.of(events)
              ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt)))
                .take(8))
              [_fmt(e.requestedAt), e.zoneName, e.status.label,
                '${e.durationMinutes}'],
          ],
        ),
      ]),
    );
  }

  // ───────────────────────── 3) Sensors ─────────────────────────
  Widget _sensorsCard(List<SensorReading> readings) {
    final nodes = _hub.nodes;
    if (nodes.isEmpty) {
      return _ReportCard(
        icon: Icons.sensors_rounded,
        title: 'Sensors',
        child: const _Empty('No sensors registered yet.'),
      );
    }

    final online = nodes.where((n) => _nodeStatus(n) == 'Online').length;
    final stale = nodes.where((n) => _nodeStatus(n) == 'Stale').length;
    final none = nodes.where((n) => _nodeStatus(n) == 'No data').length;

    final moist =
    readings.map((r) => r.soilMoisture).whereType<double>().toList();
    final avg = moist.isEmpty
        ? null
        : moist.fold<double>(0, (s, v) => s + v) / moist.length;
    final lo = moist.isEmpty ? null : moist.reduce((a, b) => a < b ? a : b);
    final hi = moist.isEmpty ? null : moist.reduce((a, b) => a > b ? a : b);

    final silent = nodes.where((n) => _nodeStatus(n) != 'Online').toList();

    return _ReportCard(
      icon: Icons.sensors_rounded,
      title: 'Sensors',
      subtitle: '${nodes.length} registered · ${_period.label}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _Stat('Online', '$online', AppColors.healthy),
          _Stat('Stale (>3 h)', '$stale', AppColors.attention),
          _Stat('No data', '$none', AppColors.offline),
          _Stat('Readings', '${readings.length}', AppColors.moisture),
        ]),
        const SizedBox(height: 14),
        if (moist.isEmpty)
          const Text('No soil-moisture readings were logged in this period.',
              style: TextStyle(color: AppColors.textGrey, fontSize: 13))
        else
          Text(
              'Soil moisture in period: avg ${_num(avg, unit: '%')}, '
                  'min ${_num(lo, unit: '%')}, max ${_num(hi, unit: '%')}',
              style: const TextStyle(color: AppColors.textDark, fontSize: 13)),
        const SizedBox(height: 18),
        const _Sub('Latest reading per sensor'),
        _table(
          ['Sensor', 'Status', 'Moisture', 'Temp', 'Last'],
          [
            for (final n in nodes)
              [n.name, _nodeStatus(n), _num(n.soilMoisture, unit: '%'),
                _num(n.temperature, d: 1, unit: '°'), n.ageLabel],
          ],
        ),
        if (silent.isNotEmpty) ...[
          const SizedBox(height: 14),
          _banner('${silent.length} sensor(s) are not reporting: '
              '${silent.take(4).map((n) => n.name).join(', ')}'
              '${silent.length > 4 ? '…' : ''}'),
        ],
      ]),
    );
  }

  // ───────────────────────── 4) Alerts ─────────────────────────
  Widget _alertsCard() {
    final alerts = _data.alerts;
    if (alerts.isEmpty) {
      return _ReportCard(
        icon: Icons.notifications_rounded,
        title: 'Alerts',
        child: const _Empty('No active alerts.'),
      );
    }
    int n(AlertSeverity s) => alerts.where((a) => a.severity == s).length;

    return _ReportCard(
      icon: Icons.notifications_rounded,
      title: 'Alerts',
      subtitle: 'Active alerts right now (${alerts.length})',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _Stat('Critical', '${n(AlertSeverity.critical)}', AppColors.critical),
          _Stat('Attention', '${n(AlertSeverity.attention)}',
              AppColors.attention),
          _Stat('Info', '${n(AlertSeverity.info)}', AppColors.moisture),
          _Stat('Unread', '${_data.unreadAlerts.length}', AppColors.primary),
        ]),
        const SizedBox(height: 18),
        _table(
          ['Severity', 'Tree', 'Alert'],
          [
            for (final a in alerts.take(10))
              [a.severity.name, a.treeName, a.title],
          ],
        ),
      ]),
    );
  }

  // ───────────────────────── Small widgets ─────────────────────────
  Widget _bar(List<(Color, int)> parts) {
    final total = parts.fold<int>(0, (s, p) => s + p.$2);
    if (total == 0) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 12,
        child: Row(children: [
          for (final p in parts)
            if (p.$2 > 0)
              Expanded(flex: p.$2, child: ColoredBox(color: p.$1)),
        ]),
      ),
    );
  }

  Widget _table(List<String> head, List<List<String>> rows) {
    const headStyle = TextStyle(
        color: AppColors.textGrey, fontSize: 12, fontWeight: FontWeight.w700);
    const cellStyle = TextStyle(color: AppColors.textDark, fontSize: 13);
    return Table(
      columnWidths: {
        0: const FlexColumnWidth(2),
        for (var i = 1; i < head.length; i++) i: const FlexColumnWidth(1.3),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.divider))),
          children: [
            for (final h in head)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(h, style: headStyle)),
          ],
        ),
        for (final r in rows)
          TableRow(
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.divider))),
            children: [
              for (final c in r)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Text(c,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cellStyle)),
            ],
          ),
      ],
    );
  }
}

class _ReportCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget child;
  const _ReportCard(
      {required this.icon,
        required this.title,
        this.subtitle,
        required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: AppColors.healthyBg,
                borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: AppColors.primary, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textDark)),
                  if (subtitle != null)
                    Text(subtitle!,
                        style: const TextStyle(
                            color: AppColors.textGrey, fontSize: 12)),
                ]),
          ),
        ]),
        const SizedBox(height: 16),
        child,
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _Stat(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value,
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 2),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
              const TextStyle(color: AppColors.textGrey, fontSize: 11.5)),
        ]),
      ),
    );
  }
}

class _Sub extends StatelessWidget {
  final String text;
  const _Sub(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(text,
        style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppColors.textDark,
            fontSize: 14)),
  );
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty(this.text);

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
    decoration: BoxDecoration(
      color: AppColors.bg,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: AppColors.textGrey)),
  );
}