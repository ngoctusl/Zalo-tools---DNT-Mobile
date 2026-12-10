import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/app_settings.dart';
import '../models/file_analysis.dart';
import '../models/monitored_target.dart';
import '../models/work_task.dart';
import '../models/zalo_message.dart';
import '../services/ai_service.dart';
import '../services/file_parser_service.dart';
import '../services/storage_service.dart';
import '../services/zalo_js_bridge.dart';

class AppController extends ChangeNotifier {
  final StorageService _storage = StorageService();
  final AiService _ai = AiService();

  AppSettings settings = const AppSettings();
  List<MonitoredTarget> targets = [];
  List<ZaloMessage> messages = [];
  List<WorkTask> tasks = [];
  List<FileAnalysis> fileAnalyses = [];
  String dailySummary = '';

  bool isInitialized = false;
  bool isAnalyzing = false;
  String activeChatTitle = '';
  String statusLog = 'Sẵn sàng kết nối Zalo Web.';
  int currentTabIndex = 0;

  WebViewController? _webController;
  Timer? _scanTimer;
  final Set<String> _processedMessageIds = {};
  final Set<String> _processedFileKeys = {};

  Future<void> init() async {
    settings = await _storage.loadSettings();
    targets = await _storage.loadTargets();
    messages = await _storage.loadMessages();
    tasks = await _storage.loadTasks();
    fileAnalyses = await _storage.loadFileAnalyses();
    dailySummary = await _storage.loadDailySummary();

    for (final m in messages) {
      _processedMessageIds.add('${m.targetName}::${m.id}');
    }
    for (final f in fileAnalyses) {
      _processedFileKeys.add('${f.sourceTarget}::${f.fileName}');
    }

    isInitialized = true;
    _restartTimer();
    notifyListeners();
  }

  void setTabIndex(int index) {
    currentTabIndex = index;
    notifyListeners();
  }

  void attachWebView(WebViewController controller) {
    _webController = controller;
  }

  void _restartTimer() {
    _scanTimer?.cancel();
    if (!settings.autoScanEnabled) return;
    final secs = settings.scanIntervalSeconds.clamp(5, 300);
    _scanTimer = Timer.periodic(Duration(seconds: secs), (_) {
      triggerScanNow(silent: true);
    });
  }

  Future<void> triggerScanNow({bool silent = false}) async {
    final wc = _webController;
    if (wc == null) return;
    if (!silent) {
      statusLog = 'Đang quét hội thoại và tin nhắn Zalo Web...';
      notifyListeners();
    }
    try {
      await wc.runJavaScript(ZaloJsBridge.initScript);
      await wc.runJavaScript('window.__zaloWatchScanConversations();');
      await wc.runJavaScript('window.__zaloWatchScanActiveChat();');
    } catch (e) {
      if (!silent) {
        statusLog = 'Lỗi quét Zalo Web: $e';
        notifyListeners();
      }
    }
  }

  Future<void> openTargetInWebView(String targetName) async {
    final wc = _webController;
    if (wc == null) return;
    await wc.runJavaScript(ZaloJsBridge.buildOpenConversationCall(targetName));
    currentTabIndex = 0;
    statusLog = 'Đã chuyển tới hội thoại "$targetName"';
    notifyListeners();
  }

  Future<void> handleJsMessage(String rawJson) async {
    try {
      final data = jsonDecode(rawJson) as Map<String, dynamic>;
      final type = data['type'] as String? ?? '';

      if (type == 'conversations') {
        _mergeDetectedConversations(data['items'] as List<dynamic>? ?? []);
      } else if (type == 'active_chat') {
        final targetName = (data['targetName'] as String? ?? '').trim();
        final rawMsgs = data['messages'] as List<dynamic>? ?? [];
        await _processActiveChat(targetName, rawMsgs);
      } else if (type == 'file_data') {
        await _processCapturedFile(data);
      } else if (type == 'reply_sent') {
        statusLog = 'Đã tự động trả lời: "${data['text']}"';
        notifyListeners();
      } else if (type == 'error') {
        statusLog = 'JS Bridge: ${data['message']}';
        notifyListeners();
      }
    } catch (e) {
      statusLog = 'Lỗi xử lý dữ liệu Zalo: $e';
      notifyListeners();
    }
  }

  void _mergeDetectedConversations(List<dynamic> items) {
    var changed = false;
    final map = {for (final t in targets) t.name.toLowerCase(): t};

    for (final raw in items) {
      if (raw is! Map<String, dynamic>) continue;
      final name = (raw['name'] as String? ?? '').trim();
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      final preview = raw['lastMessagePreview'] as String? ?? '';
      final unread = (raw['unreadCount'] as num?)?.toInt() ?? 0;
      final isGroup = raw['isGroup'] as bool? ?? true;

      if (map.containsKey(key)) {
        final existing = map[key]!;
        if (existing.lastMessagePreview != preview ||
            existing.unreadCount != unread) {
          map[key] = existing.copyWith(
            lastMessagePreview: preview,
            unreadCount: unread,
          );
          changed = true;
        }
      } else {
        map[key] = MonitoredTarget(
          id: raw['id'] as String? ?? name,
          name: name,
          isGroup: isGroup,
          lastMessagePreview: preview,
          unreadCount: unread,
        );
        changed = true;
      }
    }

    if (changed) {
      targets = map.values.toList()
        ..sort((a, b) {
          if (a.isMonitored != b.isMonitored) {
            return a.isMonitored ? -1 : 1;
          }
          return b.unreadCount.compareTo(a.unreadCount);
        });
      _storage.saveTargets(targets);
      notifyListeners();
    }
  }

  Future<void> _processActiveChat(
      String targetName, List<dynamic> rawMsgs) async {
    activeChatTitle = targetName;
    if (targetName.isEmpty) {
      notifyListeners();
      return;
    }

    final targetIndex = targets.indexWhere(
      (t) => t.name.toLowerCase() == targetName.toLowerCase(),
    );
    if (targetIndex == -1 || !targets[targetIndex].isMonitored) {
      notifyListeners();
      return;
    }

    final target = targets[targetIndex];
    final newMessages = <ZaloMessage>[];

    for (final raw in rawMsgs) {
      if (raw is! Map<String, dynamic>) continue;
      final id = (raw['id'] as String? ?? '').trim();
      if (id.isEmpty) continue;
      final uniqueKey = '$targetName::$id';
      if (_processedMessageIds.contains(uniqueKey)) continue;

      _processedMessageIds.add(uniqueKey);
      final msg = ZaloMessage.fromJson({
        ...raw,
        'targetName': targetName,
        'capturedAt': DateTime.now().toIso8601String(),
      });
      newMessages.add(msg);

      // Tự động tải file đính kèm trong tin nhắn mới
      for (final att in msg.attachments) {
        final fileKey = '$targetName::${att.name}';
        if (att.url.isNotEmpty && !_processedFileKeys.contains(fileKey)) {
          _processedFileKeys.add(fileKey);
          _webController?.runJavaScript(
            ZaloJsBridge.buildFetchFileCall(
              url: att.url,
              fileName: att.name,
              targetName: targetName,
              sender: msg.sender,
            ),
          );
        }
      }
    }

    if (newMessages.isEmpty) {
      notifyListeners();
      return;
    }

    messages = [...messages, ...newMessages];
    await _storage.saveMessages(messages);

    targets[targetIndex] = target.copyWith(lastScannedAt: DateTime.now());
    await _storage.saveTargets(targets);

    if (settings.apiKey.trim().isEmpty) {
      statusLog =
          'Đã thu thập ${newMessages.length} tin mới từ "$targetName" (chưa có API Key để phân tích).';
      notifyListeners();
      return;
    }

    final hasIncomingFromOthers = newMessages.any((m) => !m.isSelf);
    final canAutoReply = target.autoReplyEnabled &&
        hasIncomingFromOthers &&
        (target.lastAutoReplyAt == null ||
            DateTime.now().difference(target.lastAutoReplyAt!).inSeconds >=
                settings.autoReplyCooldownSeconds);

    isAnalyzing = true;
    statusLog = 'AI đang phân tích ${newMessages.length} tin nhắn từ "$targetName"...';
    notifyListeners();

    try {
      final result = await _ai.analyzeMessages(
        settings: settings,
        targetName: targetName,
        messages: newMessages,
        generateAutoReply: canAutoReply,
        autoReplyInstruction: target.autoReplyPrompt,
      );

      if (result.tasks.isNotEmpty) {
        tasks = [...result.tasks, ...tasks];
        await _storage.saveTasks(tasks);
      }

      if (canAutoReply &&
          result.suggestedReply != null &&
          result.suggestedReply!.isNotEmpty) {
        await _webController?.runJavaScript(
          ZaloJsBridge.buildSendReplyCall(result.suggestedReply!),
        );
        targets[targetIndex] = targets[targetIndex].copyWith(
          lastAutoReplyAt: DateTime.now(),
        );
        await _storage.saveTargets(targets);
      }

      statusLog = 'Đã phân tích "$targetName": +${result.tasks.length} đầu việc.';
    } catch (e) {
      statusLog = 'Lỗi phân tích AI: $e';
    } finally {
      isAnalyzing = false;
      notifyListeners();
    }
  }

  Future<void> _processCapturedFile(Map<String, dynamic> data) async {
    final fileName = (data['fileName'] as String? ?? 'file').trim();
    final mimeHint = data['mimeType'] as String? ?? '';
    final targetName = data['targetName'] as String? ?? 'Zalo';
    final sender = data['sender'] as String? ?? '';
    final b64 = data['base64'] as String? ?? '';
    if (b64.isEmpty) return;

    try {
      final bytes = base64Decode(b64);
      await analyzeFileBytes(
        fileName: fileName,
        bytes: bytes,
        targetName: targetName,
        sender: sender,
        mimeHint: mimeHint,
      );
    } catch (e) {
      statusLog = 'Lỗi giải mã file "$fileName": $e';
      notifyListeners();
    }
  }

  Future<void> analyzeFileBytes({
    required String fileName,
    required Uint8List bytes,
    required String targetName,
    String sender = '',
    String? mimeHint,
  }) async {
    if (settings.apiKey.trim().isEmpty) {
      statusLog = 'Cần nhập API Key ở tab Cài đặt để phân tích file "$fileName".';
      notifyListeners();
      return;
    }

    isAnalyzing = true;
    statusLog = 'AI đang đọc & phân tích file "$fileName"...';
    notifyListeners();

    try {
      final payload =
          FileParserService.parseBytes(fileName, bytes, mimeHint: mimeHint);
      final res = await _ai.analyzeFile(
        settings: settings,
        payload: payload,
        targetName: targetName,
      );

      final analysis = FileAnalysis(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        fileName: fileName,
        mimeType: payload.mimeType,
        sourceTarget: targetName,
        sender: sender,
        summary: res.summary,
        keyPoints: res.keyPoints,
        extractedTasks: res.extractedTasks,
        analyzedAt: DateTime.now(),
      );

      fileAnalyses = [analysis, ...fileAnalyses];
      await _storage.saveFileAnalyses(fileAnalyses);

      if (res.extractedTasks.isNotEmpty) {
        final newTasks = res.extractedTasks.map((t) {
          return WorkTask(
            id: '${DateTime.now().microsecondsSinceEpoch}_${t.hashCode}',
            title: t,
            description: 'Trích xuất từ file: $fileName',
            sourceTarget: targetName,
            assignee: sender,
            priority: TaskPriority.medium,
            createdAt: DateTime.now(),
          );
        }).toList();
        tasks = [...newTasks, ...tasks];
        await _storage.saveTasks(tasks);
      }

      statusLog = 'Đã phân tích xong file "$fileName".';
    } catch (e) {
      statusLog = 'Lỗi phân tích file "$fileName": $e';
    } finally {
      isAnalyzing = false;
      notifyListeners();
    }
  }

  Future<void> refreshDailySummary() async {
    if (settings.apiKey.trim().isEmpty) {
      statusLog = 'Vui lòng nhập API Key để tóm tắt công việc.';
      notifyListeners();
      return;
    }
    isAnalyzing = true;
    statusLog = 'AI đang tổng hợp toàn bộ công việc...';
    notifyListeners();
    try {
      dailySummary =
          await _ai.summarizeAllTasks(settings: settings, tasks: tasks);
      await _storage.saveDailySummary(dailySummary);
      statusLog = 'Đã cập nhật bản tóm tắt công việc.';
    } catch (e) {
      statusLog = 'Lỗi tóm tắt công việc: $e';
    } finally {
      isAnalyzing = false;
      notifyListeners();
    }
  }

  Future<void> addManualTarget(String name, {bool isGroup = true}) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final exists =
        targets.any((t) => t.name.toLowerCase() == clean.toLowerCase());
    if (exists) return;
    targets = [
      MonitoredTarget(
        id: clean,
        name: clean,
        isGroup: isGroup,
        isMonitored: true,
      ),
      ...targets,
    ];
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> toggleMonitor(String targetId, bool value) async {
    targets = targets
        .map((t) => t.id == targetId ? t.copyWith(isMonitored: value) : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> toggleAutoReply(String targetId, bool value) async {
    targets = targets
        .map((t) => t.id == targetId ? t.copyWith(autoReplyEnabled: value) : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> updateTargetPrompt(String targetId, String prompt) async {
    targets = targets
        .map((t) => t.id == targetId ? t.copyWith(autoReplyPrompt: prompt) : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> toggleTaskCompleted(String taskId) async {
    tasks = tasks
        .map((t) =>
            t.id == taskId ? t.copyWith(isCompleted: !t.isCompleted) : t)
        .toList();
    await _storage.saveTasks(tasks);
    notifyListeners();
  }

  Future<void> deleteTask(String taskId) async {
    tasks = tasks.where((t) => t.id != taskId).toList();
    await _storage.saveTasks(tasks);
    notifyListeners();
  }

  Future<void> updateSettings(AppSettings newSettings) async {
    settings = newSettings;
    await _storage.saveSettings(newSettings);
    _restartTimer();
    notifyListeners();
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    super.dispose();
  }
}
