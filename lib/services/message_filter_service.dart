import '../models/zalo_message.dart';

class MessageFilterService {
  static final RegExp _timeRegex = RegExp(r'\b([01]?\d|2[0-3]):[0-5]\d\b');
  static final RegExp _zaloShortcodeRegex = RegExp(r'\/-[a-zA-Z0-9_]+');
  static final RegExp _emoticonTokenRegex =
      RegExp(r'(^|\s)(:>|:[oO]|:-?\(\(|:-?[hH]|:\)\)|:-\(|:-\)|;-\))(?=\s|$)');
  static final RegExp _fileSizeLineRegex =
      RegExp(r'^\d+(?:[.,]\d+)?\s*(b|kb|mb|gb|tb)$', caseSensitive: false);
  static final RegExp _pureTimeLineRegex = RegExp(
    r'^(\d{1,2}:\d{2}|hôm qua|hôm nay|hôm kia)(\s+(hôm qua|hôm nay|am|pm))?$',
    caseSensitive: false,
  );
  static final RegExp _fileExtRegex = RegExp(
    r'\.(pdf|doc|docx|xls|xlsx|xlsm|ppt|pptx|txt|csv|zip|rar|7z|png|jpg|jpeg|webp|gif|mp3|mp4|m4a|wav)$',
    caseSensitive: false,
  );
  static final RegExp _urlRegex = RegExp(
    r'(https?:\/\/|www\.|docs\.google\.com|drive\.google\.com|forms\.gle|zalo\.me)',
    caseSensitive: false,
  );
  static final RegExp _dateTimeHintRegex = RegExp(
    r'(\b\d{1,2}\s*[:hH]\s*\d{0,2}\b|\b\d{1,2}\s*[\/\-]\s*\d{1,2}(\s*[\/\-]\s*\d{2,4})?\b)',
  );

  static const Set<String> _uiNoiseLines = {
    'tải về để xem lâu dài',
    'lưu về máy',
    'tải về',
    'tải xuống',
    'đã tải về',
    'chuyển tiếp',
    'trả lời',
    'thu hồi',
    'đã xem',
    'đã nhận',
    'đã gửi',
    'đang gửi',
    'xem thêm',
    'xem trước',
    'mở bằng',
    'ghim tin nhắn',
    'thích',
    'chia sẻ',
    'hd',
    'xem',
    'mở',
    'sao chép',
    'xóa',
  };

  static const Set<String> _uselessExactReplies = {
    'ok',
    'oke',
    'oki',
    'okie',
    'okela',
    'ok anh',
    'ok chi',
    'ok thầy',
    'ok cô',
    'ok ạ',
    'vâng',
    'vang',
    'vâng ạ',
    'vang a',
    'dạ',
    'da',
    'dạ vâng',
    'da vang',
    'dạ vâng ạ',
    'dạ rõ',
    'dạ rõ ạ',
    'dạ ok',
    'dạ ok ạ',
    'rõ',
    'đã rõ',
    'da ro',
    'đã nhận',
    'da nhan',
    'đã nhận ạ',
    'đã xem',
    'da xem',
    'nhất trí',
    'nhat tri',
    'nhất trí ạ',
    'đồng ý',
    'dong y',
    'cảm ơn',
    'cam on',
    'cám ơn',
    'cảm ơn ạ',
    'cảm ơn nhiều',
    'cảm ơn thầy',
    'cảm ơn cô',
    'cảm ơn anh',
    'cảm ơn chị',
    'cảm ơn sếp',
    'cảm ơn đ/c',
    'em cảm ơn',
    'em cảm ơn ạ',
    'thanks',
    'thank you',
    'tks',
    'ty',
    'chúc mừng',
    'chuc mung',
    'hi',
    'hello',
    'chào',
    'chao',
    'chào cả nhà',
    'chào mọi người',
    'haha',
    'hihi',
    'hehe',
    'huhu',
    'kaka',
    'kkk',
    'hì',
    'hi hi',
    'ha ha',
    '1',
    '2',
    '3',
  };

  static const List<String> _systemPatterns = [
    'tin nhắn đã được thu hồi',
    'đã thu hồi một tin nhắn',
    'đã tham gia nhóm',
    'đã rời nhóm',
    'đã đổi tên nhóm',
    'đã ghim một tin nhắn',
    'đã bỏ ghim',
    'bắt đầu cuộc gọi',
    'cuộc gọi nhỡ',
    'cuộc gọi thoại',
    'cuộc gọi video',
    'đã trở thành trưởng nhóm',
    'đã trở thành phó nhóm',
    'đã thay đổi ảnh đại diện nhóm',
  ];

  static const List<String> _usefulKeywords = [
    'họp',
    'nộp',
    'hạn',
    'báo cáo',
    'kế hoạch',
    'lịch',
    'công văn',
    'thông báo',
    'tb:',
    'đ/c',
    'đồng chí',
    'thầy',
    'cô',
    'phụ cấp',
    'cập nhật',
    'hồ sơ',
    'điểm',
    'lớp',
    'học sinh',
    'phụ huynh',
    'gửi',
    'file',
    'mẫu',
    'danh sách',
    'kiểm tra',
    'thi',
    'chấm',
    'dạy',
    'tiết',
    'giờ',
    'ngày',
    'tuần',
    'tháng',
    'phòng',
    'trường',
    'sở',
    'ubnd',
    'xã',
    'huyện',
    'tỉnh',
    'gấp',
    'khẩn',
    'lưu ý',
    'nhắc',
    'triển khai',
    'hoàn thành',
    'ký',
    'duyệt',
    'xác nhận',
    'đăng ký',
    'tham gia',
    'tập huấn',
    'chuyên môn',
    'chủ nhiệm',
    'sổ đầu bài',
    'vnedu',
    'smas',
    'kính gửi',
    'trân trọng',
    'yêu cầu',
    'đề nghị',
    'phân công',
    'trực',
    'hội nghị',
    'đại hội',
    'tổng kết',
    'sơ kết',
    'nhiệm vụ',
    'chỉ đạo',
    'hướng dẫn',
    'quyết định',
    'biên bản',
    'thâm niên',
    'lương',
    'bảo hiểm',
    'tiêm',
    'khám',
    'chứng chỉ',
    'đánh giá',
    'xếp loại',
  ];

  static String sanitizeTimeLabel(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final m = _timeRegex.firstMatch(trimmed);
    return m != null ? m.group(0)! : '';
  }

  static bool _isNoiseAttachmentName(String name) {
    final lower = name.trim().toLowerCase();
    if (lower.isEmpty) return true;
    if (_uiNoiseLines.contains(lower)) return true;
    if (_fileSizeLineRegex.hasMatch(lower)) return true;
    if (_pureTimeLineRegex.hasMatch(lower)) return true;
    if (lower == 'file' || lower == 'attachment') return true;
    return false;
  }

  static List<ZaloAttachment> sanitizeAttachments(List<ZaloAttachment> raw) {
    final Map<String, ZaloAttachment> byKey = {};
    for (final a in raw) {
      final cleanName = a.name.replaceAll(RegExp(r'\s+'), ' ').trim();
      final cleanUrl = a.url.trim();
      if (_isNoiseAttachmentName(cleanName)) continue;

      final hasExt = _fileExtRegex.hasMatch(cleanName);
      final hasValidUrl = cleanUrl.startsWith('http://') ||
          cleanUrl.startsWith('https://') ||
          cleanUrl.startsWith('blob:');
      if (!hasExt && !hasValidUrl) continue;

      final key = cleanName.toLowerCase();
      final existing = byKey[key];
      if (existing == null ||
          (existing.url.isEmpty && cleanUrl.isNotEmpty) ||
          (existing.localPath.isEmpty && a.localPath.isNotEmpty)) {
        byKey[key] = ZaloAttachment(
          name: cleanName,
          url: cleanUrl.isNotEmpty ? cleanUrl : (existing?.url ?? ''),
          mimeType: a.mimeType.isNotEmpty ? a.mimeType : (existing?.mimeType ?? ''),
          sizeLabel: a.sizeLabel.isNotEmpty ? a.sizeLabel : (existing?.sizeLabel ?? ''),
          localPath: a.localPath.isNotEmpty ? a.localPath : (existing?.localPath ?? ''),
        );
      }
    }
    return byKey.values.toList();
  }

  static String sanitizeMessageText(
    String raw, {
    String sender = '',
    List<ZaloAttachment> attachments = const [],
  }) {
    if (raw.trim().isEmpty) return '';

    var text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    text = text.replaceAll(_zaloShortcodeRegex, ' ');
    text = text.replaceAll(_emoticonTokenRegex, ' ');

    final senderLower = sender.trim().toLowerCase();
    final attNames = attachments.map((a) => a.name.toLowerCase()).toSet();

    final lines = text.split('\n');
    final cleanedLines = <String>[];
    var removedSenderOnce = false;

    for (final rawLine in lines) {
      final line = rawLine.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (line.isEmpty) continue;
      final lower = line.toLowerCase();

      if (!removedSenderOnce &&
          senderLower.isNotEmpty &&
          (lower == senderLower || senderLower.endsWith(lower) && lower.length >= 4)) {
        removedSenderOnce = true;
        continue;
      }
      if (_uiNoiseLines.contains(lower)) continue;
      if (_fileSizeLineRegex.hasMatch(lower)) continue;
      if (_pureTimeLineRegex.hasMatch(lower)) continue;
      if (attNames.contains(lower)) continue;
      final strippedSym =
          lower.replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');
      if (strippedSym.isEmpty) continue;

      cleanedLines.add(line);
    }

    var result = cleanedLines.join('\n').trim();
    if (attachments.isNotEmpty && result.isNotEmpty) {
      final joinedSingle = result.replaceAll('\n', ' ').toLowerCase();
      for (final att in attachments) {
        if (joinedSingle == att.name.toLowerCase()) {
          return '';
        }
      }
    }
    return result;
  }

  static ZaloMessage sanitizeMessage(ZaloMessage msg) {
    final cleanAtts = sanitizeAttachments(msg.attachments);
    final cleanTime = sanitizeTimeLabel(msg.timeLabel);
    final cleanSender =
        msg.sender.trim().isEmpty ? msg.targetName.trim() : msg.sender.trim();
    final cleanText = sanitizeMessageText(
      msg.text,
      sender: cleanSender,
      attachments: cleanAtts,
    );
    return ZaloMessage(
      id: msg.id,
      targetName: msg.targetName.trim(),
      sender: cleanSender,
      text: cleanText,
      timeLabel: cleanTime,
      isSelf: msg.isSelf,
      isGroupAdmin: msg.isGroupAdmin,
      senderRole: msg.senderRole.trim(),
      attachments: cleanAtts,
      capturedAt: msg.capturedAt,
      analyzed: msg.analyzed,
    );
  }

  static bool isUsefulMessage(ZaloMessage msg) {
    if (msg.attachments.isNotEmpty) return true;

    final text = msg.text.trim();
    if (text.isEmpty) return false;

    final lower = text.toLowerCase();
    final senderLower = msg.sender.trim().toLowerCase();

    // Bỏ tin chỉ lặp lại tên người gửi hoặc ký tự rời + tên người gửi (lỗi bubble ảnh/sticker)
    final singleLineLower = lower.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (senderLower.isNotEmpty &&
        (singleLineLower == senderLower ||
            senderLower.contains(singleLineLower) && singleLineLower.length <= senderLower.length + 2)) {
      return false;
    }

    for (final sys in _systemPatterns) {
      if (lower.contains(sys)) return false;
    }

    final norm = lower
        .replaceAll(RegExp(r'[.,!?;:~`"()\[\]{}]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (norm.isEmpty) return false;
    if (_uselessExactReplies.contains(norm)) return false;
    if (norm.length <= 2) return false;

    if (_urlRegex.hasMatch(text)) return true;

    for (final kw in _usefulKeywords) {
      if (lower.contains(kw)) return true;
    }

    if (_dateTimeHintRegex.hasMatch(text) && norm.length >= 10) return true;

    final wordCount = norm.split(' ').where((w) => w.isNotEmpty).length;
    if (norm.length >= 20 && wordCount >= 4) return true;

    return false;
  }

  static String contentSignature(ZaloMessage msg) {
    final atts = msg.attachments.map((a) => a.name.toLowerCase()).join('|');
    final normText =
        msg.text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    return '${msg.targetName.toLowerCase()}::${msg.sender.toLowerCase()}::$normText::$atts';
  }

  static List<ZaloMessage> sanitizeAndFilterMessages(List<ZaloMessage> input) {
    final result = <ZaloMessage>[];
    final seenSignatures = <String>{};

    for (final raw in input) {
      final clean = sanitizeMessage(raw);
      if (!isUsefulMessage(clean)) continue;
      final sig = contentSignature(clean);
      if (seenSignatures.contains(sig)) continue;
      seenSignatures.add(sig);
      result.add(clean);
    }
    return result;
  }
}
