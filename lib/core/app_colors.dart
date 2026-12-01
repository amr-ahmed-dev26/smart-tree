import 'package:flutter/material.dart';
import '../models/tree_model.dart';

/// ألوان GreenSense الموحدة لكل التطبيق.
class AppColors {
  static const primary = Color(0xFF2E7D5B);
  static const dark = Color(0xFF1F5A42);
  static const bg = Color(0xFFF7F9F7);
  static const card = Colors.white;
  static const textDark = Color(0xFF17241E);
  static const textGrey = Color(0xFF6E8B7E);
  static const divider = Color(0xFFE4EEE8);

  // حالة الشجرة / التنبيه
  static const healthy = Color(0xFF2E9E4F);
  static const healthyBg = Color(0xFFE4F6E8);
  static const attention = Color(0xFFE2A93A);
  static const attentionBg = Color(0xFFFCF1DD);
  static const critical = Color(0xFFE05A4E);
  static const criticalBg = Color(0xFFFBE4E1);
  static const offline = Color(0xFF9AA8A2);
  static const offlineBg = Color(0xFFEDF1EF);

  // ألوان الحساسات
  static const moisture = Color(0xFF2A8FA0);
  static const temperature = Color(0xFF2E7D5B);
  static const water = Color(0xFF1F5A42);
  static const humidity = Color(0xFFE2A93A);

  static Color statusColor(TreeStatus status) {
    switch (status) {
      case TreeStatus.healthy:
        return healthy;
      case TreeStatus.attention:
        return attention;
      case TreeStatus.critical:
        return critical;
      case TreeStatus.offline:
        return offline;
    }
  }

  static Color statusBg(TreeStatus status) {
    switch (status) {
      case TreeStatus.healthy:
        return healthyBg;
      case TreeStatus.attention:
        return attentionBg;
      case TreeStatus.critical:
        return criticalBg;
      case TreeStatus.offline:
        return offlineBg;
    }
  }

  static String statusLabel(TreeStatus status) => status.label;
}
