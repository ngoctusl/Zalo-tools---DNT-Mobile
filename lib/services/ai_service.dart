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

class AiBatchAnalysisResult {
  final String summary;
  final String voiceSummary;
  final List<WorkTask> tasks;
  final List<ReminderItem> reminders;
  final String? suggestedReply;
  final String usedApiName;

  const AiBatchAnalysisResult({
    required this.summary,
    this.voiceSummary = '',
    required this.tasks,
    this.reminders = const [],
    this.suggestedReply,
    this.usedApiName = '',
  });
}

class AiFileAnalysisResult {
  final String summary;
  final String voiceSummary;
  final List<String> keyPoints;
  final List<String> extractedTasks;
  final List<ReminderItem> reminders;
  final String usedApiName;

  const AiFileAnalysisResult({
    required this.summary,
    this.voiceSummary = '',
    required this.keyPoints,
    required this.extractedTasks,
    this.reminders = const [],
    this.usedApiName = '',
  });
}

class AiService {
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

  Future<AiBatchAnalysisResult> analyzeMessages({
    required AppSettings settings,
    required String targetName,
    required List<ZaloMessage> messages,
    required bool generateAutoReply,
    required String autoReplyInstruction,
    String myRoleNote = '',
    AutoReplyMode autoReplyMode = AutoReplyMode.whenNeeded,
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
    final cleanRole = myRoleNote.trim();
    final roleSection = cleanRole.isNotEmpty
        ? '''
Vai trò cá nhân của người dùng (Tôi) trong nhóm/hội thoại "$targetName": $cleanRole.
Quy tắc theo vai trò cá nhân:
- Khi soạn "suggestedReply", BẮT BUỘC dùng đúng cách xưng hô, giọng điệu, cấp bậc và góc nhìn phù hợp với vai trò này.
- Ưu tiên trích xuất các công việc, lịch hẹn và tóm tắt liên quan đến vai trò trên hoặc áp dụng chung cho cả nhóm.
'''
        : '';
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

    final prompt = '''
Thời gian hiện tại: $nowCtx.
Phân tích đoạn hội thoại Zalo từ nhóm/người dùng: "$targetName".$roleSection$contextSection
Nội dung tin nhắn mới cần xử lý:
$transcript

Yêu cầu trả về JSON thuần (không bọc markdown ```json) theo đúng cấu trúc sau:
{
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
      "scheduledAt": "YYYY-MM-DDTHH:mm:00 (quy đổi chính xác theo thời gian hiện tại; chỉ tạo mục này khi có mốc thời gian cụ thể hoặc suy ra được rõ ràng)",
      "isUrgent": true,
      "spokenMessage": "Câu đọc nhắc nhở tự nhiên bằng tiếng Việt để đọc thành tiếng khi đến giờ"
    }
  ],
  "suggestedReply": ${!generateAutoReply ? 'null' : (autoReplyMode == AutoReplyMode.always ? '"LUÔN soạn 1 câu trả lời tự động phù hợp bằng tiếng Việt cho tin nhắn mới (chỉ trả về null duy nhất nếu tin nhắn cuối cùng là của Tôi). Bắt buộc dùng đúng vai trò cá nhân & cách xưng hô (nếu có) và theo hướng dẫn: $autoReplyInstruction."' : '"CHỈ soạn câu trả lời khi tin nhắn thực sự cần phản hồi (có câu hỏi, yêu cầu xác nhận, nhắc trực tiếp đến Tôi/vai trò của Tôi, hoặc thông báo quan trọng cần đáp lại); nếu chỉ là tán gẫu, sticker, người khác đã trả lời đủ, hoặc tin nhắn cuối là của Tôi thì trả về null. Nếu trả lời, dùng đúng vai trò cá nhân & cách xưng hô (nếu có) và theo hướng dẫn: $autoReplyInstruction."')}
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

    final replyRaw = decoded['suggestedReply'];
    final suggestedReply = (replyRaw == null ||
            replyRaw.toString().trim().isEmpty ||
            replyRaw.toString().trim().toLowerCase() == 'null')
        ? null
        : replyRaw.toString().trim();

    return AiBatchAnalysisResult(
      summary: summary,
      voiceSummary: voiceSummary.isNotEmpty ? voiceSummary : summary,
      tasks: tasks,
      reminders: reminders,
      suggestedReply: suggestedReply,
      usedApiName: callResult.apiName,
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
    final cleanRole = myRoleNote.trim();
    final roleHint = cleanRole.isNotEmpty
        ? '\nVai trò cá nhân của người dùng trong nhóm này: $cleanRole (hãy nhấn mạnh các yêu cầu, lịch trình liên quan đến vai trò này).'
        : '';
    final prompt = '''
Thời gian hiện tại: $nowCtx.
Phân tích file đính kèm "${payload.fileName}" được gửi trong nhóm/hội thoại Zalo "$targetName".$roleHint
Hãy trả về JSON thuần (không bọc markdown ```json) theo cấu trúc:
{
  "summary": "Tóm tắt nội dung chính của tài liệu bằng tiếng Việt (3-5 câu)",
  "voiceSummary": "Tóm tắt ngắn gọn tự nhiên bằng tiếng Việt (1-3 câu, không markdown hay emoji) để đọc thành tiếng cho người dùng nghe điểm quan trọng nhất của file này",
  "keyPoints": ["Ý chính 1", "Ý chính 2", "..."],
  "extractedTasks": ["Đầu việc / yêu cầu cần thực hiện từ file này (nếu có)"],
  "reminders": [
    {
      "title": "Lịch họp / hạn nộp trong tài liệu (nếu có mốc ngày giờ cụ thể)",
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

    return AiFileAnalysisResult(
      summary: summary,
      voiceSummary: voiceSummary.isNotEmpty ? voiceSummary : summary,
      keyPoints: (decoded['keyPoints'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      extractedTasks: (decoded['extractedTasks'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      reminders: reminders,
      usedApiName: callResult.apiName,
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
      final parsed = DateTime.tryParse(dtStr);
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
