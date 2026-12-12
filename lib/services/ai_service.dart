import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/app_settings.dart';
import '../models/file_analysis.dart';
import '../models/monitored_target.dart';
import '../models/reminder_item.dart';
import '../models/work_task.dart';
import '../models/zalo_message.dart';
import 'file_parser_service.dart';

class AiReplyItem {
  final String replyText;
  final String quoteMessageId;
  final String quoteMessageText;

  const AiReplyItem({
    required this.replyText,
    this.quoteMessageId = '',
    this.quoteMessageText = '',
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

  const AiBatchAnalysisResult({
    required this.summary,
    this.voiceSummary = '',
    required this.tasks,
    this.reminders = const [],
    this.suggestedReply,
    this.suggestedReplies = const [],
    this.usedApiName = '',
    this.isRelevantToUser = true,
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

  const AiFileAnalysisResult({
    required this.summary,
    this.voiceSummary = '',
    required this.keyPoints,
    required this.extractedTasks,
    this.reminders = const [],
    this.usedApiName = '',
    this.isRelevantToUser = true,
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

  String _buildPersonalContextSection(
    AppSettings settings,
    String targetName,
    String myRoleNote,
  ) {
    final profileText = settings.formattedUserProfile;
    final cleanRole = myRoleNote.trim();
    if (profileText.isEmpty && cleanRole.isEmpty) return '';

    final buf = StringBuffer();
    buf.writeln('\nHồ sơ cá nhân của người dùng (Tôi):');
    if (profileText.isNotEmpty) {
      buf.writeln(profileText);
    }
    if (cleanRole.isNotEmpty) {
      buf.writeln('- Vai trò riêng trong nhóm/hội thoại "$targetName": $cleanRole');
    }
    buf.writeln('Quy tắc xử lý theo Hồ sơ cá nhân:');
    buf.writeln(
        '- Khi soạn "suggestedReply", BẮT BUỘC dùng đúng cách xưng hô, giọng điệu, cấp bậc và góc nhìn phù hợp với hồ sơ/vai trò này.');
    if (settings.strictPersonalFilter) {
      buf.writeln(
          '- Đánh giá "isRelevantToUser": đặt true CHỈ KHI nội dung liên quan trực tiếp đến người dùng (nhắc tên/biệt danh, trùng chức vụ/lớp/môn/tổ/ban kiêm nhiệm/thông tin khác ở trên) HOẶC là thông báo chung áp dụng cho toàn thể/cả nhóm (@All, mọi người, tất cả thành viên).');
      buf.writeln(
          '- Nếu nội dung CHỈ giao việc, nhắc lịch hoặc gọi đích danh người khác, lớp khác, tổ/ban khác không khớp với hồ sơ của Tôi: BẮT BUỘC đặt "isRelevantToUser": false, để "tasks": [], "extractedTasks": [], "reminders": [] và "voiceSummary": "" để không tạo báo thức hay đọc giọng nói làm phiền.');
    } else {
      buf.writeln(
          '- Ưu tiên trích xuất các công việc, lịch hẹn và tóm tắt liên quan đến hồ sơ/vai trò trên hoặc áp dụng chung cho cả nhóm.');
    }
    return buf.toString();
  }

  Future<AiBatchAnalysisResult> analyzeMessages({
    required AppSettings settings,
    required String targetName,
    required List<ZaloMessage> messages,
    required bool generateAutoReply,
    required String autoReplyInstruction,
    String myRoleNote = '',
    AutoReplyMode autoReplyMode = AutoReplyMode.whenNeeded,
    List<ZaloMessage> unansweredMessages = const [],
    List<ZaloMessage> contextMessages = const [],
    List<FileAnalysis> contextFiles = const [],
  }) async {
    final profiles = settings.orderedActiveProfiles;
    if (profiles.isEmpty) {
      throw Exception('Chưa cấu hình API Key nào đang bật trong tab Cài đặt.');
    }

    final transcript = messages
        .map((m) =>
            '[${m.timeLabel}] ${m.isSelf ? "Tôi" : m.sender}: ${m.text}'
            '${m.attachments.isNotEmpty ? " (File: ${m.attachments.map((a) => a.name).join(", ")})" : ""}')
        .join('\n');

    final nowCtx = _currentTimeContext();
    final roleSection =
        _buildPersonalContextSection(settings, targetName, myRoleNote);
    final contextBuf = StringBuffer();
    if (contextMessages.isNotEmpty) {
      const maxHistoryChars = 24000;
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
    final contextSection = contextBuf.toString();
    final unansweredForReply = unansweredMessages.isNotEmpty
        ? unansweredMessages.where((m) => !m.isSelf).toList()
        : messages.where((m) => !m.isSelf).toList();
    final unansweredSection = (generateAutoReply && unansweredForReply.isNotEmpty)
        ? '\nDanh sách tin nhắn CHƯA ĐƯỢC TÔI TRẢ LỜI (chỉ xem xét trả lời các tin này, TUYỆT ĐỐI KHÔNG trả lời lại các tin cũ mà Tôi đã trả lời trước đó):\n' +
            unansweredForReply
                .map((m) =>
                    '- [ID: ${m.id}] [${m.timeLabel}] ${m.sender}: ${m.text}')
                .join('\n')
        : '';

    final prompt = '''
Thời gian hiện tại: $nowCtx.
Phân tích đoạn hội thoại Zalo từ nhóm/người dùng: "$targetName".$roleSection$contextSection$unansweredSection
Nội dung tin nhắn mới cần xử lý:
$transcript

Yêu cầu trả về JSON thuần (không bọc markdown ```json) theo đúng cấu trúc sau:
{
  "isRelevantToUser": true,
  "summary": "Tóm tắt ngắn gọn nội dung chính của các tin nhắn bằng tiếng Việt (2-4 câu)",
  "voiceSummary": "Câu tóm tắt thông minh, tự nhiên, ngắn gọn bằng tiếng Việt (1-3 câu, không ký tự đặc biệt hay emoji) để đọc thành tiếng ngay cho người dùng nghe nội dung mới từ nhóm $targetName và nhấn mạnh nếu có việc gấp",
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
      "replyText": "Nội dung câu trả lời tự nhiên, ngắn gọn bằng tiếng Việt"
    }
  ]
  /* QUY TẮC BẮT BUỘC cho suggestedReplies:
     1) CHỈ trả lời những tin trong danh sách CHƯA ĐƯỢC TÔI TRẢ LỜI. Nếu tin đã được Tôi trả lời trước đó, hoặc tin cuối là của Tôi, hoặc chỉ là lời kết/xác nhận xã giao không cần đáp lại (như "Ừ con...", "Ok", "Cảm ơn", "👍") thì trả về mảng rỗng [].
     2) Nếu có nhiều tin chưa trả lời nhưng CÙNG chủ đề / hỏi nội dung giống nhau: BẮT BUỘC gộp gọn thành ĐÚNG 1 phần tử duy nhất (quoteMessageId: "").
     3) Nếu có từ 2 tin chưa trả lời hỏi về các chủ đề / nội dung KHÁC NHAU: tách thành từng phần tử riêng (tối đa 3 phần tử), mỗi phần tử điền đúng quoteMessageId và quoteMessageText của tin tương ứng để dùng chức năng Trả lời (Quote) của Zalo.
     4) Chế độ trả lời: ${autoReplyMode == AutoReplyMode.always ? 'Luôn trả lời các tin chưa trả lời (trừ khi tin cuối là của Tôi hoặc chỉ là lời kết đã khép hội thoại).' : 'Chỉ trả lời khi thực sự có câu hỏi, yêu cầu xác nhận hoặc nhắc trực tiếp đến Tôi.'}
     5) Bắt buộc dùng đúng vai trò cá nhân & cách xưng hô (nếu có) và tuân theo hướng dẫn: $autoReplyInstruction */'''},
  "suggestedReply": null
}
''';

    final callResult = await _callTextWithFallback(
      settings: settings,
      userPrompt: prompt,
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
          parsedReplies.add(
            AiReplyItem(
              replyText: rt,
              quoteMessageId: (item['quoteMessageId'] ?? '').toString().trim(),
              quoteMessageText:
                  (item['quoteMessageText'] ?? '').toString().trim(),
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

    final isRelevant = decoded['isRelevantToUser'] is bool
        ? decoded['isRelevantToUser'] as bool
        : true;
    final suppressNonPersonal =
        settings.strictPersonalFilter && settings.hasUserProfile && !isRelevant;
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
    );
  }

  Future<AiFileAnalysisResult> analyzeFile({
    required AppSettings settings,
    required ParsedFilePayload payload,
    required String targetName,
    String myRoleNote = '',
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
Phân tích file đính kèm "${payload.fileName}" được gửi trong nhóm/hội thoại Zalo "$targetName".$roleHint
Hãy trả về JSON thuần (không bọc markdown ```json) theo cấu trúc:
{
  "isRelevantToUser": true,
  "summary": "Tóm tắt nội dung chính của tài liệu bằng tiếng Việt (3-5 câu)",
  "voiceSummary": "Tóm tắt ngắn gọn tự nhiên bằng tiếng Việt (1-3 câu, không markdown hay emoji) để đọc thành tiếng cho người dùng nghe điểm quan trọng nhất của file này",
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

    final isRelevant = decoded['isRelevantToUser'] is bool
        ? decoded['isRelevantToUser'] as bool
        : true;
    final rawExtractedTasks =
        (decoded['extractedTasks'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();
    final suppressNonPersonal =
        settings.strictPersonalFilter && settings.hasUserProfile && !isRelevant;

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

  Future<_ApiCallOutput> _callTextWithFallback({
    required AppSettings settings,
    required String userPrompt,
  }) async {
    final profiles = settings.orderedActiveProfiles;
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
  }) async {
    final profiles = settings.orderedActiveProfiles;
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
    return {'summary': raw, 'voiceSummary': raw, 'tasks': [], 'reminders': []};
  }
}

class _ApiCallOutput {
  final String text;
  final String apiName;

  const _ApiCallOutput({required this.text, required this.apiName});
}
