import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../services/zalo_js_bridge.dart';
import '../state/app_controller.dart';

class ZaloWebScreen extends StatefulWidget {
  final AppController controller;

  const ZaloWebScreen({super.key, required this.controller});

  @override
  State<ZaloWebScreen> createState() => _ZaloWebScreenState();
}

class _ZaloWebScreenState extends State<ZaloWebScreen> {
  late final WebViewController _webController;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'ZaloBridge',
        onMessageReceived: (JavaScriptMessage message) {
          widget.controller.handleJsMessage(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (_) async {
            if (mounted) setState(() => _isLoading = false);
            await _webController.runJavaScript(ZaloJsBridge.initScript);
            await widget.controller.triggerScanNow(silent: true);
          },
        ),
      );

    if (widget.controller.settings.useDesktopUserAgent) {
      _webController.setUserAgent(ZaloJsBridge.desktopUserAgent);
    }
    _webController.loadRequest(Uri.parse('https://chat.zalo.me'));
    widget.controller.attachWebView(_webController);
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
            onPressed: () => _webController.reload(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isLoading) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: WebViewWidget(controller: _webController)),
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
