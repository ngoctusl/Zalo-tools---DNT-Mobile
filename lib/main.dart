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

class _ZaloWatchAppState extends State<ZaloWatchApp> {
  final AppController _controller = AppController();

  @override
  void initState() {
    super.initState();
    _controller.init();
  }

  @override
  void dispose() {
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
              _controller.tasks.where((t) => !t.isCompleted).length;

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
                    child: const Icon(Icons.checklist_outlined),
                  ),
                  selectedIcon: const Icon(Icons.checklist),
                  label: 'Công việc',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.analytics_outlined),
                  selectedIcon: Icon(Icons.analytics),
                  label: 'Phân tích',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings),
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
