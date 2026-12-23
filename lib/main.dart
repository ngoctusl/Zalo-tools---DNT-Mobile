import 'dart:async';
import 'package:flutter/material.dart';
import 'app_version.dart';
import 'models/app_settings.dart';
import 'models/reminder_item.dart';
import 'screens/files_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/targets_screen.dart';
import 'screens/tasks_screen.dart';
import 'screens/zalo_web_screen.dart';
import 'screens/zalo_native_screen.dart';
import 'services/app_update_service.dart';
import 'state/app_controller.dart';
import 'theme/app_theme.dart';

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
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  bool _promptedPermissions = false;
  String? _promptedUpdateVersion;
  String? _dismissedUpdateBannerVersion;
  Timer? _autoUpdateTimer;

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
      _checkUpdateOnStartup();
      _autoUpdateTimer?.cancel();
      _autoUpdateTimer = Timer.periodic(
        const Duration(minutes: 3),
        (_) => AppUpdateService.instance.checkAndAutoDownloadInBackground(),
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.isAppInBackground = false;
      _controller.refreshPermissions();
      _controller.syncQuickControlsFromNative();
      _controller.drainNativeReplyLogs();
      _controller.syncTargetsFromPhoneNotifications();
      _controller.refreshAccessibilityStatus();
      _checkUpdateOnStartup();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _controller.isAppInBackground = true;
      if (_controller.settings.autoPauseZaloWeb &&
          !_controller.settings.pauseZaloWebForPhoneNotif &&
          !_controller.isBackgroundWakeActive) {
        _controller.setPauseZaloWebForPhoneNotif(true);
      }
    }
  }

  Future<void> _checkUpdateOnStartup() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    final ready =
        await AppUpdateService.instance.checkAndAutoDownloadInBackground();
    if (!mounted || ready == null || !ready.info.hasUpdate) return;
    if (_promptedUpdateVersion == ready.info.latestVersion) return;
    _promptedUpdateVersion = ready.info.latestVersion;
    // Hiển thị hộp thoại cập nhật (1 lần cho mỗi phiên bản mới) để người dùng bấm Cài đặt ngay
    final navCtx = _navKey.currentContext;
    if (navCtx != null && navCtx.mounted) {
      await AppUpdateService.showUpdateDialog(
        navCtx,
        ready.info,
        preDownloadedPath: ready.downloadedApkPath,
      );
    }
  }

  @override
  void dispose() {
    _autoUpdateTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  ThemeMode _resolveThemeMode(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.light:
        return ThemeMode.light;
      case AppThemeMode.dark:
        return ThemeMode.dark;
      case AppThemeMode.system:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final effectiveThemeMode =
            _resolveThemeMode(_controller.settings.themeMode);
        final platformBrightness =
            MediaQuery.maybePlatformBrightnessOf(context) ?? Brightness.light;
        final resolvedBrightness = effectiveThemeMode == ThemeMode.dark
            ? Brightness.dark
            : (effectiveThemeMode == ThemeMode.light
                ? Brightness.light
                : platformBrightness);
        AppTheme.syncBrightness(resolvedBrightness);

        return MaterialApp(
          navigatorKey: _navKey,
          title: 'Zalo Tools - DNT',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: effectiveThemeMode,
          builder: (context, child) {
            AppTheme.syncBrightness(Theme.of(context).brightness);
            return child ?? const SizedBox.shrink();
          },
          home: Builder(
            builder: (context) {
              AppTheme.syncBrightness(Theme.of(context).brightness);
              if (!_controller.isInitialized) {
                return Scaffold(
                  backgroundColor: AppTheme.background,
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.primary.withValues(alpha: 0.28),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(22),
                            child: Image.asset(
                              'assets/icon/app_icon.png',
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Zalo Tools - DNT',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 2),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF0068FF), Color(0xFF0EA5E9)],
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'Phiên bản v$kAppVersion',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Đang khởi tạo trợ lý công việc & báo thức...',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final monitoredCount =
                  _controller.targets.where((t) => t.isMonitored).length;
              final pendingTasksCount =
                  _controller.tasks.where((t) => !t.isClosed).length +
                      _controller.reminders
                          .where((r) =>
                              r.status == ReminderStatus.active && r.enabled)
                          .length;
              final unreadNotifs = _controller.unreadNotificationCount;
              final missingPerms = _controller.permissions.missingCount;

              final isBusy = _controller.isBusyLoading;
              final loadingText = _controller.activeLoadingLabel;

              return Scaffold(
                body: Column(
                  children: [
                    Expanded(
                      child: IndexedStack(
                        index: _controller.currentTabIndex,
                        children: [
                          ZaloWebScreen(controller: _controller),
                          ZaloNativeScreen(controller: _controller),
                          TargetsScreen(controller: _controller),
                          TasksScreen(controller: _controller),
                          FilesScreen(controller: _controller),
                          NotificationsScreen(controller: _controller),
                          SettingsScreen(controller: _controller),
                        ],
                      ),
                    ),
                    ValueListenableBuilder<AppUpdateDownloadState>(
                      valueListenable: AppUpdateService.instance.downloadState,
                      builder: (ctx, ds, _) {
                        final cachedInfo = AppUpdateService.instance.lastCheckedInfo;
                        final showDownloading = ds.isDownloading && ds.version.isNotEmpty;
                        final showReady = !ds.isDownloading &&
                            ds.downloadedPath != null &&
                            ds.downloadedPath!.isNotEmpty &&
                            ds.version.isNotEmpty &&
                            _dismissedUpdateBannerVersion != ds.version;
                        if (!showDownloading && !showReady) {
                          return const SizedBox.shrink();
                        }
                        return Material(
                          color: showReady
                              ? const Color(0xFF065F46)
                              : const Color(0xFF1E3A8A),
                          child: InkWell(
                            onTap: () async {
                              if (showReady && ds.downloadedPath != null) {
                                final navCtx = _navKey.currentContext;
                                if (cachedInfo != null &&
                                    navCtx != null &&
                                    navCtx.mounted) {
                                  await AppUpdateService.showUpdateDialog(
                                    navCtx,
                                    cachedInfo,
                                    preDownloadedPath: ds.downloadedPath,
                                  );
                                } else {
                                  await AppUpdateService.instance
                                      .installApk(ds.downloadedPath!);
                                }
                              } else if (cachedInfo != null) {
                                final navCtx = _navKey.currentContext;
                                if (navCtx != null && navCtx.mounted) {
                                  await AppUpdateService.showUpdateDialog(
                                    navCtx,
                                    cachedInfo,
                                    preDownloadedPath: ds.downloadedPath,
                                  );
                                }
                              }
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 7),
                                  child: Row(
                                    children: [
                                      Icon(
                                        showReady
                                            ? Icons.system_update_rounded
                                            : Icons.downloading_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          showReady
                                              ? 'Đã tự động tải xong v${ds.version} • Chạm để cài đặt ngay'
                                              : 'Đang tự động tải bản mới v${ds.version}${ds.percent != null ? ' (${ds.percent}%)' : '...'}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (showReady)
                                        InkWell(
                                          onTap: () => setState(() {
                                            _dismissedUpdateBannerVersion =
                                                ds.version;
                                          }),
                                          child: const Padding(
                                            padding: EdgeInsets.all(2),
                                            child: Icon(Icons.close_rounded,
                                                color: Colors.white70, size: 17),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (showDownloading)
                                  LinearProgressIndicator(
                                    value: ds.progress,
                                    minHeight: 2.5,
                                    backgroundColor: Colors.white24,
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(
                                            Colors.white),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      child: isBusy
                          ? Container(
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: AppTheme.primarySoft,
                                border: Border(
                                  top: BorderSide(
                                    color: AppTheme.border,
                                    width: 1,
                                  ),
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const LinearProgressIndicator(
                                    minHeight: 2.2,
                                    backgroundColor: Colors.transparent,
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 6),
                                    child: Row(
                                      children: [
                                        const SizedBox(
                                          width: 13,
                                          height: 13,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                        const SizedBox(width: 9),
                                        Expanded(
                                          child: Text(
                                            loadingText.isNotEmpty
                                                ? loadingText
                                                : 'Đang tải...',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: AppTheme.primaryAdaptive,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
                bottomNavigationBar: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    border: Border(
                      top: BorderSide(color: AppTheme.border, width: 1),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: NavigationBarTheme(
                      data: NavigationBarThemeData(
                        backgroundColor: AppTheme.surface,
                        indicatorColor: AppTheme.primarySoft,
                        height: 62,
                        labelBehavior:
                            NavigationDestinationLabelBehavior.alwaysShow,
                        labelTextStyle:
                            WidgetStateProperty.resolveWith((states) {
                          final selected =
                              states.contains(WidgetState.selected);
                          return TextStyle(
                            fontSize: 9.2,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected
                                ? AppTheme.primaryAdaptive
                                : AppTheme.textSecondary,
                            overflow: TextOverflow.ellipsis,
                          );
                        }),
                        iconTheme: WidgetStateProperty.resolveWith((states) {
                          final selected =
                              states.contains(WidgetState.selected);
                          return IconThemeData(
                            color: selected
                                ? AppTheme.primaryAdaptive
                                : AppTheme.textSecondary,
                            size: 20,
                          );
                        }),
                      ),
                      child: NavigationBar(
                        selectedIndex: _controller.currentTabIndex,
                        onDestinationSelected: _controller.setTabIndex,
                        destinations: [
                          const NavigationDestination(
                            icon: Icon(Icons.chat_bubble_outline_rounded),
                            selectedIcon: Icon(Icons.chat_bubble_rounded),
                            label: 'Zalo Web',
                          ),
                          const NavigationDestination(
                            icon: Icon(Icons.phone_android_outlined),
                            selectedIcon: Icon(Icons.phone_android_rounded),
                            label: 'Zalo App',
                          ),
                          NavigationDestination(
                            icon: Badge(
                              isLabelVisible: monitoredCount > 0,
                              label: Text('$monitoredCount'),
                              child: const Icon(Icons.groups_outlined),
                            ),
                            selectedIcon: Badge(
                              isLabelVisible: monitoredCount > 0,
                              label: Text('$monitoredCount'),
                              child: const Icon(Icons.groups_rounded),
                            ),
                            label: 'Theo dõi',
                          ),
                          NavigationDestination(
                            icon: Badge(
                              isLabelVisible: pendingTasksCount > 0,
                              label: Text('$pendingTasksCount'),
                              child: const Icon(Icons.task_alt_outlined),
                            ),
                            selectedIcon: Badge(
                              isLabelVisible: pendingTasksCount > 0,
                              label: Text('$pendingTasksCount'),
                              child: const Icon(Icons.task_alt_rounded),
                            ),
                            label: 'Việc & Hẹn',
                          ),
                          const NavigationDestination(
                            icon: Icon(Icons.auto_stories_outlined),
                            selectedIcon: Icon(Icons.auto_stories_rounded),
                            label: 'Phân tích',
                          ),
                          NavigationDestination(
                            icon: Badge(
                              isLabelVisible: unreadNotifs > 0,
                              label: Text('$unreadNotifs'),
                              child: const Icon(Icons.notifications_outlined),
                            ),
                            selectedIcon: Badge(
                              isLabelVisible: unreadNotifs > 0,
                              label: Text('$unreadNotifs'),
                              child: const Icon(Icons.notifications_rounded),
                            ),
                            label: 'Thông báo',
                          ),
                          NavigationDestination(
                            icon: Badge(
                              isLabelVisible: missingPerms > 0,
                              label: Text('$missingPerms'),
                              child: const Icon(Icons.tune_outlined),
                            ),
                            selectedIcon: Badge(
                              isLabelVisible: missingPerms > 0,
                              label: Text('$missingPerms'),
                              child: const Icon(Icons.tune_rounded),
                            ),
                            label: 'Cài đặt',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
