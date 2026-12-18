import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

class WebLinkInspectionResult {
  final bool ok;
  final String url;
  final String title;
  final String textExcerpt;
  final Uint8List? screenshotBytes;
  final String error;

  const WebLinkInspectionResult({
    required this.ok,
    required this.url,
    this.title = '',
    this.textExcerpt = '',
    this.screenshotBytes,
    this.error = '',
  });
}

/// Mở ngầm đường link bằng HeadlessInAppWebView, đọc tiêu đề + nội dung trang
/// (DOM innerText + meta description) và chụp ảnh màn hình nếu trang ít chữ/nhiều ảnh
/// để AI phân tích chính xác nội dung đường link gửi trong Zalo.
class WebLinkInspectorService {
  WebLinkInspectorService._();
  static final WebLinkInspectorService instance = WebLinkInspectorService._();

  static final RegExp _urlRegex = RegExp(
    r'https?://[^\s<>"\x27\)\]]+',
    caseSensitive: false,
  );

  static List<String> extractInspectableUrls(String text) {
    final found = <String>[];
    final seen = <String>{};
    for (final m in _urlRegex.allMatches(text)) {
      var u = (m.group(0) ?? '').trim();
      u = u.replaceAll(RegExp(r'[.,;:!?]+$'), '');
      if (u.length < 10) continue;
      final low = u.toLowerCase();
      // Bỏ qua các link tệp/ảnh CDN nội bộ của Zalo vì đã có luồng tải tệp riêng
      if (low.contains('zdn.vn') ||
          low.contains('chat.zalo.me') ||
          RegExp(r'\.(jpg|jpeg|png|gif|webp|mp4|mov|m4a|aac|mp3|ogg|pdf|docx|xlsx|zip)(\?|$)')
              .hasMatch(low)) {
        continue;
      }
      if (seen.add(u)) {
        found.add(u);
      }
    }
    return found;
  }

  Future<WebLinkInspectionResult> inspectUrl(
    String url, {
    Duration timeout = const Duration(seconds: 12),
    bool forceScreenshot = false,
  }) async {
    HeadlessInAppWebView? headless;
    final loadedCompleter = Completer<void>();
    InAppWebViewController? webCtrl;

    try {
      headless = HeadlessInAppWebView(
        initialSize: const Size(1080, 1440),
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          mediaPlaybackRequiresUserGesture: true,
          useHybridComposition: true,
          transparentBackground: false,
        ),
        onWebViewCreated: (controller) {
          webCtrl = controller;
        },
        onLoadStop: (controller, loadedUrl) {
          webCtrl = controller;
          if (!loadedCompleter.isCompleted) {
            loadedCompleter.complete();
          }
        },
        onReceivedError: (controller, request, error) {
          if (request.isForMainFrame == true && !loadedCompleter.isCompleted) {
            loadedCompleter.complete();
          }
        },
      );

      await headless.run();
      await loadedCompleter.future.timeout(timeout, onTimeout: () {});
      // Chờ ngắn cho trang JS/SPA kịp render nội dung
      await Future.delayed(const Duration(milliseconds: 1100));

      final ctrl = webCtrl;
      if (ctrl == null) {
        return WebLinkInspectionResult(
          ok: false,
          url: url,
          error: 'Không khởi tạo được WebView ẩn.',
        );
      }

      String title = '';
      String textExcerpt = '';
      try {
        final raw = await ctrl.evaluateJavascript(source: '''
          (function() {
            var title = (document.title || '').trim();
            var metaDesc = '';
            var m = document.querySelector('meta[name="description"], meta[property="og:description"]');
            if (m && m.content) metaDesc = String(m.content).trim();
            var body = document.body ? (document.body.innerText || '') : '';
            body = body.replace(/\\s+/g, ' ').trim();
            if (body.length > 3500) body = body.substring(0, 3500);
            return JSON.stringify({ title: title, meta: metaDesc, body: body });
          })();
        ''');
        if (raw is String && raw.isNotEmpty) {
          // Parse an toàn (Android WebView có thể bọc thêm chuỗi JSON)
          final cleaned = raw.trim();
          final titleMatch = RegExp(r'"title":"((?:[^"\\]|\\.)*)"').firstMatch(cleaned);
          final metaMatch = RegExp(r'"meta":"((?:[^"\\]|\\.)*)"').firstMatch(cleaned);
          final bodyMatch = RegExp(r'"body":"((?:[^"\\]|\\.)*)"').firstMatch(cleaned);
          title = _unescapeJs(titleMatch?.group(1) ?? '');
          final meta = _unescapeJs(metaMatch?.group(1) ?? '');
          final body = _unescapeJs(bodyMatch?.group(1) ?? '');
          final parts = <String>[
            if (meta.isNotEmpty) meta,
            if (body.isNotEmpty) body,
          ];
          textExcerpt = parts.join('\n').trim();
          if (textExcerpt.length > 3500) {
            textExcerpt = textExcerpt.substring(0, 3500);
          }
        }
      } catch (_) {}

      Uint8List? screenshot;
      if (forceScreenshot || textExcerpt.length < 240) {
        try {
          screenshot = await ctrl.takeScreenshot(
            screenshotConfiguration: ScreenshotConfiguration(
              compressFormat: CompressFormat.JPEG,
              quality: 72,
            ),
          );
        } catch (_) {}
      }

      final hasInfo = title.isNotEmpty ||
          textExcerpt.isNotEmpty ||
          (screenshot != null && screenshot.isNotEmpty);
      return WebLinkInspectionResult(
        ok: hasInfo,
        url: url,
        title: title,
        textExcerpt: textExcerpt,
        screenshotBytes: screenshot,
        error: hasInfo ? '' : 'Trang web không trả về nội dung đọc được.',
      );
    } catch (e) {
      return WebLinkInspectionResult(
        ok: false,
        url: url,
        error: 'Lỗi mở link qua WebView: $e',
      );
    } finally {
      try {
        await headless?.dispose();
      } catch (_) {}
    }
  }

  static String _unescapeJs(String s) {
    return s
        .replaceAll(r'\"', '"')
        .replaceAll(r'\\n', '\n')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\t', ' ')
        .replaceAll(r'\\', r'\')
        .trim();
  }
}
