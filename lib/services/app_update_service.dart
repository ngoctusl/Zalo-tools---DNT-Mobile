import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../app_version.dart';
import '../theme/app_theme.dart';

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

class AppUpdateInfo {
  final String latestVersion;
  final String currentVersion;
  final bool hasUpdate;
  final String releaseTitle;
  final String releaseNotes;
  final String publishedAt;
  final String apkFileName;
  final int apkSizeBytes;
  final String apkSha256;
  final String _apkDownloadUrl;

  const AppUpdateInfo({
    required this.latestVersion,
    required this.currentVersion,
    required this.hasUpdate,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.publishedAt,
    required this.apkFileName,
    required this.apkSizeBytes,
    this.apkSha256 = '',
    required String apkDownloadUrl,
  }) : _apkDownloadUrl = apkDownloadUrl;

  bool get hasApkAsset => _apkDownloadUrl.isNotEmpty;

  String get formattedSize {
    if (apkSizeBytes <= 0) return '';
    final mb = apkSizeBytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    final kb = apkSizeBytes / 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }
}

class AppUpdateCheckResult {
  final AppUpdateInfo? info;
  final String? errorMessage;

  const AppUpdateCheckResult({this.info, this.errorMessage});

  bool get isSuccess => info != null && errorMessage == null;
}

class AppUpdateReadyResult {
  final AppUpdateInfo info;
  final String? downloadedApkPath;

  const AppUpdateReadyResult({
    required this.info,
    this.downloadedApkPath,
  });

  bool get isDownloaded =>
      downloadedApkPath != null && downloadedApkPath!.isNotEmpty;
}

class AppUpdateDownloadState {
  final bool isDownloading;
  final String version;
  final int receivedBytes;
  final int totalBytes;
  final String? downloadedPath;
  final String? errorMessage;
  final bool cancelled;

  const AppUpdateDownloadState({
    this.isDownloading = false,
    this.version = '',
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.downloadedPath,
    this.errorMessage,
    this.cancelled = false,
  });

  double? get progress =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;

  int? get percent =>
      progress != null ? (progress! * 100).round().clamp(0, 100) : null;
}

class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const String _repoOwner = 'ngoctusl';
  static const String _repoName = 'Zalo-tools---DNT-Mobile';
  static const String _prefAutoUpdateKey = 'zalo_ai_auto_update_enabled_v1';
  static const String _prefEtagKey = 'zalo_ai_update_etag_v1';
  static const String _prefReleaseJsonKey = 'zalo_ai_update_json_v1';
  static const int _minApkBytes = 5 * 1024 * 1024;
  static const MethodChannel _fileChannel =
      MethodChannel('zalo_tools_dnt/file_picker');

  static final RegExp _urlStripRegex =
      RegExp(r'https?://\S+|www\.\S+', caseSensitive: false);
  static final RegExp _semverRegex = RegExp(r'(\d+)\.(\d+)(?:\.(\d+))?');
  static final RegExp _sha256HexRegex = RegExp(r'^[0-9a-fA-F]{64}$');

  final ValueNotifier<AppUpdateDownloadState> downloadState =
      ValueNotifier<AppUpdateDownloadState>(const AppUpdateDownloadState());

  AppUpdateInfo? _lastCheckedInfo;
  String? _lastReleaseEtag;
  String? _lastDownloadedPath;
  String? _lastDownloadedVersion;
  DateTime? _lastAutoCheckAt;
  bool _isAutoDownloading = false;
  bool _cancelRequested = false;
  Future<String?>? _activeDownloadFuture;
  String? _activeDownloadVersion;

  AppUpdateInfo? get lastCheckedInfo => _lastCheckedInfo;
  String? get lastDownloadedPath => _lastDownloadedPath;
  String? get lastDownloadedVersion => _lastDownloadedVersion;
  bool get isAutoDownloading => _isAutoDownloading;
  bool get isDownloading => downloadState.value.isDownloading;

  /// Mặc định bật sẵn (true) để tự động tải ngầm khi có bản mới nhất.
  Future<bool> isAutoUpdateEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefAutoUpdateKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutoUpdateEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoUpdateKey, enabled);
    } catch (_) {}
  }

  /// Chuẩn hóa ghi chú phát hành: loại bỏ URL, markdown thô và dòng boilerplate tải APK.
  static String _sanitizeNotes(String raw, {bool fallbackIfEmpty = false}) {
    var text = raw.replaceAll('\r\n', '\n').trim();
    if (text.isEmpty) {
      return fallbackIfEmpty
          ? '• Cải thiện hiệu năng, độ ổn định và cập nhật tính năng mới.'
          : '';
    }
    text = text.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\((https?://[^)]+)\)'),
      (m) => m.group(1) ?? '',
    );
    text = text.replaceAll(_urlStripRegex, '').trim();

    final cleanLines = <String>[];
    for (final rawLine in text.split('\n')) {
      var line = rawLine.trim();
      if (line.isEmpty) continue;
      final lower = line.toLowerCase();
      if (lower.contains('tải trực tiếp file cài đặt') ||
          lower.contains('không nén zip') ||
          lower.contains('.apk') ||
          lower.contains('direct download')) {
        continue;
      }
      line = line.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
      line = line.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '');
      if (line.startsWith('- ') || line.startsWith('* ')) {
        line = '• ${line.substring(2).trim()}';
      }
      line = line.replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();
      if (line.isNotEmpty) {
        cleanLines.add(line);
      }
    }

    if (cleanLines.isEmpty && fallbackIfEmpty) {
      return '• Cải thiện hiệu năng, độ ổn định và cập nhật tính năng mới.';
    }
    return cleanLines.join('\n').trim();
  }

  static List<int>? _parseVersionTuple(String raw) {
    final m = _semverRegex.firstMatch(raw);
    if (m == null) return null;
    final major = int.tryParse(m.group(1) ?? '') ?? 0;
    final minor = int.tryParse(m.group(2) ?? '') ?? 0;
    final patch = int.tryParse(m.group(3) ?? '0') ?? 0;
    return [major, minor, patch];
  }

  static String _extractVersionString(String tag, String name, String apkName) {
    for (final candidate in [tag, name, apkName]) {
      final m = _semverRegex.firstMatch(candidate);
      if (m != null) {
        final major = m.group(1) ?? '0';
        final minor = m.group(2) ?? '0';
        final patch = m.group(3) ?? '0';
        return '$major.$minor.$patch';
      }
    }
    return tag.replaceFirst(RegExp(r'^[vV]'), '').trim();
  }

  static int compareVersions(String latest, String current) {
    final a = _parseVersionTuple(latest);
    final b = _parseVersionTuple(current);
    if (a == null || b == null) return 0;
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return 0;
  }

  static String _formatPublishedDate(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();
    return '$d/$m/$y';
  }

  static String _extractSha256Digest(dynamic rawDigest) {
    final s = (rawDigest ?? '').toString().trim();
    if (s.isEmpty) return '';
    final stripped = s.toLowerCase().startsWith('sha256:')
        ? s.substring(7).trim()
        : s.trim();
    if (_sha256HexRegex.hasMatch(stripped)) {
      return stripped.toLowerCase();
    }
    return '';
  }

  Map<String, dynamic>? _pickBestApkAsset(List<dynamic> assets) {
    final apks = assets
        .whereType<Map<String, dynamic>>()
        .where((a) => (a['name'] ?? '')
            .toString()
            .toLowerCase()
            .endsWith('.apk'))
        .toList();
    if (apks.isEmpty) return null;
    for (final a in apks) {
      final n = (a['name'] ?? '').toString().toLowerCase();
      if (n.contains('arm64')) return a;
    }
    for (final a in apks) {
      final n = (a['name'] ?? '').toString().toLowerCase();
      if (!n.contains('armeabi') && !n.contains('x86')) {
        return a;
      }
    }
    return apks.first;
  }

  AppUpdateInfo _parseReleaseJson(Map<String, dynamic> releaseJson) {
    final tag = (releaseJson['tag_name'] ?? '').toString().trim();
    final name = (releaseJson['name'] ?? '').toString().trim();
    final body = (releaseJson['body'] ?? '').toString();
    final publishedAt =
        _formatPublishedDate((releaseJson['published_at'] ?? '').toString());
    final assets = (releaseJson['assets'] as List?) ?? const [];
    final bestApk = _pickBestApkAsset(assets);
    final apkName = (bestApk?['name'] ?? '').toString().trim();
    final apkUrl = (bestApk?['browser_download_url'] ?? '').toString().trim();
    final apkSize = (bestApk?['size'] as num?)?.toInt() ?? 0;
    final apkSha256 = _extractSha256Digest(bestApk?['digest']);

    final latestVer = _extractVersionString(tag, name, apkName);
    final hasUpdate =
        latestVer.isNotEmpty && compareVersions(latestVer, kAppVersion) > 0;

    final cleanTitle = _sanitizeNotes(
      name.isNotEmpty ? name : 'Phiên bản v$latestVer',
    );
    final cleanNotes = _sanitizeNotes(body, fallbackIfEmpty: true);

    return AppUpdateInfo(
      latestVersion: latestVer.isNotEmpty ? latestVer : kAppVersion,
      currentVersion: kAppVersion,
      hasUpdate: hasUpdate,
      releaseTitle:
          cleanTitle.isNotEmpty ? cleanTitle : 'Phiên bản v$latestVer',
      releaseNotes: cleanNotes,
      publishedAt: publishedAt,
      apkFileName: apkName,
      apkSizeBytes: apkSize,
      apkSha256: apkSha256,
      apkDownloadUrl: apkUrl,
    );
  }

  /// Chỉ dùng filesDir bền vững của app (KHÔNG dùng cacheDir dễ bị Android xóa).
  Future<String> _getUpdateBaseDir() async {
    try {
      final filesDir =
          await _fileChannel.invokeMethod<String>('getAppFilesDir') ?? '';
      if (filesDir.isNotEmpty) return filesDir;
    } catch (_) {}
    return '';
  }

  /// Gọi native Android verifyApkIntegrity (size >= 5MB, đúng expectedSize, PK\x03\x04, SHA-256, ZipFile+AndroidManifest.xml, PackageManager).
  Future<bool> verifyApkIntegrity(
    String path, {
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final res = await _fileChannel.invokeMethod<dynamic>(
        'verifyApkIntegrity',
        {
          'path': path,
          'expectedSize': expectedSize,
          'expectedSha256': expectedSha256,
        },
      );
      if (res is Map) {
        return res['ok'] == true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Kiểm tra file APK đã lưu sẵn trong filesDir/updates bằng verifyApkIntegrity native.
  /// Nếu file bị hỏng -> xóa sạch ngay và trả về null.
  Future<String?> getDownloadedApkPath(
    String version, {
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final safeVer = version.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
      final baseDir = await _getUpdateBaseDir();
      if (baseDir.isEmpty) return null;
      final file = File('$baseDir/updates/zalo_tools_dnt_v$safeVer.apk');
      if (!await file.exists()) return null;

      final ok = await verifyApkIntegrity(
        file.path,
        expectedSize: expectedSize,
        expectedSha256: expectedSha256,
      );
      if (!ok) {
        try {
          await file.delete();
        } catch (_) {}
        if (_lastDownloadedPath == file.path) {
          _lastDownloadedPath = null;
          _lastDownloadedVersion = null;
        }
        return null;
      }
      _lastDownloadedPath = file.path;
      _lastDownloadedVersion = version;
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// Dự phòng khi GitHub API bị 403/429:
  /// Gọi GET https://github.com/<owner>/<repo>/releases/latest với followRedirects = false,
  /// đọc header Location lấy /releases/tag/vX.Y.Z, dựng URL APK và gọi HEAD lấy Content-Length.
  Future<AppUpdateInfo?> _checkViaRedirectFallback() async {
    final httpClient = HttpClient();
    httpClient.connectionTimeout = const Duration(seconds: 15);
    try {
      final uri =
          Uri.parse('https://github.com/$_repoOwner/$_repoName/releases/latest');
      final req = await httpClient.getUrl(uri);
      req.followRedirects = false;
      req.headers.set('User-Agent', 'ZaloToolsDNT/$kAppVersion');
      final resp = await req.close().timeout(const Duration(seconds: 15));
      await resp.drain<void>();
      final location = resp.headers.value('location') ?? '';
      final tagMatch = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(location);
      if (tagMatch == null) return null;
      final rawTag = Uri.decodeComponent(tagMatch.group(1) ?? '').trim();
      final ver = _extractVersionString(rawTag, '', '');
      if (ver.isEmpty) return null;

      final apkFileName = 'Zalo-Tools-DNT-v$ver-Android.apk';
      final apkUrl =
          'https://github.com/$_repoOwner/$_repoName/releases/download/$rawTag/$apkFileName';

      var apkSize = 0;
      try {
        final headReq = await httpClient.headUrl(Uri.parse(apkUrl));
        headReq.followRedirects = true;
        headReq.headers.set('User-Agent', 'ZaloToolsDNT/$kAppVersion');
        final headResp =
            await headReq.close().timeout(const Duration(seconds: 15));
        await headResp.drain<void>();
        if (headResp.statusCode >= 200 && headResp.statusCode < 400) {
          final cl = headResp.contentLength;
          if (cl > 0) apkSize = cl;
        }
      } catch (_) {}

      final hasUpdate = compareVersions(ver, kAppVersion) > 0;
      return AppUpdateInfo(
        latestVersion: ver,
        currentVersion: kAppVersion,
        hasUpdate: hasUpdate,
        releaseTitle: 'Phiên bản v$ver',
        releaseNotes:
            '• Cải thiện hiệu năng, độ ổn định và cập nhật tính năng mới.',
        publishedAt: '',
        apkFileName: apkFileName,
        apkSizeBytes: apkSize,
        apkSha256: '',
        apkDownloadUrl: apkUrl,
      );
    } catch (_) {
      return null;
    } finally {
      httpClient.close(force: true);
    }
  }

  Future<AppUpdateCheckResult> checkForUpdate({bool useEtag = true}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedEtag = _lastReleaseEtag ?? prefs.getString(_prefEtagKey) ?? '';
      final savedJson = prefs.getString(_prefReleaseJsonKey) ?? '';

      final headers = <String, String>{
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'ZaloToolsDNT/$kAppVersion',
      };
      final latestHeaders = <String, String>{...headers};
      if (useEtag &&
          savedEtag.isNotEmpty &&
          (_lastCheckedInfo != null || savedJson.isNotEmpty)) {
        latestHeaders['If-None-Match'] = savedEtag;
      }

      Map<String, dynamic>? releaseJson;
      var hitRateLimit = false;

      final latestUri = Uri.https(
        'api.github.com',
        '/repos/$_repoOwner/$_repoName/releases/latest',
      );
      final latestRes = await http
          .get(latestUri, headers: latestHeaders)
          .timeout(const Duration(seconds: 15));

      if (latestRes.statusCode == 304) {
        AppUpdateInfo? cached = _lastCheckedInfo;
        if (cached == null && savedJson.isNotEmpty) {
          try {
            final decoded = jsonDecode(savedJson);
            if (decoded is Map<String, dynamic>) {
              cached = _parseReleaseJson(decoded);
            }
          } catch (_) {}
        }
        if (cached != null) {
          _lastCheckedInfo = cached;
          if (cached.hasUpdate) {
            await getDownloadedApkPath(
              cached.latestVersion,
              expectedSize: cached.apkSizeBytes,
              expectedSha256: cached.apkSha256,
            );
          }
          return AppUpdateCheckResult(info: cached);
        }
      }

      if (latestRes.statusCode == 200) {
        final etag = latestRes.headers['etag'];
        if (etag != null && etag.isNotEmpty) {
          _lastReleaseEtag = etag;
          try {
            await prefs.setString(_prefEtagKey, etag);
          } catch (_) {}
        }
        final decoded = jsonDecode(latestRes.body);
        if (decoded is Map<String, dynamic>) {
          releaseJson = decoded;
          try {
            await prefs.setString(_prefReleaseJsonKey, latestRes.body);
          } catch (_) {}
        }
      } else if (latestRes.statusCode == 403 || latestRes.statusCode == 429) {
        hitRateLimit = true;
      }

      // Dự phòng 1: khi gặp 403/429 Rate Limit -> đọc redirect HTML releases/latest
      if (releaseJson == null && hitRateLimit) {
        final fb = await _checkViaRedirectFallback();
        if (fb != null) {
          _lastCheckedInfo = fb;
          if (fb.hasUpdate) {
            await getDownloadedApkPath(
              fb.latestVersion,
              expectedSize: fb.apkSizeBytes,
              expectedSha256: fb.apkSha256,
            );
          }
          return AppUpdateCheckResult(info: fb);
        }
        return const AppUpdateCheckResult(
          errorMessage:
              'Máy chủ cập nhật đang tạm giới hạn lượt kiểm tra. Vui lòng thử lại sau ít phút.',
        );
      }

      // Dự phòng 2: gọi /releases (per_page=10) nếu /releases/latest trả 404/lỗi khác
      if (releaseJson == null) {
        final listUri = Uri.https(
          'api.github.com',
          '/repos/$_repoOwner/$_repoName/releases',
          {'per_page': '10'},
        );
        final listRes = await http
            .get(listUri, headers: headers)
            .timeout(const Duration(seconds: 15));
        if (listRes.statusCode == 200) {
          final decoded = jsonDecode(listRes.body);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map<String, dynamic> && item['draft'] != true) {
                releaseJson = item;
                break;
              }
            }
          }
        } else if (listRes.statusCode == 403 || listRes.statusCode == 429) {
          final fb = await _checkViaRedirectFallback();
          if (fb != null) {
            _lastCheckedInfo = fb;
            if (fb.hasUpdate) {
              await getDownloadedApkPath(
                fb.latestVersion,
                expectedSize: fb.apkSizeBytes,
                expectedSha256: fb.apkSha256,
              );
            }
            return AppUpdateCheckResult(info: fb);
          }
          return const AppUpdateCheckResult(
            errorMessage:
                'Máy chủ cập nhật đang tạm giới hạn lượt kiểm tra. Vui lòng thử lại sau ít phút.',
          );
        } else if (listRes.statusCode == 404) {
          return const AppUpdateCheckResult(
            errorMessage: 'Chưa tìm thấy bản phát hành nào trên máy chủ cập nhật.',
          );
        }
      }

      if (releaseJson == null) {
        final fb = await _checkViaRedirectFallback();
        if (fb != null) {
          _lastCheckedInfo = fb;
          if (fb.hasUpdate) {
            await getDownloadedApkPath(
              fb.latestVersion,
              expectedSize: fb.apkSizeBytes,
              expectedSha256: fb.apkSha256,
            );
          }
          return AppUpdateCheckResult(info: fb);
        }
        return const AppUpdateCheckResult(
          errorMessage:
              'Không thể kiểm tra bản cập nhật lúc này. Vui lòng kiểm tra kết nối mạng.',
        );
      }

      final info = _parseReleaseJson(releaseJson);
      _lastCheckedInfo = info;
      if (info.hasUpdate) {
        await getDownloadedApkPath(
          info.latestVersion,
          expectedSize: info.apkSizeBytes,
          expectedSha256: info.apkSha256,
        );
      }
      return AppUpdateCheckResult(info: info);
    } on SocketException {
      return const AppUpdateCheckResult(
        errorMessage:
            'Không có kết nối mạng. Vui lòng bật Wi-Fi hoặc 4G rồi thử lại.',
      );
    } catch (_) {
      return const AppUpdateCheckResult(
        errorMessage:
            'Không thể kiểm tra phiên bản mới lúc này. Vui lòng thử lại sau.',
      );
    }
  }

  /// Hủy lượt tải APK đang chạy (nếu người dùng chủ động bấm "Hủy tải").
  void cancelActiveDownload() {
    if (_activeDownloadFuture != null) {
      _cancelRequested = true;
    }
  }

  Future<void> _showProgressNotification({
    required String version,
    required int percent,
    required int receivedBytes,
    required int totalBytes,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _fileChannel.invokeMethod('showUpdateProgressNotification', {
        'version': version,
        'percent': percent,
        'receivedBytes': receivedBytes,
        'totalBytes': totalBytes,
      });
    } catch (_) {}
  }

  Future<void> _cancelProgressNotification() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _fileChannel.invokeMethod('cancelUpdateProgressNotification');
    } catch (_) {}
  }

  /// Tải APK dùng chung cho cả hộp thoại và chế độ chạy nền (không bị hủy khi đóng hộp thoại).
  Future<String?> startSharedDownload(
    AppUpdateInfo info, {
    bool notifyWhenDone = true,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    if (!info.hasApkAsset) return null;

    if (_activeDownloadFuture != null &&
        _activeDownloadVersion == info.latestVersion) {
      return _activeDownloadFuture!;
    }

    _cancelRequested = false;
    _activeDownloadVersion = info.latestVersion;
    downloadState.value = AppUpdateDownloadState(
      isDownloading: true,
      version: info.latestVersion,
      receivedBytes: 0,
      totalBytes: info.apkSizeBytes,
    );

    final future = _runSharedDownload(info, notifyWhenDone: notifyWhenDone);
    _activeDownloadFuture = future;
    try {
      return await future;
    } finally {
      if (_activeDownloadFuture == future) {
        _activeDownloadFuture = null;
        _activeDownloadVersion = null;
      }
    }
  }

  Future<String?> _runSharedDownload(
    AppUpdateInfo info, {
    required bool notifyWhenDone,
  }) async {
    var lastEmitMs = 0;
    var lastNotifMs = 0;
    var lastNotifPct = -1;

    final path = await downloadApk(
      info,
      onProgress: (r, t) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final pct = t > 0 ? ((r * 100) ~/ t).clamp(0, 100) : -1;
        if (nowMs - lastEmitMs >= 150 || (t > 0 && r >= t)) {
          lastEmitMs = nowMs;
          downloadState.value = AppUpdateDownloadState(
            isDownloading: true,
            version: info.latestVersion,
            receivedBytes: r,
            totalBytes: t,
          );
        }
        if (nowMs - lastNotifMs >= 650 ||
            (pct >= 0 && pct - lastNotifPct >= 3) ||
            (t > 0 && r >= t)) {
          lastNotifMs = nowMs;
          lastNotifPct = pct;
          _showProgressNotification(
            version: info.latestVersion,
            percent: pct,
            receivedBytes: r,
            totalBytes: t,
          );
        }
      },
      isCancelled: () => _cancelRequested,
    );

    await _cancelProgressNotification();

    if (_cancelRequested) {
      downloadState.value = AppUpdateDownloadState(
        isDownloading: false,
        version: info.latestVersion,
        cancelled: true,
      );
      return null;
    }

    if (path == null) {
      downloadState.value = AppUpdateDownloadState(
        isDownloading: false,
        version: info.latestVersion,
        errorMessage:
            'Tải gói cài đặt thất bại hoặc tệp không toàn vẹn. Vui lòng thử lại.',
      );
      return null;
    }

    downloadState.value = AppUpdateDownloadState(
      isDownloading: false,
      version: info.latestVersion,
      receivedBytes: info.apkSizeBytes,
      totalBytes: info.apkSizeBytes,
      downloadedPath: path,
    );

    if (notifyWhenDone) {
      await showUpdateReadyNotification(
        version: info.latestVersion,
        apkPath: path,
        notes: info.releaseNotes,
        sizeLabel: info.formattedSize,
      );
    }
    return path;
  }

  static bool _isValidZipMagic(List<int> bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;
  }

  static bool _looksLikeTextErrorPayload(List<int> bytes) {
    if (bytes.isEmpty) return false;
    final sample = utf8
        .decode(bytes.take(32).toList(), allowMalformed: true)
        .trimLeft()
        .toLowerCase();
    return sample.startsWith('<!doc') ||
        sample.startsWith('<html') ||
        sample.startsWith('<?xml') ||
        sample.startsWith('{"');
  }

  Future<bool> _hasValidPartHeader(File file) async {
    try {
      final raf = await file.open(mode: FileMode.read);
      try {
        final head = await raf.read(16);
        return _isValidZipMagic(head) && !_looksLikeTextErrorPayload(head);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Tải APK an toàn:
  /// - Lưu bền vững vào filesDir/updates/.apk.part -> đổi tên nguyên tử sang .apk
  /// - Hỗ trợ Range resume + tự xử lý HTTP 416
  /// - Fail-Fast ở Header (0%), ở chunk đầu (<1s: PK\x03\x04 & chặn HTML/XML/JSON),
  ///   streaming SHA-256 trên RAM, ngắt ngay nếu vượt quá expectedSize
  /// - Gọi native verifyApkIntegrity trước khi đổi tên .part -> .apk
  /// - Luôn xóa sạch .part hỏng trước khi retry (tối đa 3 lần, backoff 1.5s - 3s)
  Future<String?> downloadApk(
    AppUpdateInfo info, {
    required void Function(int receivedBytes, int totalBytes) onProgress,
    bool Function()? isCancelled,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    if (!info.hasApkAsset) return null;

    final existing = await getDownloadedApkPath(
      info.latestVersion,
      expectedSize: info.apkSizeBytes,
      expectedSha256: info.apkSha256,
    );
    if (existing != null) {
      onProgress(info.apkSizeBytes, info.apkSizeBytes);
      return existing;
    }

    final baseDir = await _getUpdateBaseDir();
    if (baseDir.isEmpty) return null;

    final updateDir = Directory('$baseDir/updates');
    if (!await updateDir.exists()) {
      await updateDir.create(recursive: true);
    }

    final safeVer =
        info.latestVersion.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final tmpFile = File('${updateDir.path}/zalo_tools_dnt_v$safeVer.apk.part');
    final outFile = File('${updateDir.path}/zalo_tools_dnt_v$safeVer.apk');

    // Dọn sạch các file .apk bản cũ và .part của phiên bản khác
    try {
      await for (final entity in updateDir.list()) {
        if (entity is File) {
          final lower = entity.path.toLowerCase();
          if (lower.endsWith('.apk') && entity.path != outFile.path) {
            await entity.delete();
          } else if (lower.endsWith('.apk.part') &&
              entity.path != tmpFile.path) {
            await entity.delete();
          }
        }
      }
    } catch (_) {}

    final expectedSize = info.apkSizeBytes;
    final expectedSha = info.apkSha256.trim().toLowerCase();

    for (var attempt = 0; attempt < 3; attempt++) {
      if (isCancelled != null && isCancelled()) return null;

      var resumeOffset = 0;
      if (await tmpFile.exists()) {
        final existingLen = await tmpFile.length();
        final validHead = existingLen >= 4 && await _hasValidPartHeader(tmpFile);
        final withinSize = expectedSize <= 0 || existingLen < expectedSize;
        if (validHead && withinSize) {
          resumeOffset = existingLen;
        } else {
          await _safeDelete(tmpFile);
          resumeOffset = 0;
        }
      }

      final client = http.Client();
      IOSink? sink;
      var mustDeletePart = false;
      try {
        final request = http.Request('GET', Uri.parse(info._apkDownloadUrl));
        request.headers['User-Agent'] = 'ZaloToolsDNT/$kAppVersion';
        if (resumeOffset > 0) {
          request.headers['Range'] = 'bytes=$resumeOffset-';
        }

        final response =
            await client.send(request).timeout(const Duration(seconds: 30));

        // Tự xử lý HTTP 416 (Range Not Satisfiable): xóa .part tải lại từ đầu
        if (response.statusCode == 416) {
          await _safeDelete(tmpFile);
          if (attempt < 2) {
            await Future<void>.delayed(const Duration(milliseconds: 1500));
            continue;
          }
          return null;
        }

        final isPartial = response.statusCode == 206 && resumeOffset > 0;
        if (response.statusCode != 200 && !isPartial) {
          mustDeletePart = true;
          throw const HttpException('HTTP status not OK');
        }

        // Fail-Fast 1 (Header 0%): chặn trang lỗi HTML / JSON / captive portal
        final contentType =
            (response.headers['content-type'] ?? '').toLowerCase().trim();
        if (contentType.startsWith('text/') ||
            contentType.contains('application/json')) {
          mustDeletePart = true;
          throw HttpException('Invalid Content-Type: $contentType');
        }

        final respContentLen = response.contentLength ?? -1;
        final effectiveOffset = isPartial ? resumeOffset : 0;
        if (expectedSize > 0 && respContentLen > 0) {
          if (effectiveOffset + respContentLen != expectedSize) {
            mustDeletePart = true;
            throw HttpException(
              'Content-Length mismatch: $effectiveOffset + $respContentLen != $expectedSize',
            );
          }
        }

        if (!isPartial && resumeOffset > 0) {
          await _safeDelete(tmpFile);
        }

        final total = expectedSize > 0
            ? expectedSize
            : (respContentLen > 0 ? effectiveOffset + respContentLen : 0);

        // Khởi tạo streaming SHA-256 trên RAM
        final digestSink = _DigestSink();
        final hashInput = sha256.startChunkedConversion(digestSink);
        if (effectiveOffset > 0) {
          await for (final oldChunk in tmpFile.openRead()) {
            hashInput.add(oldChunk);
          }
        }

        var received = effectiveOffset;
        var checkedFirstChunk = effectiveOffset > 0;
        final headBuffer = <int>[];

        final fileSink = tmpFile.openWrite(
          mode: effectiveOffset > 0 ? FileMode.append : FileMode.write,
        );
        sink = fileSink;
        if (received > 0) {
          onProgress(received, total);
        }

        await for (final chunk
            in response.stream.timeout(const Duration(seconds: 45))) {
          if (isCancelled != null && isCancelled()) {
            await fileSink.close();
            sink = null;
            return null;
          }
          if (chunk.isEmpty) continue;

          // Fail-Fast 2 (gói dữ liệu đầu tiên < 1 giây): kiểm tra PK\x03\x04 & chặn HTML/XML/JSON
          if (!checkedFirstChunk) {
            headBuffer.addAll(chunk);
            if (headBuffer.length >= 4) {
              if (_looksLikeTextErrorPayload(headBuffer) ||
                  !_isValidZipMagic(headBuffer)) {
                mustDeletePart = true;
                throw const FormatException('Invalid APK magic header');
              }
              checkedFirstChunk = true;
              headBuffer.clear();
            }
          }

          received += chunk.length;
          // Fail-Fast 3: ngắt ngay nếu số byte nhận được vượt quá expectedSize
          if (expectedSize > 0 && received > expectedSize) {
            mustDeletePart = true;
            throw const FormatException('Download exceeded expectedSize');
          }

          hashInput.add(chunk);
          fileSink.add(chunk);
          onProgress(received, total);
        }

        await fileSink.flush();
        await fileSink.close();
        sink = null;
        hashInput.close();

        if (!checkedFirstChunk) {
          mustDeletePart = true;
          throw const FormatException('Empty or truncated APK stream');
        }

        final fileLen = await tmpFile.length();
        if (fileLen < _minApkBytes) {
          mustDeletePart = true;
          throw const FormatException('Downloaded APK smaller than 5MB');
        }
        if (expectedSize > 0 && fileLen != expectedSize) {
          mustDeletePart = true;
          throw const FormatException('Downloaded APK size mismatch');
        }

        // Kiểm tra streaming SHA-256 trên RAM
        if (expectedSha.length == 64) {
          final actualSha = digestSink.value?.toString().toLowerCase() ?? '';
          if (actualSha != expectedSha) {
            mustDeletePart = true;
            throw const FormatException('Streaming SHA-256 mismatch');
          }
        }

        // Kiểm tra toàn vẹn cuối cùng bằng native Android verifyApkIntegrity trước khi đổi tên .part -> .apk
        final verified = await verifyApkIntegrity(
          tmpFile.path,
          expectedSize: expectedSize,
          expectedSha256: expectedSha,
        );
        if (!verified) {
          mustDeletePart = true;
          throw const FormatException('Native verifyApkIntegrity failed');
        }

        await _safeDelete(outFile);
        await tmpFile.rename(outFile.path);
        _lastDownloadedPath = outFile.path;
        _lastDownloadedVersion = info.latestVersion;
        return outFile.path;
      } catch (_) {
        try {
          await sink?.close();
        } catch (_) {}
        // Quy tắc bắt buộc: LUÔN xóa sạch .part hỏng trước khi retry
        await _safeDelete(tmpFile);
        if (mustDeletePart) {
          await _safeDelete(outFile);
        }
        if (attempt < 2 && (isCancelled == null || !isCancelled())) {
          final backoffMs = attempt == 0 ? 1500 : 3000;
          await Future<void>.delayed(Duration(milliseconds: backoffMs));
          continue;
        }
        return null;
      } finally {
        client.close();
      }
    }
    return null;
  }

  /// Tự động kiểm tra ngầm, tải sẵn APK về máy và bắn thông báo nhắc bấm Cập nhật.
  Future<AppUpdateReadyResult?> checkAndAutoDownloadInBackground({
    bool force = false,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    if (!force) {
      final enabled = await isAutoUpdateEnabled();
      if (!enabled) return null;
      if (_lastAutoCheckAt != null &&
          DateTime.now().difference(_lastAutoCheckAt!) <
              const Duration(seconds: 90)) {
        if (_lastCheckedInfo?.hasUpdate == true) {
          final readyPath = await getDownloadedApkPath(
            _lastCheckedInfo!.latestVersion,
            expectedSize: _lastCheckedInfo!.apkSizeBytes,
            expectedSha256: _lastCheckedInfo!.apkSha256,
          );
          if (readyPath != null) {
            downloadState.value = AppUpdateDownloadState(
              isDownloading: false,
              version: _lastCheckedInfo!.latestVersion,
              receivedBytes: _lastCheckedInfo!.apkSizeBytes,
              totalBytes: _lastCheckedInfo!.apkSizeBytes,
              downloadedPath: readyPath,
            );
            await showUpdateReadyNotification(
              version: _lastCheckedInfo!.latestVersion,
              apkPath: readyPath,
              notes: _lastCheckedInfo!.releaseNotes,
              sizeLabel: _lastCheckedInfo!.formattedSize,
            );
            return AppUpdateReadyResult(
              info: _lastCheckedInfo!,
              downloadedApkPath: readyPath,
            );
          }
        }
        return null;
      }
    }
    if (_isAutoDownloading || isDownloading) return null;
    _lastAutoCheckAt = DateTime.now();

    final res = await checkForUpdate();
    final info = res.info;
    if (info == null || !info.hasUpdate) return null;

    if (!info.hasApkAsset) {
      return AppUpdateReadyResult(info: info);
    }

    _isAutoDownloading = true;
    try {
      final downloadedPath = await startSharedDownload(
        info,
        notifyWhenDone: true,
      );
      return AppUpdateReadyResult(
        info: info,
        downloadedApkPath: downloadedPath,
      );
    } finally {
      _isAutoDownloading = false;
    }
  }

  Future<void> showUpdateReadyNotification({
    required String version,
    required String apkPath,
    String notes = '',
    String sizeLabel = '',
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _fileChannel.invokeMethod('showUpdateReadyNotification', {
        'version': version,
        'path': apkPath,
        'notes': notes,
        'sizeLabel': sizeLabel,
      });
    } catch (_) {}
  }

  /// Trả về: 'OK', 'NEED_PERMISSION', hoặc 'ERROR'.
  Future<String> installApk(String apkPath) async {
    if (kIsWeb || !Platform.isAndroid) return 'ERROR';
    try {
      final status = await _fileChannel.invokeMethod<String>('installApk', {
        'path': apkPath,
      });
      return status ?? 'ERROR';
    } catch (_) {
      return 'ERROR';
    }
  }

  /// Hiện hộp thoại cập nhật (không bao giờ hiện đường link, cho phép thu gọn chạy nền).
  static Future<void> showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info, {
    String? preDownloadedPath,
  }) async {
    if (!context.mounted) return;
    final existingPath = preDownloadedPath ??
        await AppUpdateService.instance.getDownloadedApkPath(
          info.latestVersion,
          expectedSize: info.apkSizeBytes,
          expectedSha256: info.apkSha256,
        );
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _AppUpdateDialog(
        info: info,
        initialDownloadedPath: existingPath,
      ),
    );
  }
}

class _AppUpdateDialog extends StatefulWidget {
  final AppUpdateInfo info;
  final String? initialDownloadedPath;
  const _AppUpdateDialog({
    required this.info,
    this.initialDownloadedPath,
  });

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  String? _downloadedPath;
  String? _statusMessage;
  bool _isError = false;
  bool _needInstallPerm = false;
  bool _autoInstallTriggered = false;

  @override
  void initState() {
    super.initState();
    final p = widget.initialDownloadedPath;
    if (p != null && p.isNotEmpty && File(p).existsSync()) {
      _downloadedPath = p;
      _statusMessage =
          'Đã tải sẵn gói cài đặt phiên bản v${widget.info.latestVersion}. Ấn nút "Cài đặt ngay" bên dưới để cập nhật.';
    } else {
      final ds = AppUpdateService.instance.downloadState.value;
      if (ds.isDownloading && ds.version == widget.info.latestVersion) {
        _statusMessage =
            'Đang tải gói cài đặt phiên bản v${widget.info.latestVersion}... Bạn có thể bấm "Thu gọn" để tiếp tục dùng ứng dụng.';
      } else if (widget.info.hasApkAsset) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _startDownloadAndInstall();
        });
      }
    }
    AppUpdateService.instance.downloadState.addListener(_onDownloadStateChanged);
  }

  @override
  void dispose() {
    AppUpdateService.instance.downloadState
        .removeListener(_onDownloadStateChanged);
    super.dispose();
  }

  void _onDownloadStateChanged() {
    if (!mounted) return;
    final ds = AppUpdateService.instance.downloadState.value;
    if (ds.version != widget.info.latestVersion) return;

    if (!ds.isDownloading &&
        ds.downloadedPath != null &&
        ds.downloadedPath!.isNotEmpty &&
        File(ds.downloadedPath!).existsSync()) {
      setState(() {
        _downloadedPath = ds.downloadedPath;
        _isError = false;
        _statusMessage = 'Đã tải xong và xác thực toàn vẹn! Đang mở trình cài đặt...';
      });
      if (!_autoInstallTriggered) {
        _autoInstallTriggered = true;
        _triggerInstall(ds.downloadedPath!);
      }
    } else if (!ds.isDownloading && ds.cancelled) {
      setState(() {
        _isError = false;
        _statusMessage = 'Đã hủy tải bản cập nhật.';
      });
    } else if (!ds.isDownloading && ds.errorMessage != null) {
      setState(() {
        _isError = true;
        _statusMessage = ds.errorMessage;
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _startDownloadAndInstall() async {
    final ds = AppUpdateService.instance.downloadState.value;
    if (ds.isDownloading && ds.version == widget.info.latestVersion) return;

    if (_downloadedPath != null && File(_downloadedPath!).existsSync()) {
      await _triggerInstall(_downloadedPath!);
      return;
    }
    if (!widget.info.hasApkAsset) {
      setState(() {
        _isError = true;
        _statusMessage =
            'Bản phát hành mới chưa đính kèm tệp cài đặt APK. Vui lòng thử lại sau.';
      });
      return;
    }

    _autoInstallTriggered = false;
    setState(() {
      _isError = false;
      _needInstallPerm = false;
      _statusMessage =
          'Đang tải gói cài đặt phiên bản v${widget.info.latestVersion}... Bạn có thể bấm "Thu gọn" để dùng ứng dụng như bình thường.';
    });

    await AppUpdateService.instance.startSharedDownload(
      widget.info,
      notifyWhenDone: true,
    );
  }

  void _runInBackground() {
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          'Đang tải bản v${widget.info.latestVersion} ở nền. Sẽ thông báo cài đặt ngay khi xong!',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _triggerInstall(String path) async {
    final res = await AppUpdateService.instance.installApk(path);
    if (!mounted) return;
    if (res == 'NEED_PERMISSION') {
      setState(() {
        _needInstallPerm = true;
        _isError = false;
        _statusMessage =
            'Hãy bật quyền "Cho phép cài ứng dụng từ nguồn này" trong cửa sổ vừa mở, sau đó quay lại bấm "Cài đặt ngay".';
      });
    } else if (res == 'OK') {
      setState(() {
        _needInstallPerm = false;
        _isError = false;
        _statusMessage =
            'Đã mở trình cài đặt hệ thống. Chọn "Cập nhật" để hoàn tất.';
      });
    } else {
      setState(() {
        _isError = true;
        _statusMessage =
            'Không thể mở trình cài đặt tự động. Vui lòng thử bấm lại.';
      });
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final ds = AppUpdateService.instance.downloadState.value;
    final isDownloading = ds.isDownloading && ds.version == info.latestVersion;
    final received = isDownloading ? ds.receivedBytes : 0;
    final total = isDownloading ? ds.totalBytes : info.apkSizeBytes;
    final effectivePath = _downloadedPath ??
        ((ds.version == info.latestVersion) ? ds.downloadedPath : null);
    final isReady =
        effectivePath != null && File(effectivePath).existsSync() && !isDownloading;
    final progress = (total > 0) ? (received / total).clamp(0.0, 1.0) : null;
    final pctText =
        progress != null ? '${(progress * 100).toStringAsFixed(0)}%' : '';

    return AlertDialog(
      scrollable: true,
      title: Row(
        children: [
          Icon(
            isReady
                ? Icons.check_circle_rounded
                : Icons.system_update_rounded,
            color: isReady ? Colors.green.shade600 : AppTheme.primaryAdaptive,
            size: 24,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isReady
                  ? 'Sẵn sàng cập nhật v${info.latestVersion}'
                  : 'Có phiên bản mới v${info.latestVersion}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hiện tại: v${info.currentVersion}  →  Mới: v${info.latestVersion}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryAdaptive,
                  ),
                ),
                if (info.publishedAt.isNotEmpty || info.formattedSize.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      [
                        if (info.publishedAt.isNotEmpty)
                          'Phát hành: ${info.publishedAt}',
                        if (info.formattedSize.isNotEmpty)
                          'Dung lượng: ${info.formattedSize}',
                      ].join(' • '),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (info.releaseNotes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Nội dung cập nhật:',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 160),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.surfaceSubtle,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.border),
              ),
              child: SingleChildScrollView(
                child: Text(
                  info.releaseNotes,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            ),
          ],
          if (isDownloading) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 6),
            Text(
              progress != null
                  ? 'Đang tải: $pctText (${_formatBytes(received)} / ${_formatBytes(total)})'
                  : 'Đang tải: ${_formatBytes(received)}...',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryAdaptive,
              ),
            ),
          ],
          if (_statusMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: _isError
                    ? Colors.redAccent
                    : (_needInstallPerm
                        ? Colors.orange.shade800
                        : (isReady
                            ? Colors.green.shade700
                            : AppTheme.textSecondary)),
                fontWeight: isReady ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (isDownloading) {
              AppUpdateService.instance.cancelActiveDownload();
            }
            Navigator.of(context).pop();
          },
          child: Text(isDownloading ? 'Hủy tải' : 'Để sau'),
        ),
        if (isDownloading)
          FilledButton.icon(
            onPressed: _runInBackground,
            icon: const Icon(Icons.arrow_downward_rounded, size: 18),
            label: const Text('Thu gọn'),
          )
        else
          FilledButton.icon(
            onPressed: _startDownloadAndInstall,
            icon: Icon(
              isReady
                  ? Icons.install_mobile_rounded
                  : Icons.download_rounded,
              size: 18,
            ),
            label: Text(
              isReady ? 'Cài đặt ngay' : 'Tải & Cập nhật',
            ),
          ),
      ],
    );
  }
}
