import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/zalo_js_bridge.dart';
import '../state/app_controller.dart';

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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Zalo Web Monitor', style: TextStyle(fontSize: 17)),
            if (c.activeChatTitle.isNotEmpty)
              Text(
                'Đang mở: ${c.activeChatTitle}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Nghe tóm tắt thông minh mới nhất',
            icon: const Icon(Icons.record_voice_over),
            onPressed: () => c.speakLatestVoiceSummary(),
          ),
          IconButton(
            tooltip: 'Quét hội thoại & tin nhắn ngay',
            icon: c.isAnalyzing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.radar),
            onPressed: () => c.triggerScanNow(),
          ),
          IconButton(
            tooltip: 'Tải lại Zalo Web',
            icon: const Icon(Icons.refresh),
            onPressed: () => _webController?.reload(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_progress > 0 && _progress < 1.0)
            LinearProgressIndicator(value: _progress, minHeight: 2),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(
                url: WebUri('https://chat.zalo.me'),
              ),
              initialSettings: _buildSettings(),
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
                await controller.evaluateJavascript(
                    source: ZaloJsBridge.initScript);
                await widget.controller.triggerScanNow(silent: true);
              },
              onDownloadStartRequest: (controller, req) async {
                await widget.controller.handleDirectDownload(req);
              },
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Row(
              children: [
                Icon(
                  c.settings.autoScanEnabled
                      ? Icons.sync
                      : Icons.pause_circle_outline,
                  size: 16,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.statusLog,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: () => c.setTabIndex(1),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Chọn nhóm', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
