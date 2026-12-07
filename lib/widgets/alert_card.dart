import 'package:flutter/material.dart';
import '../core/app_colors.dart';
import '../core/time_format.dart';
import '../models/alert_model.dart';

Color alertColorFor(AlertSeverity severity) {
  switch (severity) {
    case AlertSeverity.critical:
      return AppColors.critical;
    case AlertSeverity.attention:
      return AppColors.attention;
    case AlertSeverity.info:
      return AppColors.moisture;
  }
}

IconData alertIconFor(AlertSeverity severity) {
  switch (severity) {
    case AlertSeverity.critical:
      return Icons.warning_rounded;
    case AlertSeverity.attention:
      return Icons.error_outline_rounded;
    case AlertSeverity.info:
      return Icons.info_outline_rounded;
  }
}

/// صف تنبيه مضغوط (بدون كارت) — بيتستخدم في Home.
class AlertRow extends StatelessWidget {
  final AlertModel alert;
  final VoidCallback onTap;
  const AlertRow({super.key, required this.alert, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = alertColorFor(alert.severity);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(alertIconFor(alert.severity), color: color, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(alert.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight:
                              alert.isRead ? FontWeight.w500 : FontWeight.w700,
                          color: AppColors.textDark)),
                  const SizedBox(height: 2),
                  Text('${alert.treeName} • ${timeAgo(alert.createdAt)}',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textGrey)),
                ],
              ),
            ),
            if (!alert.isRead)
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded,
                size: 20, color: AppColors.textGrey),
          ],
        ),
      ),
    );
  }
}

/// كارت تنبيه واحد — مستخدم في Home و Alerts screen.
class AlertCard extends StatelessWidget {
  final AlertModel alert;
  final VoidCallback onTap;

  const AlertCard({super.key, required this.alert, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = alertColorFor(alert.severity);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(.08),
          borderRadius: BorderRadius.circular(16),
          border: alert.isRead
              ? null
              : Border.all(color: color.withOpacity(.25)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(alertIconFor(alert.severity),
                  color: Colors.white, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(alert.treeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textDark)),
                      ),
                      if (!alert.isRead)
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(left: 6),
                          decoration: BoxDecoration(
                              color: color, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(alert.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12.5, color: AppColors.textGrey)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(timeAgo(alert.createdAt),
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textGrey)),
                const SizedBox(height: 6),
                const Icon(Icons.chevron_right_rounded,
                    size: 18, color: AppColors.textGrey),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
