import 'package:flutter/material.dart';

import 'core/app_colors.dart';
import 'core/app_nav.dart';
import 'data/mock_data.dart';
import 'greensense_auth.dart' show LoginScreen;
import 'screens/alerts/alerts_screen.dart';
import 'screens/home/home_screen.dart';
import 'screens/home/web_overview_screen.dart';
import 'screens/irrigation/integration_screen.dart';
import 'screens/map/map_screen.dart';
import 'screens/profile/profile_screen.dart';
import 'screens/reports/reports_screen.dart';
import 'screens/sensor_details/sensors_list_screen.dart';
import 'screens/trees/trees_screen.dart';
import 'services/auth_service.dart';

/// الهيكل الرئيسي.
///  • الموبايل (< 900px): Bottom Navigation بـ 5 تابات.
///  • الديسكتوب (≥ 900px): شل واحد لكل الشاشات (هيدر + سايدبار)،
///    والخريطة (GIS) تاب جواه، مش شاشة كاملة منفصلة.
/// التنقل بين التابات بيتم عن طريق AppNav.instance.
class RootShell extends StatelessWidget {
  const RootShell({super.key});

  static const _mobileTabs = [
    AppTab.home,
    AppTab.trees,
    AppTab.map,
    AppTab.alerts,
    AppTab.profile,
  ];

  static const _mobileScreens = [
    HomeScreen(),
    TreesScreen(),
    MapScreen(),
    AlertsScreen(),
    ProfileScreen(),
  ];

  static int _mobileIndex(AppTab tab) {
    final i = _mobileTabs.indexOf(tab);
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final nav = AppNav.instance;

    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 900;
        return ValueListenableBuilder<AppTab>(
          valueListenable: nav.tab,
          builder: (context, tab, _) {
            if (desktop) return _DesktopShell(tab: tab, data: data, nav: nav);
            return Scaffold(
              body: IndexedStack(
                  index: _mobileIndex(tab), children: _mobileScreens),
              bottomNavigationBar: ListenableBuilder(
                listenable: data,
                builder: (context, _) {
                  final unread = data.unreadAlerts.isNotEmpty;
                  return BottomNavigationBar(
                    currentIndex: _mobileIndex(tab),
                    onTap: (i) => nav.goTo(_mobileTabs[i]),
                    type: BottomNavigationBarType.fixed,
                    backgroundColor: AppColors.card,
                    selectedItemColor: AppColors.primary,
                    unselectedItemColor: AppColors.textGrey,
                    showUnselectedLabels: true,
                    items: [
                      const BottomNavigationBarItem(
                          icon: Icon(Icons.home_rounded), label: 'Home'),
                      const BottomNavigationBarItem(
                          icon: Icon(Icons.park_rounded), label: 'Trees'),
                      const BottomNavigationBarItem(
                          icon: Icon(Icons.location_on_rounded), label: 'Map'),
                      BottomNavigationBarItem(
                        icon: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            const Icon(Icons.notifications_rounded),
                            if (unread)
                              Positioned(
                                top: -2,
                                right: -4,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                      color: AppColors.critical,
                                      shape: BoxShape.circle),
                                ),
                              ),
                          ],
                        ),
                        label: 'Alerts',
                      ),
                      const BottomNavigationBarItem(
                          icon: Icon(Icons.person_rounded), label: 'Profile'),
                    ],
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

// ═════════════════════════ الديسكتوب ═════════════════════════
const _kDeep = Color(0xFF092F27);
const _kSide = Color(0xFF082F27);
const _kAccent = Color(0xFF157F4B);
const _kLeaf = Color(0xFF72D868);

class _DesktopShell extends StatelessWidget {
  final AppTab tab;
  final AppData data;
  final AppNav nav;
  const _DesktopShell(
      {required this.tab, required this.data, required this.nav});

  // ترتيب الـ IndexedStack = ترتيب AppTab.values
  static const _pages = <Widget>[
    WebOverviewScreen(), // home
    TreesScreen(), // trees
    MapScreen(), // map
    AlertsScreen(), // alerts
    ProfileScreen(), // profile (Settings)
    SensorsListScreen(embedded: true), // sensors
    ReportsScreen(), // reports
    IntegrationScreen(), // integration
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(children: [
        _TopBar(data: data, nav: nav),
        Expanded(
          child: Row(children: [
            _Sidebar(tab: tab, data: data, nav: nav),
            Expanded(child: IndexedStack(index: tab.index, children: _pages)),
          ]),
        ),
      ]),
    );
  }
}

// ───────────────────────── الهيدر ─────────────────────────
class _TopBar extends StatefulWidget {
  final AppData data;
  final AppNav nav;
  const _TopBar({required this.data, required this.nav});

  @override
  State<_TopBar> createState() => _TopBarState();
}

class _TopBarState extends State<_TopBar> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.nav.searchQuery.addListener(_sync);
  }

  @override
  void dispose() {
    widget.nav.searchQuery.removeListener(_sync);
    _search.dispose();
    super.dispose();
  }

  void _sync() {
    final q = widget.nav.searchQuery.value;
    if (_search.text != q) _search.text = q;
  }

  Future<void> _logOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need to sign in again to see your data.'),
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
    final data = widget.data;
    final nav = widget.nav;
    return Container(
      height: 76,
      color: _kDeep,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: ListenableBuilder(
        listenable: data,
        builder: (context, _) {
          final name = data.userName;
          final initial = name.isEmpty ? '?' : name[0].toUpperCase();
          return Row(children: [
            const Icon(Icons.eco_rounded, color: _kLeaf, size: 40),
            const SizedBox(width: 12),
            const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('GreenSense',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800)),
                Text('Smart Green Spaces',
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
            const SizedBox(width: 40),
            // بحث عام: بيدوّر في الأشجار والسينسورات ويفتح الخريطة
            Expanded(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 560),
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: _pill(),
                child: Row(children: [
                  const Icon(Icons.search_rounded, color: Colors.white, size: 21),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _search,
                      onChanged: nav.search,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: 'Search trees, sensors, or IDs…',
                        hintStyle: TextStyle(color: Colors.white70),
                      ),
                    ),
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: nav.searchQuery,
                    builder: (_, q, __) => q.isEmpty
                        ? const SizedBox.shrink()
                        : InkWell(
                      onTap: () => nav.search(''),
                      child: const Icon(Icons.close_rounded,
                          color: Colors.white70, size: 19),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 18),
            _areaMenu(data, nav),
            const Spacer(),
            InkWell(
              onTap: () => nav.goTo(AppTab.alerts),
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Badge(
                  isLabelVisible: data.unreadAlerts.isNotEmpty,
                  label: Text('${data.unreadAlerts.length}'),
                  child: const Icon(Icons.notifications_none_rounded,
                      color: Colors.white, size: 27),
                ),
              ),
            ),
            const SizedBox(width: 18),
            PopupMenuButton<String>(
              tooltip: 'Account',
              onSelected: (v) {
                if (v == 'settings') nav.goTo(AppTab.profile);
                if (v == 'logout') _logOut();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'settings',
                  child: Row(children: [
                    Icon(Icons.settings_outlined, size: 20),
                    SizedBox(width: 10),
                    Text('Settings'),
                  ]),
                ),
                PopupMenuItem(
                  value: 'logout',
                  child: Row(children: [
                    Icon(Icons.logout_rounded, size: 20),
                    SizedBox(width: 10),
                    Text('Log out'),
                  ]),
                ),
              ],
              child: Row(children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: Colors.white,
                  child: Text(initial,
                      style: const TextStyle(
                          color: _kDeep,
                          fontWeight: FontWeight.w800,
                          fontSize: 18)),
                ),
                const SizedBox(width: 10),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 170),
                      child: Text(
                          '${data.role.label} · ${data.userEmail ?? 'Signed in'}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11.5)),
                    ),
                  ],
                ),
                const Icon(Icons.keyboard_arrow_down_rounded,
                    color: Colors.white70),
              ]),
            ),
          ]);
        },
      ),
    );
  }

  /// قايمة المناطق (الكمبوندات): بتفلتر الخريطة وتقرّب عليها.
  Widget _areaMenu(AppData data, AppNav nav) {
    return ValueListenableBuilder<String>(
      valueListenable: nav.activeCompoundId,
      builder: (context, activeId, _) {
        String label = 'All areas';
        for (final c in data.compounds) {
          if (c.id == activeId) label = c.name;
        }
        return PopupMenuButton<String>(
          tooltip: 'Choose area',
          onSelected: (v) => nav.chooseCompound(v == '__all__' ? '' : v),
          itemBuilder: (_) => [
            const PopupMenuItem(value: '__all__', child: Text('All areas')),
            for (final c in data.compounds)
              PopupMenuItem(value: c.id, child: Text(c.name)),
          ],
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: _pill(),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.location_on_rounded,
                  color: Colors.white, size: 20),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white),
            ]),
          ),
        );
      },
    );
  }

  BoxDecoration _pill() => BoxDecoration(
    color: const Color(0xFF0D3D33),
    borderRadius: BorderRadius.circular(26),
    border: Border.all(color: const Color(0xFF3FBF6B).withOpacity(.45)),
  );
}

// ───────────────────────── السايدبار ─────────────────────────
class _Sidebar extends StatelessWidget {
  final AppTab tab;
  final AppData data;
  final AppNav nav;
  const _Sidebar({required this.tab, required this.data, required this.nav});

  @override
  Widget build(BuildContext context) {
    const items = <(IconData, String, AppTab)>[
      (Icons.map_outlined, 'Map', AppTab.map),
      (Icons.grid_view_rounded, 'Dashboard', AppTab.home),
      (Icons.park_outlined, 'Trees', AppTab.trees),
      (Icons.sensors_rounded, 'Sensors', AppTab.sensors),
      (Icons.hub_outlined, 'Integration', AppTab.integration),
      (Icons.notifications_none_rounded, 'Alerts', AppTab.alerts),
      (Icons.assessment_outlined, 'Reports', AppTab.reports),
      (Icons.settings_outlined, 'Settings', AppTab.profile),
    ];
    return Container(
      width: 200,
      color: _kSide,
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
      child: ListenableBuilder(
        listenable: data,
        builder: (context, _) => Column(children: [
          for (final it in items)
            _SideItem(
              icon: it.$1,
              label: it.$2,
              selected: tab == it.$3,
              badge: it.$3 == AppTab.alerts ? data.unreadAlerts.length : 0,
              onTap: () => nav.goTo(it.$3),
            ),
          const Spacer(),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(.07),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(children: [
              Icon(
                data.cloudReady
                    ? Icons.cloud_done_rounded
                    : Icons.cloud_off_rounded,
                size: 19,
                color: data.cloudReady
                    ? const Color(0xFF65D59A)
                    : const Color(0xFFFFC857),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Tooltip(
                  message: data.cloudReady
                      ? 'Shared company data in Firestore'
                      : (data.cloudError ?? 'Not connected to Firestore'),
                  child: Text(
                    data.cloudReady ? 'Cloud connected' : 'Offline demo data',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final int badge;
  final bool isNew;
  final VoidCallback onTap;
  const _SideItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.badge,
    this.isNew = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: selected ? _kAccent : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          child: Row(children: [
            Icon(icon, color: Colors.white, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight:
                      selected ? FontWeight.w700 : FontWeight.w500)),
            ),
            if (isNew)
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                    color: const Color(0xFF72D868),
                    borderRadius: BorderRadius.circular(8)),
                child: const Text('New',
                    style: TextStyle(
                        color: Color(0xFF082F27),
                        fontSize: 10,
                        fontWeight: FontWeight.w800)),
              ),
            if (badge > 0)
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: const BoxDecoration(
                    color: Color(0xFFE67563), shape: BoxShape.circle),
                child: Text('$badge',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800)),
              ),
          ]),
        ),
      ),
    ),
  );
}