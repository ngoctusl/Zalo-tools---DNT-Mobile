import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/app_settings.dart';
import '../models/work_task.dart';
import '../models/zalo_message.dart';
import 'file_parser_service.dart';

class AiBatchAnalysisResult {
  final String summary;
  final List<WorkTask> tasks;
  final String? suggestedReply;

  const AiBatchAnalysisResult({
    required this.summary,
    required this.tasks,
    this.suggestedReply,
  });
}

class AiFileAnalysisResult {
  final String summary;
  final List<String> keyPoints;
  final List<String> extractedTasks;

  const AiFileAnalysisResult({
    required this.summary,
    required this.keyPoints,
    required this.extractedTasks,
  });
}

class AiService {
  Future<AiBatchAnalysisResult> analyzeMessages({
    required AppSettings settings,
    required String targetName,
    required List<ZaloMessage> messages,
    required bool generateAutoReply,
    required String autoReplyInstruction,
  }) async {
    if (settings.apiKey.trim().isEmpty) {
      throw Exception('Chưa cấu hình API Key trong tab Cài đặt.');
    }

    final transcript = messages
        .map((m) =>
            '[${m.timeLabel}] ${m.isSelf ? "Tôi" : m.sender}: ${m.text}'
            '${m.attachments.isNotEmpty ? " (File: ${m.attachments.map((a) => a.name).join(", ")})" : ""}')
        .join('\n');

    final prompt = '''
Phân tích đoạn hội thoại Zalo từ nhóm/người dùng: "$targetName".

Nội dung tin nhắn mới:
$transcript

Yêu cầu trả về JSON thuần (không bọc markdown ```json) theo đúng cấu trúc sau:
{
  "summary": "Tóm tắt ngắn gọn nội dung chính của các tin nhắn bằng tiếng Việt (2-4 câu)",
  "tasks": [
    {
      "title": "Tên đầu việc ngắn gọn",
      "description": "Chi tiết yêu cầu",
      "assignee": "Người được giao hoặc liên quan (nếu có)",
      "deadline": "Thời hạn (nếu có, không thì để rỗng)",
      "priority": "high | medium | low"
    }
  ],
  "suggestedReply": ${generateAutoReply ? '"Câu trả lời tự động phù hợp bằng tiếng Việt theo hướng dẫn: $autoReplyInstruction. Nếu tin nhắn cuối là của Tôi hoặc chỉ là sticker/không cần trả lời thì trả về null."' : 'null'}
}
''';

    final rawText = await _callTextApi(settings: settings, userPrompt: prompt);
    final decoded = _extractJsonMap(rawText);

    final summary = decoded['summary']?.toString() ?? 'Đã phân tích tin nhắn.';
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
        priority: priority,
        createdAt: DateTime.now(),
      );
    }).toList();

    final replyRaw = decoded['suggestedReply'];
    final suggestedReply = (replyRaw == null ||
            replyRaw.toString().trim().isEmpty ||
            replyRaw.toString().trim().toLowerCase() == 'null')
        ? null
        : replyRaw.toString().trim();

    return AiBatchAnalysisResult(
      summary: summary,
      tasks: tasks,
      suggestedReply: suggestedReply,
    );
  }

  Future<AiFileAnalysisResult> analyzeFile({
    required AppSettings settings,
    required ParsedFilePayload payload,
    required String targetName,
  }) async {
    if (settings.apiKey.trim().isEmpty) {
      throw Exception('Chưa cấu hình API Key trong tab Cài đặt.');
    }

    final prompt = '''
Phân tích file đính kèm "${payload.fileName}" được gửi trong nhóm/hội thoại Zalo "$targetName".
Hãy trả về JSON thuần (không bọc markdown ```json) theo cấu trúc:
{
  "summary": "Tóm tắt nội dung chính của tài liệu bằng tiếng Việt (3-5 câu)",
  "keyPoints": ["Ý chính 1", "Ý chính 2", "..."],
  "extractedTasks": ["Đầu việc / yêu cầu cần thực hiện từ file này (nếu có)"]
}
''';

    String rawText;
    if (payload.isMultimodalSupported &&
        payload.binaryBytes != null &&
        settings.provider == AiProvider.gemini) {
      rawText = await _callGeminiMultimodal(
        settings: settings,
        prompt: prompt,
        mimeType: payload.mimeType,
        base64Data: base64Encode(payload.binaryBytes!),
      );
    } else if (payload.isMultimodalSupported &&
        payload.binaryBytes != null &&
        payload.mimeType.startsWith('image/') &&
        settings.provider != AiProvider.gemini) {
      rawText = await _callOpenAiVision(
        settings: settings,
        prompt: prompt,
        mimeType: payload.mimeType,
        base64Data: base64Encode(payload.binaryBytes!),
      );
    } else {
      final textToAnalyze = payload.extractedText ??
          'File ${payload.fileName} (${payload.mimeType}) không thể đọc trực tiếp trên provider hiện tại. Hãy dùng Gemini API cho PDF.';
      rawText = await _callTextApi(
        settings: settings,
        userPrompt: '$prompt\n\nNội dung file:\n$textToAnalyze',
      );
    }

    final decoded = _extractJsonMap(rawText);
    return AiFileAnalysisResult(
      summary: decoded['summary']?.toString() ?? rawText,
      keyPoints: (decoded['keyPoints'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      extractedTasks: (decoded['extractedTasks'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  Future<String> summarizeAllTasks({
    required AppSettings settings,
    required List<WorkTask> tasks,
  }) async {
    if (settings.apiKey.trim().isEmpty) {
      throw Exception('Chưa cấu hình API Key trong tab Cài đặt.');
    }
    if (tasks.isEmpty) return 'Hiện chưa có đầu việc nào được ghi nhận.';

    final listText = tasks
        .map((t) =>
            '- [${t.isCompleted ? "XONG" : "CHƯA XONG"}] (${t.priority.name.toUpperCase()}) '
            '${t.title} | Nhóm: ${t.sourceTarget} | Hạn: ${t.deadline.isEmpty ? "Không rõ" : t.deadline} | Chi tiết: ${t.description}')
        .join('\n');

    final prompt = '''
Dưới đây là danh sách các công việc được tổng hợp từ các nhóm Zalo đang theo dõi:
$listText

Hãy viết một bản tổng hợp công việc ngắn gọn, rõ ràng theo mức độ ưu tiên (Việc gấp / Việc cần làm / Việc đã xong) bằng tiếng Việt để người dùng nắm bắt nhanh trong ngày.
''';

    return _callTextApi(settings: settings, userPrompt: prompt);
  }

  Future<String> _callTextApi({
    required AppSettings settings,
    required String userPrompt,
  }) async {
    if (settings.provider == AiProvider.gemini) {
      final model = settings.model.trim().isEmpty
          ? 'gemini-2.5-flash'
          : settings.model.trim();
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${settings.apiKey.trim()}',
      );
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'systemInstruction': {
                'parts': [
                  {'text': settings.systemPrompt}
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
            }),
          )
          .timeout(const Duration(seconds: 60));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Gemini API lỗi ${response.statusCode}: ${response.body}');
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = body['candidates'] as List<dynamic>? ?? [];
      if (candidates.isEmpty) {
        throw Exception('Gemini không trả về kết quả.');
      }
      final parts =
          (candidates.first['content']?['parts'] as List<dynamic>?) ?? [];
      return parts.map((p) => p['text']?.toString() ?? '').join('\n').trim();
    } else {
      final baseUrl = settings.provider == AiProvider.openai
          ? 'https://api.openai.com/v1'
          : settings.customBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final model =
          settings.model.trim().isEmpty ? 'gpt-4o-mini' : settings.model.trim();
      final url = Uri.parse('$baseUrl/chat/completions');
      final response = await http
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${settings.apiKey.trim()}',
            },
            body: jsonEncode({
              'model': model,
              'temperature': 0.2,
              'messages': [
                {'role': 'system', 'content': settings.systemPrompt},
                {'role': 'user', 'content': userPrompt},
              ],
            }),
          )
          .timeout(const Duration(seconds: 60));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('API lỗi ${response.statusCode}: ${response.body}');
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = body['choices'] as List<dynamic>? ?? [];
      if (choices.isEmpty) throw Exception('API không trả về choices.');
      return choices.first['message']?['content']?.toString().trim() ?? '';
    }
  }

  Future<String> _callGeminiMultimodal({
    required AppSettings settings,
    required String prompt,
    required String mimeType,
    required String base64Data,
  }) async {
    final model = settings.model.trim().isEmpty
        ? 'gemini-2.5-flash'
        : settings.model.trim();
    final url = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${settings.apiKey.trim()}',
    );
    final response = await http
        .post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'systemInstruction': {
              'parts': [
                {'text': settings.systemPrompt}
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
          }),
        )
        .timeout(const Duration(seconds: 90));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Gemini Multimodal lỗi ${response.statusCode}: ${response.body}');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = body['candidates'] as List<dynamic>? ?? [];
    if (candidates.isEmpty) throw Exception('Gemini không trả về kết quả.');
    final parts =
        (candidates.first['content']?['parts'] as List<dynamic>?) ?? [];
    return parts.map((p) => p['text']?.toString() ?? '').join('\n').trim();
  }

  Future<String> _callOpenAiVision({
    required AppSettings settings,
    required String prompt,
    required String mimeType,
    required String base64Data,
  }) async {
    final baseUrl = settings.provider == AiProvider.openai
        ? 'https://api.openai.com/v1'
        : settings.customBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final model =
        settings.model.trim().isEmpty ? 'gpt-4o-mini' : settings.model.trim();
    final url = Uri.parse('$baseUrl/chat/completions');
    final response = await http
        .post(
          url,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${settings.apiKey.trim()}',
          },
          body: jsonEncode({
            'model': model,
            'temperature': 0.2,
            'messages': [
              {'role': 'system', 'content': settings.systemPrompt},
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
      throw Exception('OpenAI Vision lỗi ${response.statusCode}: ${response.body}');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final choices = body['choices'] as List<dynamic>? ?? [];
    if (choices.isEmpty) throw Exception('API không trả về choices.');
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
    return {'summary': raw, 'tasks': []};
  }
}
