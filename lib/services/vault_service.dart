import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import '../models/zalo_message.dart';

class VaultTargetStat {
  final String targetName;
  final int messageCount;
  final int bytes;
  final DateTime? oldestAt;
  final DateTime? newestAt;

  const VaultTargetStat({
    required this.targetName,
    required this.messageCount,
    required this.bytes,
    this.oldestAt,
    this.newestAt,
  });

  String get sizeLabel => VaultStats._fmtBytes(bytes);
}

class VaultStats {
  final int targetFileCount;
  final int totalMessages;
  final int totalBytes;
  final int cachedAttachmentCount;
  final int cachedAttachmentBytes;
  final bool encryptionActive;
  final List<VaultTargetStat> targetStats;

  const VaultStats({
    this.targetFileCount = 0,
    this.totalMessages = 0,
    this.totalBytes = 0,
    this.cachedAttachmentCount = 0,
    this.cachedAttachmentBytes = 0,
    this.encryptionActive = true,
    this.targetStats = const [],
  });

  String get vaultSizeLabel => _fmtBytes(totalBytes);
  String get attachmentSizeLabel => _fmtBytes(cachedAttachmentBytes);

  static String _fmtBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

/// Kho lưu trữ tin nhắn mã hóa AES-256-GCM (Android Keystore) + nén Gzip,
/// tách riêng mỗi hội thoại thành 1 tệp `.zvault` để lưu trữ không giới hạn.
class VaultService {
  static const MethodChannel _channel = MethodChannel('zalo_tools_dnt/vault');
  static const List<int> _magicEncrypted = [0x5A, 0x56, 0x4C, 0x31]; // ZVL1
  static const List<int> _magicGzipOnly = [0x5A, 0x56, 0x47, 0x31]; // ZVG1

  String? _vaultDirPath;
  bool _encryptionActive = true;
  final Map<String, List<ZaloMessage>> _targetCache = {};

  Future<Directory?> _getVaultDir() async {
    if (_vaultDirPath != null && _vaultDirPath!.isNotEmpty) {
      final d = Directory(_vaultDirPath!);
      if (!await d.exists()) await d.create(recursive: true);
      return d;
    }
    try {
      final path = await _channel.invokeMethod<String>('getVaultDir');
      if (path != null && path.trim().isNotEmpty) {
        _vaultDirPath = path.trim();
        final d = Directory(_vaultDirPath!);
        if (!await d.exists()) await d.create(recursive: true);
        return d;
      }
    } catch (_) {}
    try {
      final fallback = Directory('${Directory.systemTemp.path}/zalo_dnt_vault');
      if (!await fallback.exists()) await fallback.create(recursive: true);
      _vaultDirPath = fallback.path;
      return fallback;
    } catch (_) {
      return null;
    }
  }

  String _targetFileKey(String targetName) {
    final norm = targetName.trim().toLowerCase();
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final cu in norm.codeUnits) {
      h1 ^= cu;
      h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
      h2 = ((h2 << 5) ^ (h2 >> 27) ^ cu) & 0xFFFFFFFF;
    }
    return 't_${h1.toRadixString(16).padLeft(8, '0')}_${h2.toRadixString(16).padLeft(8, '0')}';
  }

  Future<Uint8List> _encodePayload(List<ZaloMessage> msgs) async {
    final jsonStr = jsonEncode(msgs.map((m) => m.toJson()).toList());
    final utf8Bytes = utf8.encode(jsonStr);
    final gzipped = GZipEncoder().encode(utf8Bytes) ?? utf8Bytes;
    final gzBytes = Uint8List.fromList(gzipped);
    try {
      final encrypted = await _channel.invokeMethod<Uint8List>(
        'encrypt',
        {'data': gzBytes},
      );
      if (encrypted != null && encrypted.isNotEmpty) {
        _encryptionActive = true;
        final out = BytesBuilder(copy: false);
        out.add(_magicEncrypted);
        out.add(encrypted);
        return out.toBytes();
      }
    } catch (_) {
      _encryptionActive = false;
    }
    final out = BytesBuilder(copy: false);
    out.add(_magicGzipOnly);
    out.add(gzBytes);
    return out.toBytes();
  }

  Future<List<ZaloMessage>> _decodePayload(Uint8List raw) async {
    if (raw.length <= 4) return [];
    final isEnc = raw[0] == _magicEncrypted[0] &&
        raw[1] == _magicEncrypted[1] &&
        raw[2] == _magicEncrypted[2] &&
        raw[3] == _magicEncrypted[3];
    final isGz = raw[0] == _magicGzipOnly[0] &&
        raw[1] == _magicGzipOnly[1] &&
        raw[2] == _magicGzipOnly[2] &&
        raw[3] == _magicGzipOnly[3];
    if (!isEnc && !isGz) return [];

    Uint8List? gzBytes;
    final body = raw.sublist(4);
    if (isEnc) {
      try {
        gzBytes = await _channel.invokeMethod<Uint8List>(
          'decrypt',
          {'data': body},
        );
      } catch (_) {
        return [];
      }
    } else {
      gzBytes = body;
    }
    if (gzBytes == null || gzBytes.isEmpty) return [];

    try {
      final decodedBytes = GZipDecoder().decodeBytes(gzBytes);
      final jsonStr = utf8.decode(decodedBytes);
      final list = jsonDecode(jsonStr);
      if (list is! List) return [];
      return list
          .whereType<Map<String, dynamic>>()
          .map(ZaloMessage.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  String _msgDedupKey(ZaloMessage m) {
    final id = m.id.trim();
    if (id.isNotEmpty && !id.startsWith('self_pn_')) {
      return 'id:$id';
    }
    final attStr = m.attachments.map((a) => a.name).join(',');
    return 'txt:${m.sender.toLowerCase()}|${m.timeLabel}|${m.text.trim()}|$attStr';
  }

  Future<List<ZaloMessage>> loadTargetMessages(String targetName) async {
    final key = _targetFileKey(targetName);
    final cached = _targetCache[key];
    if (cached != null) return List<ZaloMessage>.from(cached);

    final dir = await _getVaultDir();
    if (dir == null) return [];
    final file = File('${dir.path}/$key.zvault');
    if (!await file.exists()) return [];
    try {
      final raw = await file.readAsBytes();
      final list = await _decodePayload(raw);
      _targetCache[key] = list;
      return List<ZaloMessage>.from(list);
    } catch (_) {
      return [];
    }
  }

  Future<void> appendMessages(List<ZaloMessage> newMessages) async {
    if (newMessages.isEmpty) return;
    final dir = await _getVaultDir();
    if (dir == null) return;

    final byTarget = <String, List<ZaloMessage>>{};
    for (final m in newMessages) {
      final t = m.targetName.trim();
      if (t.isEmpty) continue;
      byTarget.putIfAbsent(t, () => []).add(m);
    }

    for (final entry in byTarget.entries) {
      final key = _targetFileKey(entry.key);
      final existing = await loadTargetMessages(entry.key);
      final merged = <ZaloMessage>[...existing];
      final seen = <String>{for (final m in existing) _msgDedupKey(m)};
      var changed = false;
      for (final m in entry.value) {
        final dk = _msgDedupKey(m);
        if (seen.add(dk)) {
          merged.add(m);
          changed = true;
        }
      }
      if (!changed) continue;
      merged.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
      // Trần an toàn cực lớn cho mỗi hội thoại (50.000 tin/nhóm)
      final finalList = merged.length > 50000
          ? merged.sublist(merged.length - 50000)
          : merged;
      try {
        final encoded = await _encodePayload(finalList);
        final file = File('${dir.path}/$key.zvault');
        final tmp = File('${dir.path}/$key.zvault.tmp');
        await tmp.writeAsBytes(encoded, flush: true);
        if (await file.exists()) await file.delete();
        await tmp.rename(file.path);
        _targetCache[key] = finalList;
      } catch (_) {}
    }
  }

  Future<List<ZaloMessage>> loadRecentHotMessages({
    int perTargetLimit = 300,
    int totalMax = 6000,
  }) async {
    final dir = await _getVaultDir();
    if (dir == null) return [];
    final allRecent = <ZaloMessage>[];
    try {
      final entities = await dir.list().toList();
      for (final ent in entities) {
        if (ent is! File || !ent.path.endsWith('.zvault')) continue;
        try {
          final raw = await ent.readAsBytes();
          final msgs = await _decodePayload(raw);
          if (msgs.isEmpty) continue;
          final key = ent.uri.pathSegments.last.replaceAll('.zvault', '');
          _targetCache[key] = msgs;
          final slice = msgs.length > perTargetLimit
              ? msgs.sublist(msgs.length - perTargetLimit)
              : msgs;
          allRecent.addAll(slice);
        } catch (_) {}
      }
    } catch (_) {}
    allRecent.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    if (allRecent.length > totalMax) {
      return allRecent.sublist(allRecent.length - totalMax);
    }
    return allRecent;
  }

  Future<VaultStats> getStats() async {
    final dir = await _getVaultDir();
    var targetFileCount = 0;
    var totalMessages = 0;
    var totalBytes = 0;
    final perTarget = <VaultTargetStat>[];
    if (dir != null && await dir.exists()) {
      try {
        final entities = await dir.list().toList();
        for (final ent in entities) {
          if (ent is! File || !ent.path.endsWith('.zvault')) continue;
          targetFileCount++;
          final stat = await ent.stat();
          totalBytes += stat.size;
          final key = ent.uri.pathSegments.last.replaceAll('.zvault', '');
          List<ZaloMessage> msgs = _targetCache[key] ?? [];
          if (_targetCache[key] == null) {
            try {
              final raw = await ent.readAsBytes();
              msgs = await _decodePayload(raw);
              _targetCache[key] = msgs;
            } catch (_) {
              msgs = [];
            }
          }
          totalMessages += msgs.length;
          if (msgs.isNotEmpty) {
            final tName = msgs.last.targetName.trim().isNotEmpty
                ? msgs.last.targetName.trim()
                : key;
            DateTime? oldest;
            DateTime? newest;
            for (final m in msgs) {
              if (oldest == null || m.capturedAt.isBefore(oldest)) {
                oldest = m.capturedAt;
              }
              if (newest == null || m.capturedAt.isAfter(newest)) {
                newest = m.capturedAt;
              }
            }
            perTarget.add(VaultTargetStat(
              targetName: tName,
              messageCount: msgs.length,
              bytes: stat.size,
              oldestAt: oldest,
              newestAt: newest,
            ));
          }
        }
      } catch (_) {}
    }
    perTarget.sort((a, b) => b.messageCount.compareTo(a.messageCount));
    var attCount = 0;
    var attBytes = 0;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('getFilesCacheStats');
      if (res != null) {
        attCount = (res['fileCount'] as num?)?.toInt() ?? 0;
        attBytes = (res['totalBytes'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {}

    return VaultStats(
      targetFileCount: targetFileCount,
      totalMessages: totalMessages,
      totalBytes: totalBytes,
      cachedAttachmentCount: attCount,
      cachedAttachmentBytes: attBytes,
      encryptionActive: _encryptionActive,
      targetStats: perTarget,
    );
  }

  Future<({bool ok, String reason})> authenticateDeviceLock({
    String title = 'Xác nhận khóa màn hình',
    String subtitle = 'Xác thực vân tay, khuôn mặt hoặc mã PIN để tiếp tục',
  }) async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'authenticateDeviceLock',
        {'title': title, 'subtitle': subtitle},
      );
      if (res != null) {
        return (
          ok: res['ok'] == true,
          reason: (res['reason'] ?? 'cancelled').toString(),
        );
      }
    } catch (_) {}
    return (ok: false, reason: 'error');
  }

  Future<bool> deleteTargetVault(String targetName) async {
    final key = _targetFileKey(targetName);
    _targetCache.remove(key);
    final dir = await _getVaultDir();
    if (dir == null) return false;
    final file = File('${dir.path}/$key.zvault');
    try {
      if (await file.exists()) {
        await file.delete();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<int> clearAllVaults() async {
    _targetCache.clear();
    final dir = await _getVaultDir();
    if (dir == null || !await dir.exists()) return 0;
    var count = 0;
    try {
      final entities = await dir.list().toList();
      for (final ent in entities) {
        if (ent is File && ent.path.endsWith('.zvault')) {
          try {
            await ent.delete();
            count++;
          } catch (_) {}
        }
      }
    } catch (_) {}
    return count;
  }

  Future<Map<String, int>> cleanOldCachedFiles({int olderThanDays = 30}) async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'cleanOldCachedFiles',
        {'days': olderThanDays},
      );
      if (res != null) {
        return {
          'deletedCount': (res['deletedCount'] as num?)?.toInt() ?? 0,
          'freedBytes': (res['freedBytes'] as num?)?.toInt() ?? 0,
        };
      }
    } catch (_) {}
    return {'deletedCount': 0, 'freedBytes': 0};
  }
}
