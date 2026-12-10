import 'package:flutter/material.dart';
import 'screens/files_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/targets_screen.dart';
import 'screens/tasks_screen.dart';
import 'screens/zalo_web_screen.dart';
import 'state/app_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ZaloWatchApp());
}

class ZaloWatchApp extends StatefulWidget {
  const ZaloWatchApp({super.key});

  @override
  State<ZaloWatchApp> createState() => _ZaloWatchAppState();
}

class _ZaloWatchAppState extends State<ZaloWatchApp>
    with WidgetsBindingObserver {
  final AppController _controller = AppController();
  bool _promptedPermissions = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.init().then((_) {
      if (mounted &&
          !_promptedPermissions &&
          !_controller.permissions.allCriticalGranted) {
        _promptedPermissions = true;
        _controller.requestAllPermissions();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.refreshPermissions();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Zalo tools - DNT-Mobile',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF0068FF),
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      home: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          if (!_controller.isInitialized) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          final monitoredCount =
              _controller.targets.where((t) => t.isMonitored).length;
          final pendingTasksCount =
              _controller.tasks.where((t) => !t.isCompleted).length +
                  _controller.reminders.where((r) => r.enabled).length;
          final missingPerms = _controller.permissions.missingCount;

          return Scaffold(
            body: IndexedStack(
              index: _controller.currentTabIndex,
              children: [
                ZaloWebScreen(controller: _controller),
                TargetsScreen(controller: _controller),
                TasksScreen(controller: _controller),
                FilesScreen(controller: _controller),
                SettingsScreen(controller: _controller),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _controller.currentTabIndex,
              onDestinationSelected: _controller.setTabIndex,
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.chat_outlined),
                  selectedIcon: Icon(Icons.chat),
                  label: 'Zalo Web',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: monitoredCount > 0,
                    label: Text('$monitoredCount'),
                    child: const Icon(Icons.groups_outlined),
                  ),
                  selectedIcon: const Icon(Icons.groups),
                  label: 'Theo dõi',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: pendingTasksCount > 0,
                    label: Text('$pendingTasksCount'),
                    child: const Icon(Icons.alarm_on_outlined),
                  ),
                  selectedIcon: const Icon(Icons.alarm_on),
                  label: 'Việc & Hẹn',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.analytics_outlined),
                  selectedIcon: Icon(Icons.analytics),
                  label: 'Phân tích',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: missingPerms > 0,
                    label: Text('$missingPerms'),
                    child: const Icon(Icons.settings_outlined),
                  ),
                  selectedIcon: const Icon(Icons.settings),
                  label: 'Cài đặt',
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
