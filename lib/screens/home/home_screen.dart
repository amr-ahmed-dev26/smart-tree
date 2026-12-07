import 'package:flutter/material.dart';
import '../../core/app_colors.dart';
import '../../core/app_nav.dart';
import '../../core/time_format.dart';
import '../../data/mock_data.dart';
import '../../models/irrigation_model.dart';
import '../../models/sensor_model.dart';
import '../../models/tree_model.dart';
import '../../data/irrigation_hub.dart';
import '../../widgets/alert_card.dart';
import '../../widgets/water_dashboard.dart';
import '../../widgets/sensor_card.dart';
import '../../widgets/tree_card.dart';
import '../irrigation/irrigation_screen.dart';
import '../sensor_details/sensor_details_screen.dart';
import '../sensor_details/sensors_list_screen.dart';
import '../tree_details/tree_details_screen.dart';

/// Home = Dashboard لمنتج IoT: قراءات وحالة بدل كروت.
/// - التنقل بين التابات (Alerts / Profile / Trees) عن طريق AppNav (الـ Bottom Nav يفضل ظاهر).
/// - التفاصيل (Tree / Sensor / Irrigation) بـ Navigator.push.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good Morning';
    if (h < 18) return 'Good Afternoon';
    return 'Good Evening';
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final nav = AppNav.instance;

    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: AppColors.bg,
          body: SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                _header(data, nav),
                const SizedBox(height: 22),
                _greetingBlock(data),
                const SizedBox(height: 22),
                _gardenOverview(data, nav),
                _gap(),
                _myTrees(context, data, nav),
                _gap(),
                _liveSensors(context, data),
                _gap(),
                _irrigation(context, data),
                _gap(),
                const ScheduleTodayCard(),
                _gap(),
                const WaterNeedCard(),
                _gap(),
                _recentAlerts(context, data, nav),
              ],
            ),
          ),
        );
      },
    );
  }

  // ───────────────────────── Header ─────────────────────────
  Widget _header(AppData data, AppNav nav) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.eco_rounded, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            const TextSpan(children: [
              TextSpan(
                  text: 'Green', style: TextStyle(color: AppColors.textDark)),
              TextSpan(
                  text: 'Sense', style: TextStyle(color: AppColors.primary)),
            ]),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ),
        // 🔔 → تاب Alerts
        _HeaderIcon(
          icon: Icons.notifications_none_rounded,
          showDot: data.unreadAlerts.isNotEmpty,
          onTap: () => nav.goTo(AppTab.alerts),
        ),
        const SizedBox(width: 8),
        // 👤 → تاب Profile
        _HeaderIcon(
          icon: Icons.person_outline_rounded,
          showDot: false,
          onTap: () => nav.goTo(AppTab.profile),
        ),
      ],
    );
  }

  Widget _greetingBlock(AppData data) {
    final critical = data.criticalCount;
    final attention = data.attentionCount;
    final String summary;
    final Color summaryColor;
    if (critical > 0) {
      summary =
      '$critical ${critical == 1 ? 'tree needs' : 'trees need'} immediate attention';
      summaryColor = AppColors.critical;
    } else if (attention > 0) {
      summary =
      '$attention ${attention == 1 ? 'tree needs' : 'trees need'} a look';
      summaryColor = AppColors.attention;
    } else {
      summary = 'Your garden is doing well';
      summaryColor = AppColors.healthy;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${_greeting()}, ${data.userName}',
            style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppColors.textDark)),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(Icons.circle, size: 8, color: summaryColor),
            const SizedBox(width: 6),
            Expanded(
              child: Text(summary,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: summaryColor)),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Text(IrrigationHub.instance.lastReadingAt == null
              ? 'No sensor readings yet'
              : 'Updated ${timeAgo(IrrigationHub.instance.lastReadingAt!)}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textGrey)),
        ),
      ],
    );
  }

  // ───────────────────────── Garden Overview ─────────────────────────
  Widget _gardenOverview(AppData data, AppNav nav) {
    final total = data.trees.length;
    final healthyPercent =
    total == 0 ? 0 : (data.healthyCount / total * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('Garden Overview'),
        const SizedBox(height: 10),
        // Total Trees → تاب Trees (من غير فلتر)
        InkWell(
          onTap: () => nav.showTrees(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('$total',
                    style: const TextStyle(
                        fontSize: 38,
                        height: 1,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark)),
                const SizedBox(width: 8),
                const Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: Text('trees monitored',
                      style: TextStyle(
                          fontSize: 14, color: AppColors.textGrey)),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('$healthyPercent% healthy',
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.healthy)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // شريط واحد مقسوم حسب الحالة
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 8,
            child: Row(
              children: [
                for (final s in TreeStatus.values)
                  if (data.countByStatus(s) > 0)
                    Expanded(
                      flex: data.countByStatus(s),
                      child: Container(
                        margin: const EdgeInsets.only(right: 2),
                        color: AppColors.statusColor(s),
                      ),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final s in TreeStatus.values)
              Expanded(
                child: InkWell(
                  // Healthy / Attention / Critical / Offline → Trees مفلترة
                  onTap: () => nav.showTrees(filter: s),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                  color: AppColors.statusColor(s),
                                  shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 6),
                            Text('${data.countByStatus(s)}',
                                style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textDark)),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Padding(
                          padding: const EdgeInsets.only(left: 14),
                          child: Text(s.label,
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textGrey)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  // ───────────────────────── My Trees ─────────────────────────
  Widget _myTrees(BuildContext context, AppData data, AppNav nav) {
    final trees = data.treesByPriority.take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle('My Trees',
            actionLabel: 'View all', onAction: () => nav.showTrees()),
        const SizedBox(height: 4),
        for (int i = 0; i < trees.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.divider),
          _TreeRow(
            tree: trees[i],
            // 🌳 Tree → Tree Details
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => TreeDetailsScreen(treeId: trees[i].id)),
            ),
          ),
        ],
      ],
    );
  }

  // ───────────────────────── Live Sensors ─────────────────────────
  Widget _liveSensors(BuildContext context, AppData data) {
    final nodes = IrrigationHub.instance.freshNodes;
    final summaries = <_LiveSummary>[
      _LiveSummary.fromNodes(SensorType.soilMoisture, nodes),
      _LiveSummary.fromNodes(SensorType.temperature, nodes),
      _LiveSummary.fromNodes(SensorType.humidity, nodes),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle('Live Sensors',
            actionLabel: 'All sensors',
            onAction: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => const SensorsListScreen()),
            )),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final s in summaries)
              Expanded(
                child: _SensorStat(
                  summary: s,
                  // 📊 Sensor → Sensor Details (متوسط الحديقة + كل شجرة)
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => SensorDetailsScreen.garden(type: s.type)),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  // ───────────────────────── Irrigation ─────────────────────────
  Widget _irrigation(BuildContext context, AppData data) {
    final irr = data.irrigation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('Irrigation'),
        const SizedBox(height: 4),
        InkWell(
          // 💧 → Irrigation Control
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const IrrigationScreen()),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(Icons.water_drop_rounded,
                    color: irr.isOn ? AppColors.primary : AppColors.offline),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(irr.isOn ? 'Running' : 'Stopped',
                          style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textDark)),
                      Text(
                          '${irr.mode.label} • ${irr.durationMinutes} min per cycle',
                          style: const TextStyle(
                              fontSize: 12.5, color: AppColors.textGrey)),
                    ],
                  ),
                ),
                // ON/OFF مباشرة من الـ Home من غير ما يفتح الشاشة
                Switch(
                  value: irr.isOn,
                  activeColor: AppColors.primary,
                  onChanged: (_) => data.toggleIrrigation(),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: AppColors.textGrey),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: AppData.instance.waterUsedTodayPercent / 100,
                  minHeight: 6,
                  backgroundColor: AppColors.divider,
                  valueColor:
                  const AlwaysStoppedAnimation(AppColors.primary),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text('${AppData.instance.waterUsedTodayPercent.toInt()}% water used today',
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textGrey)),
          ],
        ),
      ],
    );
  }

  // ───────────────────────── Recent Alerts ─────────────────────────
  Widget _recentAlerts(BuildContext context, AppData data, AppNav nav) {
    final recent = data.alerts.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle('Recent Alerts',
            actionLabel: 'View all', onAction: () => nav.goTo(AppTab.alerts)),
        const SizedBox(height: 4),
        if (recent.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('No alerts right now',
                style: TextStyle(color: AppColors.textGrey)),
          )
        else
          for (int i = 0; i < recent.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.divider),
            AlertRow(
              alert: recent[i],
              // 🚨 Alert → يعلّمه مقروء ويفتح الشجرة المتأثرة
              onTap: () {
                data.markAlertRead(recent[i].id);
                Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) =>
                          TreeDetailsScreen(treeId: recent[i].treeId)),
                );
              },
            ),
          ],
      ],
    );
  }

  Widget _gap() => const Padding(
    padding: EdgeInsets.symmetric(vertical: 18),
    child: Divider(height: 1, color: AppColors.divider),
  );
}

// ═════════════════════════ Small private widgets ═════════════════════════

class _SectionTitle extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _SectionTitle(this.title, {this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title,
            style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.textDark)),
        if (actionLabel != null)
          InkWell(
            onTap: onAction,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Text(actionLabel!,
                      style: const TextStyle(
                          fontSize: 13.5,
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600)),
                  const Icon(Icons.chevron_right_rounded,
                      size: 18, color: AppColors.primary),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _TreeRow extends StatelessWidget {
  final TreeModel tree;
  final VoidCallback onTap;
  const _TreeRow({required this.tree, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.statusColor(tree.status);
    final offline = tree.status == TreeStatus.offline;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.statusBg(tree.status),
                shape: BoxShape.circle,
              ),
              child: Icon(treeIconFor(tree.species), color: color, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tree.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textDark)),
                  const SizedBox(height: 2),
                  Text.rich(TextSpan(children: [
                    TextSpan(
                        text: tree.status.label,
                        style: TextStyle(
                            color: color, fontWeight: FontWeight.w600)),
                    TextSpan(text: ' • ${tree.zone}'),
                  ]),
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textGrey)),
                ],
              ),
            ),
            Text(offline ? '—' : '${tree.soilMoisture.toInt()}%',
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textDark)),
            const SizedBox(width: 2),
            const Icon(Icons.chevron_right_rounded,
                size: 20, color: AppColors.textGrey),
          ],
        ),
      ),
    );
  }
}

class _LiveSummary {
  final SensorType type;
  final double? average;
  final int count;
  final bool simulated;
  const _LiveSummary(this.type, this.average, this.count, this.simulated);
  factory _LiveSummary.fromNodes(SensorType type, List<dynamic> nodes) {
    final values = nodes.map((n) => type == SensorType.soilMoisture ? n.soilMoisture : type == SensorType.temperature ? n.temperature : n.humidity).whereType<double>().toList();
    return _LiveSummary(type, values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length, values.length, nodes.any((n) => n.simulated));
  }
}

class _SensorStat extends StatelessWidget {
  final _LiveSummary summary;
  final VoidCallback onTap;
  const _SensorStat({required this.summary, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = sensorColorFor(summary.type);
    final warn = summary.average != null && ((summary.type == SensorType.soilMoisture && summary.average! < 35) || (summary.type == SensorType.temperature && summary.average! > 30) || (summary.type == SensorType.humidity && summary.average! < 35));
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Column(
          children: [
            Icon(sensorIconFor(summary.type), color: color, size: 22),
            const SizedBox(height: 8),
            Text(summary.average == null ? '—' : '${summary.average!.round()}${summary.type.unit}',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: warn ? AppColors.attention : AppColors.textDark)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(summary.count == 0 ? 'No readings' : '${summary.type.label} • ${summary.count}${summary.simulated ? ' SIM' : ''}',
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.textGrey)),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderIcon extends StatelessWidget {
  final IconData icon;
  final bool showDot;
  final VoidCallback onTap;
  const _HeaderIcon(
      {required this.icon, required this.showDot, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
                color: AppColors.divider, shape: BoxShape.circle),
            child: Icon(icon, color: AppColors.textDark),
          ),
          if (showDot)
            Positioned(
              top: 8,
              right: 9,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: AppColors.critical,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.bg, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
