import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/app_colors.dart';
import '../../data/irrigation_hub.dart';
import '../../data/mock_data.dart';

/// Integration: حالة كل خدمة خارجية التطبيق معتمد عليها، وزرار Test Connection
/// لكل واحدة بيعمل اختبار فعلي (طلب حقيقي) ويعرض النتيجة والـ latency.
///
/// ملحوظات صريحة عن المشروع الحالي:
///  • التطبيق بيكلّم Firestore مباشرة، ومش بيكلّم الـ Node backend.
///    (الـ backend بيتاختبر هنا من الرابط اللي تكتبه.)
///  • مفيش MQTT: الأجهزة (ESP32) بتكتب في Firestore. فبنختبر الأجهزة منه.
///  • الخرائط flutter_map (Esri + OpenStreetMap) مش Google Maps.
enum _Status { idle, running, ok, warn, fail }

class _Result {
  final _Status status;
  final String headline;
  final List<String> lines;
  final int? ms;
  final DateTime at;
  _Result(this.status, this.headline, {this.lines = const [], this.ms})
      : at = DateTime.now();
}

class IntegrationScreen extends StatefulWidget {
  const IntegrationScreen({super.key});

  @override
  State<IntegrationScreen> createState() => _IntegrationScreenState();
}

class _IntegrationScreenState extends State<IntegrationScreen> {
  final AppData _data = AppData.instance;
  final IrrigationHub _hub = IrrigationHub.instance;
  final Map<String, _Result> _results = {};
  final _backendUrl = TextEditingController();

  static const _ids = ['firestore', 'backend', 'devices', 'tiles', 'weather'];

  @override
  void dispose() {
    _backendUrl.dispose();
    super.dispose();
  }

  bool _running(String id) => _results[id]?.status == _Status.running;

  Future<void> _run(String id) async {
    if (_running(id)) return;
    setState(() => _results[id] = _Result(_Status.running, 'Testing…'));
    _Result r;
    try {
      switch (id) {
        case 'firestore':
          r = await _testFirestore();
        case 'backend':
          r = await _testBackend();
        case 'devices':
          r = _testDevices();
        case 'tiles':
          r = await _testTiles();
        default:
          r = await _testWeather();
      }
    } catch (e) {
      r = _Result(_Status.fail, 'Unexpected error', lines: ['$e']);
    }
    if (!mounted) return;
    setState(() => _results[id] = r);
  }

  Future<void> _runAll() async {
    await Future.wait([for (final id in _ids) _run(id)]);
  }

  // ───────────────────────── Tests ─────────────────────────
  Future<_Result> _testFirestore() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return _Result(_Status.fail, 'Not signed in',
          lines: ['Sign in first. Your staff profile lives in users/{uid}.']);
    }
    final sw = Stopwatch()..start();
    try {
      // source: server => بيتأكد إننا فعلًا وصلنا للسيرفر مش الكاش
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 8));
      sw.stop();
      return _Result(_Status.ok, 'Connected to Firestore server',
          ms: sw.elapsedMilliseconds,
          lines: [
            'Server read OK (${snap.exists ? 'staff profile found, role: ${snap.data()?['role'] ?? 'none'}' : 'staff profile not created yet'}).',
            if (!_data.cloudReady)
              'Note: the app is still in offline-demo mode. Log out and in again.',
            if (_hub.error != null) 'Last sync error: ${_hub.error}',
          ]);
    } on TimeoutException {
      return _Result(_Status.fail, 'Timed out after 8 s',
          lines: ['No answer from the Firestore server. Check internet or rules.']);
    } on FirebaseException catch (e) {
      return _Result(_Status.fail, 'Firestore error: ${e.code}',
          lines: [e.message ?? 'No details']);
    }
  }

  Future<_Result> _testBackend() async {
    var base = _backendUrl.text.trim();
    if (base.isEmpty) {
      return _Result(_Status.warn, 'No backend URL entered',
          lines: [
            'Type the server address above (for example http://localhost:3000), then test again.',
          ]);
    }
    if (!base.startsWith('http')) base = 'http://$base';
    base = base.replaceAll(RegExp(r'/+$'), '');
    final sw = Stopwatch()..start();
    try {
      final res = await http
          .get(Uri.parse('$base/health'))
          .timeout(const Duration(seconds: 6));
      sw.stop();
      final code = res.statusCode;
      if (code >= 200 && code < 300) {
        return _Result(_Status.ok, 'Backend reachable (HTTP $code)',
            ms: sw.elapsedMilliseconds, lines: ['GET $base/health']);
      }
      return _Result(_Status.warn, 'Server answered HTTP $code',
          ms: sw.elapsedMilliseconds,
          lines: [
            'The server is up, but GET /health did not return success.',
            'If your backend has no /health route, add one (it should return 200).',
          ]);
    } on TimeoutException {
      return _Result(_Status.fail, 'Timed out after 6 s',
          lines: ['No answer from $base.']);
    } catch (e) {
      return _Result(_Status.fail, 'Request failed', lines: [
        'The server may be down, the address wrong, or the browser blocked it (CORS).',
        'Details: $e',
      ]);
    }
  }

  /// مفيش طلب شبكة: بنقيّم الأجهزة من اللي وصل فعلًا على Firestore.
  _Result _testDevices() {
    final nodes = _hub.nodes;
    if (nodes.isEmpty) {
      return _Result(_Status.fail, 'No sensors registered',
          lines: ['Add a sensor node or create the demo sensors first.']);
    }
    final real = nodes.where((n) => !n.simulated).toList();
    final fresh = nodes.where((n) => n.isFresh).toList();
    final newest = nodes
        .where((n) => n.updatedAt != null)
        .map((n) => n.updatedAt!)
        .fold<DateTime?>(
        null, (p, d) => p == null || d.isAfter(p) ? d : p);
    final age = newest == null ? null : DateTime.now().difference(newest);
    final lines = <String>[
      '${nodes.length} registered · ${fresh.length} reporting in the last 3 h · '
          '${real.length} real · ${nodes.length - real.length} simulated',
      if (age != null) 'Newest reading: ${_ago(age)}' else 'No reading received yet.',
      if (real.isEmpty) 'All readings come from the simulator, not from hardware.',
    ];
    if (fresh.isEmpty) {
      return _Result(_Status.warn, 'Sensors registered but not reporting',
          lines: lines);
    }
    if (real.isEmpty) {
      return _Result(_Status.warn, 'Receiving simulated data only',
          lines: lines);
    }
    return _Result(_Status.ok, 'Devices are reporting', lines: lines);
  }

  (int, int) _tileXY(double lat, double lon, int z) {
    final n = 1 << z;
    final x = ((lon + 180) / 360 * n).floor();
    final r = lat * math.pi / 180;
    final y = ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) /
        2 *
        n)
        .floor();
    return (x, y);
  }

  Future<_Result> _testTiles() async {
    const z = 15;
    final (x, y) = _tileXY(30.0205, 30.9800, z); // منطقة الشيخ زايد
    final targets = <String, String>{
      'Esri satellite':
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/$z/$y/$x',
      'OpenStreetMap': 'https://tile.openstreetmap.org/$z/$x/$y.png',
    };
    final lines = <String>[];
    var okCount = 0;
    var total = 0;
    for (final e in targets.entries) {
      final sw = Stopwatch()..start();
      try {
        final res = await http
            .get(Uri.parse(e.value))
            .timeout(const Duration(seconds: 8));
        sw.stop();
        final isImage =
        (res.headers['content-type'] ?? '').startsWith('image');
        if (res.statusCode == 200 && isImage && res.bodyBytes.isNotEmpty) {
          okCount++;
          total += sw.elapsedMilliseconds;
          lines.add('${e.key}: OK (${sw.elapsedMilliseconds} ms, '
              '${(res.bodyBytes.length / 1024).toStringAsFixed(0)} KB)');
        } else {
          lines.add('${e.key}: HTTP ${res.statusCode}');
        }
      } catch (err) {
        lines.add('${e.key}: failed ($err)');
      }
    }
    final ms = okCount == 0 ? null : (total / okCount).round();
    if (okCount == targets.length) {
      return _Result(_Status.ok, 'Both tile servers answer',
          ms: ms, lines: lines);
    }
    if (okCount > 0) {
      return _Result(_Status.warn, 'One tile server is not answering',
          ms: ms, lines: lines);
    }
    return _Result(_Status.fail, 'No tile server reachable', lines: lines);
  }

  Future<_Result> _testWeather() async {
    final sw = Stopwatch()..start();
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '30.0205',
        'longitude': '30.9800',
        'daily': 'precipitation_probability_max,temperature_2m_max',
        'forecast_days': '1',
        'timezone': 'auto',
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      sw.stop();
      if (res.statusCode != 200) {
        return _Result(_Status.fail, 'HTTP ${res.statusCode}',
            ms: sw.elapsedMilliseconds);
      }
      final daily = (jsonDecode(res.body) as Map<String, dynamic>)['daily'];
      final t = (daily?['temperature_2m_max'] as List?)?.first;
      final p = (daily?['precipitation_probability_max'] as List?)?.first;
      return _Result(_Status.ok, 'Weather service answers',
          ms: sw.elapsedMilliseconds,
          lines: [
            'Today at the pilot area: max ${t ?? '—'}°C, rain chance ${p ?? '—'}%',
          ]);
    } on TimeoutException {
      return _Result(_Status.fail, 'Timed out after 8 s',
          lines: ['No answer from api.open-meteo.com.']);
    } catch (e) {
      return _Result(_Status.fail, 'Request failed', lines: ['$e']);
    }
  }

  static String _ago(Duration a) {
    if (a.inSeconds < 60) return 'just now';
    if (a.inMinutes < 60) return '${a.inMinutes} min ago';
    if (a.inHours < 48) return '${a.inHours} h ago';
    return '${a.inDays} d ago';
  }

  // ───────────────────────── UI ─────────────────────────
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_data, _hub]),
      builder: (context, _) {
        return Container(
          color: AppColors.bg,
          child: LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth >= 980;
            const gap = 18.0;
            final pad = wide ? 28.0 : 16.0;
            final colW =
            wide ? (c.maxWidth - pad * 2 - gap) / 2 : double.infinity;
            Widget col(Widget w) => SizedBox(width: colW, child: w);

            return SingleChildScrollView(
              padding: EdgeInsets.all(pad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Integration',
                              style: TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textDark)),
                          SizedBox(height: 2),
                          Text('Live status of every service GreenSense depends on',
                              style: TextStyle(color: AppColors.textGrey)),
                        ],
                      ),
                      FilledButton.icon(
                        onPressed: _results.values
                            .any((r) => r.status == _Status.running)
                            ? null
                            : _runAll,
                        style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary),
                        icon: const Icon(Icons.network_check_rounded, size: 18),
                        label: const Text('Test all'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Wrap(spacing: gap, runSpacing: gap, children: [
                    col(_firestoreCard()),
                    col(_backendCard()),
                    col(_devicesCard()),
                    col(_tilesCard()),
                    col(_weatherCard()),
                  ]),
                ],
              ),
            );
          }),
        );
      },
    );
  }

  Widget _firestoreCard() {
    String projectId;
    try {
      projectId = Firebase.app().options.projectId;
    } catch (_) {
      projectId = '—';
    }
    final user = FirebaseAuth.instance.currentUser;
    return _card(
      id: 'firestore',
      icon: Icons.cloud_rounded,
      title: 'Firebase / Firestore',
      info: [
        ('Project', projectId),
        ('Account', user?.email ?? user?.phoneNumber ?? 'Not signed in'),
        ('Cloud sync', _data.cloudReady ? 'Connected' : 'Offline demo data'),
        ('Live data',
        '${_data.trees.length} trees · ${_hub.nodes.length} sensors · '
            '${_hub.zones.length} zones · ${_hub.events.length} irrigation events'),
        if (_hub.error != null) ('Last error', _hub.error!),
      ],
    );
  }

  Widget _backendCard() {
    return _card(
      id: 'backend',
      icon: Icons.dns_rounded,
      title: 'Backend API',
      info: const [
        ('Used by',
        'The ESP32 devices: readings in, valve orders out. It also runs the irrigation schedules every 15 s.'),
        ('Writes to', 'Firestore (no MySQL)'),
        ('What this tests', 'GET <address>/health on your Node server'),
      ],
      extra: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: _backendUrl,
          decoration: InputDecoration(
            isDense: true,
            hintText: 'http://localhost:3000',
            prefixIcon: const Icon(Icons.link_rounded, size: 18),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
    );
  }

  Widget _devicesCard() {
    final nodes = _hub.nodes;
    final fresh = nodes.where((n) => n.isFresh).length;
    return _card(
      id: 'devices',
      icon: Icons.sensors_rounded,
      title: 'IoT devices',
      info: [
        ('Protocol', 'ESP32 → backend API (HTTPS) → Firestore (sensor_nodes). MQTT is not used.'),
        ('Sensors', '${nodes.length} registered · $fresh reporting now'),
        ('Simulator', _hub.simulatorOn ? 'On' : 'Off'),
      ],
      testLabel: 'Check devices',
    );
  }

  Widget _tilesCard() {
    return _card(
      id: 'tiles',
      icon: Icons.map_rounded,
      title: 'Map tiles',
      info: const [
        ('Engine', 'flutter_map (Google Maps is not used)'),
        ('Satellite', 'Esri World Imagery'),
        ('Street', 'Esri World Street Map'),
        ('API key', 'Not required'),
      ],
    );
  }

  Widget _weatherCard() {
    return _card(
      id: 'weather',
      icon: Icons.wb_sunny_rounded,
      title: 'Weather (Open-Meteo)',
      info: const [
        ('Used for',
        'Skipping irrigation when rain is expected, and today\'s evapotranspiration (ET) for water need and smart schedules'),
        ('API key', 'Not required'),
      ],
    );
  }

  Color _color(_Status s) => switch (s) {
    _Status.ok => AppColors.healthy,
    _Status.warn => AppColors.attention,
    _Status.fail => AppColors.critical,
    _Status.running => AppColors.moisture,
    _Status.idle => AppColors.offline,
  };

  String _label(_Status s) => switch (s) {
    _Status.ok => 'Connected',
    _Status.warn => 'Warning',
    _Status.fail => 'Failed',
    _Status.running => 'Testing…',
    _Status.idle => 'Not tested',
  };

  Widget _card({
    required String id,
    required IconData icon,
    required String title,
    required List<(String, String)> info,
    Widget? extra,
    String testLabel = 'Test Connection',
  }) {
    final r = _results[id];
    final status = r?.status ?? _Status.idle;
    final color = _color(status);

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
            child: Text(title,
                style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textDark)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (status == _Status.running)
                const SizedBox(
                    width: 11,
                    height: 11,
                    child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(Icons.circle, size: 9, color: color),
              const SizedBox(width: 6),
              Text(_label(status),
                  style: TextStyle(
                      color: color, fontWeight: FontWeight.w700, fontSize: 12)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        for (final row in info)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 110,
                child: Text(row.$1,
                    style: const TextStyle(
                        color: AppColors.textGrey, fontSize: 13)),
              ),
              Expanded(
                child: Text(row.$2,
                    style: const TextStyle(
                        color: AppColors.textDark, fontSize: 13)),
              ),
            ]),
          ),
        if (extra != null) extra,
        if (r != null && r.status != _Status.running) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.ms == null ? r.headline : '${r.headline} · ${r.ms} ms',
                    style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5),
                  ),
                  for (final l in r.lines)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(l,
                          style: const TextStyle(
                              color: AppColors.textDark, fontSize: 12.5)),
                    ),
                  const SizedBox(height: 6),
                  Text(
                      'Tested at ${r.at.hour.toString().padLeft(2, '0')}:'
                          '${r.at.minute.toString().padLeft(2, '0')}:'
                          '${r.at.second.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                          color: AppColors.textGrey, fontSize: 11)),
                ]),
          ),
        ],
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _running(id) ? null : () => _run(id),
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: Text(testLabel),
          ),
        ),
      ]),
    );
  }
}