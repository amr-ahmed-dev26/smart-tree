import 'package:flutter/foundation.dart';
import '../models/tree_model.dart';

/// `sensors` في آخر الـ enum عشان ترتيب باقي التابات يفضل زي ما هو.
/// (الموبايل بيستخدم أول 5 بس، الديسكتوب بيستخدم الكل.)
enum AppTab { home, trees, map, alerts, profile, sensors, reports, integration }

/// التحكم في تابات الـ RootShell من أي شاشة (Home مثلًا) من غير
/// Navigator.push — فالـ Bottom Navigation / السايدبار يفضل ظاهر دايمًا.
class AppNav {
  AppNav._();
  static final AppNav instance = AppNav._();

  final ValueNotifier<AppTab> tab = ValueNotifier(AppTab.home);

  final ValueNotifier<TreeStatus?> treesFilter = ValueNotifier(null);

  /// نص البحث العام (من الهيدر) بيروح للخريطة.
  final ValueNotifier<String> searchQuery = ValueNotifier('');

  /// أمر للخريطة تختار منطقة: id الكمبوند، أو '' = كل المناطق.
  /// الخريطة بتصفّره (null) بعد ما تنفّذه.
  final ValueNotifier<String?> compoundRequest = ValueNotifier(null);

  /// الكمبوند المختار فعلاً في الخريطة (للعرض في الهيدر). '' = كل المناطق.
  final ValueNotifier<String> activeCompoundId = ValueNotifier('');

  void goTo(AppTab target) => tab.value = target;

  void showTrees({TreeStatus? filter}) {
    treesFilter.value = filter;
    tab.value = AppTab.trees;
  }

  void search(String query) {
    searchQuery.value = query;
    if (query.trim().isNotEmpty) tab.value = AppTab.map;
  }

  void chooseCompound(String id) {
    compoundRequest.value = id;
    tab.value = AppTab.map;
  }
}