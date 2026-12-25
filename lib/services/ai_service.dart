import 'dart:typed_data';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/ai_chat_message.dart';
import '../models/app_settings.dart';
import '../models/file_analysis.dart';
import '../models/knowledge_file.dart';
import '../models/monitored_target.dart';
import '../models/reminder_item.dart';
import '../models/work_task.dart';
import '../models/zalo_message.dart';
import 'file_parser_service.dart';
import 'local_search_service.dart';
import 'web_link_inspector_service.dart';

class AiReplyItem {
  final String replyText;
  final String quoteMessageId;
  final String quoteMessageText;
  final List<String> attachFileIds;

  const AiReplyItem({
    required this.replyText,
    this.quoteMessageId = '',
    this.quoteMessageText = '',
    this.attachFileIds = const [],
  });
}

class AiBatchAnalysisResult {
  final String summary;
  final String voiceSummary;
  final List<WorkTask> tasks;
  final List<ReminderItem> reminders;
  final String? suggestedReply;
  final List<AiReplyItem> suggestedReplies;
  final String usedApiName;
  final bool isRelevantToUser;
  final MessageImportance importance;

  const AiBatchAnalysisResult({
    required this.summary,
    this.voiceSummary = '',
    required this.tasks,
    this.reminders = const [],
    this.suggestedReply,
    this.suggestedReplies = const [],
    this.usedApiName = '',
    this.isRelevantToUser = true,
    this.importance = MessageImportance.medium,
  });
}

class AiFileAnalysisResult {
  final String summary;
  final String voiceSummary;
  final List<String> keyPoints;
  final List<String> extractedTasks;
  final List<ReminderItem> reminders;
  final String usedApiName;
  final bool isRelevantToUser;
  final bool isOfficialDocument;
  final MessageImportance importance;

  const AiFileAnalysisResult({
    required this.summary,
    this.voiceSummary = '',
    required this.keyPoints,
    required this.extractedTasks,
    this.reminders = const [],
    this.usedApiName = '',
    this.isRelevantToUser = true,
    this.isOfficialDocument = false,
    this.importance = MessageImportance.medium,
  });
}


class AiDirectAnswerResult {
  final String answer;
  final String usedApiName;
  final List<String> usedSources;

  const AiDirectAnswerResult({
    required this.answer,
    this.usedApiName = '',
    this.usedSources = const [],
  });
}

class PersonaLearnResult {
  final String groupNotes;
  final List<MemberAddressingRule> memberRules;

  const PersonaLearnResult({
    required this.groupNotes,
    this.memberRules = const [],
  });
}

class AiService {
  /// Chuyển đổi linh hoạt chuỗi ngày giờ ISO hoặc định dạng Việt Nam
  /// (VD: "2026-12-12T14:00:00", "14:00 12/12/2026", "12/12/2026 14h30", "12/12/2026")
  static DateTime? tryParseFlexibleDateTime(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;

    final iso = DateTime.tryParse(s);
    if (iso != null) return iso;

    final now = DateTime.now();

    // 1. Giờ trước, ngày sau: "14:00 12/12/2026", "14h30 ngày 12/12", "8h 15-12-2026"
    final mTimeDate = RegExp(
      r'(\d{1,2})\s*[:hH]\s*(\d{2})?[^\d]{1,12}(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?',
    ).firstMatch(s);
    if (mTimeDate != null) {
      final hour = int.tryParse(mTimeDate.group(1) ?? '');
      final min = int.tryParse(mTimeDate.group(2) ?? '0') ?? 0;
      final day = int.tryParse(mTimeDate.group(3) ?? '');
      final month = int.tryParse(mTimeDate.group(4) ?? '');
      var year = int.tryParse(mTimeDate.group(5) ?? '') ?? now.year;
      if (year < 100) year += 2000;
      if (hour != null &&
          day != null &&
          month != null &&
          hour >= 0 &&
          hour <= 23 &&
          min >= 0 &&
          min <= 59 &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        return DateTime(year, month, day, hour, min);
      }
    }

    // 2. Ngày trước, giờ sau: "12/12/2026 14:00", "12/12/2026 lúc 14h30"
    final mDateTime = RegExp(
      r'(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?[^\d]{1,12}(\d{1,2})\s*[:hH]\s*(\d{2})?',
    ).firstMatch(s);
    if (mDateTime != null) {
      final day = int.tryParse(mDateTime.group(1) ?? '');
      final month = int.tryParse(mDateTime.group(2) ?? '');
      var year = int.tryParse(mDateTime.group(3) ?? '') ?? now.year;
      if (year < 100) year += 2000;
      final hour = int.tryParse(mDateTime.group(4) ?? '');
      final min = int.tryParse(mDateTime.group(5) ?? '0') ?? 0;
      if (hour != null &&
          day != null &&
          month != null &&
          hour >= 0 &&
          hour <= 23 &&
          min >= 0 &&
          min <= 59 &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        return DateTime(year, month, day, hour, min);
      }
    }

    // 3. Chỉ có ngày dd/MM/yyyy hoặc dd/MM -> mặc định 07:30 sáng
    final mDateOnly = RegExp(
      r'(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?',
    ).firstMatch(s);
    if (mDateOnly != null) {
      final day = int.tryParse(mDateOnly.group(1) ?? '');
      final month = int.tryParse(mDateOnly.group(2) ?? '');
      var year = int.tryParse(mDateOnly.group(3) ?? '') ?? now.year;
      if (year < 100) year += 2000;
      if (day != null &&
          month != null &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        return DateTime(year, month, day, 7, 30);
      }
    }

    return null;
  }

  static String buildSpokenReminderForTask(WorkTask t) {
    final buf = StringBuffer('Nhắc lịch: ${t.title}');
    if (t.location.trim().isNotEmpty) {
      buf.write(', tại ${t.location.trim()}');
    }
    if (t.requiredDocs.trim().isNotEmpty) {
      buf.write(', cần chuẩn bị ${t.requiredDocs.trim()}');
    }
    return buf.toString();
  }
  String _currentTimeContext() {
    final now = DateTime.now();
    const weekdays = [
      '',
      'Thứ Hai',
      'Thứ Ba',
      'Thứ Tư',
      'Thứ Năm',
      'Thứ Sáu',
      'Thứ Bảy',
      'Chủ Nhật',
    ];
    final formatted = DateFormat('yyyy-MM-dd HH:mm').format(now);
    return '$formatted (${weekdays[now.weekday]}, múi giờ Việt Nam UTC+7)';
  }

  MessageImportance _parseMessageImportance(dynamic raw) {
    final s = (raw ?? 'medium').toString().trim().toLowerCase();
    if (s == 'high' || s == 'urgent' || s == 'cao' || s == 'quan trọng') {
      return MessageImportance.high;
    }
    if (s == 'low' || s == 'thấp' || s == 'thap') {
      return MessageImportance.low;
    }
    return MessageImportance.medium;
  }

  TaskCategory _parseCategory(String? raw) {
    final v = (raw ?? '').trim().toLowerCase();
    switch (v) {
      case 'meeting':
        return TaskCategory.meeting;
      case 'submission':
        return TaskCategory.submission;
      case 'teaching':
        return TaskCategory.teaching;
      case 'homeroom':
        return TaskCategory.homeroom;
      default:
        return TaskCategory.admin;
    }
  }

  static MemberAddressingRule? _matchMemberRule(
    List<MemberAddressingRule> rules,
    String senderName,
  ) {
    final norm = senderName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (norm.isEmpty || rules.isEmpty) return null;
    for (final r in rules) {
      final rn = r.memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (rn.isNotEmpty && rn == norm) return r;
    }
    for (final r in rules) {
      final rn = r.memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (rn.length >= 3 && (norm.contains(rn) || rn.contains(norm))) return r;
    }
    return null;
  }

  String _buildPersonalContextSection(
    AppSettings settings,
    String targetName,
    String myRoleNote, {
    String aiPersonaNotes = '',
    bool isGroup = true,
    List<MemberAddressingRule> memberAddressingRules = const [],
    String activeSender = '',
  }) {
    final profileText = settings.formattedUserProfile;
    final cleanRole = myRoleNote.trim();
    final cleanPersona = aiPersonaNotes.trim();
    final cleanSender = activeSender.trim();
    final matchedMember = (isGroup && cleanSender.isNotEmpty)
        ? _matchMemberRule(memberAddressingRules, cleanSender)
        : null;
    if (profileText.isEmpty &&
        cleanRole.isEmpty &&
        cleanPersona.isEmpty &&
        matchedMember == null &&
        !(isGroup && cleanSender.isNotEmpty)) {
      return '';
    }

    final buf = StringBuffer();
    buf.writeln('\nHồ sơ cá nhân của người dùng (Tôi):');
    if (profileText.isNotEmpty) {
      buf.writeln(profileText);
    }
    if (cleanRole.isNotEmpty) {
      buf.writeln('- Vai trò riêng trong nhóm/hội thoại "$targetName": $cleanRole');
    }
    if (cleanPersona.isNotEmpty) {
      buf.writeln('Hồ sơ giao tiếp & quy tắc chung của Tôi trong "$targetName":');
      buf.writeln(cleanPersona);
    }
    if (isGroup && cleanSender.isNotEmpty) {
      if (matchedMember != null) {
        buf.writeln(
            'QUY TẮC XƯNG HÔ RIÊNG VỚI THÀNH VIÊN "$cleanSender" (BẮT BUỘC ƯU TIÊN HƠN QUY TẮC CHUNG NHÓM):');
        buf.writeln('- ${matchedMember.toPromptLine()}');
      } else {
        buf.writeln(
            'Lưu ý xưng hô trong nhóm lớn với "$cleanSender": Chưa có hồ sơ xưng hô riêng cho người này. Nếu tên hiển thị có sẵn chức danh/vai vế (Thầy/Cô/Anh/Chị/BGH/PHHS...) thì gọi đúng theo chức danh đó; nếu KHÔNG rõ vai vế, BẮT BUỘC dùng lối nói trung tính, lịch sự (VD: "Dạ vâng, nội dung cụ thể là..." hoặc không gọi bừa anh/chị/em/bạn) để tránh thất lễ.');
      }
    }
    buf.writeln('Quy tắc xử lý theo Hồ sơ cá nhân:');
    buf.writeln(
        '- Khi soạn "suggestedReply", BẮT BUỘC dùng đúng cách xưng hô, giọng điệu, cấp bậc và góc nhìn phù hợp với hồ sơ/vai trò này.');
    if (settings.strictPersonalFilter) {
      buf.writeln(
          '- LẬP LUẬN TRƯỚC KHI CHẤM "isRelevantToUser" (điền ngắn vào "relevanceReason"):');
      buf.writeln(
          '  + CHỈ đặt "isRelevantToUser": true khi: (1) nhắc trực tiếp tên/biệt danh/@tag/chức vụ/lớp/môn/tổ/ban kiêm nhiệm của Tôi; HOẶC (2) là thông báo/chỉ đạo/lịch họp/hạn nộp thực sự áp dụng cho TOÀN THỂ nhóm (@All, tất cả thành viên, toàn trường) mà Tôi phải thực hiện; HOẶC (3) chat cá nhân 1-1 có câu hỏi/công việc/thông tin thực chất.');
      buf.writeln(
          '  + BẮT BUỘC đặt "isRelevantToUser": false (và để "tasks": [], "extractedTasks": [], "reminders": [], "voiceSummary": "") khi: (a) chỉ nhắc/giao việc/nhắc lịch cho người khác, lớp khác, môn khác, tổ/ban khác không khớp hồ sơ của Tôi; (b) 2 thành viên khác trong nhóm đang trao đổi riêng với nhau; (c) tin xã giao, xác nhận ngắn, cảm ơn, chúc mừng, sticker/emoji ("ok", "vâng", "dạ", "cảm ơn", "đã nhận", "nhất trí", "👍"); (d) thành viên khác báo họ đã xong việc ("em nộp rồi", "lớp khác đã ký").');
    } else {
      buf.writeln(
          '- Ưu tiên trích xuất các công việc, lịch hẹn và tóm tắt liên quan đến hồ sơ/vai trò trên hoặc áp dụng chung cho cả nhóm.');
    }
    return buf.toString();
  }

  static bool? _parseStrictRelevanceBool(dynamic raw) {
    if (raw is bool) return raw;
    if (raw is String) {
      final low = raw.trim().toLowerCase();
      if (low == 'true' || low == '1' || low == 'yes') return true;
      if (low == 'false' || low == '0' || low == 'no') return false;
    }
    return null;
  }

  static final RegExp _socialOnlyRegex = RegExp(
    r'^(ok|oke|okay|okie|uk|uh|uhm|ừ|ừm|vâng|dạ|dạ vâng|vâng ạ|dạ ạ|rồi|rồi ạ|đã nhận|đã rõ|rõ rồi|nhất trí|đồng ý|cảm ơn|cám ơn|cảm ơn ạ|thanks|thank you|tks|tk|ty|chúc mừng|tuyệt vời|hay quá|đẹp quá|haha|hihi|kaka|hjhj|like|đã thả cảm xúc|đã bày tỏ cảm xúc|sticker|nhãn dán|biểu cảm|[\s\.,!~\-\+\?👍👌❤️♥️🙏🎉👏😊😄😁😂🤣😍🥰🤝✅💯🔥]+)+$',
    caseSensitive: false,
  );

  static bool _isPureSocialChatterBatch(
    List<ZaloMessage> messages, {
    required bool isGroup,
    required AppSettings settings,
  }) {
    if (!isGroup || messages.isEmpty) return false;
    final incoming = messages.where((m) => !m.isSelf).toList();
    if (incoming.isEmpty) return false;

    final userTokens = <String>[];
    for (final raw in [settings.userFullName, settings.userAliases]) {
      for (final part in raw.split(RegExp(r'[,;/|]'))) {
        final f = _foldVietnamese(part).trim();
        if (f.length >= 2) userTokens.add(f);
      }
    }

    for (final m in incoming) {
      if (m.attachments.isNotEmpty) return false;
      final txt = m.text.trim();
      if (txt.isEmpty) continue;
      if (txt.contains('?') || txt.contains('@all') || txt.contains('@All')) {
        return false;
      }
      final folded = _foldVietnamese(txt);
      for (final tok in userTokens) {
        if (folded.contains(tok)) return false;
      }
      if (txt.length > 36) return false;
      if (!_socialOnlyRegex.hasMatch(txt)) return false;
    }
    return true;
  }

  static String _foldVietnamese(String input) {
    var s = input.toLowerCase();
    const groups = <String, String>{
      'a': 'àáạảãâầấậẩẫăằắặẳẵ',
      'e': 'èéẹẻẽêềếệểễ',
      'i': 'ìíịỉĩ',
      'o': 'òóọỏõôồốộổỗơờớợởỡ',
      'u': 'ùúụủũưừứựửữ',
      'y': 'ỳýỵỷỹ',
      'd': 'đ',
    };
    groups.forEach((base, chars) {
      for (var i = 0; i < chars.length; i++) {
        s = s.replaceAll(chars[i], base);
      }
    });
    return s;
  }

  static String _selectRelevantExcerpt(
    String content,
    String queryText,
    int maxChars,
  ) {
    final trimmed = content.trim();
    if (trimmed.length <= maxChars) return trimmed;

    final lines = trimmed.split(RegExp(r'\r?\n'));
    if (lines.length <= 15) {
      return '${trimmed.substring(0, maxChars)}...';
    }

    final foldedQuery = _foldVietnamese(queryText);
    final tokens = foldedQuery
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 2)
        .toSet()
        .toList();

    final picked = <int>{};
    // Luôn giữ các dòng tiêu đề / tên cột đầu file (quan trọng cho bảng Excel/CSV/văn bản)
    final headerCount = lines.length < 10 ? lines.length : 10;
    for (var i = 0; i < headerCount; i++) {
      picked.add(i);
    }

    if (tokens.isNotEmpty) {
      final scored = <MapEntry<int, int>>[];
      for (var i = headerCount; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        final foldedLine = _foldVietnamese(line);
        var score = 0;
        for (final tok in tokens) {
          if (foldedLine.contains(tok)) {
            score += tok.length >= 4 ? 3 : 1;
          }
        }
        if (score > 0) {
          scored.add(MapEntry(i, score));
        }
      }
      scored.sort((a, b) => b.value.compareTo(a.value));
      for (final entry in scored.take(60)) {
        final idx = entry.key;
        if (idx > 0) picked.add(idx - 1);
        picked.add(idx);
        if (idx + 1 < lines.length) picked.add(idx + 1);
      }
    }

    final orderedIdx = picked.toList()..sort();
    final buf = StringBuffer();
    var prev = -1;
    for (final idx in orderedIdx) {
      final line = lines[idx];
      if (buf.length + line.length + 8 > maxChars) break;
      if (prev >= 0 && idx > prev + 1) {
        buf.writeln('...');
      }
      buf.writeln(line);
      prev = idx;
    }
    return buf.toString().trim();
  }

  String _buildKnowledgeSection({
    required String targetName,
    required List<KnowledgeFile> targetFiles,
    required List<KnowledgeFile> globalFiles,
    String queryText = '',
  }) {
    final validTarget =
        targetFiles.where((f) => f.contentText.trim().isNotEmpty).toList();
    final validGlobal =
        globalFiles.where((f) => f.contentText.trim().isNotEmpty).toList();
    if (validTarget.isEmpty && validGlobal.isEmpty) return '';

    // v2.4.74: Local BM25 + Vietnamese accent-folded chunking.
    // Strictly skips 0-hit files/chunks so irrelevant files spend 0 prompt tokens.
    if (queryText.trim().isNotEmpty) {
      final ranked = LocalSearchService.rankKnowledgeFilesInMemory(
        targetFiles: validTarget,
        globalFiles: validGlobal,
        queryText: queryText,
        maxChunks: 8,
        maxTotalChars: 7500,
      );
      if (ranked.isEmpty) return '';
      final buf = StringBuffer();
      buf.writeln(
          '\nKHO TRI THỨC / BỘ NÃO DỮ LIỆU LIÊN QUAN (đã lọc cục bộ theo câu hỏi — BẮT BUỘC ưu tiên tra cứu số liệu, danh sách, công văn từ đây để trả lời chính xác):');
      final targetHits = ranked.where((c) => c.isTargetScope).toList();
      final globalHits = ranked.where((c) => !c.isTargetScope).toList();
      if (targetHits.isNotEmpty) {
        buf.writeln('1) Tài liệu riêng của "$targetName":');
        for (final c in targetHits) {
          buf.writeln('--- [${c.fileName}] ---');
          buf.writeln(c.content);
        }
      }
      if (globalHits.isNotEmpty) {
        buf.writeln('2) Tài liệu chung (Bộ não toàn hệ thống):');
        for (final c in globalHits) {
          buf.writeln('--- [${c.fileName}] ---');
          buf.writeln(c.content);
        }
      }
      return buf.toString();
    }

    // Fallback when queryText is empty (generic summary): compact excerpt only.
    const totalBudget = 3000;
    var used = 0;
    final buf = StringBuffer();
    buf.writeln('\nKHO TRI THỨC / BỘ NÃO DỮ LIỆU CỦA TÔI:');
    for (final f in [...validTarget, ...validGlobal].take(2)) {
      if (used >= totalBudget) break;
      final remaining = totalBudget - used;
      if (remaining < 200) break;
      final slice = _selectRelevantExcerpt(f.contentText, queryText, remaining.clamp(200, 1400));
      buf.writeln('--- [${f.name}] ---');
      buf.writeln(slice);
      used += slice.length + f.name.length + 16;
    }
    return buf.toString();
  }

  Future<String> learnConversationPersona({
    required AppSettings settings,
    required String targetName,
    required bool isGroup,
    required List<ZaloMessage> messages,
  }) async {
    final profiles = settings.orderedActiveProfiles;
    if (profiles.isEmpty) {
      throw Exception('Chưa cấu hình API Key nào đang bật trong tab Cài đặt.');
    }
    if (messages.isEmpty) {
      throw Exception('Chưa có tin nhắn nào để AI phân tích phong cách.');
    }

    final recent = messages.length > 55
        ? messages.sublist(messages.length - 55)
        : messages;
    final transcript = recent
        .map((m) =>
            '[${m.timeLabel}] ${m.isSelf ? "Tôi (Chủ tài khoản)" : m.sender}: ${m.text}')
        .join('\n');

    final profileHint = settings.formattedUserProfile.isNotEmpty
        ? '\nHồ sơ gốc của Tôi:\n${settings.formattedUserProfile}\n'
        : '';

    final prompt = '''
Hãy đọc đoạn lịch sử tin nhắn Zalo gần đây của ${isGroup ? 'nhóm chat' : 'cuộc trò chuyện cá nhân'} "$targetName".$profileHint
Lịch sử tin nhắn (lưu ý các dòng "Tôi (Chủ tài khoản)" là tin nhắn do chính Tôi viết):
$transcript

Dựa vào các tin nhắn trên (đặc biệt cách Tôi và mọi người trò chuyện với nhau), hãy viết bản ghi chú NGẮN GỌN, THỰC TẾ bằng tiếng Việt theo đúng 4 dòng sau (không thêm mở bài/kết bài, không markdown ** đậm):
- Vai trò nhóm/hội thoại: [mục đích nhóm hoặc mối quan hệ trong 1 câu ngắn]
- Vai trò của tôi: [vai trò thực tế của Tôi trong cuộc trò chuyện này]
- Cách xưng hô: [Tôi xưng gì, gọi đối phương/mọi người là gì, VD: xưng em - gọi anh/chị, xưng thầy - gọi phụ huynh/em...]
- Kiểu nói chuyện: [giọng điệu, độ dài câu, thói quen dùng từ như ạ/nhé/nha/ok, mức độ trang trọng hay thân mật]
''';

    final res = await _callTextWithFallback(
      settings: settings,
      userPrompt: prompt,
      taskSlot: AiTaskSlot.personaAndChat,
    );
    return res.text
        .replaceAll('```', '')
        .replaceAll('**', '')
        .trim();
  }

  /// Học sâu hồ sơ nhóm + Bản đồ xưng hô theo từng thành viên (từ @tag, Quote/Reply & chức danh)
  Future<PersonaLearnResult> learnConversationPersonaDetailed({
    required AppSettings settings,
    required String targetName,
    required bool isGroup,
    required List<ZaloMessage> messages,
  }) async {
    final profiles = settings.orderedActiveProfiles;
    if (profiles.isEmpty) {
      throw Exception('Chưa cấu hình API Key nào đang bật trong tab Cài đặt.');
    }
    if (messages.isEmpty) {
      throw Exception('Chưa có tin nhắn nào để AI phân tích phong cách.');
    }

    // Quét sâu tối đa 140 tin, ưu tiên giữ lại toàn bộ cặp tin có Tôi @tag hoặc Trả lời (Quote)
    final selectedIndices = <int>{};
    final recentStart = messages.length > 75 ? messages.length - 75 : 0;
    for (var i = recentStart; i < messages.length; i++) {
      selectedIndices.add(i);
    }
    final scanStart = messages.length > 260 ? messages.length - 260 : 0;
    for (var i = scanStart; i < messages.length; i++) {
      final m = messages[i];
      if (m.isSelf && (m.text.contains('@') || m.replyToSender.trim().isNotEmpty)) {
        if (i > 0) selectedIndices.add(i - 1);
        selectedIndices.add(i);
      }
    }
    final sortedIdx = selectedIndices.toList()..sort();
    final cappedIdx = sortedIdx.length > 140
        ? sortedIdx.sublist(sortedIdx.length - 140)
        : sortedIdx;
    final selectedMsgs = cappedIdx.map((i) => messages[i]).toList();

    final transcript = selectedMsgs.map((m) {
      final who = m.isSelf
          ? 'Tôi (Chủ tài khoản)'
          : (m.senderRole.trim().isNotEmpty ? '${m.sender} [${m.senderRole}]' : m.sender);
      final qTag = m.replyToSender.trim().isNotEmpty
          ? '[Trả lời ${m.replyToSender.trim()}] '
          : '';
      return '[${m.timeLabel}] $who: $qTag${m.text}';
    }).join('\n');

    final profileHint = settings.formattedUserProfile.isNotEmpty
        ? '\nHồ sơ gốc của Tôi:\n${settings.formattedUserProfile}\n'
        : '';

    final memberSectionInstruction = isGroup
        ? '''
SAU 4 dòng trên, nếu trong lịch sử có các tình huống Tôi @tag, [Trả lời <Tên>], hoặc trò chuyện trực tiếp với từng thành viên cụ thể trong nhóm (khác biệt vai vế như cấp trên/BGH/tổ trưởng/đồng nghiệp/đàn em/phụ huynh), hãy thêm dòng phân tách chính xác:
===MEMBER_RULES_JSON===
và một mảng JSON tối đa 25 thành viên có bằng chứng rõ ràng trong lịch sử (nếu không có thì ghi []):
[{"memberName":"Tên thành viên","roleHint":"Chức vụ/vai vế nếu rõ","selfPronoun":"Tôi xưng (VD: em/mình/thầy/anh)","callThem":"Gọi họ (VD: thầy/cô/anh/chị/cậu/em)","toneNote":"Sắc thái ngắn (VD: Lịch sự, dùng ạ)","sampleReply":"Trích ngắn 1 câu mẫu của Tôi (<=50 ký tự)"}]'''
        : '';

    final prompt = '''
Hãy đọc đoạn lịch sử tin nhắn Zalo của ${isGroup ? 'nhóm chat' : 'cuộc trò chuyện cá nhân'} "$targetName".$profileHint
Lịch sử tin nhắn (lưu ý "Tôi (Chủ tài khoản)" là tin do chính Tôi viết; chú ý các @tag và [Trả lời <Tên>]):
$transcript

Dựa vào các tin nhắn trên, hãy viết phần 1 gồm ĐÚNG 4 dòng ngắn gọn bằng tiếng Việt (không mở bài/kết bài, không markdown ** đậm):
- Vai trò nhóm/hội thoại: [mục đích nhóm hoặc mối quan hệ trong 1 câu ngắn]
- Vai trò của tôi: [vai trò thực tế của Tôi trong cuộc trò chuyện này]
- Cách xưng hô chung: [khi nói chung cả nhóm/hội thoại thì Tôi xưng gì, gọi mọi người là gì]
- Kiểu nói chuyện: [giọng điệu, độ dài câu, thói quen dùng từ như ạ/nhé/nha/ok, mức độ trang trọng hay thân mật]$memberSectionInstruction
''';

    final res = await _callTextWithFallback(
      settings: settings,
      userPrompt: prompt,
      taskSlot: AiTaskSlot.personaAndChat,
    );
    final raw = res.text.replaceAll('```json', '').replaceAll('```', '').trim();
    const marker = '===MEMBER_RULES_JSON===';
    var notesPart = raw;
    final parsedRules = <MemberAddressingRule>[];
    final markerIdx = raw.indexOf(marker);
    if (markerIdx >= 0) {
      notesPart = raw.substring(0, markerIdx).trim();
      final jsonPart = raw.substring(markerIdx + marker.length).trim();
      final startArr = jsonPart.indexOf('[');
      final endArr = jsonPart.lastIndexOf(']');
      if (startArr >= 0 && endArr > startArr) {
        try {
          final decoded = jsonDecode(jsonPart.substring(startArr, endArr + 1));
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map<String, dynamic>) {
                final r = MemberAddressingRule.fromJson(item);
                if (r.memberName.length >= 2 &&
                    (r.selfPronoun.isNotEmpty ||
                        r.callThem.isNotEmpty ||
                        r.roleHint.isNotEmpty)) {
                  parsedRules.add(r);
                }
              }
            }
          }
        } catch (_) {}
      }
    }

    // Bổ sung thêm các cặp @tag / Quote trích xuất cục bộ (0 token) nếu AI bỏ sót
    if (isGroup) {
      for (final m in selectedMsgs) {
        if (!m.isSelf) continue;
        final localRule = extractMemberRuleFromSelfMessage(m);
        if (localRule != null &&
            _matchMemberRule(parsedRules, localRule.memberName) == null) {
          parsedRules.add(localRule);
        }
      }
    }

    return PersonaLearnResult(
      groupNotes: notesPart.replaceAll('**', '').trim(),
      memberRules: parsedRules.take(40).toList(),
    );
  }

  /// Trích xuất cục bộ 0-token quy tắc xưng hô khi người dùng tự nhắn @tag hoặc Trả lời ai đó trong nhóm
  static MemberAddressingRule? extractMemberRuleFromSelfMessage(ZaloMessage selfMsg) {
    if (!selfMsg.isSelf) return null;
    final text = selfMsg.text.trim();
    if (text.isEmpty) return null;

    var targetPerson = selfMsg.replyToSender.trim();
    var bodyAfterTag = text;
    final tagMatch = RegExp(
      r'@([A-ZÀ-Ỹa-zà-ỹ0-9][A-ZÀ-Ỹa-zà-ỹ0-9._-]*(?:\s+[A-ZÀ-Ỹa-zà-ỹ0-9._-]+){0,3})',
    ).firstMatch(text);
    if (targetPerson.isEmpty && tagMatch != null) {
      final cand = (tagMatch.group(1) ?? '').trim();
      final lowCand = cand.toLowerCase();
      if (cand.length >= 2 && lowCand != 'all' && lowCand != 'mọi người') {
        targetPerson = cand;
        bodyAfterTag = text.substring(tagMatch.end).trim();
      }
    }
    if (targetPerson.length < 2) return null;

    final low = bodyAfterTag.toLowerCase();
    String selfP = '';
    String callP = '';
    if (RegExp(r'\b(dạ\s+)?em\b').hasMatch(low)) {
      selfP = 'em';
    } else if (RegExp(r'\bmình\b').hasMatch(low)) {
      selfP = 'mình';
    } else if (RegExp(r'\bthầy\b').hasMatch(low) &&
        RegExp(r'\b(phụ huynh|phhs|con|em|cháu)\b').hasMatch(low)) {
      selfP = 'thầy';
    } else if (RegExp(r'\banh\b').hasMatch(low) &&
        RegExp(r'\bem\b').hasMatch(low)) {
      final idxA = low.indexOf('anh');
      final idxE = low.indexOf('em');
      if (idxA >= 0 && idxE >= 0 && idxA < idxE) {
        selfP = 'anh';
        callP = 'em';
      } else {
        selfP = 'em';
        callP = 'anh';
      }
    }

    if (callP.isEmpty) {
      if (RegExp(r'\bthầy\b').hasMatch(low) && selfP != 'thầy') {
        callP = 'thầy';
      } else if (RegExp(r'\bcô\b').hasMatch(low)) {
        callP = 'cô';
      } else if (RegExp(r'\banh\b').hasMatch(low) && selfP != 'anh') {
        callP = 'anh';
      } else if (RegExp(r'\bchị\b').hasMatch(low)) {
        callP = 'chị';
      } else if (RegExp(r'\bbác\b').hasMatch(low)) {
        callP = 'bác';
      } else if (RegExp(r'\bchú\b').hasMatch(low)) {
        callP = 'chú';
      } else if (RegExp(r'\bcậu\b').hasMatch(low)) {
        callP = 'cậu';
      } else if (RegExp(r'\bbạn\b').hasMatch(low)) {
        callP = 'bạn';
      } else if (RegExp(r'\bphụ huynh\b').hasMatch(low)) {
        callP = 'phụ huynh';
      }
    }

    final polite = RegExp(r'\b(dạ|vâng|ạ)\b').hasMatch(low);
    if (selfP.isEmpty && callP.isEmpty && !polite) return null;

    final sample = text.length > 52 ? '${text.substring(0, 52)}...' : text;
    return MemberAddressingRule(
      memberName: targetPerson,
      selfPronoun: selfP,
      callThem: callP,
      toneNote: polite ? 'Lịch sự, dùng "ạ"' : 'Tự nhiên',
      sampleReply: sample,
      isManual: false,
    );
  }

  Future<String> extractKnowledgeTextFromPayload({
    required AppSettings settings,
    required ParsedFilePayload payload,
  }) async {
    if (payload.extractedText != null &&
        payload.extractedText!.trim().isNotEmpty &&
        !payload.isMultimodalSupported) {
      final txt = payload.extractedText!.trim();
      return txt.length > 80000 ? txt.substring(0, 80000) : txt;
    }
    final profiles = settings.orderedActiveProfiles;
    if (profiles.isEmpty) {
      return payload.extractedText?.trim() ?? '';
    }
    final prompt = '''
Hãy trích xuất đầy đủ, chính xác toàn bộ nội dung văn bản, số liệu, bảng biểu, lịch trình, quy định, danh sách và thông tin quan trọng từ tài liệu "${payload.fileName}" để lưu vào kho tri thức tra cứu cho trợ lý AI.
Chỉ trả về nội dung văn bản thuần bằng tiếng Việt rõ ràng, có cấu trúc gạch đầu dòng gọn gàng (tối đa 14.000 ký tự), không thêm lời mở đầu hay giải thích.
''';
    final res = await _callFileWithFallback(
      settings: settings,
      payload: payload,
      prompt: prompt,
    );
    final clean = res.text.trim();
    return clean.length > 80000 ? clean.substring(0, 80000) : clean;
  }

  Future<AiBatchAnalysisResult> analyzeMessages({
    required AppSettings settings,
    required String targetName,
    required List<ZaloMessage> messages,
    required bool generateAutoReply,
    required String autoReplyInstruction,
    String myRoleNote = '',
    String aiPersonaNotes = '',
    List<MemberAddressingRule> memberAddressingRules = const [],
    List<KnowledgeFile> targetKnowledgeFiles = const [],
    AutoReplyMode autoReplyMode = AutoReplyMode.whenNeeded,
    List<ZaloMessage> unansweredMessages = const [],
    List<ZaloMessage> contextMessages = const [],
    List<FileAnalysis> contextFiles = const [],
    bool isGroup = true,
    int memberCount = 0,
    String sharedSourceContext = '',
    String sessionSummariesContext = '',
  }) async {
    final profiles = settings.orderedActiveProfiles;
    if (profiles.isEmpty) {
      throw Exception('Chưa cấu hình API Key nào đang bật trong tab Cài đặt.');
    }

    final transcript = messages
        .map((m) {
          final roleTag = (!m.isSelf && m.senderRole.trim().isNotEmpty)
              ? ' [${m.senderRole.trim()}]'
              : '';
          return '[${m.timeLabel}] ${m.isSelf ? "Tôi" : "${m.sender}$roleTag"}: ${m.text}'
              '${m.attachments.isNotEmpty ? " (File: ${m.attachments.map((a) => a.name).join(", ")})" : ""}';
        })
        .join('\n');

    final nowCtx = _currentTimeContext();
    final activeIncomingSender = messages
        .where((m) => !m.isSelf && m.sender.trim().isNotEmpty)
        .map((m) => m.sender.trim())
        .fold<String>('', (prev, s) => s);
    final roleSection = _buildPersonalContextSection(
      settings,
      targetName,
      myRoleNote,
      aiPersonaNotes: aiPersonaNotes,
      isGroup: isGroup,
      memberAddressingRules: memberAddressingRules,
      activeSender: activeIncomingSender,
    );
    final knowledgeSection = _buildKnowledgeSection(
      targetName: targetName,
      targetFiles: targetKnowledgeFiles,
      globalFiles: settings.globalKnowledgeFiles,
      queryText: transcript,
    );
    final contextBuf = StringBuffer();
    if (sessionSummariesContext.trim().isNotEmpty) {
      contextBuf.writeln(
          '\nTóm tắt các khoảng hội thoại trước đó trong "$targetName" (dùng để nắm bối cảnh nhanh, KHÔNG tạo lại việc/lịch hẹn cũ từ đây):');
      contextBuf.writeln(sessionSummariesContext.trim());
    }
    if (contextMessages.isNotEmpty) {
      const maxHistoryChars = 6500;
      final selectedLines = <String>[];
      var usedChars = 0;
      for (var i = contextMessages.length - 1; i >= 0; i--) {
        final m = contextMessages[i];
        final line =
            '[${m.timeLabel}] ${m.isSelf ? "Tôi" : m.sender}: ${m.text}'
            '${m.attachments.isNotEmpty ? " (File: ${m.attachments.map((a) => a.name).join(", ")})" : ""}';
        if (usedChars + line.length > maxHistoryChars &&
            selectedLines.isNotEmpty) {
          break;
        }
        selectedLines.add(line);
        usedChars += line.length + 1;
      }
      final historyTranscript = selectedLines.reversed.join('\n');
      contextBuf.writeln(
          '\nNgữ cảnh lịch sử (${selectedLines.length} nội dung quan trọng trước đó trong "$targetName" — CHỈ dùng để hiểu đúng toàn bộ mạch hội thoại và trả lời hiệu quả nhất, KHÔNG tạo lại công việc hay lịch hẹn trùng từ phần này):');
      contextBuf.writeln(historyTranscript);
    }
    if (contextFiles.isNotEmpty) {
      contextBuf.writeln('\nTóm tắt tài liệu liên quan gần đây trong "$targetName":');
      for (final f in contextFiles) {
        contextBuf.writeln('- File "${f.fileName}": ${f.summary}');
      }
    }
    if (sharedSourceContext.trim().isNotEmpty) {
      contextBuf.writeln(
          '\n=== NGUỒN THÔNG TIN CHUNG ĐƯỢC PHÉP CHIA SẺ ===\n'
          '(Người dùng đã cho phép trích xuất thông tin từ các nhóm nguồn dưới đây để trả lời cho "$targetName". Quy tắc tra cứu bắt buộc:\n'
          '0. Các mục có nhãn [NHÓM CHUNG VỚI ...] là nhóm mà cả Tôi và đối phương đều là thành viên — hãy chủ động đối chiếu thông tin, thông báo, lịch và văn bản từ các nhóm chung đó để trả lời đúng ý cho đối phương.\n'
          '1. Phân biệt rõ đối tượng câu hỏi: nếu hỏi việc chung của trường/cơ quan thì tổng hợp lịch/thông báo chung đúng mốc thời gian; nếu hỏi việc liên quan đến chính người hỏi thì ưu tiên lọc mục có tên hoặc vai trò của người hỏi; nếu hỏi lịch/việc của Tôi thì đối chiếu hồ sơ cá nhân của Tôi.\n'
          '2. BẮT BUỘC DÙNG SỰ KIỆN/CÔNG VĂN/VIỆC CỤ THỂ CÓ THẬT trong nguồn (nêu rõ tên việc, tên file/công văn, người gửi, mốc hạn). Lưu ý: người có chữ "HT" hoặc vai trò "(Trưởng nhóm)" trong nhóm trường chính là Hiệu trưởng; "PHT" là Phó Hiệu trưởng. TUYỆT ĐỐI KHÔNG BỊA LÝ DO kiểu "đi vắng suốt hay sao ấy", "tuần rồi trôi qua êm ru", "đang làm hồ sơ cuối năm" và KHÔNG BAO GIỜ dùng đại từ thiếu tôn trọng như "ổng", "bả", "lão" khi nhắc đến lãnh đạo/đồng nghiệp (luôn gọi lịch sự: Thầy/Cô/Chú/Anh/Chị).\n'
          '3. QUY TẮC GỬI KÈM VĂN BẢN (BẮT BUỘC): Nếu có mục "DANH SÁCH FILE / CÔNG VĂN CÓ SẴN ĐỂ GỬI KÈM" [DOC_x] liên quan đến thông tin/công văn/kế hoạch đang nhắc tới hoặc đối phương xin xem file, LUÔN điền mã [DOC_x] (tối đa 2 mã) vào trường attachFileIds của suggestedReplies để hệ thống tự động gửi file đính kèm ngay lập tức — KHÔNG hứa hẹn tìm file gửi sau và KHÔNG nói "file đây nhé" nếu attachFileIds đang rỗng):');
      contextBuf.writeln(sharedSourceContext.trim());
    }
    final contextSection = contextBuf.toString();
    final unansweredForReply = unansweredMessages.isNotEmpty
        ? unansweredMessages.where((m) => !m.isSelf).toList()
        : messages.where((m) => !m.isSelf).toList();
    final unansweredSection = (generateAutoReply && unansweredForReply.isNotEmpty)
        ? '\nDanh sách tin nhắn CHƯA ĐƯỢC TÔI TRẢ LỜI (chỉ xem xét trả lời các tin này, TUYỆT ĐỐI KHÔNG trả lời lại các tin cũ mà Tôi đã trả lời trước đó):\n' +
            unansweredForReply
                .map((m) {
                  final rTag = m.senderRole.trim().isNotEmpty ? ' [${m.senderRole.trim()}]' : '';
                  return '- [ID: ${m.id}] [${m.timeLabel}] ${m.sender}$rTag: ${m.text}';
                })
                .join('\n')
        : '';

    final prompt = '''
Thời gian hiện tại: $nowCtx.
Phân tích đoạn hội thoại Zalo từ ${isGroup ? (memberCount > 0 ? "nhóm ($memberCount thành viên)" : "nhóm") : "cá nhân"}: "$targetName" (chú ý ưu tiên chỉ đạo/yêu cầu từ [Trưởng nhóm]/[Phó nhóm] nếu có).$roleSection$knowledgeSection$contextSection$unansweredSection
Nội dung tin nhắn mới cần xử lý:
$transcript

Yêu cầu trả về JSON thuần (không bọc markdown ```json) theo đúng cấu trúc sau:
{
  "relevanceReason": "Giải thích ngắn gọn 1 câu vì sao đoạn tin này liên quan hay KHÔNG liên quan trực tiếp đến Tôi",
  "isRelevantToUser": false,
  "importance": "high | medium | low (high = việc gấp, lịch họp, hạn nộp, chỉ đạo trực tiếp hoặc công văn quan trọng liên quan đến Tôi/toàn nhóm; medium = thông báo/công việc thường liên quan; low = trò chuyện xã giao, hỏi thăm, cảm ơn, xác nhận ngắn, việc của người khác)", 
  "summary": "Tóm tắt ngắn gọn nội dung chính của các tin nhắn bằng tiếng Việt (2-4 câu)",
  "voiceSummary": "CHỈ tóm tắt ngắn gọn nội dung thực sự có ý nghĩa bằng tiếng Việt (1-2 câu tự nhiên). TUYỆT ĐỐI KHÔNG đọc tên file, tên văn bản dài, số ký hiệu công văn (như 123/CV-PGD), đuôi .pdf/.docx/.xlsx/.jpg, link URL, ký tự đặc biệt hay emoji; tự viết rõ chữ viết tắt (GV->giáo viên, BGH->ban giám hiệu, Đ/c->đồng chí, ko->không) và bỏ ký hiệu lạ sau tên người (Mb/Gv). ${!generateAutoReply ? 'Mục này KHÔNG bật tự trả lời: TUYỆT ĐỐI KHÔNG viết hay nhắc bất kỳ câu trả lời gợi ý nào (không nói \"trả lời như sau\", \"đề xuất trả lời\"). ' : ''}Nếu tin nhắn chỉ là xã giao/vô nghĩa (ok, vâng, cảm ơn, sticker, ảnh không rõ nội dung) thì BẮT BUỘC để chuỗi rỗng \"\". LUÔN gọi chủ máy là \"bạn\", báo gọn từ ${isGroup ? 'nhóm $targetName' : '$targetName (không gọi là nhóm)'}.",
  "tasks": [
    {
      "title": "Tên đầu việc ngắn gọn",
      "description": "Chi tiết yêu cầu",
      "assignee": "Người được giao hoặc liên quan (nếu có)",
      "deadline": "Thời hạn dạng dễ đọc (nếu có, không thì để rỗng)",
      "location": "Địa điểm họp / phòng / link trực tuyến (nếu có)",
      "requiredDocs": "Tài liệu / hồ sơ / file cần chuẩn bị (nếu có)",
      "category": "meeting | submission | teaching | homeroom | admin",
      "priority": "high | medium | low"
    }
  ],
  "reminders": [
    {
      "title": "Tên lịch hẹn / cuộc họp / hạn nộp cần đặt báo thức",
      "description": "Chi tiết ngắn gọn",
      "scheduledAt": "YYYY-MM-DDTHH:mm:00 (BẮT BUỘC tạo lịch hẹn trong mảng reminders cho MỌI cuộc họp, lịch tập trung, sinh hoạt chuyên môn hoặc hạn nộp có ngày giờ cụ thể hoặc suy ra được; nếu chỉ có ngày thì mặc định 07:30)",
      "isUrgent": true,
      "spokenMessage": "Câu đọc nhắc nhở tự nhiên bằng tiếng Việt để đọc thành tiếng khi đến giờ"
    }
  ],
  "suggestedReplies": ${!generateAutoReply ? '[]' : '''[
    {
      "quoteMessageId": "ID chính xác từ [ID: ...] của tin cần trích dẫn trả lời, hoặc để rỗng \"\" nếu chỉ cần trả lời gộp gọn 1 tin",
      "quoteMessageText": "Đoạn ngắn nguyên văn của tin cần trích dẫn (hoặc để rỗng \"\" nếu trả lời gộp 1 tin)",
      "replyText": "Nội dung câu trả lời tự nhiên, ngắn gọn bằng tiếng Việt",
      "attachFileIds": ["Danh sách mã DOC_x cần gửi kèm từ DANH SÁCH FILE / CÔNG VĂN CÓ SẴN (tối đa 2 mã, để mảng rỗng [] nếu chỉ cần trả lời bằng chữ)"]
    }
  ]
  /* QUY TẮC BẮT BUỘC cho suggestedReplies:
     1) CHỈ trả lời những tin trong danh sách CHƯA ĐƯỢC TÔI TRẢ LỜI. Nếu tin đã được Tôi trả lời trước đó, hoặc tin cuối là của Tôi, hoặc chỉ là lời kết/xác nhận xã giao không cần đáp lại (như "Ừ con...", "Ok", "Cảm ơn", "👍") thì trả về mảng rỗng [].
     2) Khi người gửi nhắn nhiều tin liên tiếp (ví dụ tin 1 chỉ là xã giao như "Oke", "Ừ" còn tin 2 là câu hỏi như "Máy giờ rồi" / "Mấy giờ rồi"): BẮT BUỘC đọc hiểu toàn bộ các tin chưa trả lời, tự suy hiểu lỗi chính tả/gõ thiếu dấu tiếng Việt, bỏ qua tin xã giao thừa và trả lời TRỰC TIẾP, CHÍNH XÁC vào câu hỏi chính (dùng đúng Thời gian hiện tại nếu hỏi ngày/giờ; TUYỆT ĐỐI KHÔNG trả lời chung chung kiểu "Ok anh" khi họ đang đặt câu hỏi!).
     3) Nếu có từ 2 câu hỏi / chủ đề thực sự KHÁC NHAU cần trả lời riêng: tách thành từng phần tử riêng (tối đa 3 phần tử), mỗi phần tử điền đúng quoteMessageId và quoteMessageText của tin tương ứng để dùng chức năng Trả lời (Quote) của Zalo; nếu chỉ có 1 ý/câu hỏi chính thì gộp gọn thành ĐÚNG 1 phần tử (quoteMessageId: "").
     4) Chế độ trả lời: ${autoReplyMode == AutoReplyMode.always ? 'Luôn trả lời các tin chưa trả lời (trừ khi tin cuối là của Tôi hoặc chỉ là lời kết đã khép hội thoại).' : 'Chỉ trả lời khi thực sự có câu hỏi, yêu cầu xác nhận hoặc nhắc trực tiếp đến Tôi.'}
     5) PHÂN LOẠI CÂU HỎI TRƯỚC KHI TRẢ LỜI:
        - Nếu đối phương hỏi về TÌNH HÌNH CHUNG CỦA TRƯỜNG / CƠ QUAN (lịch họp, công văn, thi đua, lịch dạy, nghỉ lễ, thông báo chung...): BẮT BUỘC tra kỹ mục NGUỒN THÔNG TIN CHUNG / NHÓM TRƯỜNG & DỮ LIỆU DÙNG CHUNG ở trên để trả lời chính xác, đúng ngày giờ; nếu chưa thấy thông báo trong dữ liệu thì nói rõ chưa thấy thông báo chứ không bịa.
        - Nếu đối phương hỏi về VIỆC RIÊNG CỦA HỌ: đối chiếu Dữ liệu riêng & lịch sử chat với họ (và các mục có tên họ trong văn bản trường).
        - Nếu đối phương hỏi về VIỆC / LỊCH TRÌNH CỦA TÔI (chủ máy): đối chiếu mục LỊCH VIỆC & NHẮC HẸN CỦA TÔI và Hồ sơ cá nhân của Tôi.
     6) KHÓA VAI VẾ XƯNG HÔ TUYỆT ĐỐI (CẤM ĐẢO NGƯỢC): Kiểm tra kỹ ai là Tôi (người gửi câu trả lời này) và ai là đối phương. Nếu đối phương tự xưng "cô/chú/bác/anh/chị/thầy" thì BẮT BUỘC gọi đối phương đúng vai đó và Tôi tự xưng vai dưới ("cháu/em"); TUYỆT ĐỐI KHÔNG BAO GIỜ đảo ngược gọi cô/chú là "cháu" hay gọi anh/chị là "em"! Tuân thủ hướng dẫn: $autoReplyInstruction
     7) PHONG CÁCH NGƯỜI THẬT & ĐỌC SÂU FILE: Viết tự nhiên như người Việt gõ Zalo hằng ngày (1-2 câu với câu hỏi ngắn; 3-5 câu nêu rõ con số, điều khoản, mốc ngày giờ, yêu cầu trích từ [NỘI DUNG CHI TIẾT ĐỌC TRỰC TIẾP TỪ FILE KHỚP CÂU HỎI] khi đối phương hỏi "cụ thể hơn / như nào / chi tiết"). Nếu dữ liệu chỉ có tên file mà KHÔNG có nội dung chi tiết bên trong, nói thẳng là chưa mở xem kỹ file đó — TUYỆT ĐỐI KHÔNG trả lời chung chung hay bịa nội dung! KHÔNG tự xưng là AI/trợ lý, KHÔNG lặp đi lặp lại từ mở đầu "Thì..." ở các tin liên tiếp.
     8) CHỐNG HỨA HẸN — HOÀN THIỆN ĐÚNG YÊU CẦU NGAY TẠI CHỖ (QUAN TRỌNG):
        - GIẢM THIỂU TỐI ĐA các câu trả lời hứa hẹn, khất lần chung chung kiểu "đã nhận thông tin và sẽ xử lý sớm", "để mình kiểm tra lại rồi báo sau", "lát nữa mình gửi", "để em xem lại sau", "sẽ phản hồi sau".
        - Cố gắng GIẢI QUYẾT DỨT ĐIỂM yêu cầu ngay trong câu trả lời:
          + Nếu họ hỏi số liệu, lịch họp, quy định, danh sách, điểm số, giờ giấc -> tra ngay Kho tri thức / Bộ não, Nguồn thông tin chung, Tài liệu đã phân tích, Lịch sử hội thoại và Thời gian hiện tại để trả lời thẳng con số, ngày giờ, tên người hoặc kết quả cụ thể.
          + Nếu họ xin văn bản/công văn/biểu mẫu có trong DANH SÁCH FILE / CÔNG VĂN CÓ SẴN [DOC_x] -> gắn luôn mã vào attachFileIds để gửi kèm ngay, KHÔNG hẹn gửi sau.
          + Nếu họ nhờ soạn mẫu thông báo, viết nhận xét, tính toán, giải đáp nghiệp vụ hoặc hướng dẫn thao tác -> hoàn thiện luôn nội dung ngắn gọn dùng được ngay.
          + Nếu thật sự thiếu dữ liệu để chốt (hoặc cần chính chủ máy trực tiếp phê duyệt/ký/làm ngoài đời): ưu tiên nêu rõ phần đã có + hỏi lại đúng 1 chi tiết còn thiếu thay vì buông câu hứa suông. Riêng trong NHÓM, nếu hoàn toàn không có dữ liệu để hoàn thiện yêu cầu và không bị gọi đích danh bắt buộc phải đáp ngay -> trả về mảng rỗng [] để chủ máy tự xử lý tốt hơn là nhắn câu hứa hẹn chung chung. */'''},
  "suggestedReply": null
}
''';

    final callResult = await _callTextWithFallback(
      settings: settings,
      userPrompt: prompt,
      taskSlot: generateAutoReply
          ? AiTaskSlot.autoReply
          : AiTaskSlot.messageAnalysis,
    );
    final decoded = _extractJsonMap(callResult.text);

    final summary = decoded['summary']?.toString() ?? 'Đã phân tích tin nhắn.';
    final voiceSummary = (decoded['voiceSummary']?.toString() ?? '').trim();
    final rawTasks = decoded['tasks'] as List<dynamic>? ?? [];
    final tasks = rawTasks.whereType<Map<String, dynamic>>().map((t) {
      final pStr = (t['priority'] ?? 'medium').toString().toLowerCase();
      final priority = pStr == 'high'
          ? TaskPriority.high
          : (pStr == 'low' ? TaskPriority.low : TaskPriority.medium);
      return WorkTask(
        id: '${DateTime.now().microsecondsSinceEpoch}_${t['title'].hashCode}',
        title: (t['title'] ?? 'Công việc mới').toString(),
        description: (t['description'] ?? '').toString(),
        sourceTarget: targetName,
        assignee: (t['assignee'] ?? '').toString(),
        deadline: (t['deadline'] ?? '').toString(),
        location: (t['location'] ?? '').toString(),
        requiredDocs: (t['requiredDocs'] ?? '').toString(),
        category: _parseCategory(t['category']?.toString()),
        priority: priority,
        createdAt: DateTime.now(),
      );
    }).toList();

    final reminders = _parseReminders(
      decoded['reminders'] as List<dynamic>? ?? [],
      settings: settings,
      targetName: targetName,
      sender: messages.isNotEmpty ? messages.last.sender : '',
    );

    final parsedReplies = <AiReplyItem>[];
    final rawRepliesList = decoded['suggestedReplies'];
    if (rawRepliesList is List) {
      for (final item in rawRepliesList) {
        if (item is Map<String, dynamic>) {
          final rt = (item['replyText'] ?? item['text'] ?? '').toString().trim();
          if (rt.isEmpty || rt.toLowerCase() == 'null') continue;
          final rawAttach = item['attachFileIds'];
          final attachIds = <String>[];
          if (rawAttach is List) {
            for (final a in rawAttach) {
              final s = a.toString().trim();
              if (s.isNotEmpty && s.startsWith('DOC_') && !attachIds.contains(s)) {
                attachIds.add(s);
                if (attachIds.length >= 2) break;
              }
            }
          }
          parsedReplies.add(
            AiReplyItem(
              replyText: rt,
              quoteMessageId: (item['quoteMessageId'] ?? '').toString().trim(),
              quoteMessageText:
                  (item['quoteMessageText'] ?? '').toString().trim(),
              attachFileIds: attachIds,
            ),
          );
        } else if (item is String && item.trim().isNotEmpty) {
          parsedReplies.add(AiReplyItem(replyText: item.trim()));
        }
        if (parsedReplies.length >= 3) break;
      }
    }
    final replyRaw = decoded['suggestedReply'];
    final fallbackSingleReply = (replyRaw == null ||
            replyRaw.toString().trim().isEmpty ||
            replyRaw.toString().trim().toLowerCase() == 'null')
        ? null
        : replyRaw.toString().trim();
    if (parsedReplies.isEmpty && fallbackSingleReply != null) {
      parsedReplies.add(AiReplyItem(replyText: fallbackSingleReply));
    }
    final suggestedReply =
        parsedReplies.isNotEmpty ? parsedReplies.first.replyText : null;

    final parsedImportance = _parseMessageImportance(decoded['importance']);
    final pureSocial = _isPureSocialChatterBatch(
      messages,
      isGroup: isGroup,
      settings: settings,
    );
    final rawRel = _parseStrictRelevanceBool(decoded['isRelevantToUser']);
    var isRelevant = rawRel ??
        !(isGroup &&
            parsedImportance == MessageImportance.low &&
            tasks.isEmpty &&
            reminders.isEmpty);
    if (pureSocial) {
      isRelevant = false;
    }
    final suppressNonPersonal = settings.strictPersonalFilter && !isRelevant;
    final filteredTasks = suppressNonPersonal ? <WorkTask>[] : tasks;

    // Tự động tạo lịch hẹn & báo thức cho mọi cuộc họp / công việc có mốc ngày giờ sắp tới nếu AI bỏ sót
    final combinedReminders = List<ReminderItem>.from(reminders);
    final nowTs = DateTime.now();
    for (final t in filteredTasks) {
      if (t.deadline.trim().isEmpty) continue;
      final parsedDt = tryParseFlexibleDateTime(t.deadline);
      if (parsedDt == null) continue;
      if (parsedDt.isBefore(nowTs.subtract(const Duration(minutes: 10)))) {
        continue;
      }
      final alreadyExists = combinedReminders.any((r) =>
          r.title.toLowerCase() == t.title.toLowerCase() ||
          r.scheduledAt.difference(parsedDt).abs().inMinutes <= 10);
      if (alreadyExists) continue;

      final remId =
          'rem_task_${DateTime.now().microsecondsSinceEpoch}_${t.title.hashCode.abs()}';
      final notifId = (remId.hashCode.abs() % 200000) * 4 + 20000;
      combinedReminders.add(
        ReminderItem(
          id: remId,
          notificationId: notifId,
          title: t.title,
          description: [
            if (t.location.trim().isNotEmpty) 'Địa điểm: ${t.location.trim()}',
            if (t.requiredDocs.trim().isNotEmpty)
              'Chuẩn bị: ${t.requiredDocs.trim()}',
            if (t.description.trim().isNotEmpty) t.description.trim(),
          ].join(' • '),
          sourceTarget: targetName,
          sender: messages.isNotEmpty ? messages.last.sender : targetName,
          scheduledAt: parsedDt,
          leadMinutes: settings.defaultLeadMinutes,
          alertMode: settings.defaultReminderMode,
          repeat: ReminderRepeat.once,
          spokenMessage: buildSpokenReminderForTask(t),
          isUrgent:
              t.priority == TaskPriority.high || t.category == TaskCategory.meeting,
          enabled: settings.autoScheduleReminders,
          isAutoExtracted: true,
          createdAt: nowTs,
        ),
      );
    }

    final filteredReminders =
        suppressNonPersonal ? <ReminderItem>[] : combinedReminders;

    var msgImportance = pureSocial ? MessageImportance.low : parsedImportance;
    if (suppressNonPersonal) {
      msgImportance = MessageImportance.low;
    } else if (filteredTasks.any((t) => t.priority == TaskPriority.high) ||
        filteredReminders.any((r) => r.isUrgent)) {
      msgImportance = MessageImportance.high;
    }

    return AiBatchAnalysisResult(
      summary: summary,
      voiceSummary: suppressNonPersonal
          ? ''
          : (voiceSummary.isNotEmpty ? voiceSummary : summary),
      tasks: filteredTasks,
      reminders: filteredReminders,
      suggestedReply: suggestedReply,
      suggestedReplies: parsedReplies,
      usedApiName: callResult.apiName,
      isRelevantToUser: isRelevant,
      importance: msgImportance,
    );
  }

  Future<({String replyText, String usedApiName})> draftDocumentAutoReply({
    required AppSettings settings,
    required String targetName,
    required bool isGroup,
    required String fileName,
    required String fileSummary,
    required List<String> keyPoints,
    required List<String> extractedTasks,
    required String extractedText,
    required List<ZaloMessage> accompanyingMessages,
    String myRoleNote = '',
    String aiPersonaNotes = '',
    List<MemberAddressingRule> memberAddressingRules = const [],
    String autoReplyInstruction = '',
    String sharedSourceContext = '',
  }) async {
    final nowCtx = _currentTimeContext();
    final activeDocSender = accompanyingMessages
        .where((m) => !m.isSelf && m.sender.trim().isNotEmpty)
        .map((m) => m.sender.trim())
        .fold<String>('', (prev, s) => s);
    final roleSection = _buildPersonalContextSection(
      settings,
      targetName,
      myRoleNote,
      aiPersonaNotes: aiPersonaNotes,
      isGroup: isGroup,
      memberAddressingRules: memberAddressingRules,
      activeSender: activeDocSender,
    );
    final accText = accompanyingMessages.isEmpty
        ? '(Không có câu hỏi kèm theo trước/sau khi gửi tệp)'
        : accompanyingMessages
            .map((m) => '[${m.timeLabel}] ${m.isSelf ? "Tôi" : m.sender}: ${m.text}')
            .join('\n');
    final excerpt = extractedText.trim().length > 6000
        ? extractedText.trim().substring(0, 6000)
        : extractedText.trim();
    final chatKind = isGroup ? 'nhóm' : 'cuộc trò chuyện cá nhân';
    final sharedTrimmed = sharedSourceContext.trim();
    final sharedClipped = sharedTrimmed.length > 6000
        ? sharedTrimmed.substring(0, 6000)
        : sharedTrimmed;
    final sharedBlock = sharedClipped.isNotEmpty
        ? '\n=== NGỮ CẢNH NHÓM TRƯỜNG / DỮ LIỆU CHUNG & LỊCH CỦA TÔI ===\n$sharedClipped\n'
        : '';
    final kpStr = keyPoints.isEmpty ? '(không)' : keyPoints.join(' | ');
    final tkStr = extractedTasks.isEmpty ? '(không)' : extractedTasks.join(' | ');

    final prompt = '''
Thời gian hiện tại: $nowCtx.
Đối phương vừa gửi văn bản/tệp tài liệu trong $chatKind "$targetName".
$roleSection$sharedBlock
Tin nhắn kèm theo trước/sau khi gửi tệp:
$accText

Thông tin tệp tài liệu "$fileName":
- Tóm tắt: $fileSummary
- Ý chính: $kpStr
- Đầu việc / yêu cầu: $tkStr
- Nội dung trích xuất:
$excerpt

Yêu cầu soạn 1 câu trả lời Zalo tự nhiên, ngắn gọn, rõ ý bằng tiếng Việt (trả về CHỈ nội dung tin nhắn thuần để gửi đi, không bọc JSON hay tiêu đề thừa):
1. Nếu đối phương có CÂU HỎI / YÊU CẦU CỤ THỂ kèm theo (trước hoặc sau khi gửi tệp) liên quan đến tệp: ưu tiên TRẢ LỜI TRỰC TIẾP, CHÍNH XÁC vào câu hỏi đó dựa trên nội dung tệp.
2. Nếu không có câu hỏi cụ thể: TÓM TẮT ngắn gọn nội dung chính của tài liệu và NHẤN MẠNH rõ các điểm liên quan đến Tôi (mình), đối phương (họ), hoặc cơ quan/trường học chung (hạn nộp, việc cần làm, tên người/tổ liên quan).
3. Dùng đúng cách xưng hô tự nhiên với đối phương theo vai trò/kịch bản: $autoReplyInstruction
4. Nếu trong nhóm đông người và tài liệu hoàn toàn không cần Tôi phải phản hồi (chỉ là thông báo một chiều đã rõ, không ai hỏi hay gọi tên Tôi), trả về đúng chuỗi NO_REPLY.
5. HẠN CHẾ TỐI ĐA CÂU HỨA HẸN: Giải quyết trực tiếp yêu cầu/câu hỏi dựa trên nội dung tệp và dữ liệu hiện có (nêu thẳng số liệu, hạn nộp, đầu việc liên quan hoặc hoàn thiện luôn nội dung họ nhờ); TUYỆT ĐỐI tránh đáp kiểu chung chung "đã nhận được file, để mình kiểm tra lại/xử lý sau".
''';

    final callResult = await _callTextWithFallback(
      settings: settings,
      userPrompt: prompt,
      taskSlot: AiTaskSlot.autoReply,
    );
    final clean = callResult.text
        .trim()
        .replaceAll(RegExp(r'^["\x27]+|["\x27]+$'), '')
        .trim();
    return (replyText: clean, usedApiName: callResult.apiName);
  }

  Future<AiFileAnalysisResult> analyzeFile({
    required AppSettings settings,
    required ParsedFilePayload payload,
    required String targetName,
    String myRoleNote = '',
    bool isGroup = true,
  }) async {
    final profiles = settings.orderedActiveProfiles;
    if (profiles.isEmpty) {
      throw Exception('Chưa cấu hình API Key nào đang bật trong tab Cài đặt.');
    }

    final nowCtx = _currentTimeContext();
    final roleHint =
        _buildPersonalContextSection(settings, targetName, myRoleNote);
    final prompt = '''
Thời gian hiện tại: $nowCtx.
Phân tích file đính kèm "${payload.fileName}" được gửi từ ${isGroup ? 'nhóm Zalo "$targetName"' : 'tin nhắn cá nhân Zalo của "$targetName"'}.$roleHint
Hãy trả về JSON thuần (không bọc markdown ```json) theo cấu trúc:
{
  "relevanceReason": "Giải thích ngắn gọn 1 câu vì sao tài liệu này liên quan hay KHÔNG liên quan trực tiếp đến Tôi",
  "isRelevantToUser": false,
  "isOfficialDocument": true,
  "importance": "high | medium | low (high = công văn khẩn, lịch họp, hạn nộp, chỉ đạo quan trọng; medium = tài liệu công việc/thông báo thường; low = ảnh/tệp giải trí, xã giao không quan trọng)",
  "summary": "Tóm tắt nội dung chính của tài liệu bằng tiếng Việt (3-5 câu). Đặt isOfficialDocument = true nếu đây là công văn, văn bản hành chính, quyết định, thông báo, kế hoạch, báo cáo, quy định, thời khóa biểu, danh sách hoặc bảng dữ liệu; đặt false nếu chỉ là ảnh thường/trò chuyện không phải tài liệu",
  "voiceSummary": "CHỈ tóm tắt ngắn gọn nội dung cốt lõi có ý nghĩa của tài liệu bằng tiếng Việt tự nhiên (1-2 câu). TUYỆT ĐỐI KHÔNG đọc tên file, tên văn bản, số hiệu công văn (như 123/QĐ-UBND), mã số, đuôi tệp, markdown hay emoji; KHÔNG gợi ý câu trả lời; LUÔN gọi người dùng là \"bạn\". Nếu tài liệu/ảnh không có nội dung ý nghĩa rõ ràng thì để chuỗi rỗng \"\".",
  "keyPoints": ["Ý chính 1", "Ý chính 2", "..."],
  "extractedTasks": ["Đầu việc / yêu cầu cần thực hiện từ file này (nếu có)"],
  "reminders": [
    {
      "title": "BẮT BUỘC trích xuất mọi lịch họp / lịch tập trung / hạn nộp có ngày giờ trong tài liệu",
      "description": "Chi tiết ngắn gọn",
      "scheduledAt": "YYYY-MM-DDTHH:mm:00",
      "isUrgent": true,
      "spokenMessage": "Câu đọc nhắc nhở tự nhiên bằng tiếng Việt"
    }
  ]
}
''';

    final callResult = await _callFileWithFallback(
      settings: settings,
      payload: payload,
      prompt: prompt,
    );
    final decoded = _extractJsonMap(callResult.text);
    final reminders = _parseReminders(
      decoded['reminders'] as List<dynamic>? ?? [],
      settings: settings,
      targetName: targetName,
      sender: payload.fileName,
    );

    final summary = decoded['summary']?.toString() ?? callResult.text;
    final voiceSummary = (decoded['voiceSummary']?.toString() ?? '').trim();

    final isRelevant =
        _parseStrictRelevanceBool(decoded['isRelevantToUser']) ?? !isGroup;
    final lowerFile = payload.fileName.toLowerCase();
    final docExtHeuristic = lowerFile.endsWith('.pdf') ||
        lowerFile.endsWith('.docx') ||
        lowerFile.endsWith('.doc') ||
        lowerFile.endsWith('.xlsx') ||
        lowerFile.endsWith('.xls') ||
        lowerFile.endsWith('.pptx') ||
        lowerFile.endsWith('.csv');
    final isOfficialDoc = decoded['isOfficialDocument'] is bool
        ? decoded['isOfficialDocument'] as bool
        : docExtHeuristic;
    final rawExtractedTasks =
        (decoded['extractedTasks'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();
    final suppressNonPersonal = settings.strictPersonalFilter && !isRelevant;

    var fileImportance = suppressNonPersonal
        ? MessageImportance.low
        : _parseMessageImportance(decoded['importance']);
    if (!suppressNonPersonal &&
        (reminders.any((r) => r.isUrgent) ||
            (isOfficialDoc && rawExtractedTasks.isNotEmpty))) {
      fileImportance = MessageImportance.high;
    }

    return AiFileAnalysisResult(
      summary: summary,
      voiceSummary: suppressNonPersonal
          ? ''
          : (voiceSummary.isNotEmpty ? voiceSummary : summary),
      keyPoints: (decoded['keyPoints'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      extractedTasks: suppressNonPersonal ? const [] : rawExtractedTasks,
      reminders: suppressNonPersonal ? const [] : reminders,
      usedApiName: callResult.apiName,
      isRelevantToUser: isRelevant,
      isOfficialDocument: isOfficialDoc,
      importance: fileImportance,
    );
  }

  Future<String> summarizeAllTasks({
    required AppSettings settings,
    required List<WorkTask> tasks,
  }) async {
    if (!settings.hasConfiguredApi) {
      throw Exception('Chưa cấu hình API Key nào đang bật trong tab Cài đặt.');
    }
    if (tasks.isEmpty) return 'Hiện chưa có đầu việc nào được ghi nhận.';

    final listText = tasks
        .map((t) =>
            '- [${t.status.label}] (${t.priority.name.toUpperCase()} | ${t.category.label}) '
            '${t.title} | Nhóm: ${t.sourceTarget} | Hạn: ${t.deadline.isEmpty ? "Không rõ" : t.deadline}'
            '${t.location.isNotEmpty ? " | Địa điểm: ${t.location}" : ""}'
            '${t.requiredDocs.isNotEmpty ? " | Hồ sơ: ${t.requiredDocs}" : ""}'
            ' | Chi tiết: ${t.description}')
        .join('\n');

    final prompt = '''
Dưới đây là danh sách các công việc được tổng hợp từ các nhóm Zalo đang theo dõi:
$listText

Hãy viết một bản tổng hợp công việc ngắn gọn, rõ ràng theo mức độ ưu tiên (Việc gấp / Việc đang làm & cần làm / Việc đã xong) bằng tiếng Việt để người dùng nắm bắt nhanh trong ngày và có thể nghe đọc bằng giọng nói.
''';

    final res = await _callTextWithFallback(
      settings: settings,
      userPrompt: prompt,
    );
    return res.text;
  }

  List<ReminderItem> _parseReminders(
    List<dynamic> rawList, {
    required AppSettings settings,
    required String targetName,
    required String sender,
  }) {
    final now = DateTime.now();
    final items = <ReminderItem>[];
    for (final raw in rawList.whereType<Map<String, dynamic>>()) {
      final title = (raw['title'] ?? '').toString().trim();
      final dtStr = (raw['scheduledAt'] ?? '').toString().trim();
      if (title.isEmpty || dtStr.isEmpty) continue;
      final parsed = tryParseFlexibleDateTime(dtStr);
      if (parsed == null) continue;
      if (parsed.isBefore(now.subtract(const Duration(minutes: 10)))) continue;

      final id =
          'rem_${DateTime.now().microsecondsSinceEpoch}_${title.hashCode.abs()}';
      final notifId = (id.hashCode.abs() % 200000) * 4 + 20000;
      items.add(
        ReminderItem(
          id: id,
          notificationId: notifId,
          title: title,
          description: (raw['description'] ?? '').toString().trim(),
          sourceTarget: targetName,
          sender: sender,
          scheduledAt: parsed,
          leadMinutes: settings.defaultLeadMinutes,
          alertMode: settings.defaultReminderMode,
          repeat: ReminderRepeat.once,
          spokenMessage: (raw['spokenMessage'] ?? '').toString().trim(),
          isUrgent: raw['isUrgent'] == true,
          enabled: settings.autoScheduleReminders,
          isAutoExtracted: true,
          createdAt: now,
        ),
      );
    }
    return items;
  }


  Future<AiDirectAnswerResult> askDirectQuestion({
    required AppSettings settings,
    required String question,
    required List<AiChatMessage> history,
    required List<MonitoredTarget> targets,
    required List<ZaloMessage> messages,
    required List<WorkTask> tasks,
    required List<ReminderItem> reminders,
    required List<FileAnalysis> fileAnalyses,
    String? scopeTargetName,
  }) async {
    final profiles = settings.orderedActiveProfiles;
    if (profiles.isEmpty) {
      throw Exception('Chưa cấu hình API Key nào đang bật trong tab Cài đặt.');
    }

    final cleanScope = (scopeTargetName ?? '').trim();
    final scopeLower = cleanScope.toLowerCase();
    final usedSources = <String>[];
    final contextBuf = StringBuffer();

    final foldedQ = _foldVietnamese(question);
    final qTokens = foldedQ
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 2)
        .toSet()
        .toList();

    int scoreText(String raw) {
      if (qTokens.isEmpty || raw.trim().isEmpty) return 0;
      final folded = _foldVietnamese(raw);
      var sc = 0;
      for (final tok in qTokens) {
        if (folded.contains(tok)) {
          sc += tok.length >= 4 ? 3 : 1;
        }
      }
      return sc;
    }

    // 1. Bộ não riêng của nhóm & Bộ não chung
    final targetKnowledgeEntries = <MapEntry<String, KnowledgeFile>>[];
    for (final t in targets) {
      if (cleanScope.isNotEmpty && t.name.trim().toLowerCase() != scopeLower) {
        continue;
      }
      for (final kf in t.knowledgeFiles) {
        if (kf.contentText.trim().isNotEmpty) {
          targetKnowledgeEntries.add(MapEntry(t.name, kf));
        }
      }
    }

    final globalKnowledge = settings.globalKnowledgeFiles
        .where((f) => f.contentText.trim().isNotEmpty)
        .toList();

    const knowledgeBudget = 16000;
    var kUsed = 0;
    final kBuf = StringBuffer();

    if (targetKnowledgeEntries.isNotEmpty) {
      targetKnowledgeEntries.sort((a, b) =>
          scoreText('${b.key} ${b.value.name} ${b.value.contentText}')
              .compareTo(scoreText('${a.key} ${a.value.name} ${a.value.contentText}')));
      kBuf.writeln('--- BỘ NÃO RIÊNG CÁC NHÓM ---');
      for (final entry in targetKnowledgeEntries) {
        if (kUsed >= knowledgeBudget) break;
        final cap = (knowledgeBudget - kUsed).clamp(0, 4500);
        if (cap < 200) break;
        final slice = _selectRelevantExcerpt(entry.value.contentText, question, cap);
        kBuf.writeln('[Nhóm: ${entry.key} | File: ${entry.value.name}]');
        kBuf.writeln(slice);
        kUsed += slice.length + entry.value.name.length + 24;
        usedSources.add('Bộ não (${entry.key}): ${entry.value.name}');
      }
    }

    if (globalKnowledge.isNotEmpty && kUsed < knowledgeBudget) {
      final sortedGlobal = List<KnowledgeFile>.from(globalKnowledge)
        ..sort((a, b) => scoreText('${b.name} ${b.contentText}')
            .compareTo(scoreText('${a.name} ${a.contentText}')));
      kBuf.writeln('--- BỘ NÃO CHUNG TOÀN HỆ THỐNG ---');
      for (final f in sortedGlobal) {
        if (kUsed >= knowledgeBudget) break;
        final cap = (knowledgeBudget - kUsed).clamp(0, 5000);
        if (cap < 200) break;
        final slice = _selectRelevantExcerpt(f.contentText, question, cap);
        kBuf.writeln('[Bộ não chung | File: ${f.name}]');
        kBuf.writeln(slice);
        kUsed += slice.length + f.name.length + 24;
        usedSources.add('Dữ liệu dùng chung: ${f.name}');
      }
    }

    if (kBuf.isNotEmpty) {
      contextBuf.writeln(kBuf.toString());
    }

    // 2. Tài liệu Zalo đã phân tích
    final scopedFiles = fileAnalyses.where((f) {
      if (cleanScope.isEmpty) return true;
      return f.sourceTarget.trim().toLowerCase() == scopeLower;
    }).toList();
    if (scopedFiles.isNotEmpty) {
      final rankedFiles = List<FileAnalysis>.from(scopedFiles)
        ..sort((a, b) {
          final sb = scoreText('${b.fileName} ${b.summary} ${b.keyPoints.join(" ")} ${b.extractedText}');
          final sa = scoreText('${a.fileName} ${a.summary} ${a.keyPoints.join(" ")} ${a.extractedText}');
          if (sb != sa) return sb.compareTo(sa);
          return b.analyzedAt.compareTo(a.analyzedAt);
        });
      contextBuf.writeln('\n--- TÀI LIỆU / CÔNG VĂN ZALO ĐÃ PHÂN TÍCH ---');
      var fBudget = 5500;
      for (final f in rankedFiles.take(8)) {
        if (fBudget < 200) break;
        final bufF = StringBuffer();
        bufF.writeln(
            '• [${f.fileName}] (Nhóm: ${f.sourceTarget}, lúc ${DateFormat('dd/MM HH:mm').format(f.analyzedAt)})');
        if (f.summary.trim().isNotEmpty) {
          bufF.writeln('  Tóm tắt: ${f.summary.trim()}');
        }
        if (f.keyPoints.isNotEmpty) {
          bufF.writeln('  Ý chính: ${f.keyPoints.take(5).join(" | ")}');
        }
        if (f.extractedText.trim().isNotEmpty) {
          final ex = _selectRelevantExcerpt(f.extractedText, question, 1200);
          bufF.writeln('  Trích đoạn: $ex');
        }
        final block = bufF.toString();
        contextBuf.write(block);
        fBudget -= block.length;
        usedSources.add('Tài liệu: ${f.fileName}');
      }
    }

    // 3. Công việc & Lịch hẹn
    final scopedTasks = tasks.where((t) {
      if (cleanScope.isEmpty) return true;
      return t.sourceTarget.trim().toLowerCase() == scopeLower;
    }).toList();
    if (scopedTasks.isNotEmpty) {
      final activeTasks = scopedTasks.where((t) => !t.isClosed).toList();
      final closedMatched = scopedTasks
          .where((t) => t.isClosed && scoreText('${t.title} ${t.description} ${t.notes}') > 0)
          .take(5)
          .toList();
      final pickedTasks = [...activeTasks.take(20), ...closedMatched];
      if (pickedTasks.isNotEmpty) {
        contextBuf.writeln('\n--- CÔNG VIỆC HIỆN CÓ ---');
        for (final t in pickedTasks) {
          contextBuf.writeln(
              '- [${t.status.label} | ${t.priority.name}] ${t.title} (Nhóm: ${t.sourceTarget}'
              '${t.deadline.isNotEmpty ? ", Hạn: ${t.deadline}" : ""}'
              '${t.location.isNotEmpty ? ", Địa điểm: ${t.location}" : ""}'
              '${t.requiredDocs.isNotEmpty ? ", Hồ sơ: ${t.requiredDocs}" : ""})');
        }
        usedSources.add('Công việc (${pickedTasks.length})');
      }
    }

    final scopedReminders = reminders.where((r) {
      if (cleanScope.isEmpty) return true;
      return r.sourceTarget.trim().toLowerCase() == scopeLower;
    }).toList();
    if (scopedReminders.isNotEmpty) {
      final activeRems = scopedReminders
          .where((r) => r.status == ReminderStatus.active)
          .toList();
      if (activeRems.isNotEmpty) {
        contextBuf.writeln('\n--- LỊCH HẸN & BÁO THỨC ĐANG CHỜ ---');
        for (final r in activeRems.take(15)) {
          contextBuf.writeln(
              '- ${DateFormat('HH:mm dd/MM/yyyy').format(r.scheduledAt)}: ${r.title}'
              ' (Nhóm: ${r.sourceTarget}${r.isUrgent ? ", GẤP" : ""})');
        }
        usedSources.add('Lịch hẹn (${activeRems.length})');
      }
    }

    // 4. Tin nhắn Zalo đã lưu + Bộ phân tích dòng thời gian / đếm ảnh & người gửi chính xác
    bool isImageAttachment(ZaloAttachment a) {
      final mt = a.mimeType.trim().toLowerCase();
      if (mt.startsWith('image/')) return true;
      return RegExp(r'\.(jpe?g|png|webp|gif|bmp|heic)$', caseSensitive: false)
          .hasMatch(a.name.trim());
    }

    int countImagesInMsg(ZaloMessage m) {
      if (m.attachments.isNotEmpty) {
        final imgAtts = m.attachments.where(isImageAttachment).length;
        if (imgAtts > 0) return imgAtts;
      }
      final low = m.text.trim().toLowerCase();
      if (low.contains('[hình ảnh]') ||
          low.contains('[ảnh]') ||
          low.contains('đã gửi ảnh') ||
          low.contains('đã gửi hình ảnh') ||
          RegExp(r'\b[\w\-]+\.(jpe?g|png|webp)\b', caseSensitive: false)
              .hasMatch(low)) {
        return 1;
      }
      return 0;
    }

    String formatMsgLine(ZaloMessage m) {
      final senderLabel = m.isSelf ? 'Tôi' : m.sender;
      final attPart = m.attachments.isEmpty
          ? ''
          : ' [Đính kèm (${m.attachments.length}): ${m.attachments.map((a) => '${isImageAttachment(a) ? "Ảnh" : "File"}:${a.name}').join(", ")}]';
      final body = m.text.trim().isEmpty && m.attachments.isNotEmpty
          ? '[Gửi tệp/hình ảnh]'
          : m.text.trim();
      return '[${m.targetName} | ${m.timeLabel}] $senderLabel: $body$attPart';
    }

    final directTimeRange =
        LocalSearchService.parseVietnameseTimeRange(question, DateTime.now());
    final directPeople = LocalSearchService.extractMentionedPeople(question);

    // Tự dự đoán nhóm mục tiêu khi người dùng đang chọn "Tất cả dữ liệu"
    final inferredTargetLowers = <String>{};
    if (cleanScope.isNotEmpty) {
      inferredTargetLowers.add(scopeLower);
    } else {
      final isSchoolMention = RegExp(
        r'(nhom nha truong|nhom truong|nha truong|thcs|muong bam|\bbgh\b)',
        caseSensitive: false,
      ).hasMatch(foldedQ);
      for (final t in targets) {
        final tFold = _foldVietnamese(t.name);
        final tLow = t.name.trim().toLowerCase();
        if (tFold.length >= 3 && foldedQ.contains(tFold)) {
          inferredTargetLowers.add(tLow);
        } else if (isSchoolMention &&
            (t.isSharedSource ||
                tFold.contains('thcs') ||
                tFold.contains('muong bam') ||
                tFold.contains('nha truong') ||
                tFold.contains('bgh'))) {
          inferredTargetLowers.add(tLow);
        }
      }
    }

    final scopedMessages = messages.where((m) {
      if (cleanScope.isEmpty) return true;
      return m.targetName.trim().toLowerCase() == scopeLower;
    }).toList();

    if (scopedMessages.isNotEmpty) {
      // 4a. Nếu câu hỏi liên quan mốc thời gian / đếm số ảnh / hỏi "sau tin nhắn..." / "là của những ai"
      final isTimelineOrCountQuery = RegExp(
        r'(sau tin nhan|truoc tin nhan|tu tin nhan|sau thong bao|bao nhieu hinh|bao nhieu anh|bao nhieu file|bao nhieu tin|la cua nhung ai|ai da gui|ai da nop|nhung ai gui|thong ke)',
        caseSensitive: false,
      ).hasMatch(foldedQ);

      if (isTimelineOrCountQuery) {
        final candidatePool = inferredTargetLowers.isNotEmpty
            ? scopedMessages
                .where((m) => inferredTargetLowers
                    .contains(m.targetName.trim().toLowerCase()))
                .toList()
            : scopedMessages;

        // Trích tên người được nhắc sau danh xưng ("cô Thương", "thầy Hùng", "đ/c Thương"...)
        final personMentions = <String>[];
        for (final m in RegExp(
          r'\b(?:co|thay|anh|chi|chu|bac|em|dong chi|dc|d/c)\s+([a-z]{2,16}(?:\s+[a-z]{2,16})?)\b',
        ).allMatches(foldedQ)) {
          final p = (m.group(1) ?? '').trim();
          if (p.isNotEmpty &&
              !const {'nay', 'do', 'kia', 'nao', 'truong', 'nhom'}.contains(p)) {
            personMentions.add(p);
          }
        }

        // Lọc từ khóa nội dung để tìm tin nhắn mốc (loại từ nối hỏi đếm chung chung)
        const stopTokens = {
          'co', 'bao', 'nhieu', 'hinh', 'anh', 'duoc', 'gui', 'trong', 'nhom',
          'nha', 'truong', 'sau', 'truoc', 'tin', 'nhan', 'cua', 'nhung', 'ai',
          'la', 'nay', 'do', 'thi', 'va', 'cac', 'cho', 'de', 've', 'mot',
        };
        final anchorTokens = qTokens
            .where((t) => t.length >= 2 && !stopTokens.contains(t))
            .toList();

        ZaloMessage? bestAnchor;
        var bestAnchorScore = 0;
        for (final m in candidatePool) {
          final senderFold = _foldVietnamese(m.sender);
          final textFold = _foldVietnamese(m.text);
          var sc = 0;
          for (final tok in anchorTokens) {
            if (textFold.contains(tok)) {
              sc += tok.length >= 4 ? 4 : 2;
            } else if (senderFold.contains(tok)) {
              sc += 3;
            }
          }
          for (final pm in personMentions) {
            if (senderFold.contains(pm)) sc += 14;
            if (textFold.contains(pm)) sc += 6;
          }
          // Ưu tiên tin mốc mới hơn khi điểm bằng nhau
          if (sc > bestAnchorScore ||
              (sc > 0 &&
                  sc == bestAnchorScore &&
                  bestAnchor != null &&
                  m.capturedAt.isAfter(bestAnchor.capturedAt))) {
            bestAnchorScore = sc;
            bestAnchor = m;
          }
        }

        if (bestAnchor != null && bestAnchorScore >= 6) {
          final anchorGroupLow = bestAnchor.targetName.trim().toLowerCase();
          final groupTimeline = scopedMessages
              .where((m) => m.targetName.trim().toLowerCase() == anchorGroupLow)
              .toList()
            ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
          final anchorIdx =
              groupTimeline.indexWhere((m) => m.id == bestAnchor!.id);
          if (anchorIdx >= 0) {
            final askBefore = foldedQ.contains('truoc tin nhan');
            final slice = askBefore
                ? groupTimeline.sublist(
                    (anchorIdx - 120).clamp(0, anchorIdx), anchorIdx)
                : groupTimeline.sublist(
                    anchorIdx + 1,
                    (anchorIdx + 1 + 150).clamp(anchorIdx + 1, groupTimeline.length),
                  );

            var totalImages = 0;
            var totalFiles = 0;
            final imagesBySender = <String, int>{};
            final msgsBySender = <String, int>{};

            for (final m in slice) {
              final sName = m.isSelf ? 'Tôi' : m.sender.trim();
              msgsBySender[sName] = (msgsBySender[sName] ?? 0) + 1;
              final imgCnt = countImagesInMsg(m);
              if (imgCnt > 0) {
                totalImages += imgCnt;
                imagesBySender[sName] = (imagesBySender[sName] ?? 0) + imgCnt;
              }
              final fileCnt =
                  m.attachments.where((a) => !isImageAttachment(a)).length;
              totalFiles += fileCnt;
            }

            contextBuf.writeln(
                '\n--- THỐNG KÊ CHÍNH XÁC THEO DÒNG THỜI GIAN NHÓM "${bestAnchor.targetName}" ---');
            contextBuf.writeln(
                'Tin nhắn mốc tìm thấy: ${formatMsgLine(bestAnchor)}');
            contextBuf.writeln(
                'Phạm vi thống kê: ${slice.length} tin nhắn gửi ${askBefore ? "TRƯỚC" : "SAU"} tin mốc này.');
            contextBuf.writeln(
                'Tổng số hình ảnh: $totalImages ảnh | Tổng số tệp khác: $totalFiles tệp.');
            if (imagesBySender.isNotEmpty) {
              contextBuf.writeln('Chi tiết hình ảnh theo từng người gửi:');
              for (final entry in imagesBySender.entries) {
                contextBuf.writeln(
                    '  • ${entry.key}: ${entry.value} hình ảnh');
              }
            }
            if (slice.isNotEmpty) {
              contextBuf.writeln('Danh sách tin nhắn theo thứ tự thời gian:');
              var sliceBudget = 6500;
              for (final m in slice) {
                final line = formatMsgLine(m);
                if (sliceBudget - line.length < 0) break;
                contextBuf.writeln(line);
                sliceBudget -= line.length;
              }
            }
            usedSources.add(
                'Dòng thời gian (${bestAnchor.targetName}: ${slice.length} tin, $totalImages ảnh)');
          }
        }
      }

      // 4a-bis. Nếu câu hỏi nhắc tới người cụ thể ("khang", "đ/c hùng") hoặc mốc thời gian ("tháng trước", "năm ngoái")
      if (directPeople.isNotEmpty) {
        final personMsgs = scopedMessages.where((m) {
          if (m.isSelf) return false;
          if (directTimeRange != null &&
              (m.capturedAt.isBefore(directTimeRange.from) ||
                  m.capturedAt.isAfter(directTimeRange.to))) {
            return false;
          }
          return directPeople.any((p) =>
              LocalSearchService.senderMatchesPerson(m.sender, p) ||
              LocalSearchService.senderMatchesPerson(m.text, p));
        }).toList()
          ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));

        if (personMsgs.isNotEmpty) {
          final tail = personMsgs.length > 30
              ? personMsgs.sublist(personMsgs.length - 30)
              : personMsgs;
          contextBuf.writeln(
              '\n--- TIN NHẮN / THÔNG BÁO TỪ NGƯỜI ĐƯỢC NHẮC (${directPeople.join(", ")}'
              '${directTimeRange != null ? " • ${directTimeRange.label}" : ""}) ---');
          for (final m in tail) {
            final dtFull =
                '${m.capturedAt.day.toString().padLeft(2, '0')}/${m.capturedAt.month.toString().padLeft(2, '0')}/${m.capturedAt.year} ${m.timeLabel}';
            contextBuf.writeln('[${m.targetName} | $dtFull] ${m.sender}: ${m.text}'
                '${m.attachments.isEmpty ? "" : " [Đính kèm: ${m.attachments.map((a) => a.name).join(", ")}]"}');
          }
          usedSources.add('Theo người (${directPeople.join(", ")}: ${tail.length} tin)');
        }
      }

      if (directTimeRange != null) {
        final inRangeMsgs = (inferredTargetLowers.isNotEmpty
                ? scopedMessages.where((m) => inferredTargetLowers
                    .contains(m.targetName.trim().toLowerCase()))
                : scopedMessages)
            .where((m) =>
                !m.capturedAt.isBefore(directTimeRange.from) &&
                !m.capturedAt.isAfter(directTimeRange.to))
            .toList()
          ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));

        if (inRangeMsgs.isNotEmpty) {
          final tail = inRangeMsgs.length > 35
              ? inRangeMsgs.sublist(inRangeMsgs.length - 35)
              : inRangeMsgs;
          contextBuf.writeln(
              '\n--- DỮ LIỆU TRONG KHOẢNG THỜI GIAN "${directTimeRange.label}" (${inRangeMsgs.length} tin) ---');
          for (final m in tail) {
            contextBuf.writeln(formatMsgLine(m));
          }
          usedSources.add('Thời gian (${directTimeRange.label}: ${inRangeMsgs.length} tin)');
        }
      }

      // 4b. Xếp hạng tin nhắn liên quan theo điểm khớp giảm dần (không lấy 25 tin cũ nhất)
      final scoredMsgs = scopedMessages
          .map((m) {
            final baseSc = scoreText(
                '${m.targetName} ${m.sender} ${m.text} ${m.attachments.map((a) => a.name).join(" ")}');
            final grpBonus = inferredTargetLowers
                    .contains(m.targetName.trim().toLowerCase())
                ? 4
                : 0;
            return (msg: m, score: baseSc > 0 ? baseSc + grpBonus : 0);
          })
          .where((e) => e.score > 0)
          .toList()
        ..sort((a, b) {
          if (b.score != a.score) return b.score.compareTo(a.score);
          return b.msg.capturedAt.compareTo(a.msg.capturedAt);
        });

      final recentPool = inferredTargetLowers.isNotEmpty
          ? scopedMessages
              .where((m) => inferredTargetLowers
                  .contains(m.targetName.trim().toLowerCase()))
              .toList()
          : scopedMessages;
      final recentMsgs = recentPool.length > 35
          ? recentPool.sublist(recentPool.length - 35)
          : recentPool;

      final combined = <ZaloMessage>[];
      final seenIds = <String>{};
      for (final m in [
        ...scoredMsgs.take(30).map((e) => e.msg),
        ...recentMsgs,
      ]) {
        if (seenIds.add(m.id)) combined.add(m);
      }
      combined.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));

      if (combined.isNotEmpty) {
        contextBuf.writeln('\n--- TIN NHẮN ZALO GẦN ĐÂY / LIÊN QUAN ---');
        var mBudget = 7000;
        for (final m in combined) {
          final line = formatMsgLine(m);
          if (mBudget - line.length < 0) break;
          contextBuf.writeln(line);
          mBudget -= line.length;
        }
        usedSources.add('Tin nhắn Zalo (${combined.length})');
      }
    }

    // 5. Hồ sơ giao tiếp nếu đang lọc theo 1 nhóm
    if (cleanScope.isNotEmpty) {
      final targetMatch = targets.where((t) => t.name.trim().toLowerCase() == scopeLower).toList();
      if (targetMatch.isNotEmpty && targetMatch.first.aiPersonaNotes.trim().isNotEmpty) {
        contextBuf.writeln('\n--- GHI CHÚ VAI TRÒ & PHONG CÁCH NHÓM "$cleanScope" ---');
        contextBuf.writeln(targetMatch.first.aiPersonaNotes.trim());
      }
    }

    // Lịch sử hỏi đáp gần đây (tối đa 6 lượt)
    final recentHistory = history.length > 6 ? history.sublist(history.length - 6) : history;
    final histBuf = StringBuffer();
    if (recentHistory.isNotEmpty) {
      histBuf.writeln('\n--- LỊCH SỬ HỎI ĐÁP TRƯỚC ĐÓ ---');
      for (final h in recentHistory) {
        if (h.isError) continue;
        histBuf.writeln('${h.isUser ? "Người dùng" : "Trợ lý AI"}: ${h.text}');
      }
    }

    final userProfile = settings.formattedUserProfile.isNotEmpty
        ? '\nHồ sơ người dùng (Tôi):\n${settings.formattedUserProfile}\n'
        : '';

    final prompt = '''
Thời gian hiện tại: ${_currentTimeContext()}
Phạm vi tra cứu: ${cleanScope.isEmpty ? "Toàn bộ dữ liệu (Bộ não chung, Bộ não các nhóm, Tài liệu, Việc & Hẹn, Tin nhắn)" : "Nhóm/Hội thoại '$cleanScope' và Bộ não chung"}
$userProfile
DỮ LIỆU ĐÃ TRA CỨU TỪ ỨNG DỤNG:
${contextBuf.isEmpty ? "(Hiện chưa có tài liệu, công việc hay tin nhắn nào được lưu trong phạm vi này.)" : contextBuf.toString()}
$histBuf
CÂU HỎI CỦA NGƯỜI DÙNG:
$question

YÊU CẦU TRẢ LỜI:
- Trả lời trực tiếp, rõ ràng, tự nhiên bằng tiếng Việt, đi thẳng vào trọng tâm câu hỏi.
- Ưu tiên trích dẫn chính xác số liệu, tên file, danh sách Excel/Word, ngày giờ, tên người hoặc nhóm từ phần DỮ LIỆU ĐÃ TRA CỨU ở trên.
- Nếu câu hỏi yêu cầu tra cứu một thông tin cụ thể nhưng không có trong dữ liệu đã lưu, hãy nói rõ là chưa thấy trong Bộ não/tin nhắn hiện tại (không bịa số liệu), đồng thời vẫn hỗ trợ giải đáp kiến thức chung nếu phù hợp.
- Trình bày gọn gàng bằng gạch đầu dòng ngắn gọn khi liệt kê nhiều mục.
''';

    final out = await _callTextWithFallback(
      settings: settings,
      userPrompt: prompt,
      taskSlot: AiTaskSlot.personaAndChat,
    );

    final uniqueSources = usedSources.toSet().take(6).toList();
    return AiDirectAnswerResult(
      answer: out.text.trim(),
      usedApiName: out.apiName,
      usedSources: uniqueSources,
    );
  }

  Future<_ApiCallOutput> _callTextWithFallback({
    required AppSettings settings,
    required String userPrompt,
    AiTaskSlot taskSlot = AiTaskSlot.messageAnalysis,
  }) async {
    final profiles = settings.orderedProfilesForTask(taskSlot);
    Object? lastError;
    for (final profile in profiles) {
      try {
        final text = await _callTextOnProfile(
          profile: profile,
          systemPrompt: settings.systemPrompt,
          userPrompt: userPrompt,
        );
        return _ApiCallOutput(text: text, apiName: profile.name);
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception('Tất cả API đang bật đều lỗi. Lỗi gần nhất: $lastError');
  }

  Future<_ApiCallOutput> _callFileWithFallback({
    required AppSettings settings,
    required ParsedFilePayload payload,
    required String prompt,
    AiTaskSlot taskSlot = AiTaskSlot.fileAnalysis,
  }) async {
    final profiles = settings.orderedProfilesForTask(taskSlot);
    Object? lastError;
    for (final profile in profiles) {
      try {
        String text;
        if (payload.isMultimodalSupported &&
            payload.binaryBytes != null &&
            profile.provider == AiProvider.gemini) {
          text = await _callGeminiMultimodal(
            profile: profile,
            systemPrompt: settings.systemPrompt,
            prompt: prompt,
            mimeType: payload.mimeType,
            base64Data: base64Encode(payload.binaryBytes!),
          );
        } else if (payload.isMultimodalSupported &&
            payload.binaryBytes != null &&
            payload.mimeType.startsWith('image/') &&
            profile.provider != AiProvider.gemini) {
          text = await _callOpenAiCompatibleVision(
            profile: profile,
            systemPrompt: settings.systemPrompt,
            prompt: prompt,
            mimeType: payload.mimeType,
            base64Data: base64Encode(payload.binaryBytes!),
          );
        } else {
          final textToAnalyze = payload.extractedText ??
              'File ${payload.fileName} (${payload.mimeType}) không thể đọc nhị phân trực tiếp trên ${profile.provider.displayName}. Hãy thêm API Google Gemini để phân tích PDF tốt nhất.';
          text = await _callTextOnProfile(
            profile: profile,
            systemPrompt: settings.systemPrompt,
            userPrompt: '$prompt\n\nNội dung file:\n$textToAnalyze',
          );
        }
        return _ApiCallOutput(text: text, apiName: profile.name);
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception(
        'Không thể phân tích file qua các API đã cấu hình: $lastError');
  }

  Future<String> _callTextOnProfile({
    required AiApiProfile profile,
    required String systemPrompt,
    required String userPrompt,
  }) async {
    if (profile.provider == AiProvider.gemini) {
      return _postGeminiGenerateContent(
        profile: profile,
        payload: {
          'systemInstruction': {
            'parts': [
              {'text': systemPrompt}
            ]
          },
          'contents': [
            {
              'parts': [
                {'text': userPrompt}
              ]
            }
          ],
          'generationConfig': {'temperature': 0.2},
        },
        timeout: const Duration(seconds: 60),
        errorLabel: profile.name,
      );
    } else {
      final url = Uri.parse('${profile.effectiveBaseUrl}/chat/completions');
      final response = await http
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${profile.apiKey.trim()}',
            },
            body: jsonEncode({
              'model': profile.effectiveModel,
              'temperature': 0.2,
              'messages': [
                {'role': 'system', 'content': systemPrompt},
                {'role': 'user', 'content': userPrompt},
              ],
            }),
          )
          .timeout(const Duration(seconds: 60));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
            '${profile.name} lỗi ${response.statusCode}: ${response.body}');
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = body['choices'] as List<dynamic>? ?? [];
      if (choices.isEmpty) {
        throw Exception('${profile.name} không trả về choices.');
      }
      return choices.first['message']?['content']?.toString().trim() ?? '';
    }
  }

  Future<String> _postGeminiGenerateContent({
    required AiApiProfile profile,
    required Map<String, dynamic> payload,
    required Duration timeout,
    required String errorLabel,
  }) async {
    final queue = <String>[
      profile.effectiveModel,
      'gemini-3.5-flash-lite',
      'gemini-2.5-flash-lite',
      'gemini-3-flash-preview',
    ];
    final tried = <String>{};
    String? lastError;

    while (queue.isNotEmpty) {
      final modelName = queue.removeAt(0).trim();
      if (modelName.isEmpty || !tried.add(modelName)) continue;

      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent?key=${profile.apiKey.trim()}',
      );
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final candidates = body['candidates'] as List<dynamic>? ?? [];
        if (candidates.isEmpty) {
          throw Exception('$errorLabel không trả về kết quả.');
        }
        final parts =
            (candidates.first['content']?['parts'] as List<dynamic>?) ?? [];
        return parts.map((p) => p['text']?.toString() ?? '').join('\n').trim();
      }

      lastError = '$errorLabel lỗi ${response.statusCode}: ${response.body}';

      // Tự động nhận diện model thay thế từ thông báo 404 của Google (nếu có) và thử lại ngay
      if (response.statusCode == 404) {
        final matches =
            RegExp(r'models/([a-zA-Z0-9._-]+)').allMatches(response.body);
        for (final m in matches.toList().reversed) {
          final suggested = (m.group(1) ?? '').trim();
          if (suggested.isNotEmpty &&
              suggested != modelName &&
              !tried.contains(suggested)) {
            queue.insert(0, suggested);
          }
        }
        continue;
      }

      throw Exception(lastError);
    }

    throw Exception(lastError ?? '$errorLabel không có model khả dụng.');
  }

  Future<String> _callGeminiMultimodal({
    required AiApiProfile profile,
    required String systemPrompt,
    required String prompt,
    required String mimeType,
    required String base64Data,
  }) async {
    return _postGeminiGenerateContent(
      profile: profile,
      payload: {
        'systemInstruction': {
          'parts': [
            {'text': systemPrompt}
          ]
        },
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {
                  'mime_type': mimeType,
                  'data': base64Data,
                }
              }
            ]
          }
        ],
        'generationConfig': {'temperature': 0.2},
      },
      timeout: const Duration(seconds: 90),
      errorLabel: '${profile.name} Multimodal',
    );
  }

  Future<String> _callOpenAiCompatibleVision({
    required AiApiProfile profile,
    required String systemPrompt,
    required String prompt,
    required String mimeType,
    required String base64Data,
  }) async {
    final url = Uri.parse('${profile.effectiveBaseUrl}/chat/completions');
    final response = await http
        .post(
          url,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${profile.apiKey.trim()}',
          },
          body: jsonEncode({
            'model': profile.effectiveModel,
            'temperature': 0.2,
            'messages': [
              {'role': 'system', 'content': systemPrompt},
              {
                'role': 'user',
                'content': [
                  {'type': 'text', 'text': prompt},
                  {
                    'type': 'image_url',
                    'image_url': {'url': 'data:$mimeType;base64,$base64Data'}
                  }
                ]
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 90));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
          '${profile.name} Vision lỗi ${response.statusCode}: ${response.body}');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final choices = body['choices'] as List<dynamic>? ?? [];
    if (choices.isEmpty) {
      throw Exception('${profile.name} không trả về choices.');
    }
    return choices.first['message']?['content']?.toString().trim() ?? '';
  }

  String _repairBrokenJson(String input) {
    // Sửa lỗi LLM chèn newline/tab thật bên trong dấu ngoặc kép JSON (VD: "extractedTasks\n": [])
    final sb = StringBuffer();
    var inStr = false;
    var escaped = false;
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inStr) {
        if (escaped) {
          sb.write(ch);
          escaped = false;
        } else if (ch == '\\') {
          sb.write(ch);
          escaped = true;
        } else if (ch == '"') {
          sb.write(ch);
          inStr = false;
        } else if (ch == '\n' || ch == '\r') {
          sb.write(' ');
        } else if (ch == '\t') {
          sb.write(' ');
        } else {
          sb.write(ch);
        }
      } else {
        if (ch == '"') {
          inStr = true;
        }
        sb.write(ch);
      }
    }
    return sb
        .toString()
        .replaceAll(RegExp(r',\s*([}\]])'), r'$1')
        .replaceAll(RegExp(r'"\s+([a-zA-Z0-9_]+)\s*"\s*:'), r'"$1":');
  }

  Map<String, dynamic> _extractJsonMap(String raw) {
    var cleaned = raw.trim();
    final fenceMatch =
        RegExp(r'```(?:json)?\s*([\s\S]*?)\s*```').firstMatch(cleaned);
    if (fenceMatch != null) {
      cleaned = fenceMatch.group(1)?.trim() ?? cleaned;
    }
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start != -1 && end > start) {
      cleaned = cleaned.substring(start, end + 1);
    }
    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}

    // Lần 2: Sửa lỗi ngắt dòng trong key/string JSON do model trả về
    try {
      final repaired = _repairBrokenJson(cleaned);
      final decoded = jsonDecode(repaired);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}

    // Lần 3: Regex cứu hộ rút trực tiếp summary & keyPoints, tuyệt đối không đổ JSON thô lên UI
    final sumMatch = RegExp(
      r'"summary"\s*:\s*"((?:[^"\\]|\\.)*)"',
      dotAll: true,
    ).firstMatch(cleaned);
    if (sumMatch != null) {
      final sumText = (sumMatch.group(1) ?? '')
          .replaceAll('\\n', '\n')
          .replaceAll('\\"', '"')
          .trim();
      final kpMatch = RegExp(
        r'"keyPoints"\s*:\s*\[([\s\S]*?)\]',
      ).firstMatch(cleaned);
      final kps = <String>[];
      if (kpMatch != null) {
        for (final m in RegExp(r'"((?:[^"\\]|\\.)*)"')
            .allMatches(kpMatch.group(1) ?? '')) {
          final v = (m.group(1) ?? '').replaceAll('\\"', '"').trim();
          if (v.isNotEmpty) kps.add(v);
        }
      }
      final isRel = RegExp(r'"isRelevantToUser"\s*:\s*true').hasMatch(cleaned);
      final isOff =
          RegExp(r'"isOfficialDocument"\s*:\s*true').hasMatch(cleaned);
      return {
        'isRelevantToUser': isRel,
        'isOfficialDocument': isOff,
        'summary': sumText,
        'voiceSummary': '',
        'keyPoints': kps,
        'tasks': [],
        'extractedTasks': [],
        'reminders': [],
      };
    }

    return {'summary': raw, 'voiceSummary': raw, 'tasks': [], 'reminders': []};
  }


  /// Soạn 1 tin nhắn hỏi thăm chủ động tự nhiên (1-2 câu) theo đúng phong cách giao tiếp,
  /// khung giờ hiện tại và mạch trò chuyện gần nhất (kể cả khi đối phương chưa trả lời tin trước).
  Future<({String text, String usedApiName})> generateProactiveCheckInMessage({
    required AppSettings settings,
    required MonitoredTarget target,
    required List<ZaloMessage> recentMessages,
    DateTime? now,
  }) async {
    final current = now ?? DateTime.now();
    final timeStr =
        '${current.hour.toString().padLeft(2, '0')}:${current.minute.toString().padLeft(2, '0')} ngày ${current.day}/${current.month}/${current.year}';
    final recentText = recentMessages.isEmpty
        ? '(Chưa có lịch sử chat gần đây)'
        : recentMessages
            .reversed
            .take(6)
            .toList()
            .reversed
            .map((m) => '- ${m.isSelf ? "Tôi" : m.sender}: ${m.text.trim()}')
            .join('\n');

    final userPrompt = '''
Bạn đang thay mặt chủ máy (Tôi) soạn ĐÚNG 1 tin nhắn Zalo hỏi thăm/mở đầu tự nhiên để duy trì kết nối với "${target.name}" (${target.isGroup ? 'nhóm' : 'cá nhân'}).
- Thời gian hiện tại: $timeStr
${target.myRoleNote.trim().isNotEmpty ? '- Vai trò của Tôi: ${target.myRoleNote.trim()}' : ''}
${target.aiPersonaNotes.trim().isNotEmpty ? '- Hồ sơ phong cách & xưng hô đã học (BẮT BUỘC giữ đúng): ${target.aiPersonaNotes.trim()}' : ''}
${target.proactiveCheckInTopic.trim().isNotEmpty ? '- Chủ đề / gợi ý hỏi thăm: ${target.proactiveCheckInTopic.trim()}' : ''}
- Một vài tin nhắn gần đây nhất:
$recentText

QUY TẮC BẮT BUỘC:
1) Viết đúng 1-2 câu ngắn gọn, ấm áp, có ý nghĩa và tự nhiên như người Việt gõ Zalo hằng ngày.
2) Dùng chính xác cặp xưng hô, giọng điệu phù hợp với hồ sơ giao tiếp ở trên.
3) Nếu tin nhắn trước là của Tôi mà đối phương chưa trả lời: hỏi thăm nhẹ nhàng sang ý mới hợp khung giờ hiện tại, TUYỆT ĐỐI KHÔNG trách móc, KHÔNG dồn dập, KHÔNG lặp lại đúng nguyên văn câu đã nhắn trước đó.
4) TUYỆT ĐỐI KHÔNG tự xưng là AI/trợ lý, KHÔNG giải thích, KHÔNG bọc dấu ngoặc kép hay markdown. Chỉ trả về đúng nội dung tin nhắn sẽ gửi.
''';

    final res = await _callTextWithFallback(
      settings: settings,
      userPrompt: userPrompt,
      taskSlot: AiTaskSlot.autoReply,
    );
    final cleaned = res.text
        .trim()
        .replaceAll(RegExp(r'^["“”]+|["“”]+$'), '')
        .trim();
    return (text: cleaned, usedApiName: res.apiName);
  }

  Future<String> _callMultimodalWithFallback({
    required AppSettings settings,
    required String prompt,
    required List<Uint8List> jpegImages,
    AiTaskSlot taskSlot = AiTaskSlot.fileAnalysis,
  }) async {
    final profiles = settings.orderedProfilesForTask(taskSlot);
    if (profiles.isEmpty) return '';
    if (jpegImages.isNotEmpty) {
      final geminiProfiles =
          profiles.where((p) => p.provider == AiProvider.gemini).toList();
      for (final profile in geminiProfiles) {
        try {
          final parts = <Map<String, dynamic>>[
            {'text': prompt},
            for (final img in jpegImages.take(4))
              {
                'inline_data': {
                  'mime_type': 'image/jpeg',
                  'data': base64Encode(img),
                }
              },
          ];
          final payload = {
            'contents': [
              {'parts': parts}
            ],
            'generationConfig': {'temperature': 0.2},
          };
          final out = await _postGeminiGenerateContent(
            profile: profile,
            payload: payload,
            timeout: const Duration(seconds: 40),
            errorLabel: profile.name,
          );
          if (out.trim().isNotEmpty) return out.trim();
        } catch (_) {}
      }
    }
    try {
      final out = await _callTextWithFallback(
        settings: settings,
        userPrompt: prompt,
        taskSlot: taskSlot,
      );
      return out.text.trim();
    } catch (_) {
      return '';
    }
  }

  Future<String> summarizeVideoFromFramesAndTranscript({
    required AppSettings settings,
    required String fileName,
    required List<Uint8List> frames,
    required String transcript,
    String targetName = '',
  }) async {
    final cleanTrans = transcript.trim();
    final prompt = '''
Hãy tổng hợp thông tin ngắn gọn, rõ ràng bằng tiếng Việt (3-5 câu) cho video "$fileName"${targetName.isNotEmpty ? ' trong "$targetName"' : ''} dựa trên ${frames.length} khung hình trích xuất từ video và đoạn phiên âm lời nói dưới đây:
- Lời nói trích xuất từ âm thanh: ${cleanTrans.isEmpty ? '(Không có lời nói rõ ràng)' : cleanTrans}

Yêu cầu:
1. Nêu rõ nội dung hình ảnh chính thấy trong video (chữ trên màn hình/bảng/slide, bối cảnh, hoạt động) kết hợp với thông tin nghe được từ lời nói.
2. Nếu có lịch họp, hạn nộp, thông báo hoặc yêu cầu công việc thì nhấn mạnh rõ.
3. Viết ngắn gọn, thực tế, không bịa thêm chi tiết không có.
''';
    return _callMultimodalWithFallback(
      settings: settings,
      prompt: prompt,
      jpegImages: frames,
      taskSlot: AiTaskSlot.fileAnalysis,
    );
  }

  Future<String> summarizeWebLink({
    required AppSettings settings,
    required WebLinkInspectionResult inspection,
  }) async {
    final hasShot = inspection.screenshotBytes != null &&
        inspection.screenshotBytes!.isNotEmpty;
    final excerpt = inspection.textExcerpt.trim();
    final prompt = '''
Hãy tóm tắt ngắn gọn, chính xác bằng tiếng Việt (2-4 câu) nội dung chính của đường link sau:
- URL: ${inspection.url}
- Tiêu đề trang: ${inspection.title.isEmpty ? '(không rõ)' : inspection.title}
- Nội dung văn bản đọc từ trang:
${excerpt.isEmpty ? '(Trang ít chữ hoặc hiển thị bằng ảnh/biểu mẫu — hãy đọc trực tiếp từ ảnh chụp màn hình đính kèm)' : excerpt}

Yêu cầu: Nêu thẳng thông tin cốt lõi (thông báo gì, lịch/hạn nộp/mốc thời gian, yêu cầu điền form hoặc nội dung bài viết), không nói vòng vo.
''';
    return _callMultimodalWithFallback(
      settings: settings,
      prompt: prompt,
      jpegImages: hasShot ? [inspection.screenshotBytes!] : const [],
      taskSlot: AiTaskSlot.fileAnalysis,
    );
  }
}

class _ApiCallOutput {
  final String text;
  final String apiName;

  const _ApiCallOutput({required this.text, required this.apiName});

}
