enum TreeStatus { healthy, attention, critical, offline }

enum TreeSpecies { olive, lemon, orange, fig, apple, palm }

extension TreeStatusX on TreeStatus {
  String get label {
    switch (this) {
      case TreeStatus.healthy:
        return 'Healthy';
      case TreeStatus.attention:
        return 'Attention';
      case TreeStatus.critical:
        return 'Critical';
      case TreeStatus.offline:
        return 'Offline';
    }
  }
}

extension TreeSpeciesX on TreeSpecies {
  String get label => name[0].toUpperCase() + name.substring(1);
}

/// بيانات شجرة واحدة.
/// الـ API هيرجّع status/species كـ string والـ fromJson هيحوّلهم لـ enum.
/// [lastWatered] بتبقى null لو الشجرة عمرها ما اتسقت / الحساس offline.
/// [imageUrl] بتبقى null لو الشجرة لسه معندهاش صورة مرفوعة — وساعتها
/// الكارت بيعرض أيقونة بديلة حسب النوع (species) بدلها.
class TreeModel {
  final String id;
  final String name;
  final TreeSpecies species;
  final String zone;
  final TreeStatus status;
  final double soilMoisture; // %
  final double temperature; // °C
  final double waterLevel; // %
  final double humidity; // %
  final DateTime? lastWatered;
  final List<double> moistureHistory; // لآخر 7 قراءات (للرسم البياني)
  final String? imageUrl;
  /// Basic record fields. These map directly to a future Firestore document.
  final DateTime plantedAt;
  final double latitude;
  final double longitude;
  final bool sensorOnline;

  /// مصدر المكان: 'map' (اتحطت بإيدك على الخريطة)، 'gps' (من الموبايل في الأرض)،
  /// 'csv' (جرد ميداني). null = شجرة قديمة/تجريبية.
  final String? source;

  /// دقة الـ GPS بالمتر وقت تسجيل المكان (لو اتسجلت بالـ GPS).
  final double? gpsAccuracyM;

  /// قطر التاج بالمتر (لو اتقاس). null = بنستخدم متوسط النوع.
  final double? crownDiameterM;

  const TreeModel({
    required this.id,
    required this.name,
    required this.species,
    required this.zone,
    required this.status,
    required this.soilMoisture,
    required this.temperature,
    required this.waterLevel,
    required this.humidity,
    required this.lastWatered,
    required this.moistureHistory,
    this.imageUrl,
    required this.plantedAt,
    required this.latitude,
    required this.longitude,
    this.sensorOnline = true,
    this.source,
    this.gpsAccuracyM,
    this.crownDiameterM,
  });

  /// شجرة جرد حقيقي (اتسجل مكانها في الأرض) ومالهاش سينسور عليها.
  bool get isSurveyed => source != null;

  TreeModel copyWith({
    String? id,
    String? name,
    TreeSpecies? species,
    String? zone,
    TreeStatus? status,
    double? soilMoisture,
    double? temperature,
    double? waterLevel,
    double? humidity,
    DateTime? lastWatered,
    List<double>? moistureHistory,
    String? imageUrl,
    DateTime? plantedAt,
    double? latitude,
    double? longitude,
    bool? sensorOnline,
    String? source,
    double? gpsAccuracyM,
    double? crownDiameterM,
  }) => TreeModel(
    id: id ?? this.id,
    name: name ?? this.name,
    species: species ?? this.species,
    zone: zone ?? this.zone,
    status: status ?? this.status,
    soilMoisture: soilMoisture ?? this.soilMoisture,
    temperature: temperature ?? this.temperature,
    waterLevel: waterLevel ?? this.waterLevel,
    humidity: humidity ?? this.humidity,
    lastWatered: lastWatered ?? this.lastWatered,
    moistureHistory: moistureHistory ?? this.moistureHistory,
    imageUrl: imageUrl ?? this.imageUrl,
    plantedAt: plantedAt ?? this.plantedAt,
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
    sensorOnline: sensorOnline ?? this.sensorOnline,
    source: source ?? this.source,
    gpsAccuracyM: gpsAccuracyM ?? this.gpsAccuracyM,
    crownDiameterM: crownDiameterM ?? this.crownDiameterM,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'species': species.name,
    'zone': zone,
    'status': status.name,
    'soilMoisture': soilMoisture,
    'temperature': temperature,
    'waterLevel': waterLevel,
    'humidity': humidity,
    'lastWatered': lastWatered?.toIso8601String(),
    'moistureHistory': moistureHistory,
    'imageUrl': imageUrl,
    'plantedAt': plantedAt.toIso8601String(),
    'latitude': latitude,
    'longitude': longitude,
    'sensorOnline': sensorOnline,
    if (source != null) 'source': source,
    if (gpsAccuracyM != null) 'gpsAccuracyM': gpsAccuracyM,
    if (crownDiameterM != null) 'crownDiameterM': crownDiameterM,
  };

  factory TreeModel.fromJson(Map<String, dynamic> j) => TreeModel(
    id: j['id'] as String,
    name: j['name'] as String,
    species: TreeSpecies.values.byName(j['species'] as String),
    zone: j['zone'] as String,
    status: TreeStatus.values.byName(j['status'] as String),
    soilMoisture: (j['soilMoisture'] as num).toDouble(),
    temperature: (j['temperature'] as num).toDouble(),
    waterLevel: (j['waterLevel'] as num).toDouble(),
    humidity: (j['humidity'] as num).toDouble(),
    lastWatered: j['lastWatered'] == null
        ? null
        : DateTime.parse(j['lastWatered'] as String),
    moistureHistory: (j['moistureHistory'] as List)
        .map((e) => (e as num).toDouble())
        .toList(),
    imageUrl: j['imageUrl'] as String?,
    plantedAt: DateTime.parse(j['plantedAt'] as String),
    latitude: (j['latitude'] as num).toDouble(),
    longitude: (j['longitude'] as num).toDouble(),
    sensorOnline: j['sensorOnline'] as bool? ?? true,
    source: j['source'] as String?,
    gpsAccuracyM: (j['gpsAccuracyM'] as num?)?.toDouble(),
    crownDiameterM: (j['crownDiameterM'] as num?)?.toDouble(),
  );
}