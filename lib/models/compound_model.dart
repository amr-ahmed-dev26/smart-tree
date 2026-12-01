import 'dart:math' as math;

/// نقطة على الخريطة (اسمها مختلف عن GeoPoint بتاع Firestore عشان ما يحصلش تعارض).
class CompoundPoint {
  final double lat;
  final double lon;
  const CompoundPoint(this.lat, this.lon);

  Map<String, dynamic> toJson() => {'lat': lat, 'lon': lon};

  factory CompoundPoint.fromJson(Map<String, dynamic> j) =>
      CompoundPoint((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble());
}

/// كمبوند = منطقة على الخريطة. إما مضلع (Polygon) برؤوس بترسمها،
/// أو دايرة (نقطة + نصف قطر) زي النسخة القديمة.
/// أي شجرة موقعها جوه المنطقة بتتحسب تابعة للكمبوند.
class CompoundModel {
  final String id;
  final String name;
  final double latitude; // المركز
  final double longitude;
  final double radiusMeters; // للدايرة. وللمضلع: أبعد رأس عن المركز
  final List<CompoundPoint> polygon; // فاضية = دايرة

  const CompoundModel({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
    this.polygon = const [],
  });

  /// كمبوند من مضلع: المركز = متوسط الرؤوس.
  factory CompoundModel.polygonal({
    required String id,
    required String name,
    required List<CompoundPoint> points,
  }) {
    double lat = 0, lon = 0;
    for (final p in points) {
      lat += p.lat;
      lon += p.lon;
    }
    lat /= points.length;
    lon /= points.length;
    double r = 0;
    for (final p in points) {
      r = math.max(r, distanceMeters(lat, lon, p.lat, p.lon));
    }
    return CompoundModel(
      id: id,
      name: name,
      latitude: lat,
      longitude: lon,
      radiusMeters: r,
      polygon: List.unmodifiable(points),
    );
  }

  bool get isPolygon => polygon.length >= 3;

  /// المساحة بالمتر المربع.
  double get areaSquareMeters =>
      isPolygon ? polygonAreaM2(polygon) : math.pi * radiusMeters * radiusMeters;

  /// المسافة بالمتر بين نقطتين (Haversine).
  static double distanceMeters(
      double lat1, double lon1, double lat2, double lon2) {
    const earth = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLon = rad(lon2 - lon1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(lat1)) *
            math.cos(rad(lat2)) *
            math.pow(math.sin(dLon / 2), 2);
    return 2 * earth * math.asin(math.min(1.0, math.sqrt(a.toDouble())));
  }

  /// مساحة مضلع بالمتر المربع (Shoelace على إسقاط محلي بالمتر).
  static double polygonAreaM2(List<CompoundPoint> pts) {
    if (pts.length < 3) return 0;
    final origin = pts.first;
    final kx = 111320 * math.cos(origin.lat * math.pi / 180);
    const ky = 110574.0;
    final xs = [for (final p in pts) (p.lon - origin.lon) * kx];
    final ys = [for (final p in pts) (p.lat - origin.lat) * ky];
    double sum = 0;
    for (int i = 0; i < pts.length; i++) {
      final j = (i + 1) % pts.length;
      sum += xs[i] * ys[j] - xs[j] * ys[i];
    }
    return sum.abs() / 2;
  }

  /// الشجرة جوه الكمبوند؟ (Point-in-Polygon أو جوه الدايرة)
  bool contains(double lat, double lon) {
    if (!isPolygon) {
      return distanceMeters(latitude, longitude, lat, lon) <= radiusMeters;
    }
    bool inside = false;
    for (int i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final a = polygon[i];
      final b = polygon[j];
      final crosses = (a.lat > lat) != (b.lat > lat) &&
          lon < (b.lon - a.lon) * (lat - a.lat) / (b.lat - a.lat) + a.lon;
      if (crosses) inside = !inside;
    }
    return inside;
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'latitude': latitude,
    'longitude': longitude,
    'radiusMeters': radiusMeters,
    if (isPolygon) 'polygon': polygon.map((p) => p.toJson()).toList(),
  };

  factory CompoundModel.fromJson(String id, Map<String, dynamic> j) {
    final raw = j['polygon'] as List?;
    return CompoundModel(
      id: id,
      name: j['name'] as String,
      latitude: (j['latitude'] as num).toDouble(),
      longitude: (j['longitude'] as num).toDouble(),
      radiusMeters: (j['radiusMeters'] as num).toDouble(),
      polygon: raw == null
          ? const []
          : [
        for (final e in raw)
          CompoundPoint.fromJson(Map<String, dynamic>.from(e as Map)),
      ],
    );
  }
}