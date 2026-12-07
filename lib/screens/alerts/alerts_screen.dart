import 'package:flutter/material.dart';
import '../../core/app_colors.dart';
import '../../data/mock_data.dart';
import '../../widgets/alert_card.dart';
import '../tree_details/tree_details_screen.dart';

/// كل التنبيهات + فلتر (الكل / غير مقروء) + الضغط يروح لتفاصيل الشجرة المتأثرة.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  String _filter = 'All'; // All | Unread

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;

    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final alerts = _filter == 'Unread'
            ? data.alerts.where((a) => !a.isRead).toList()
            : data.alerts;

        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: AppBar(title: const Text('Alerts')),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(
                  children: [
                    _chip('All', data.alerts.length),
                    const SizedBox(width: 10),
                    _chip('Unread', data.unreadAlerts.length),
                  ],
                ),
              ),
              Expanded(
                child: alerts.isEmpty
                    ? const Center(
                  child: Text('No alerts 🎉',
                      style: TextStyle(color: AppColors.textGrey)),
                )
                    : ListView(
                  padding:
                  const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  children: alerts
                      .map((a) => AlertCard(
                    alert: a,
                    onTap: () {
                      data.markAlertRead(a.id);
                      // 🚨 Alert → شاشة تفاصيل الشجرة المتأثرة
                      Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => TreeDetailsScreen(
                                treeId: a.treeId)),
                      );
                    },
                  ))
                      .toList(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _chip(String label, int count) {
    final active = label == _filter;
    return GestureDetector(
      onTap: () => setState(() => _filter = label),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.card,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text('$label ($count)',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : AppColors.textGrey)),
      ),
    );
  }
}
