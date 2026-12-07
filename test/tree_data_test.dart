import 'package:flutter_test/flutter_test.dart';
import 'package:finalpro1/data/mock_data.dart';
import 'package:finalpro1/models/tree_model.dart';

void main() {
  test('tree records can be added, updated and deleted', () {
    final data = AppData.instance;
    const id = 'test-tree-crud';
    final tree = TreeModel(
      id: id,
      name: 'Test Olive',
      species: TreeSpecies.olive,
      zone: 'Test Zone',
      status: TreeStatus.healthy,
      soilMoisture: 60,
      temperature: 25,
      waterLevel: 80,
      humidity: 50,
      lastWatered: null,
      moistureHistory: [55, 56, 57, 58, 59, 60, 60],
      plantedAt: DateTime(2025, 1, 1),
      latitude: 30.0,
      longitude: 31.0,
    );

    data.addTree(tree);
    expect(data.treeById(id).name, 'Test Olive');
    expect(data.sensorsForTree(id), hasLength(4));

    data.updateTree(tree.copyWith(name: 'Updated Olive', sensorOnline: false));
    expect(data.treeById(id).name, 'Updated Olive');
    expect(data.sensorsForTree(id), isEmpty);

    data.deleteTree(id);
    expect(data.trees.where((tree) => tree.id == id), isEmpty);
  });
}
