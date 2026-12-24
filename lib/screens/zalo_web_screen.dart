import 'dart:collection';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../app_version.dart';
import '../services/app_update_service.dart';
import '../services/zalo_js_bridge.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

class ZaloWebScreen extends StatefulWidget {
  final AppController controller;

  const ZaloWebScreen({super.key, required this.controller});

  @override
  State<ZaloWebScreen> createState() => _ZaloWebScreenState();
}

class _ZaloWebScreenState extends State<ZaloWebScreen> {
  InAppWebViewController? _webController;
  double _progress = 0.0;
  bool _checkingUpdateBadge = false;

  Future<void> _onTapVersionBadge() async {
    if (_checkingUpdateBadge) return;
    final svc = AppUpdateService.instance;
    final cached = svc.lastCheckedInfo;
    final ds = svc.downloadState.value;

    // Nếu đang tải nền hoặc đã tải sẵn bản mới -> mở ngay hộp thoại cập nhật
    if (cached != null &&
        cached.hasUpdate &&
        (ds.isDownloading ||
            (ds.downloadedPath != null && ds.version == cached.latestVersion))) {
      await AppUpdateService.showUpdateDialog(
        context,
        cached,
        preDownloadedPath: ds.downloadedPath,
      );
      return;
    }

    setState(() => _checkingUpdateBadge = true);
    final res = await svc.checkForUpdate(useEtag: false);
    if (!mounted) return;
    setState(() => _checkingUpdateBadge = false);

    if (!res.isSuccess || res.info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.errorMessage ?? 'Không thể kiểm tra cập nhật lúc này.',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    final info = res.info!;
    if (!info.hasUpdate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bạn đang dùng phiên bản mới nhất (v$kAppVersion).'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final readyPath = await svc.getDownloadedApkPath(
      info.latestVersion,
      expectedSize: info.apkSizeBytes,
      expectedSha256: info.apkSha256,
    );
    if (!mounted) return;
    if (readyPath == null && info.hasApkAsset) {
      svc.startSharedDownload(info, notifyWhenDone: true);
    }
    await AppUpdateService.showUpdateDialog(
      context,
      info,
      preDownloadedPath: readyPath,
    );
  }

  InAppWebViewSettings _buildSettings() {
    final useDesktop = widget.controller.settings.useDesktopUserAgent;
    return InAppWebViewSettings(
      javaScriptEnabled: true,
      domStorageEnabled: true,
      databaseEnabled: true,
      useWideViewPort: true,
      loadWithOverviewMode: true,
      supportZoom: true,
      builtInZoomControls: true,
      displayZoomControls: false,
      thirdPartyCookiesEnabled: true,
      mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
      allowFileAccessFromFileURLs: true,
      allowUniversalAccessFromFileURLs: true,
      allowsInlineMediaPlayback: true,
      mediaPlaybackRequiresUserGesture: false,
      javaScriptCanOpenWindowsAutomatically: true,
      supportMultipleWindows: false,
      useOnDownloadStart: true,
      preferredContentMode: useDesktop
          ? UserPreferredContentMode.DESKTOP
          : UserPreferredContentMode.RECOMMENDED,
      userAgent: useDesktop ? ZaloJsBridge.desktopUserAgent : null,
    );
  }

  UnmodifiableListView<UserScript> _buildUserScripts() {
    final scripts = <UserScript>[];
    if (widget.controller.settings.keepPhoneZaloNotifications) {
      scripts.add(
        UserScript(
          source: ZaloJsBridge.keepPhoneNotifStartScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      );
    }
    return UnmodifiableListView(scripts);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 36,
                height: 36,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Flexible(
                        child: Text(
                          'Zalo Web',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ValueListenableBuilder<AppUpdateDownloadState>(
                        valueListenable:
                            AppUpdateService.instance.downloadState,
                        builder: (context, ds, _) {
                          final cached =
                              AppUpdateService.instance.lastCheckedInfo;
                          final isDl = ds.isDownloading;
                          final isReady = !isDl &&
                              ds.downloadedPath != null &&
                              cached?.hasUpdate == true &&
                              ds.version == cached?.latestVersion;
                          final pct = ds.percent;
                          final label = _checkingUpdateBadge
                              ? 'v$kAppVersion'
                              : isDl
                                  ? (pct != null ? '$pct%' : 'Đang tải')
                                  : isReady
                                      ? 'Cập nhật!'
                                      : 'v$kAppVersion';
                          final colors = isReady
                              ? const [Color(0xFF16A34A), Color(0xFF22C55E)]
                              : const [Color(0xFF0068FF), Color(0xFF0EA5E9)];
                          return Tooltip(
                            message: 'Chạm để kiểm tra & cập nhật phiên bản',
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: _onTapVersionBadge,
                                borderRadius: BorderRadius.circular(12),
                                child: Ink(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(colors: colors),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_checkingUpdateBadge || isDl) ...[
                                        const SizedBox(
                                          width: 11,
                                          height: 11,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 1.8,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                      ] else if (isReady) ...[
                                        const Icon(
                                          Icons.system_update_rounded,
                                          size: 13,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 4),
                                      ],
                                      Text(
                                        label,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  Text(
                    c.activeChatTitle.isNotEmpty
                        ? c.activeChatTitle
                        : 'Chạm nhóm để theo dõi tự động',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: c.activeChatTitle.isNotEmpty
                          ? AppTheme.primaryAdaptive
                          : AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Nghe tóm tắt thông minh mới nhất',
            icon: const Icon(Icons.record_voice_over_rounded, size: 21),
            onPressed: () => c.speakLatestVoiceSummary(),
          ),
          IconButton(
            tooltip: 'Quét hội thoại & tin nhắn ngay',
            icon: c.isAnalyzing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.radar_rounded, size: 21),
            onPressed: () => c.triggerScanNow(),
          ),
          IconButton(
            tooltip: c.settings.pauseZaloWebForPhoneNotif
                ? 'Mở lại Zalo Web'
                : 'Tải lại Zalo Web',
            icon: const Icon(Icons.refresh_rounded, size: 21),
            onPressed: () {
              if (c.settings.pauseZaloWebForPhoneNotif) {
                c.setPauseZaloWebForPhoneNotif(false);
              } else {
                _webController?.reload();
              }
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: AppTheme.border),
        ),
      ),
      body: Column(
        children: [
          if (_progress > 0 && _progress < 1.0)
            LinearProgressIndicator(
              value: _progress,
              minHeight: 2.5,
              backgroundColor: AppTheme.primarySoft,
            ),
          Expanded(
            child: c.settings.pauseZaloWebForPhoneNotif
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primarySoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.notifications_active_rounded,
                                    color: AppTheme.primaryAdaptive,
                                    size: 24,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Đã ngắt Zalo Web (Không chiếm thông báo ĐT)',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14.5,
                                        ),
                                      ),
                                      SizedBox(height: 2),
                                      Text(
                                        'Zalo điện thoại nhận 100% thông báo như bình thường; app đọc & tự trả lời trực tiếp qua Zalo máy kể cả khi khóa màn hình.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (!c.permissions.notificationListenerGranted) ...[
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppTheme.softTint(const Color(0xFFFFF7ED)),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: AppTheme.isDark ? const Color(0xFF9A3412) : const Color(0xFFFDBA74)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.warning_amber_rounded,
                                        color: Color(0xFFEA580C), size: 20),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Cần cấp quyền "Đọc thông báo" để nhận tin & tự trả lời ở màn hình khóa.',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.onSoftOrange),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    FilledButton(
                                      onPressed: () => c.requestSinglePermission(
                                          'notification_listener'),
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFFEA580C),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        minimumSize: const Size(0, 32),
                                      ),
                                      child: const Text('Cấp quyền',
                                          style: TextStyle(fontSize: 12)),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const Divider(height: 22),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: const Text(
                                'Nhận thông báo Zalo máy (kể cả màn hình khóa)',
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600),
                              ),
                              subtitle: const Text(
                                'Đọc tin từ các nhóm đang theo dõi và tự đặt lịch hẹn',
                                style: TextStyle(fontSize: 12),
                              ),
                              value: c.settings.phoneNotifListenerEnabled,
                              onChanged: (v) =>
                                  c.setPhoneNotifListenerEnabled(v),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: const Text(
                                'Tự động trả lời bằng AI (kể cả màn hình khóa)',
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600),
                              ),
                              subtitle: const Text(
                                'Trả lời trực tiếp qua Quick Reply của Zalo điện thoại',
                                style: TextStyle(fontSize: 12),
                              ),
                              value: c.settings.lockScreenAutoReplyEnabled,
                              onChanged: (v) =>
                                  c.setLockScreenAutoReplyEnabled(v),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: const Text(
                                'Tự động ngắt Zalo Web',
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                c.settings.autoPauseZaloWeb
                                    ? 'Tự ngắt khi rời tab Zalo Web hoặc ẩn app để giữ 100% thông báo ĐT'
                                    : 'Đang tắt — Zalo Web sẽ giữ kết nối khi chuyển tab hoặc ẩn app',
                                style: const TextStyle(fontSize: 12),
                              ),
                              value: c.settings.autoPauseZaloWeb,
                              onChanged: (v) => c.setAutoPauseZaloWeb(v),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    c.setPauseZaloWebForPhoneNotif(false),
                                icon: const Icon(Icons.open_in_browser_rounded,
                                    size: 18),
                                label: const Text(
                                    'Mở lại Zalo Web (khi cần chọn nhóm / tải file)'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : InAppWebView(
              initialUrlRequest: URLRequest(
                url: WebUri('https://chat.zalo.me'),
              ),
              initialSettings: _buildSettings(),
              initialUserScripts: _buildUserScripts(),
              onWebViewCreated: (controller) {
                _webController = controller;
                controller.addJavaScriptHandler(
                  handlerName: 'ZaloBridge',
                  callback: (args) {
                    if (args.isNotEmpty) {
                      widget.controller.handleJsMessage(args.first.toString());
                    }
                    return null;
                  },
                );
                widget.controller.attachWebView(controller);
              },
              onProgressChanged: (controller, progress) {
                if (mounted) {
                  setState(() => _progress = progress / 100.0);
                }
              },
              onLoadStop: (controller, url) async {
                if (mounted) setState(() => _progress = 1.0);
                if (widget.controller.settings.keepPhoneZaloNotifications) {
                  await controller.evaluateJavascript(
                      source: ZaloJsBridge.keepPhoneNotifStartScript);
                }
                await controller.evaluateJavascript(
                    source: ZaloJsBridge.initScript);
                await widget.controller.onWebViewPageReady();
                await widget.controller.triggerScanNow(silent: true);
                Future.delayed(const Duration(seconds: 2), () {
                  if (mounted) {
                    widget.controller.triggerScanNow(silent: true);
                  }
                });
                Future.delayed(const Duration(seconds: 5), () {
                  if (mounted) {
                    widget.controller.triggerScanNow(silent: true);
                  }
                });
              },
              onDownloadStartRequest: (controller, req) async {
                await widget.controller.handleDirectDownload(req);
              },
            ),
          ),
          if (!c.settings.pauseZaloWebForPhoneNotif)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.softTint(const Color(0xFFF8FAFC)),
                border: Border(top: BorderSide(color: AppTheme.border)),
              ),
              child: Row(
                children: [
                  Icon(
                    c.settings.autoPauseZaloWeb
                        ? Icons.power_settings_new_rounded
                        : Icons.link_rounded,
                    size: 15,
                    color: c.settings.autoPauseZaloWeb
                        ? AppTheme.primaryAdaptive
                        : AppTheme.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      c.settings.autoPauseZaloWeb
                          ? 'Tự động ngắt Zalo Web khi rời tab / ẩn app'
                          : 'Giữ Zalo Web chạy nền (không tự ngắt)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 28,
                    child: Switch.adaptive(
                      value: c.settings.autoPauseZaloWeb,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onChanged: (v) => c.setAutoPauseZaloWeb(v),
                    ),
                  ),
                ],
              ),
            ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border(top: BorderSide(color: AppTheme.border)),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.isAnalyzing
                        ? AppTheme.warning
                        : (c.settings.autoScanEnabled
                            ? AppTheme.success
                            : AppTheme.textSecondary),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.statusLog,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => c.setPauseZaloWebForPhoneNotif(
                      !c.settings.pauseZaloWebForPhoneNotif),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.settings.pauseZaloWebForPhoneNotif
                        ? AppTheme.success
                        : AppTheme.danger,
                    side: BorderSide(
                      color: c.settings.pauseZaloWebForPhoneNotif
                          ? AppTheme.success
                          : AppTheme.danger.withValues(alpha: 0.45),
                    ),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    c.settings.pauseZaloWebForPhoneNotif
                        ? 'Bật Web'
                        : 'Ngắt Web',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton.tonal(
                  onPressed: () => c.setTabIndex(2),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primarySoft,
                    foregroundColor: AppTheme.primaryAdaptive,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text(
                    'Chọn nhóm',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
