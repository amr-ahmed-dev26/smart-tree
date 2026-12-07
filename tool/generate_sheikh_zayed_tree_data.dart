import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

/// Creates a compact 420-tree *demonstration* inventory for the Landscape
/// Pilot. Points follow planted avenues and garden groves, never a rectangle.
/// They are not survey-grade field observations.
void main() {
  const species = [
    'Date Palm', 'Washingtonia Palm', 'Olive', 'Ficus', 'Casuarina',
    'Sidr', 'Jacaranda', 'Royal Poinciana', 'Eucalyptus', 'Banyan Fig',
    'Sesbania', 'Damask Rose', 'Jasmine', 'Bougainvillea', 'Oleander',
    'Hibiscus', 'Lantana', 'Sago Palm', 'Bermuda Grass', 'Prickly Pear',
  ];
  final trees = <Map<String, Object>>[];
  final random = math.Random(20261022);

  void add(double lat, double lon, String corridor) {
    final index = trees.length;
    final jitterLat = (random.nextDouble() - .5) * .00012;
    final jitterLon = (random.nextDouble() - .5) * .00012;
    trees.add({
      'id': 'sz-${index + 1}',
      'lat': double.parse((lat + jitterLat).toStringAsFixed(6)),
      'lon': double.parse((lon + jitterLon).toStringAsFixed(6)),
      'species': species[index % species.length],
      'description': 'Demonstration inventory · $corridor',
    });
  }
  for (final lon in [30.9772, 30.9795, 30.9818, 30.9832]) {
    for (var i = 0; i < 55; i++) {
      add(30.0173 + i * .000125, lon, 'Landscape Avenue');
    }
  }
  for (final center in [(30.0187, 30.9765), (30.0224, 30.9833)]) {
    for (var i = 0; i < 100; i++) {
      final angle = random.nextDouble() * math.pi * 2;
      final radius = math.sqrt(random.nextDouble()) * .00075;
      add(center.$1 + math.sin(angle) * radius,
          center.$2 + math.cos(angle) * radius, 'Garden Grove');
    }
  }
  File('assets/data/tree_data.json').writeAsStringSync(jsonEncode(trees));
}
