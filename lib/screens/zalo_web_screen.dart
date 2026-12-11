import 'dart:collection';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../app_version.dart';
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
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0068FF), Color(0xFF0EA5E9)],
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'v$kAppVersion',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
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
                          ? AppTheme.primary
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
            tooltip: 'Tải lại Zalo Web',
            icon: const Icon(Icons.refresh_rounded, size: 21),
            onPressed: () => _webController?.reload(),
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
            child: InAppWebView(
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
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: Colors.white,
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
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: () => c.setTabIndex(1),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primarySoft,
                    foregroundColor: AppTheme.primary,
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
