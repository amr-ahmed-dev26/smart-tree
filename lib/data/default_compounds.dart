import '../models/compound_model.dart';

/// A compact, clearly labelled GIS pilot area in Sheikh Zayed.
/// It is a demonstration landscape boundary, not a legal/cadastral boundary.
const String kDefaultCompoundId = 'madinaty_gis_study';

const CompoundModel kMadinatyStudy = CompoundModel(
  id: kDefaultCompoundId,
  name: 'Sheikh Zayed Landscape Pilot',
  latitude: 30.0205,
  longitude: 30.9800,
  radiusMeters: 550,
  polygon: [
    CompoundPoint(30.0168, 30.9755),
    CompoundPoint(30.0168, 30.9845),
    CompoundPoint(30.0242, 30.9845),
    CompoundPoint(30.0242, 30.9755),
  ],
);

/// Editable operational zones for the compact Sheikh Zayed GIS pilot.
const List<CompoundModel> kMadinatyZones = [
  CompoundModel(id: 'mad_zone_residential', name: 'North Grove', latitude: 30.0222, longitude: 30.9780, radiusMeters: 250, polygon: [CompoundPoint(30.0205, 30.9758), CompoundPoint(30.0205, 30.9802), CompoundPoint(30.0238, 30.9802), CompoundPoint(30.0238, 30.9758)]),
  CompoundModel(id: 'mad_zone_central', name: 'Central Lawn', latitude: 30.0222, longitude: 30.9820, radiusMeters: 250, polygon: [CompoundPoint(30.0205, 30.9802), CompoundPoint(30.0205, 30.9842), CompoundPoint(30.0238, 30.9842), CompoundPoint(30.0238, 30.9802)]),
  CompoundModel(id: 'mad_zone_service', name: 'South Garden', latitude: 30.0186, longitude: 30.9780, radiusMeters: 250, polygon: [CompoundPoint(30.0172, 30.9758), CompoundPoint(30.0172, 30.9802), CompoundPoint(30.0205, 30.9802), CompoundPoint(30.0205, 30.9758)]),
  CompoundModel(id: 'mad_zone_entrance', name: 'Entrance Avenue', latitude: 30.0186, longitude: 30.9820, radiusMeters: 250, polygon: [CompoundPoint(30.0172, 30.9802), CompoundPoint(30.0172, 30.9842), CompoundPoint(30.0205, 30.9842), CompoundPoint(30.0205, 30.9802)]),
];

const List<CompoundModel> kReadyCompounds = [kMadinatyStudy];
