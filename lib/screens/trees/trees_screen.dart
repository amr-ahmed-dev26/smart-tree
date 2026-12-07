import 'package:flutter/material.dart';
import '../../core/app_colors.dart';
import '../../core/app_nav.dart';
import '../../models/tree_model.dart';
import '../../data/mock_data.dart';
import '../../widgets/tree_card.dart';
import '../tree_details/tree_details_screen.dart';

/// كل الأشجار + بحث + فلتر حقيقي بالحالة.
class TreesScreen extends StatefulWidget {
  const TreesScreen({super.key});

  @override
  State<TreesScreen> createState() => _TreesScreenState();
}

class _TreesScreenState extends State<TreesScreen> {
  String _query = '';

  /// null = All. القيمة مشتركة مع AppNav عشان الـ Home يقدر يفتح الشاشة مفلترة.
  static const List<TreeStatus?> _filters = [null, ...TreeStatus.values];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppData.instance,
      builder: (context, _) => ValueListenableBuilder<TreeStatus?>(
        valueListenable: AppNav.instance.treesFilter,
        builder: (context, filter, _) => _buildScreen(context, filter),
      ),
    );
  }

  Widget _buildScreen(BuildContext context, TreeStatus? filter) {
    final data = AppData.instance;

    final filtered = data.trees.where((t) {
      final matchesFilter = filter == null || t.status == filter;
      final matchesQuery = _query.isEmpty ||
          t.name.toLowerCase().contains(_query.toLowerCase()) ||
          t.zone.toLowerCase().contains(_query.toLowerCase());
      return matchesFilter && matchesQuery;
    }).toList();

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('My Trees'),
        actions: data.hasDemoTrees ? [
          Padding(padding: const EdgeInsets.only(right: 12), child: Center(child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: const Color(0xFFFFF1CF), borderRadius: BorderRadius.circular(20)),
            child: const Text('DEMO DATA', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF8A641B))),
          ))),
        ] : const [],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Column(
              children: [
                TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Search trees or zone...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: AppColors.card,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _filters.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final f = _filters[i];
                      final active = f == filter;
                      return GestureDetector(
                        onTap: () => AppNav.instance.treesFilter.value = f,
                        child: Container(
                          padding:
                          const EdgeInsets.symmetric(horizontal: 16),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color:
                            active ? AppColors.primary : AppColors.card,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(f == null ? 'All' : f.label,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: active
                                      ? Colors.white
                                      : AppColors.textGrey)),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
              child: Text('No trees match this filter',
                  style: TextStyle(color: AppColors.textGrey)),
            )
            // ── Grid متجاوب: بيزوّد عدد الأعمدة على الشاشات العريضة
            // بدل ما يمدّد ارتفاع الكارت لحد ما يبوظ (ده كان سبب
            // الفراغات البيضاء الضخمة على Chrome web). كل كارت
            // بقى له عرض وارتفاع ثابتين تقريبًا (maxCrossAxisExtent +
            // mainAxisExtent) بدل نسبة عرض-لطول بتتأثر بعرض الشاشة.
                : GridView.builder(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              itemCount: filtered.length,
              gridDelegate:
              const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 260,
                mainAxisExtent: 300,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
              ),
              itemBuilder: (_, i) {
                final tree = filtered[i];
                return Stack(children: [
                  TreeCard(
                    tree: tree,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => TreeDetailsScreen(treeId: tree.id)),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Material(
                      color: Colors.white.withOpacity(.92),
                      shape: const CircleBorder(),
                      child: PopupMenuButton<_TreeAction>(
                        tooltip: 'Manage tree',
                        icon: const Icon(Icons.more_horiz_rounded, color: AppColors.textDark),
                        onSelected: (action) => _handleAction(context, tree, action),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: _TreeAction.edit, child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Edit tree'))),
                          PopupMenuItem(value: _TreeAction.delete, child: ListTile(leading: Icon(Icons.delete_outline, color: AppColors.critical), title: Text('Delete tree', style: TextStyle(color: AppColors.critical)))),
                        ],
                      ),
                    ),
                  ),
                ]);
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add tree'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
    );
  }

  Future<void> _handleAction(BuildContext context, TreeModel tree, _TreeAction action) async {
    if (action == _TreeAction.edit) return _openEditor(context, tree: tree);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this tree?'),
        content: Text('${tree.name} and its sensor records will be removed from this demo workspace.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.critical),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      AppData.instance.deleteTree(tree.id);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tree.name} deleted')));
    }
  }

  Future<void> _openEditor(BuildContext context, {TreeModel? tree}) async {
    final result = await showDialog<TreeModel>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TreeEditorDialog(tree: tree),
    );
    if (result == null) return;
    if (tree == null) {
      AppData.instance.addTree(result);
    } else {
      AppData.instance.updateTree(result);
    }
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tree == null ? '${result.name} added' : '${result.name} updated')),
    );
  }
}

enum _TreeAction { edit, delete }

class _TreeEditorDialog extends StatefulWidget {
  final TreeModel? tree;
  const _TreeEditorDialog({this.tree});
  @override State<_TreeEditorDialog> createState() => _TreeEditorDialogState();
}

class _TreeEditorDialogState extends State<_TreeEditorDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _zone;
  late final TextEditingController _image;
  late final TextEditingController _latitude;
  late final TextEditingController _longitude;
  late TreeSpecies _species;
  late TreeStatus _status;
  late bool _sensorOnline;
  late DateTime _plantedAt;

  @override void initState() { super.initState(); final t = widget.tree;
    _name = TextEditingController(text: t?.name ?? ''); _zone = TextEditingController(text: t?.zone ?? '');
    _image = TextEditingController(text: t?.imageUrl ?? ''); _latitude = TextEditingController(text: t?.latitude.toString() ?? '30.0444'); _longitude = TextEditingController(text: t?.longitude.toString() ?? '31.2357');
    _species = t?.species ?? TreeSpecies.olive; _status = t?.status ?? TreeStatus.healthy; _sensorOnline = t?.sensorOnline ?? true; _plantedAt = t?.plantedAt ?? DateTime.now();
  }
  @override void dispose() { for (final c in [_name, _zone, _image, _latitude, _longitude]) { c.dispose(); } super.dispose(); }

  String? _required(String? value, String label) => value == null || value.trim().isEmpty ? '$label is required' : null;
  String? _coordinate(String? value, String label, double min, double max) { final n = double.tryParse(value ?? ''); if (n == null || n < min || n > max) return 'Enter a valid $label'; return null; }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final old = widget.tree;
    // New tree records never receive fabricated readings. A real sensor (or a
    // nearby-sensor estimate) is responsible for populating monitoring data.
    final status = old?.status ?? TreeStatus.offline;
    final moisture = old?.soilMoisture ?? 0;
    final tree = TreeModel(
      id: old?.id ?? 'tree_${DateTime.now().microsecondsSinceEpoch}', name: _name.text.trim(), species: _species, zone: _zone.text.trim(), status: status,
      soilMoisture: moisture, temperature: old?.temperature ?? 0, waterLevel: old?.waterLevel ?? 0, humidity: old?.humidity ?? 0,
      lastWatered: old?.lastWatered, moistureHistory: old?.moistureHistory ?? const [], imageUrl: _image.text.trim().isEmpty ? null : _image.text.trim(),
      plantedAt: _plantedAt, latitude: double.parse(_latitude.text), longitude: double.parse(_longitude.text), sensorOnline: old?.sensorOnline ?? false,
    );
    Navigator.pop(context, tree);
  }

  @override Widget build(BuildContext context) {
    final editing = widget.tree != null;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(20),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
      title: Text(editing ? 'Edit tree' : 'Add a tree'),
      content: SizedBox(width: 720, child: Form(key: _form, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Tree profile', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.textDark)), const SizedBox(height: 12),
        LayoutBuilder(builder: (context, c) { final wide = c.maxWidth > 540; final fields = [
          _field(_name, 'Tree name', Icons.park_outlined, validator: (v) => _required(v, 'Tree name')),
          _field(_zone, 'Zone / garden area', Icons.location_on_outlined, validator: (v) => _required(v, 'Zone')),
        ]; return wide ? Row(children: [Expanded(child: fields[0]), const SizedBox(width: 14), Expanded(child: fields[1])]) : Column(children: fields); }),
        const SizedBox(height: 12),
        _dropdown<TreeSpecies>('Species', _species, TreeSpecies.values, (v) => setState(() => _species = v!), (v) => v.label),
        const SizedBox(height: 16), const Text('Location for Google Maps', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.textDark)), const SizedBox(height: 6),
        const Text('Use decimal coordinates. They will become the real map marker after Google Maps is connected.', style: TextStyle(fontSize: 12, color: AppColors.textGrey)), const SizedBox(height: 12),
        LayoutBuilder(builder: (context, c) { final wide = c.maxWidth > 540; final lat = _field(_latitude, 'Latitude', Icons.my_location_outlined, keyboard: const TextInputType.numberWithOptions(decimal: true, signed: true), validator: (v) => _coordinate(v, 'latitude', -90, 90)); final lng = _field(_longitude, 'Longitude', Icons.explore_outlined, keyboard: const TextInputType.numberWithOptions(decimal: true, signed: true), validator: (v) => _coordinate(v, 'longitude', -180, 180)); return wide ? Row(children: [Expanded(child: lat), const SizedBox(width: 14), Expanded(child: lng)]) : Column(children: [lat, const SizedBox(height: 12), lng]); }),
        const SizedBox(height: 12),
        _field(_image, 'Image URL (optional)', Icons.image_outlined, keyboard: TextInputType.url),
        if (_image.text.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                _image.text.trim(), height: 96, width: 150, fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(
                  height: 40,
                  child: Center(child: Text('Image preview unavailable')),
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Planting date', style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.textDark)), Text('${_plantedAt.day}/${_plantedAt.month}/${_plantedAt.year}', style: const TextStyle(color: AppColors.textGrey))])),
          OutlinedButton.icon(onPressed: () async { final picked = await showDatePicker(context: context, initialDate: _plantedAt, firstDate: DateTime(1900), lastDate: DateTime.now()); if (picked != null) setState(() => _plantedAt = picked); }, icon: const Icon(Icons.calendar_month_outlined), label: const Text('Choose date')),
        ]),
        const SizedBox(height: 10),
        const Padding(padding: EdgeInsets.only(top: 10), child: Text('New trees start with “No readings yet”. Add a sensor node or wait for nearby sensor estimates.', style: TextStyle(fontSize: 12, color: AppColors.textGrey))),
      ])))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), FilledButton.icon(onPressed: _save, icon: Icon(editing ? Icons.save_outlined : Icons.add_rounded), label: Text(editing ? 'Save changes' : 'Add tree'))],
    );
  }

  Widget _field(TextEditingController controller, String label, IconData icon, {TextInputType? keyboard, String? Function(String?)? validator}) => TextFormField(controller: controller, keyboardType: keyboard, validator: validator, onChanged: label.startsWith('Image') ? (_) => setState(() {}) : null, decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon), filled: true, fillColor: const Color(0xFFF8FAF8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)));
  Widget _dropdown<T>(String label, T value, List<T> options, ValueChanged<T?> onChanged, String Function(T) labelOf) => DropdownButtonFormField<T>(value: value, onChanged: onChanged, items: options.map((v) => DropdownMenuItem(value: v, child: Text(labelOf(v)))).toList(), decoration: InputDecoration(labelText: label, filled: true, fillColor: const Color(0xFFF8FAF8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)));
}
