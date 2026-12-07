import 'package:flutter/material.dart';
import '../../core/app_colors.dart';
import '../../data/mock_data.dart';
import '../../greensense_auth.dart' show LoginScreen;
import '../../services/auth_service.dart';

/// بروفايل المستخدم + إعدادات سريعة (كل سويتش Functional محليًا).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _pushNotifications = true;
  bool _emailAlerts = false;
  bool _darkMode = false;

  @override
  void initState() {
    super.initState();
    final data = AppData.instance;
    _pushNotifications = data.pushNotifications;
    _emailAlerts = data.emailAlerts;
    _darkMode = data.darkMode;
  }

  Future<void> _logOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need to sign in again to see your trees.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Log out')),
        ],
      ),
    );
    if (ok != true) return;
    await AuthService.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Column(
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: AppColors.healthyBg,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.primary, width: 2),
                  ),
                  child: const Icon(Icons.person_rounded,
                      size: 44, color: AppColors.dark),
                ),
                const SizedBox(height: 12),
                Text(data.userName,
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark)),
                Text(data.userEmail ?? 'GreenSense Member',
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.textGrey)),
              ],
            ),
          ),
          const SizedBox(height: 26),
          Row(
            children: [
              Expanded(
                  child: _statBox('${data.trees.length}', 'Total Trees')),
              const SizedBox(width: 12),
              Expanded(child: _statBox('${data.healthyCount}', 'Healthy')),
              const SizedBox(width: 12),
              Expanded(
                  child: _statBox(
                      '${data.unreadAlerts.length}', 'Alerts')),
            ],
          ),
          const SizedBox(height: 26),
          const Text('Notifications',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark)),
          const SizedBox(height: 10),
          _settingsCard([
            _switchTile('Push Notifications', Icons.notifications_none_rounded,
                _pushNotifications,
                    (v) { setState(() => _pushNotifications = v); data.saveProfileSettings(push: v); }),
            _switchTile('Email Alerts', Icons.mail_outline_rounded,
                _emailAlerts, (v) { setState(() => _emailAlerts = v); data.saveProfileSettings(email: v); }),
          ]),
          const SizedBox(height: 22),
          const Text('App',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark)),
          const SizedBox(height: 10),
          _settingsCard([
            _switchTile('Dark Mode', Icons.dark_mode_outlined, _darkMode,
                    (v) { setState(() => _darkMode = v); data.saveProfileSettings(dark: v); }),
            _navTile('Units & Measurements', Icons.straighten_rounded, () => _units(data)),
            _navTile('Help & Support', Icons.help_outline_rounded, _help),
            _navTile('About GreenSense', Icons.info_outline_rounded, _about),
          ]),
          const SizedBox(height: 22),
          GestureDetector(
            onTap: _logOut,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.criticalBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Text('Log Out',
                  style: TextStyle(
                      color: AppColors.critical, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _units(AppData data) async {
    final imperial = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Units & Measurements'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        RadioListTile<bool>(value: false, groupValue: data.useImperialUnits, onChanged: (v) => Navigator.pop(ctx, v), title: const Text('Metric (°C, metres)')),
        RadioListTile<bool>(value: true, groupValue: data.useImperialUnits, onChanged: (v) => Navigator.pop(ctx, v), title: const Text('Imperial (°F, feet)')),
      ]),
    ));
    if (imperial != null) data.saveProfileSettings(imperial: imperial);
  }

  void _help() => showDialog(context: context, builder: (ctx) => AlertDialog(title: const Text('Help & Support'), content: const Text('1. Add a compound or irrigation zone.\n2. Add sensor nodes inside the zone.\n3. Live readings update the dashboard, map, recommendations and alerts.\n\nFor the demo, simulated nodes are clearly labelled.'), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))]));

  void _about() => showDialog(context: context, builder: (ctx) => AlertDialog(title: const Text('About GreenSense'), content: const Text('GreenSense is a smart tree monitoring and irrigation system.\n\nVersion 1.0.0\nBuilt with Flutter and Firebase.'), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))]));

  Widget _statBox(String value, String label) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      children: [
        Text(value,
            style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textDark)),
        const SizedBox(height: 2),
        Text(label,
            style:
            const TextStyle(fontSize: 11.5, color: AppColors.textGrey)),
      ],
    ),
  );

  Widget _settingsCard(List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(children: children),
  );

  Widget _switchTile(
      String label, IconData icon, bool value, ValueChanged<bool> onChanged) {
    return ListTile(
      leading: Icon(icon, color: AppColors.primary),
      title: Text(label,
          style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              color: AppColors.textDark)),
      trailing: Switch(
          value: value, activeColor: AppColors.primary, onChanged: onChanged),
    );
  }

  Widget _navTile(String label, IconData icon, VoidCallback onTap) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: AppColors.primary),
      title: Text(label,
          style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              color: AppColors.textDark)),
      trailing:
      const Icon(Icons.chevron_right_rounded, color: AppColors.textGrey),
    );
  }
}
