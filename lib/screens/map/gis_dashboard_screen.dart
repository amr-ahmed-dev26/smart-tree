import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/app_nav.dart';
import '../../data/mock_data.dart';
import '../../models/alert_model.dart';
import '../../models/tree_model.dart';

/// Desktop GIS dashboard.  Its map tiles are real satellite imagery and every
/// number/marker comes from the signed-in user's Firestore tree records.
/// It deliberately does not consume assets/data/tree_data.json because that
/// asset is labelled as a demonstration inventory, not a field survey.
class GisDashboardScreen extends StatefulWidget {
  const GisDashboardScreen({super.key});

  @override
  State<GisDashboardScreen> createState() => _GisDashboardScreenState();
}

class _GisDashboardScreenState extends State<GisDashboardScreen> {
  final _map = MapController();
  String _query = '';
  String? _zone;
  TreeModel? _selected;
  bool _satellite = true;
  bool _showTrees = true;
  bool _showSensors = true;
  bool _showBoundary = false;
  bool _showMoisture = false;

  List<TreeModel> _records(AppData data) {
    // The offline list in AppData is explicitly mock data. Never show it here
    // as a surveyed GIS inventory.
    if (!data.cloudReady) return const [];
    return data.trees.where((tree) {
      final matchesQuery = tree.name.toLowerCase().contains(_query.toLowerCase()) ||
          tree.id.toLowerCase().contains(_query.toLowerCase()) ||
          tree.species.label.toLowerCase().contains(_query.toLowerCase());
      return matchesQuery && (_zone == null || tree.zone == _zone);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final trees = _records(data);
        final allTrees = data.cloudReady ? data.trees : const <TreeModel>[];
        final selected = _selected != null && allTrees.any((t) => t.id == _selected!.id)
            ? _selected
            : (trees.isNotEmpty ? trees.first : null);
        return Scaffold(
          backgroundColor: const Color(0xFF092F27),
          body: Column(children: [
            _topBar(data),
            Expanded(
              child: Row(children: [
                _sideNav(data),
                Expanded(child: _mapStage(data, trees, selected)),
                SizedBox(width: 348, child: _rightPanel(data, allTrees)),
              ]),
            ),
          ]),
        );
      },
    );
  }

  Widget _topBar(AppData data) => Container(
        height: 82,
        color: const Color(0xFF092F27),
        padding: const EdgeInsets.symmetric(horizontal: 27),
        child: Row(children: [
          const Icon(Icons.eco_rounded, color: Color(0xFF72D868), size: 46),
          const SizedBox(width: 14),
          const Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GreenSense', style: TextStyle(color: Colors.white, fontSize: 27, fontWeight: FontWeight.w800)),
            Text('Smart Green Spaces', style: TextStyle(color: Colors.white70, fontSize: 13)),
          ]),
          const SizedBox(width: 58),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 610),
              height: 47,
              padding: const EdgeInsets.symmetric(horizontal: 17),
              decoration: _darkPill(),
              child: Row(children: [
                const Icon(Icons.search_rounded, color: Colors.white, size: 23),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    onChanged: (value) => setState(() => _query = value),
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'Search live tree records, sensors, or locations...',
                      hintStyle: TextStyle(color: Colors.white70),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(width: 22),
          Container(
            height: 47,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            decoration: _darkPill(),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.location_on_rounded, color: Colors.white, size: 21),
              SizedBox(width: 8),
              Text('Sheikh Zayed', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              SizedBox(width: 8),
              Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white),
            ]),
          ),
          const Spacer(),
          _alertBadge(data.unreadAlerts.length),
          const SizedBox(width: 24),
          const CircleAvatar(radius: 22, backgroundColor: Colors.white, child: Text('A', style: TextStyle(color: Color(0xFF092F27), fontWeight: FontWeight.w800, fontSize: 20))),
          const SizedBox(width: 10),
          const Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Amr', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            Text('Student', style: TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
        ]),
      );

  Widget _sideNav(AppData data) {
    const entries = <(IconData, String, AppTab)>[
      (Icons.map_outlined, 'Map', AppTab.map),
      (Icons.grid_view_rounded, 'Dashboard', AppTab.home),
      (Icons.park_outlined, 'Trees', AppTab.trees),
      (Icons.sensors_rounded, 'Sensors', AppTab.map),
      (Icons.notifications_none_rounded, 'Alerts', AppTab.alerts),
      (Icons.settings_outlined, 'Settings', AppTab.profile),
    ];
    return Container(
      width: 158,
      color: const Color(0xFF082F27),
      padding: const EdgeInsets.fromLTRB(12, 23, 12, 18),
      child: Column(children: [
        for (final entry in entries) _navItem(entry.$1, entry.$2, entry.$3, entry.$3 == AppTab.map ? data.unreadAlerts.length : 0),
        const Spacer(),
        const Icon(Icons.eco_rounded, color: Color(0xFF72D868), size: 68),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFF62C56C).withOpacity(.35))),
          child: const Text('Greener Today\nHealthier Tomorrow', style: TextStyle(color: Color(0xFF82D97B), height: 1.3, fontSize: 14)),
        ),
      ]),
    );
  }

  Widget _navItem(IconData icon, String label, AppTab tab, int badge) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Material(
          color: tab == AppTab.map ? const Color(0xFF157F4B) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => AppNav.instance.goTo(tab),
            child: Container(
              height: 53,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Row(children: [
                Stack(clipBehavior: Clip.none, children: [
                  Icon(icon, color: Colors.white, size: 24),
                  if (badge > 0) Positioned(right: -8, top: -7, child: _countBadge(badge)),
                ]),
                const SizedBox(width: 10),
                Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
              ]),
            ),
          ),
        ),
      );

  Widget _mapStage(AppData data, List<TreeModel> trees, TreeModel? selected) {
    final center = trees.isEmpty
        ? const LatLng(30.04453, 30.99599)
        : LatLng(
            trees.map((t) => t.latitude).reduce((a, b) => a + b) / trees.length,
            trees.map((t) => t.longitude).reduce((a, b) => a + b) / trees.length,
          );
    final markers = <Marker>[
      if (_showTrees)
        for (final tree in trees)
          Marker(
            point: LatLng(tree.latitude, tree.longitude), width: 23, height: 23,
            child: GestureDetector(onTap: () => setState(() => _selected = tree), child: _treeDot(tree.status, selected?.id == tree.id)),
          ),
      if (_showSensors)
        for (final tree in trees.where((tree) => tree.sensorOnline))
          Marker(
            point: LatLng(tree.latitude, tree.longitude), width: 30, height: 30,
            child: const Icon(Icons.sensors_rounded, color: Color(0xFF287CE8), size: 25),
          ),
    ];
    return Container(
      color: const Color(0xFF183A2D),
      child: Stack(children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            // Open directly at the database records, so real tree markers
            // are visible without a post-load controller jump.
            initialCenter: center,
            initialZoom: 15.2,
            maxZoom: 19,
          ),
          children: [
            // Reliable street-map fallback: it remains visible if the
            // satellite provider is slow or temporarily rejects a tile.
            TileLayer(
              key: const ValueKey('osm-fallback'),
              urlTemplate: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
              userAgentPackageName: 'com.example.finalpro1',
              maxNativeZoom: 19,
            ),
            TileLayer(
              key: ValueKey(_satellite),
              urlTemplate: _satellite
                  ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
                  : 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
              userAgentPackageName: 'com.example.finalpro1',
              maxNativeZoom: _satellite ? 18 : 19,
            ),
            MarkerLayer(markers: markers),
            RichAttributionWidget(
              alignment: AttributionAlignment.bottomLeft,
              attributions: [TextSourceAttribution(_satellite ? 'Tiles © Esri — Maxar, Earthstar Geographics' : '© OpenStreetMap contributors')],
            ),
          ],
        ),
        Positioned(left: 16, top: 16, width: 302, child: _layersPanel(data)),
        Positioned(right: 16, top: 18, child: _compass()),
        Positioned(right: 16, bottom: 116, child: _mapControls()),
        if (selected != null) Positioned(left: 16, bottom: 89, width: 390, child: _treeCard(selected)) else Positioned(left: 16, bottom: 89, width: 390, child: _noDataCard(data)),
        Positioned(left: 17, right: 17, bottom: 20, child: _zoneBar(data, trees)),
      ]),
    );
  }

  Widget _layersPanel(AppData data) => _overlayCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [Icon(Icons.layers_rounded, color: Color(0xFF14332B)), SizedBox(width: 10), Text('Layer Control', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))]),
          const Divider(height: 22),
          _switchRow(Icons.satellite_alt_rounded, 'Base Map (Satellite)', _satellite, (v) => setState(() => _satellite = v)),
          _switchRow(Icons.crop_square_rounded, 'Study boundary', _showBoundary, null, note: 'Unavailable: add verified GeoJSON'),
          _switchRow(Icons.park_rounded, 'Field tree inventory', _showTrees, (v) => setState(() => _showTrees = v), note: data.cloudReady ? null : 'Connect Firestore first'),
          _switchRow(Icons.sensors_rounded, 'Sensors', _showSensors, (v) => setState(() => _showSensors = v)),
          _switchRow(Icons.water_drop_outlined, 'Soil moisture heatmap', _showMoisture, null, note: 'Unavailable: no heatmap data source'),
          const SizedBox(height: 5),
          Text(data.cloudReady ? 'Live records are read from your cloud workspace.' : 'Offline demo records are hidden from this GIS view.', style: const TextStyle(fontSize: 10.5, color: Color(0xFF5E7A71), height: 1.35)),
        ]),
      );

  Widget _rightPanel(AppData data, List<TreeModel> trees) {
    final online = trees.where((tree) => tree.sensorOnline).length;
    final readingTrees = trees.where((tree) => tree.sensorOnline && tree.soilMoisture > 0).toList();
    final average = readingTrees.isEmpty ? null : readingTrees.map((tree) => tree.soilMoisture).reduce((a, b) => a + b) / readingTrees.length;
    final healthy = trees.where((tree) => tree.status == TreeStatus.healthy).length;
    final attention = trees.where((tree) => tree.status == TreeStatus.attention).length;
    final critical = trees.where((tree) => tree.status == TreeStatus.critical).length;
    return Container(
      color: const Color(0xFFF0F4F2),
      child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: Column(children: [
        _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _PanelHeader(Icons.bar_chart_rounded, 'Overview'), const SizedBox(height: 14),
          Row(children: [_metric(Icons.park_rounded, '${trees.length}', 'Field trees', const Color(0xFF0E8F5A)), const SizedBox(width: 9), _metric(Icons.sensors_rounded, '$online', 'Sensors online', const Color(0xFF2F7DE1))]),
          const SizedBox(height: 9),
          Row(children: [_metric(Icons.water_drop_outlined, average == null ? '—' : '${average.round()}%', 'Avg. moisture', const Color(0xFF0E8F5A)), const SizedBox(width: 9), _metric(Icons.warning_amber_rounded, '${attention + critical}', 'Needs attention', const Color(0xFFE53935))]),
        ])),
        const SizedBox(height: 13),
        _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _PanelHeader(Icons.health_and_safety_outlined, 'Tree Health'), const Divider(height: 23),
          if (trees.isEmpty) const Text('No verified field-tree records yet.', style: TextStyle(color: Color(0xFF5E7A71), fontSize: 13)) else ...[
            _healthLine('Healthy', healthy, const Color(0xFF21A866)),
            _healthLine('Needs attention', attention, const Color(0xFFF5B81E)),
            _healthLine('Critical', critical, const Color(0xFFE53935)),
          ],
        ])),
        const SizedBox(height: 13),
        _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _PanelHeader(Icons.water_drop_outlined, 'Soil Moisture'), const SizedBox(height: 16),
          Container(height: 12, decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: const LinearGradient(colors: [Color(0xFFE53935), Color(0xFFF5C518), Color(0xFF32A760), Color(0xFF287CE8)]))),
          const SizedBox(height: 9),
          Text(average == null ? 'No fresh sensor readings available.' : 'Average from $online connected sensor(s): ${average.toStringAsFixed(0)}%', style: const TextStyle(color: Color(0xFF5E7A71), fontSize: 12)),
        ])),
        const SizedBox(height: 13),
        _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _PanelHeader(Icons.notifications_none_rounded, 'Recent Alerts', link: 'View all'), const Divider(height: 23),
          if (data.unreadAlerts.isEmpty) const Text('No unread alerts.', style: TextStyle(color: Color(0xFF5E7A71)))
          else for (final alert in data.unreadAlerts.take(3)) _alertRow(alert),
        ])),
      ])),
    );
  }

  Widget _zoneBar(AppData data, List<TreeModel> shown) {
    final zones = data.cloudReady ? data.trees.map((tree) => tree.zone).toSet().take(4).toList() : <String>[];
    return _darkCard(child: SizedBox(height: 54, child: Row(children: [
      _zoneButton('All areas', _zone == null, () => setState(() => _zone = null)),
      for (final zone in zones) _zoneButton(zone, _zone == zone, () => setState(() => _zone = zone)),
      const Spacer(),
      Text('${shown.length} live records', style: const TextStyle(color: Colors.white70, fontSize: 12)),
    ])));
  }

  Widget _zoneButton(String label, bool selected, VoidCallback onTap) => InkWell(onTap: onTap, borderRadius: BorderRadius.circular(22), child: Container(margin: const EdgeInsets.all(6), padding: const EdgeInsets.symmetric(horizontal: 14), decoration: BoxDecoration(color: selected ? const Color(0xFF157F4B) : Colors.transparent, borderRadius: BorderRadius.circular(22)), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.park_outlined, color: Colors.white, size: 18), const SizedBox(width: 7), Text(label, style: const TextStyle(color: Colors.white, fontSize: 12.5))])));

  Widget _treeCard(TreeModel tree) => _overlayCard(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Container(width: 76, height: 92, decoration: BoxDecoration(color: _statusColor(tree.status).withOpacity(.15), borderRadius: BorderRadius.circular(11)), child: Icon(Icons.park_rounded, size: 55, color: _statusColor(tree.status))),
    const SizedBox(width: 13), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Expanded(child: Text(tree.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))), _statusChip(tree.status)]),
      Text('${tree.species.label} · ${tree.id}', style: const TextStyle(fontSize: 12, color: Color(0xFF5E7A71))), const SizedBox(height: 7),
      _detail(Icons.water_drop_outlined, 'Soil moisture', tree.sensorOnline ? '${tree.soilMoisture.round()}%' : 'No sensor'),
      _detail(Icons.opacity_rounded, 'Last irrigation', tree.lastWatered == null ? 'No record' : _ago(tree.lastWatered!)),
      _detail(Icons.sensors_rounded, 'Sensor', tree.sensorOnline ? 'Connected' : 'Offline'),
    ])),
  ]));

  Widget _noDataCard(AppData data) => _overlayCard(child: const Row(children: [
    Icon(Icons.location_searching_rounded, size: 38, color: Color(0xFF157F4B)), SizedBox(width: 12), Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Ready for field data', style: TextStyle(fontWeight: FontWeight.w800)), SizedBox(height: 3), Text('Add GPS-surveyed trees in Firestore to show verified markers here.', style: TextStyle(fontSize: 12, color: Color(0xFF5E7A71)))])),
  ]));

  Widget _switchRow(IconData icon, String label, bool value,
          ValueChanged<bool>? changed, {String? note}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(children: [
          Row(children: [
            Icon(icon, color: const Color(0xFF157F4B), size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
            Transform.scale(
              scale: .82,
              child: Switch(
                value: value,
                onChanged: changed,
                activeThumbColor: Colors.white,
                activeTrackColor: const Color(0xFF0E8F5A),
                trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
              ),
            ),
          ]),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(left: 30, bottom: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(note, style: const TextStyle(fontSize: 10, color: Color(0xFF5E7A71))),
              ),
            ),
        ]),
      );

  Widget _metric(IconData icon, String value, String label, Color color) => Expanded(child: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE0E8E4)), borderRadius: BorderRadius.circular(10)), child: Row(children: [Container(width: 34, height: 34, decoration: BoxDecoration(color: color.withOpacity(.12), shape: BoxShape.circle), child: Icon(icon, size: 19, color: color)), const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Color(0xFF5E7A71)))]))])));
  Widget _healthLine(String label, int value, Color color) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)), const SizedBox(width: 9), Expanded(child: Text(label, style: const TextStyle(fontSize: 13))), Text('$value', style: const TextStyle(fontWeight: FontWeight.w800))]));
  Widget _alertRow(AlertModel a) => Padding(padding: const EdgeInsets.only(bottom: 9), child: Row(children: [CircleAvatar(radius: 15, backgroundColor: _alertColor(a.severity).withOpacity(.12), child: Icon(a.severity == AlertSeverity.critical ? Icons.warning_rounded : Icons.notifications_rounded, color: _alertColor(a.severity), size: 18)), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a.treeName, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)), Text(a.message, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF5E7A71)))]))]));
  Widget _detail(IconData icon, String label, String value) => Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [Icon(icon, size: 15, color: const Color(0xFF5E7A71)), const SizedBox(width: 7), SizedBox(width: 95, child: Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF5E7A71))),), Expanded(child: Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)))]));
  Widget _statusChip(TreeStatus s) => Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: _statusColor(s).withOpacity(.12), borderRadius: BorderRadius.circular(12)), child: Text(s.label, style: TextStyle(color: _statusColor(s), fontSize: 10.5, fontWeight: FontWeight.w700)));
  Widget _treeDot(TreeStatus s, bool selected) => Container(decoration: BoxDecoration(color: _statusColor(s), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: selected ? 3 : 1.5), boxShadow: [BoxShadow(color: Colors.black.withOpacity(.24), blurRadius: 4)]));
  Widget _panel({required Widget child}) => Container(width: double.infinity, padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [BoxShadow(color: Colors.black.withOpacity(.07), blurRadius: 10, offset: const Offset(0, 2))]), child: child);
  Widget _overlayCard({required Widget child}) => Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: Colors.white.withOpacity(.94), borderRadius: BorderRadius.circular(15), boxShadow: [BoxShadow(color: Colors.black.withOpacity(.18), blurRadius: 14)]), child: child);
  Widget _darkCard({required Widget child}) => Container(decoration: BoxDecoration(color: const Color(0xE9083B31), borderRadius: BorderRadius.circular(15), border: Border.all(color: Colors.white.withOpacity(.2))), child: child);
  BoxDecoration _darkPill() => BoxDecoration(color: const Color(0xFF0D3D33), borderRadius: BorderRadius.circular(28), border: Border.all(color: const Color(0xFF3FBF6B).withOpacity(.5)));
  Widget _alertBadge(int count) => Stack(clipBehavior: Clip.none, children: [const Icon(Icons.notifications_none_rounded, color: Colors.white, size: 29), if (count > 0) Positioned(right: -7, top: -6, child: _countBadge(count))]);
  Widget _countBadge(int count) => Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2), decoration: const BoxDecoration(color: Color(0xFFE53935), shape: BoxShape.circle), child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)));
  Widget _compass() => Container(width: 50, height: 50, decoration: const BoxDecoration(color: Color(0xD9083B31), shape: BoxShape.circle), child: const Center(child: Text('N', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18))));
  Widget _mapControls() => Column(children: [Material(color: Colors.white, shape: const CircleBorder(), child: IconButton(icon: const Icon(Icons.my_location_rounded), onPressed: () => _map.move(const LatLng(30.04453, 30.99599), 15.2))), const SizedBox(height: 9), Material(color: Colors.white, borderRadius: BorderRadius.circular(14), child: Column(children: [IconButton(icon: const Icon(Icons.add), onPressed: () => _map.move(_map.camera.center, _map.camera.zoom + 1)), const Divider(height: 1), IconButton(icon: const Icon(Icons.remove), onPressed: () => _map.move(_map.camera.center, _map.camera.zoom - 1))]))]);
  static Color _statusColor(TreeStatus s) => switch (s) {TreeStatus.healthy => const Color(0xFF21A866), TreeStatus.attention => const Color(0xFFF5B81E), TreeStatus.critical => const Color(0xFFE53935), TreeStatus.offline => const Color(0xFF7B8D88)};
  static Color _alertColor(AlertSeverity s) => switch (s) {AlertSeverity.critical => const Color(0xFFE53935), AlertSeverity.attention => const Color(0xFFF5B81E), AlertSeverity.info => const Color(0xFF287CE8)};
  static String _ago(DateTime date) { final d = DateTime.now().difference(date); if (d.inDays > 0) return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago'; if (d.inHours > 0) return '${d.inHours}h ago'; return 'Just now'; }
}

class _PanelHeader extends StatelessWidget {
  const _PanelHeader(this.icon, this.title, {this.link});
  final IconData icon; final String title; final String? link;
  @override Widget build(BuildContext context) => Row(children: [Icon(icon, color: const Color(0xFF14332B), size: 22), const SizedBox(width: 9), Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))), if (link != null) Text(link!, style: const TextStyle(color: Color(0xFF0E8F5A), fontSize: 11.5, fontWeight: FontWeight.w700))]);
}
