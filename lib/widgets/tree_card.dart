import 'package:flutter/material.dart';
import '../core/app_colors.dart';
import '../models/tree_model.dart';

/// أيقونة بديلة لكل نوع شجرة — بتتعرض لما الشجرة معندهاش [imageUrl]،
/// أو وقت تحميل الصورة، أو لو الصورة فشلت تتحمّل.
IconData treeIconFor(TreeSpecies species) {
  switch (species) {
    case TreeSpecies.olive:
    case TreeSpecies.palm:
      return Icons.park_rounded;
    case TreeSpecies.lemon:
    case TreeSpecies.orange:
    case TreeSpecies.apple:
      return Icons.eco_rounded;
    case TreeSpecies.fig:
      return Icons.local_florist_rounded;
  }
}

/// كارت شجرة واحدة — يُستخدم في Home والـ Trees list.
/// [width] يسمح بعرض ثابت للسلايدر الأفقي في الـ Home.
class TreeCard extends StatelessWidget {
  final TreeModel tree;
  final double? width;
  final VoidCallback onTap;

  const TreeCard({
    super.key,
    required this.tree,
    required this.onTap,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final statusColor = AppColors.statusColor(tree.status);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // صورة الشجرة (لو موجودة) أو تدرج لوني + أيقونة بديلة + status badge
            Stack(
              children: [
                ClipRRect(
                  borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(18)),
                  child: SizedBox(
                    height: 110,
                    width: double.infinity,
                    child: _TreeImage(tree: tree),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(.35),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                              color: statusColor, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Text(AppColors.statusLabel(tree.status),
                            style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                                fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: const BoxDecoration(
                        color: Colors.white, shape: BoxShape.circle),
                    child: const Icon(Icons.chevron_right_rounded,
                        size: 18, color: AppColors.textDark),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tree.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textDark)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined,
                          size: 13, color: AppColors.textGrey),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Text('${tree.zone} • Garden',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.textGrey)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _miniStat(Icons.water_drop_rounded,
                            '${tree.soilMoisture.toInt()}%', 'Soil Moisture'),
                      ),
                      Expanded(
                        child: _miniStat(Icons.thermostat_rounded,
                            '${tree.temperature.toInt()}°C', 'Temperature'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniStat(IconData icon, String value, String label) {
    return Row(
      children: [
        Icon(icon, size: 15, color: AppColors.primary),
        const SizedBox(width: 4),
        Flexible(
          child: Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textDark)),
        ),
      ],
    );
  }
}

/// صورة الشجرة، أو الـ fallback (تدرج + أيقونة) لو:
/// - مفيش imageUrl أصلًا
/// - الصورة لسه بتتحمّل (بيبان التدرج/الأيقونة بدل سبينر فاضي)
/// - التحميل فشل (رابط باظ / مفيش نت)
class _TreeImage extends StatelessWidget {
  final TreeModel tree;
  const _TreeImage({required this.tree});

  Widget _fallback() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primary.withOpacity(.85),
            AppColors.dark,
          ],
        ),
      ),
      child: Icon(treeIconFor(tree.species),
          color: Colors.white.withOpacity(.85), size: 44),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = tree.imageUrl;
    if (url == null || url.isEmpty) return _fallback();

    return Image.network(
      url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return _fallback();
      },
      errorBuilder: (context, error, stackTrace) => _fallback(),
    );
  }
}