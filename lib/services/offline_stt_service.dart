import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

class OfflineSttStatus {
  final bool isReady;
  final int sizeBytes;
  final String modelDir;

  const OfflineSttStatus({
    this.isReady = false,
    this.sizeBytes = 0,
    this.modelDir = '',
  });

  String get sizeLabel {
    if (sizeBytes <= 0) return '0 MB';
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class OfflineSttResult {
  final bool ok;
  final String text;
  final double durationSec;
  final String error;

  const OfflineSttResult({
    required this.ok,
    this.text = '',
    this.durationSec = 0,
    this.error = '',
  });
}

/// Hệ thống nhận dạng giọng nói tiếng Việt 100% Offline (0đ) dùng sherpa-onnx
/// (mô hình Zipformer-Vi INT8) kết hợp Android MediaExtractor + MediaCodec
/// để tự động tách âm thanh từ mọi định dạng audio (.m4a, .mp3, .aac, .ogg, .wav...)
/// và video (.mp4, .mkv, .mov, .webm, .3gp).
class OfflineSttService {
  OfflineSttService._();
  static final OfflineSttService instance = OfflineSttService._();

  static const MethodChannel _vaultChannel = MethodChannel('zalo_tools_dnt/vault');
  static const MethodChannel _fileChannel = MethodChannel('zalo_tools_dnt/file_picker');

  static const String modelDownloadUrl =
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/'
      'sherpa-onnx-zipformer-vi-int8-2025-04-20.tar.bz2';

  static const String _encoderName = 'encoder-epoch-12-avg-8.int8.onnx';
  static const String _decoderName = 'decoder-epoch-12-avg-8.onnx';
  static const String _joinerName = 'joiner-epoch-12-avg-8.int8.onnx';
  static const String _tokensName = 'tokens.txt';

  String? _baseDir;
  bool _bindingsInited = false;
  bool _isModelReadyCached = false;
  sherpa_onnx.OfflineRecognizer? _recognizer;

  bool get isModelReadySync => _isModelReadyCached;

  Future<String> _getModelDir() async {
    if (_baseDir != null && _baseDir!.isNotEmpty) {
      return '$_baseDir/zipformer_vi';
    }
    try {
      final p = await _vaultChannel.invokeMethod<String>('getSttModelDir');
      if (p != null && p.trim().isNotEmpty) {
        _baseDir = p.trim();
        return '$_baseDir/zipformer_vi';
      }
    } catch (_) {}
    _baseDir = '${Directory.systemTemp.path}/zalo_dnt_stt_models';
    return '$_baseDir/zipformer_vi';
  }

  Future<OfflineSttStatus> getStatus() async {
    final dirPath = await _getModelDir();
    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      _isModelReadyCached = false;
      return OfflineSttStatus(isReady: false, sizeBytes: 0, modelDir: dirPath);
    }
    final reqFiles = [
      File('$dirPath/$_encoderName'),
      File('$dirPath/$_decoderName'),
      File('$dirPath/$_joinerName'),
      File('$dirPath/$_tokensName'),
    ];
    var allOk = true;
    var totalBytes = 0;
    for (final f in reqFiles) {
      if (!await f.exists()) {
        allOk = false;
      } else {
        final sz = await f.length();
        if (sz <= 0) allOk = false;
        totalBytes += sz;
      }
    }
    _isModelReadyCached = allOk;
    return OfflineSttStatus(
      isReady: allOk,
      sizeBytes: totalBytes,
      modelDir: dirPath,
    );
  }

  Future<({bool ok, String message})> downloadAndInstallModel({
    void Function(double progress, String stage)? onProgress,
  }) async {
    final dirPath = await _getModelDir();
    final dir = Directory(dirPath);
    await dir.create(recursive: true);
    final archiveFile = File('$dirPath/model_download.tar.bz2');

    try {
      onProgress?.call(0.02, 'Đang kết nối máy chủ tải mô hình tiếng Việt...');
      final client = http.Client();
      try {
        final req = http.Request('GET', Uri.parse(modelDownloadUrl));
        final resp = await client.send(req);
        if (resp.statusCode != 200) {
          return (
            ok: false,
            message: 'Không tải được mô hình (HTTP ${resp.statusCode}).',
          );
        }
        final total = resp.contentLength ?? (74 * 1024 * 1024);
        var received = 0;
        final sink = archiveFile.openWrite();
        await for (final chunk in resp.stream) {
          sink.add(chunk);
          received += chunk.length;
          final pct = (received / total).clamp(0.0, 1.0);
          final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
          final mbAll = (total / (1024 * 1024)).toStringAsFixed(1);
          onProgress?.call(
            0.05 + pct * 0.78,
            'Đang tải mô hình tiếng Việt: $mbDone / $mbAll MB',
          );
        }
        await sink.flush();
        await sink.close();
      } finally {
        client.close();
      }

      onProgress?.call(0.86, 'Đang giải nén mô hình ONNX (mất vài giây)...');
      final compressedBytes = await archiveFile.readAsBytes();
      final tarBytes = BZip2Decoder().decodeBytes(compressedBytes);
      final archive = TarDecoder().decodeBytes(tarBytes);

      final needed = <String>{
        _encoderName,
        _decoderName,
        _joinerName,
        _tokensName,
      };
      var extractedCount = 0;
      for (final file in archive) {
        if (!file.isFile) continue;
        final baseName = file.name.split('/').last;
        if (!needed.contains(baseName)) continue;
        final outFile = File('$dirPath/$baseName');
        await outFile.writeAsBytes(file.content as List<int>, flush: true);
        extractedCount++;
        onProgress?.call(
          0.88 + (extractedCount / needed.length) * 0.11,
          'Đã giải nén $baseName ($extractedCount/${needed.length})',
        );
      }

      if (await archiveFile.exists()) {
        await archiveFile.delete();
      }

      final st = await getStatus();
      if (!st.isReady) {
        return (
          ok: false,
          message: 'Giải nén thiếu tệp mô hình. Vui lòng thử tải lại.',
        );
      }
      onProgress?.call(1.0, 'Mô hình tiếng Việt Offline đã sẵn sàng (${st.sizeLabel}).');
      return (
        ok: true,
        message: 'Đã cài xong mô hình phiên âm tiếng Việt Offline (${st.sizeLabel}).',
      );
    } catch (e) {
      try {
        if (await archiveFile.exists()) await archiveFile.delete();
      } catch (_) {}
      return (ok: false, message: 'Lỗi tải/giải nén mô hình: $e');
    }
  }

  Future<void> deleteModel() async {
    _recognizer?.free();
    _recognizer = null;
    _isModelReadyCached = false;
    final dirPath = await _getModelDir();
    final dir = Directory(dirPath);
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<sherpa_onnx.OfflineRecognizer?> _ensureRecognizer() async {
    if (_recognizer != null) return _recognizer;
    final st = await getStatus();
    if (!st.isReady) return null;
    if (!_bindingsInited) {
      await sherpa_onnx.initBindingsAsync();
      _bindingsInited = true;
    }
    final d = st.modelDir;
    final config = sherpa_onnx.OfflineRecognizerConfig(
      model: sherpa_onnx.OfflineModelConfig(
        transducer: sherpa_onnx.OfflineTransducerModelConfig(
          encoder: '$d/$_encoderName',
          decoder: '$d/$_decoderName',
          joiner: '$d/$_joinerName',
        ),
        tokens: '$d/$_tokensName',
        numThreads: 2,
        provider: 'cpu',
      ),
    );
    _recognizer = sherpa_onnx.OfflineRecognizer(config);
    return _recognizer;
  }

  Future<({String name, String path})?> pickMediaFileToTempPath() async {
    try {
      final res = await _fileChannel
          .invokeMapMethod<String, dynamic>('pickMediaToTempPath');
      if (res == null) return null;
      final path = (res['path'] ?? '').toString().trim();
      final name = (res['name'] ?? 'media').toString().trim();
      if (path.isEmpty) return null;
      return (name: name, path: path);
    } catch (_) {
      return null;
    }
  }

  Future<OfflineSttResult> transcribeBytes(
    Uint8List bytes, {
    String ext = 'm4a',
  }) async {
    if (bytes.isEmpty) {
      return const OfflineSttResult(ok: false, error: 'Dữ liệu âm thanh trống.');
    }
    final tmpPath =
        '${Directory.systemTemp.path}/stt_in_${DateTime.now().microsecondsSinceEpoch}.$ext';
    final tmpFile = File(tmpPath);
    try {
      await tmpFile.writeAsBytes(bytes, flush: true);
      return await transcribeFile(tmpPath);
    } catch (e) {
      return OfflineSttResult(ok: false, error: 'Lỗi ghi tệp tạm: $e');
    } finally {
      try {
        if (await tmpFile.exists()) await tmpFile.delete();
      } catch (_) {}
    }
  }

  Future<OfflineSttResult> transcribeFile(String inputPath) async {
    final recognizer = await _ensureRecognizer();
    if (recognizer == null) {
      return const OfflineSttResult(
        ok: false,
        error: 'Chưa tải mô hình tiếng Việt Offline (vào Cài đặt để tải 1 lần ~74 MB).',
      );
    }

    String wavPath = '';
    double durationSec = 0;
    try {
      final extracted = await _vaultChannel.invokeMapMethod<String, dynamic>(
        'extractAudioToWav16k',
        {'inputPath': inputPath},
      );
      if (extracted == null || extracted['ok'] != true) {
        final err = (extracted?['error'] ?? 'Không tách được luồng âm thanh từ tệp này.').toString();
        return OfflineSttResult(ok: false, error: err);
      }
      wavPath = (extracted['wavPath'] ?? '').toString();
      durationSec = (extracted['durationSec'] as num?)?.toDouble() ?? 0;
      if (wavPath.isEmpty || !await File(wavPath).exists()) {
        return const OfflineSttResult(
          ok: false,
          error: 'Tệp âm thanh sau giải mã bị trống.',
        );
      }

      final wave = sherpa_onnx.readWave(wavPath);
      final samples = wave.samples;
      final sr = wave.sampleRate > 0 ? wave.sampleRate : 16000;
      if (samples.isEmpty) {
        return const OfflineSttResult(
          ok: false,
          error: 'Không phát hiện tín hiệu âm thanh trong tệp.',
        );
      }

      // Chia nhỏ từng đoạn 25 giây để dịch mượt cả audio/video dài mà không tốn RAM
      final chunkSamples = sr * 25;
      final parts = <String>[];
      for (var start = 0; start < samples.length; start += chunkSamples) {
        final end = (start + chunkSamples < samples.length)
            ? start + chunkSamples
            : samples.length;
        if (end - start < sr ~/ 5) break; // bỏ mảnh < 0.2s cuối
        final slice = Float32List.sublistView(samples, start, end);
        final stream = recognizer.createStream();
        try {
          stream.acceptWaveform(samples: slice, sampleRate: sr);
          recognizer.decode(stream);
          final segText = recognizer.getResult(stream).text.trim();
          if (segText.isNotEmpty) {
            parts.add(segText);
          }
        } finally {
          stream.free();
        }
      }

      final formatted = _formatVietnameseTranscript(parts.join(' '));
      return OfflineSttResult(
        ok: true,
        text: formatted,
        durationSec: durationSec > 0 ? durationSec : (samples.length / sr),
      );
    } catch (e) {
      return OfflineSttResult(ok: false, error: 'Lỗi phiên âm offline: $e');
    } finally {
      if (wavPath.isNotEmpty) {
        try {
          final wf = File(wavPath);
          if (await wf.exists()) await wf.delete();
        } catch (_) {}
      }
    }
  }

  Future<({List<Uint8List> frames, double durationSec})> extractVideoKeyframes(
    String inputPath, {
    int count = 3,
  }) async {
    try {
      final res = await _vaultChannel.invokeMapMethod<String, dynamic>(
        'extractVideoKeyframes',
        {'inputPath': inputPath, 'count': count},
      );
      if (res != null && res['ok'] == true) {
        final rawList = (res['frames'] as List<dynamic>? ?? []);
        final frames = rawList
            .whereType<Uint8List>()
            .where((b) => b.isNotEmpty)
            .toList();
        final dur = (res['durationSec'] as num?)?.toDouble() ?? 0.0;
        return (frames: frames, durationSec: dur);
      }
    } catch (_) {}
    return (frames: <Uint8List>[], durationSec: 0.0);
  }

  static bool isAudioOrVideoFileName(String name) {
    final low = name.trim().toLowerCase();
    return RegExp(
      r'\.(m4a|aac|mp3|ogg|opus|wav|flac|amr|3gp|mp4|mkv|mov|webm)$',
    ).hasMatch(low);
  }

  static bool isVideoFileName(String name) {
    final low = name.trim().toLowerCase();
    return RegExp(r'\.(mp4|mkv|mov|webm|3gp)$').hasMatch(low);
  }

  static String _formatVietnameseTranscript(String raw) {
    final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return '';
    // Zipformer-Vi trả về chữ IN HOA toàn bộ -> chuyển về chữ thường, viết hoa chữ cái đầu câu
    final lower = clean.toLowerCase();
    return lower[0].toUpperCase() + lower.substring(1);
  }
}
