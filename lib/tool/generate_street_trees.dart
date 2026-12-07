// بيولّد assets/data/tree_data.json بأشجار على جانبي الطرق الفعلية.
//
// الطرق بتتسحب من OpenStreetMap (Overpass API)، فالأشجار بتتوزع على الأرصفة
// بجوار الأسفلت مش في أماكن عشوائية. المواقع لسه "Demonstration inventory"
// (تجريبية) لحد ما تتسجل أشجار حقيقية.
//
// التشغيل (من جذر المشروع، ويحتاج إنترنت):
//   dart run tool/generate_street_trees.dart
//
// لو Overpass مشغول أو رجّع error، جرّب تاني بعد دقيقة.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

// حدود منطقة الشيخ زايد التجريبية (جوه الـ polygon بهامش صغير).
const south = 30.0172, north = 30.0238, west = 30.9760, east = 30.9840;

// أقصى عدد أشجار (بيزوّد المسافة بين الأشجار لو الطرق طويلة).
const maxTrees = 200;

// نصف عرض الطريق (متر) حسب النوع، والرصيف بيتضاف عليه.
const halfWidth = <String, double>{
  'trunk': 9,
  'primary': 8,
  'secondary': 6.5,
  'tertiary': 5.5,
  'residential': 4,
  'unclassified': 4,
};
const sidewalk = 2.8;

const avenueSpecies = [
  'Ficus',
  'Jacaranda',
  'Casuarina',
  'Eucalyptus',
  'Date Palm',
  'Washingtonia Palm',
  'Orange',
  'Lemon',
  'Olive',
];

class P {
  final double x, y; // متر شرق/شمال من نقطة الأصل
  const P(this.x, this.y);
}

const lat0 = (south + north) / 2;
final lon0 = (west + east) / 2;
final mPerDegLat = 111320.0;
final mPerDegLon = 111320.0 * math.cos(lat0 * math.pi / 180);

P toXY(double lat, double lon) =>
    P((lon - lon0) * mPerDegLon, (lat - lat0) * mPerDegLat);

(double, double) toLatLon(P p) =>
    (lat0 + p.y / mPerDegLat, lon0 + p.x / mPerDegLon);

bool inside(double lat, double lon) =>
    lat >= south && lat <= north && lon >= west && lon <= east;

String zoneOf(double lat, double lon) {
  final midLat = 30.0205, midLon = 30.9802;
  if (lat >= midLat) return lon < midLon ? 'North Grove' : 'Central Lawn';
  return lon < midLon ? 'South Garden' : 'Entrance Avenue';
}

Future<List<dynamic>> fetchRoads() async {
  final query = '[out:json][timeout:40];'
      'way["highway"~"^(trunk|primary|secondary|tertiary|residential|unclassified)\$"]'
      '($south,$west,$north,$east);out geom;';
  final uri =
  Uri.https('overpass-api.de', '/api/interpreter', {'data': query});
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final req = await client.getUrl(uri);
    req.headers.set('User-Agent', 'GreenSense-graduation-project/1.0');
    final res = await req.close().timeout(const Duration(seconds: 60));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw 'Overpass answered HTTP ${res.statusCode}: '
          '${body.substring(0, math.min(200, body.length))}';
    }
    return (jsonDecode(body) as Map<String, dynamic>)['elements'] as List;
  } finally {
    client.close();
  }
}

Future<void> main() async {
  stdout.writeln('Downloading roads from OpenStreetMap…');
  final ways = await fetchRoads();
  stdout.writeln('Roads found: ${ways.length}');
  if (ways.isEmpty) {
    stderr.writeln('No roads returned. Nothing was written.');
    exit(1);
  }

  // 1) نحوّل كل طريق لخط بالمتر ونحسب الطول الكلي.
  final roads = <({int id, String name, String type, List<P> pts})>[];
  var totalLen = 0.0;
  for (final w in ways) {
    final geom = (w['geometry'] as List?) ?? const [];
    final tags = (w['tags'] as Map?) ?? const {};
    final pts = [
      for (final g in geom) toXY((g['lat'] as num).toDouble(), (g['lon'] as num).toDouble())
    ];
    if (pts.length < 2) continue;
    for (var i = 1; i < pts.length; i++) {
      totalLen += math.sqrt(math.pow(pts[i].x - pts[i - 1].x, 2) +
          math.pow(pts[i].y - pts[i - 1].y, 2));
    }
    roads.add((
    id: w['id'] as int,
    name: (tags['name'] ?? tags['name:en'] ?? '').toString(),
    type: (tags['highway'] ?? 'residential').toString(),
    pts: pts,
    ));
  }

  // 2) المسافة بين الأشجار: 24 متر كحد أدنى، وتزيد لو الطرق كتير.
  final spacing = math.max(24.0, 2 * totalLen / maxTrees);
  stdout.writeln('Road length: ${totalLen.round()} m, spacing: ${spacing.toStringAsFixed(1)} m');

  final rnd = math.Random(29);
  final placed = <P>[];
  final out = <Map<String, dynamic>>[];

  bool farEnough(P p) {
    for (final q in placed) {
      final dx = p.x - q.x, dy = p.y - q.y;
      if (dx * dx + dy * dy < 100) return false; // أقل من 10 متر
    }
    return true;
  }

  for (final r in roads) {
    // الشارع كله بنوع شجر رئيسي (زي الشوارع الحقيقية)، وفي استثناءات قليلة.
    final main = avenueSpecies[r.id % avenueSpecies.length];
    final off = (halfWidth[r.type] ?? 4) + sidewalk;
    final label = r.name.isEmpty ? 'Local road' : r.name;

    var carry = rnd.nextDouble() * spacing; // مسافة متبقية لحد الشجرة الجاية
    for (var i = 1; i < r.pts.length; i++) {
      final a = r.pts[i - 1], b = r.pts[i];
      final dx = b.x - a.x, dy = b.y - a.y;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len < 0.01) continue;
      final ux = dx / len, uy = dy / len;
      final nx = -uy, ny = ux; // العمودي على الطريق

      var d = carry;
      while (d <= len) {
        final cx = a.x + ux * d, cy = a.y + uy * d;
        for (final side in const [1.0, -1.0]) {
          if (rnd.nextDouble() > 0.88) continue; // أحيانًا شجرة ناقصة
          final jitter = (rnd.nextDouble() - .5) * 1.6;
          final along = (rnd.nextDouble() - .5) * 3.0;
          final p = P(cx + nx * (off + jitter) * side + ux * along,
              cy + ny * (off + jitter) * side + uy * along);
          final (la, lo) = toLatLon(p);
          if (!inside(la, lo) || !farEnough(p)) continue;
          placed.add(p);
          final sp = rnd.nextDouble() < .85
              ? main
              : avenueSpecies[rnd.nextInt(avenueSpecies.length)];
          out.add({
            'id': 'sz-${out.length + 1}',
            'lat': double.parse(la.toStringAsFixed(6)),
            'lon': double.parse(lo.toStringAsFixed(6)),
            'species': sp,
            'description':
            'Demonstration inventory · $label · ${zoneOf(la, lo)}',
          });
        }
        d += spacing * (0.85 + rnd.nextDouble() * 0.3);
      }
      carry = d - len;
    }
  }

  if (out.isEmpty) {
    stderr.writeln('No trees were placed. Nothing was written.');
    exit(1);
  }

  final file = File('assets/data/tree_data.json');
  await file.parent.create(recursive: true);
  await file.writeAsString(jsonEncode(out));
  stdout.writeln('Wrote ${out.length} trees to ${file.path}');
}