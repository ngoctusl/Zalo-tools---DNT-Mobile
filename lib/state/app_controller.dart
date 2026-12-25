import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import '../app_version.dart';
import '../models/ai_chat_message.dart';
import '../models/app_notification_log.dart';
import '../models/app_settings.dart';
import '../models/file_analysis.dart';
import '../models/knowledge_file.dart';
import '../models/monitored_target.dart';
import '../models/reminder_item.dart';
import '../models/work_task.dart';
import '../models/zalo_message.dart';
import '../services/ai_service.dart';
import '../services/file_parser_service.dart';
import '../services/local_search_service.dart';
import '../services/local_quick_reply_service.dart';
import '../services/followup_loop_service.dart';
import '../services/message_filter_service.dart';
import '../services/permission_service.dart';
import '../services/phone_zalo_listener_service.dart';
import '../services/reminder_service.dart';
import '../services/storage_service.dart';
import '../services/offline_stt_service.dart';
import '../services/web_link_inspector_service.dart';
import '../services/vault_service.dart';
import '../services/zalo_js_bridge.dart';

class _ShareableDoc {
  final String docId;
  final String fileName;
  final String mimeType;
  final String localPath;
  final String sourceTarget;
  final bool isOfficialDocument;
  final String summary;
  final String extractedText;

  const _ShareableDoc({
    required this.docId,
    required this.fileName,
    required this.mimeType,
    required this.localPath,
    required this.sourceTarget,
    this.isOfficialDocument = false,
    this.summary = '',
    this.extractedText = '',
  });
}

class _SharedSourceBundle {
  final String contextText;
  final Map<String, _ShareableDoc> shareableFiles;

  const _SharedSourceBundle({
    this.contextText = '',
    this.shareableFiles = const {},
  });
}

class _PendingWakeFileJob {
  final MonitoredTarget target;
  final List<_ShareableDoc> docs;

  const _PendingWakeFileJob({
    required this.target,
    required this.docs,
  });
}

class AppController extends ChangeNotifier {
  final StorageService _storage = StorageService();
  final VaultService _vault = VaultService();
  final LocalSearchService _localSearch = LocalSearchService();
  final AiService _ai = AiService();
  final ReminderService _reminderService = ReminderService.instance;
  final PermissionService _permissionService = PermissionService.instance;
  static const _fileChannel = MethodChannel('zalo_tools_dnt/file_picker');
  String _pendingOpenFileName = '';

  AppSettings settings = const AppSettings();
  List<MonitoredTarget> targets = [];
  List<ZaloMessage> messages = [];
  List<WorkTask> tasks = [];
  final Set<String> _dismissedSignatures = <String>{};
  List<ReminderItem> reminders = [];
  List<FileAnalysis> fileAnalyses = [];
  List<AppNotificationLog> notificationLogs = [];
  List<AiChatMessage> aiChatMessages = [];
  bool isAskingAi = false;

  int get unreadNotificationCount =>
      notificationLogs.where((n) => !n.isRead).length;
  String dailySummary = '';
  String lastSmartVoiceSummary = '';
  PermissionStatusSnapshot permissions = const PermissionStatusSnapshot();
  VaultStats vaultStats = const VaultStats();

  bool isInitialized = false;
  bool isAppInBackground = false;
  bool _isHeadlessFileSending = false;
  final Map<String, DateTime> _recentSentFilesByKey = {};
  final List<_PendingWakeFileJob> _headlessFileQueue = [];
  bool isAnalyzing = false;
  bool isSyncingTargets = false;
  bool isDownloadingFile = false;
  bool isBackfillingHistory = false;
  bool isVerifyingFileLocations = false;
  Completer<Map<String, List<Map<String, dynamic>>>>? _verifyFileLocCompleter;
  bool _cancelBackfillRequested = false;
  String backfillStatusText = '';
  int backfillFilesDone = 0;
  int backfillFilesTotal = 0;
  Completer<void>? _backfillJsCompleter;
  final List<ZaloMessage> _freshBackfillMessages = [];
  String loadingMessage = '';

  bool get isBusyLoading =>
      isSyncingTargets ||
      isDownloadingFile ||
      isAnalyzing ||
      isImportingKnowledge ||
      isAskingAi ||
      learningPersonaTargetIds.isNotEmpty;

  String get activeLoadingLabel {
    if (loadingMessage.trim().isNotEmpty) return loadingMessage.trim();
    if (isDownloadingFile) return 'Đang tải tệp đính kèm...';
    if (isImportingKnowledge) return 'Đang nạp tài liệu vào Bộ não AI...';
    if (isSyncingTargets) return 'Đang tải danh sách hội thoại & ảnh đại diện...';
    if (isAskingAi) return 'AI đang trả lời câu hỏi...';
    if (learningPersonaTargetIds.isNotEmpty) {
      return 'AI đang học phong cách giao tiếp...';
    }
    if (isAnalyzing) {
      return statusLog.trim().isNotEmpty
          ? statusLog.trim()
          : 'AI đang phân tích dữ liệu...';
    }
    return '';
  }
  String activeChatTitle = '';
  String statusLog = 'Sẵn sàng kết nối Zalo Web.';
  int currentTabIndex = 0;
  int filesSubTabIndex = 0;

  void setFilesSubTabIndex(int index) {
    final safe = index.clamp(0, 2);
    if (filesSubTabIndex != safe) {
      filesSubTabIndex = safe;
      notifyListeners();
    }
  }

  bool isAccessibilityEnabled = false;
  bool isAccessibilityRunning = false;
  bool accessibilityCaptureEnabled = true;
  String accessibilityLastConversation = '';
  int accessibilityCapturedCount = 0;
  String accessibilityDebugInfo = '';
  List<Map<String, dynamic>> localZaloFiles = [];
  bool isScanningLocalZaloFiles = false;

  void openAiChatTab() {
    currentTabIndex = 4;
    filesSubTabIndex = 2;
    notifyListeners();
  }

  void _handleOpenQuickTarget(String target) {
    if (target == 'ai_chat') {
      openAiChatTab();
    } else if (target == 'tasks') {
      setTabIndex(3);
    }
  }

  Future<void> refreshAccessibilityStatus() async {
    final st = await PhoneZaloListenerService.instance.getAccessibilityStatus();
    if (st.isNotEmpty) {
      isAccessibilityEnabled = st['enabled'] == true;
      isAccessibilityRunning = st['running'] == true;
      accessibilityCaptureEnabled = st['captureEnabled'] != false;
      accessibilityLastConversation = (st['lastConversation'] ?? '').toString();
      accessibilityCapturedCount = (st['totalCaptured'] as int?) ?? 0;
      accessibilityDebugInfo = (st['debugInfo'] ?? '').toString();
    }
    final pending =
        await PhoneZaloListenerService.instance.drainAccessibilityMessages();
    if (pending.isNotEmpty) {
      await _handleAccessibilityMessages(pending);
    } else {
      notifyListeners();
    }
  }

  Future<void> openAccessibilitySettings() async {
    await PhoneZaloListenerService.instance.openAccessibilitySettings();
  }

  Future<bool> openZaloAppNative() async {
    return PhoneZaloListenerService.instance.openZaloApp();
  }

  Future<void> setAccessibilityCaptureEnabled(bool enabled) async {
    accessibilityCaptureEnabled = enabled;
    await PhoneZaloListenerService.instance
        .setAccessibilityCaptureEnabled(enabled);
    notifyListeners();
  }

  Future<void> scanLocalZaloFiles() async {
    if (isScanningLocalZaloFiles) return;
    isScanningLocalZaloFiles = true;
    notifyListeners();
    try {
      localZaloFiles = await PhoneZaloListenerService.instance
          .scanLocalZaloFiles(maxFiles: 150);
    } finally {
      isScanningLocalZaloFiles = false;
      notifyListeners();
    }
  }

  Future<void> _handleAccessibilityMessages(
      List<Map<String, dynamic>> items) async {
    if (items.isEmpty) return;
    final added = <ZaloMessage>[];
    for (final raw in items) {
      final targetName = (raw['targetName'] ?? '').toString().trim();
      final text = (raw['text'] ?? '').toString().trim();
      if (targetName.isEmpty || text.isEmpty) continue;
      final sender = (raw['sender'] ?? targetName).toString().trim();
      final timeLabel = (raw['timeLabel'] ?? '').toString().trim();
      final isSelf = raw['isSelf'] == true;
      final tsMs = (raw['capturedAtMs'] as int?) ??
          DateTime.now().millisecondsSinceEpoch;
      final attName = (raw['attachmentName'] ?? '').toString().trim();
      final attPath = (raw['attachmentPath'] ?? '').toString().trim();

      final atts = <ZaloAttachment>[];
      if (attName.isNotEmpty) {
        atts.add(ZaloAttachment(
          name: attName,
          url: '',
          localPath: attPath,
        ));
      }

      final msg = ZaloMessage(
        id: 'a11y_${tsMs}_${text.hashCode.abs()}',
        targetName: targetName,
        sender: sender.isNotEmpty ? sender : targetName,
        text: text,
        timeLabel: timeLabel,
        isSelf: isSelf,
        attachments: atts,
        capturedAt: DateTime.fromMillisecondsSinceEpoch(tsMs),
      );
      final sig = MessageFilterService.contentSignature(msg);
      if (_messageSignatures.contains(sig)) continue;
      // Cross-source dedup: avoid duplicating a message already captured by Zalo Web / Notification
      final normTarget = targetName.toLowerCase();
      final normText = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
      final alreadyExists = messages.any((existing) {
        if (existing.targetName.trim().toLowerCase() != normTarget) return false;
        final exText = existing.text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
        return exText == normText;
      });
      if (alreadyExists) {
        _messageSignatures.add(sig);
        continue;
      }
      _messageSignatures.add(sig);
      _processedMessageIds.add('${msg.targetName}::${msg.id}');
      added.add(msg);
      accessibilityLastConversation = targetName;
    }

    if (added.isNotEmpty) {
      accessibilityCapturedCount += added.length;
      messages.addAll(added);
      messages.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
      _trimMessagesBalanced();
      await _vault.appendMessages(added);
      await _storage.saveMessages(messages);
      notifyListeners();
    }
  }

  Future<bool> sendNativeQuickReply(String targetName, String text) async {
    final cleanTarget = targetName.trim();
    final cleanText = text.trim();
    if (cleanTarget.isEmpty || cleanText.isEmpty) return false;
    final sent = await PhoneZaloListenerService.instance.sendQuickReply(
      key: '',
      title: cleanTarget,
      text: cleanText,
    );
    if (sent) {
      final now = DateTime.now();
      final msg = ZaloMessage(
        id: 'native_out_${now.millisecondsSinceEpoch}',
        targetName: cleanTarget,
        sender: 'Tôi',
        text: cleanText,
        timeLabel:
            '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
        isSelf: true,
        capturedAt: now,
      );
      messages.add(msg);
      _trimMessagesBalanced();
      await _vault.appendMessages([msg]);
      await _storage.saveMessages(messages);
      notifyListeners();
    }
    return sent;
  }

  /// Xóa sạch tin nhắn cục bộ + Vault + chữ ký chống trùng của 1 cuộc trò chuyện để gom lại sạch từ đầu
  Future<void> clearLocalThreadMessages(String targetName) async {
    final clean = targetName.trim();
    final norm = clean.toLowerCase();
    if (norm.isEmpty) return;
    final toRemove = messages
        .where((m) => m.targetName.trim().toLowerCase() == norm)
        .toList();
    for (final m in toRemove) {
      _messageSignatures.remove(MessageFilterService.contentSignature(m));
      _processedMessageIds.remove('${m.targetName}::${m.id}');
    }
    messages.removeWhere((m) => m.targetName.trim().toLowerCase() == norm);
    await _vault.deleteTargetVault(clean);
    await _storage.saveMessages(messages);
    notifyListeners();
  }

  /// Quét, làm sạch dữ liệu rác cũ (nút Lưu My Documents/Lưu file, ký tự [i]/[s]/GỌI LẠI),
  /// bóc tách ngày giờ thực còn dính trong nội dung tin, sửa mình/đối phương cho cuộc gọi đi/đến,
  /// gộp trùng chéo nguồn và sắp xếp lại toàn bộ lịch sử tin nhắn theo đúng thứ tự thời gian.
  Future<({int removed, int fixed})> sanitizeAndResortSavedMessages({
    bool saveImmediately = true,
  }) async {
    if (messages.isEmpty) return (removed: 0, fixed: 0);

    const junkTexts = <String>{
      'lưu my documents',
      'lưu vào my documents',
      'lưu file',
      'lưu về máy',
      'lưu vào cloud',
      'lưu vào cloud của tôi',
      'tải xuống',
      'chia sẻ',
      'chuyển tiếp',
      'xem trước',
      'mở bằng',
      'xem ảnh',
      'lưu ảnh',
      'đã lưu',
      'gọi lại',
      'đã có trên máy',
      'đã gửi',
      'đã nhận',
      'đã xem',
      'nhập tin nhắn',
      'lưu vào bộ sưu tập',
      'chuyển đến',
    };

    final fullDtRe = RegExp(r'(\d{1,2}):(\d{2})\s+(\d{1,2})/(\d{1,2})/(\d{4})');
    final trailHmRe = RegExp(r'[\s\u00A0]+(\d{1,2}):(\d{2})\s*$');
    final leadHmRe = RegExp(r'^(\d{1,2}):(\d{2})[\s\u00A0]+');
    final noiseRe = RegExp(
      r'\[(i|s)\]|Đã có trên máy|GỌI LẠI',
      caseSensitive: false,
    );
    final filePrefixRe = RegExp(r'^(?:\d{4}\s+)?\[File\]\s*', caseSensitive: false);

    int removedCount = 0;
    int fixedCount = 0;
    final cleaned = <ZaloMessage>[];

    for (final m in messages) {
      var working = m.text.replaceAll('\u00A0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      final lowOrig = working.toLowerCase();
      if (junkTexts.contains(lowOrig)) {
        removedCount++;
        continue;
      }

      var newCapturedAt = m.capturedAt;
      var newTimeLabel = m.timeLabel.trim();
      var newIsSelf = m.isSelf;
      var newSender = m.sender;
      var changed = false;

      // 1. Extract embedded full HH:mm dd/MM/yyyy from text
      final fdt = fullDtRe.firstMatch(working);
      if (fdt != null) {
        final hh = int.tryParse(fdt.group(1)!) ?? 0;
        final mm = int.tryParse(fdt.group(2)!) ?? 0;
        final dd = int.tryParse(fdt.group(3)!) ?? 1;
        final mo = int.tryParse(fdt.group(4)!) ?? 1;
        final yy = int.tryParse(fdt.group(5)!) ?? m.capturedAt.year;
        newCapturedAt = DateTime(yy, mo.clamp(1, 12), dd.clamp(1, 31), hh.clamp(0, 23), mm.clamp(0, 59));
        newTimeLabel =
            '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')} ${dd.toString().padLeft(2, '0')}/${mo.toString().padLeft(2, '0')}/$yy';
        working = working.replaceFirst(fdt.group(0)!, ' ').trim();
        changed = true;
      } else {
        final tm = trailHmRe.firstMatch(working) ?? leadHmRe.firstMatch(working);
        if (tm != null) {
          final hh = int.tryParse(tm.group(1)!) ?? m.capturedAt.hour;
          final mm = int.tryParse(tm.group(2)!) ?? m.capturedAt.minute;
          newCapturedAt = DateTime(
            m.capturedAt.year,
            m.capturedAt.month,
            m.capturedAt.day,
            hh.clamp(0, 23),
            mm.clamp(0, 59),
          );
          newTimeLabel =
              '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
          working = working.replaceFirst(tm.group(0)!, ' ').trim();
          changed = true;
        }
      }

      // Strip trailing duplicate HH:mm left after full date-time extraction
      final dupTrail = trailHmRe.firstMatch(working);
      if (dupTrail != null) {
        working = working.replaceFirst(dupTrail.group(0)!, '').trim();
        changed = true;
      }

      // 2. Strip Zalo accessibility noise ([i], [s], Đã có trên máy, GỌI LẠI)
      final noNoise = working.replaceAll(noiseRe, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (noNoise != working) {
        working = noNoise;
        changed = true;
      }

      if (junkTexts.contains(working.toLowerCase()) && m.attachments.isEmpty) {
        removedCount++;
        continue;
      }

      // 3. Fix outgoing/incoming call direction
      final lowW = working.toLowerCase();
      if (lowW.contains('cuộc gọi thoại đi') || lowW.contains('cuộc gọi video đi')) {
        if (!newIsSelf) {
          newIsSelf = true;
          newSender = 'Tôi';
          changed = true;
        }
      } else if (lowW.contains('cuộc gọi thoại đến') || lowW.contains('cuộc gọi video đến')) {
        if (newIsSelf) {
          newIsSelf = false;
          if (newSender == 'Tôi') newSender = m.targetName;
          changed = true;
        }
      }

      // 4. Clean attachment filenames & match local files
      final newAtts = <ZaloAttachment>[];
      for (final att in m.attachments) {
        final cleanAttName = att.name.replaceFirst(filePrefixRe, '').trim();
        var lp = att.localPath;
        if (lp.isEmpty && cleanAttName.isNotEmpty) {
          lp = findLocalZaloFilePath(cleanAttName);
        }
        if (cleanAttName != att.name || lp != att.localPath) {
          changed = true;
        }
        newAtts.add(ZaloAttachment(
          name: cleanAttName.isNotEmpty ? cleanAttName : att.name,
          url: att.url,
          mimeType: att.mimeType,
          sizeLabel: att.sizeLabel,
          localPath: lp,
        ));
      }

      if (working.isEmpty && newAtts.isEmpty) {
        removedCount++;
        continue;
      }

      if (changed) fixedCount++;
      cleaned.add(ZaloMessage(
        id: m.id,
        targetName: m.targetName,
        sender: newSender,
        text: working,
        timeLabel: newTimeLabel,
        isSelf: newIsSelf,
        isGroupAdmin: m.isGroupAdmin,
        senderRole: m.senderRole,
        replyToSender: m.replyToSender,
        attachments: newAtts,
        capturedAt: newCapturedAt,
        analyzed: m.analyzed,
      ));
    }

    // 5. Sort chronologically & deduplicate per conversation
    cleaned.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    final deduped = <ZaloMessage>[];
    final seenIndexByKey = <String, int>{};

    for (final m in cleaned) {
      final key =
          '${m.targetName.trim().toLowerCase()}|${m.isSelf ? "1" : "0"}|${m.text.trim().toLowerCase()}';
      final existingIdx = seenIndexByKey[key];
      if (existingIdx == null) {
        seenIndexByKey[key] = deduped.length;
        deduped.add(m);
      } else {
        removedCount++;
        final prev = deduped[existingIdx];
        final prevHasFullDate = prev.timeLabel.contains('/');
        final currHasFullDate = m.timeLabel.contains('/');
        final currHasLocal = m.attachments.any((a) => a.localPath.isNotEmpty);
        final prevHasLocal = prev.attachments.any((a) => a.localPath.isNotEmpty);
        if ((currHasFullDate && !prevHasFullDate) ||
            (currHasLocal && !prevHasLocal)) {
          deduped[existingIdx] = m;
        }
      }
    }

    deduped.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));

    if (removedCount > 0 || fixedCount > 0 || deduped.length != messages.length) {
      messages = deduped;
      _trimMessagesBalanced();
      _messageSignatures.clear();
      _processedMessageIds.clear();
      for (final m in messages) {
        _processedMessageIds.add('${m.targetName}::${m.id}');
        _messageSignatures.add(MessageFilterService.contentSignature(m));
      }
      if (saveImmediately) {
        await _storage.saveMessages(messages);
      }
      notifyListeners();
    }
    return (removed: removedCount, fixed: fixedCount);
  }

  /// Tìm đường dẫn tệp gốc trên máy từ tên tệp (tự làm sạch tiền tố [File])
  String findLocalZaloFilePath(String rawFileName) {
    final clean = rawFileName
        .replaceAll(RegExp(r'^\[File\]\s*', caseSensitive: false), '')
        .trim()
        .toLowerCase();
    if (clean.isEmpty) return '';
    for (final f in localZaloFiles) {
      final name = (f['name'] ?? '').toString().trim().toLowerCase();
      final path = (f['path'] ?? '').toString().trim();
      if (path.isEmpty) continue;
      if (name == clean || name.endsWith(clean) || clean.endsWith(name)) {
        if (File(path).existsSync()) return path;
      }
    }
    return '';
  }

  Future<void> analyzeLocalZaloFile(
    Map<String, dynamic> fileInfo, {
    String targetName = 'Tệp Zalo máy',
  }) async {
    final path = (fileInfo['path'] ?? '').toString().trim();
    final name = (fileInfo['name'] ?? '').toString().trim();
    if (path.isEmpty || name.isEmpty) return;
    try {
      final f = File(path);
      if (!await f.exists()) return;
      final size = await f.length();
      if (size <= 0 || size > 25 * 1024 * 1024) {
        statusLog = 'Tệp "$name" vượt giới hạn 25MB hoặc rỗng.';
        notifyListeners();
        return;
      }
      final bytes = await f.readAsBytes();
      await analyzeFileBytes(
        fileName: name,
        bytes: bytes,
        targetName: targetName,
        sender: 'Tệp trên máy',
        allowAutoReply: false,
      );
    } catch (e) {
      statusLog = 'Không thể đọc tệp "$name": $e';
      notifyListeners();
    }
  }

  Future<void> _applyQuickControlsFromNative(Map<String, bool> state) async {
    if (state['notifMuted'] == true) {
      unawaited(_reminderService.cancelAllUrgentChains());
    }
    final paused = state['autoReplyPaused'] == true;
    if (settings.globalAutoReplyPaused != paused) {
      settings = settings.copyWith(globalAutoReplyPaused: paused);
      await _storage.saveSettings(settings);
      notifyListeners();
    }
  }

  Future<void> syncQuickControlsFromNative() async {
    final state = await PhoneZaloListenerService.instance.getQuickControlsState();
    await _applyQuickControlsFromNative(state);
    final pendingTarget =
        await PhoneZaloListenerService.instance.consumePendingOpenTarget();
    if (pendingTarget != null) {
      _handleOpenQuickTarget(pendingTarget);
    }
    await syncBackgroundCompletedItems();
    await _drainPendingNativeAlertActions();
  }

  Future<void> _drainPendingNativeAlertActions() async {
    await _reminderService.syncMutedSigsFromStorage();
    final actions =
        await PhoneZaloListenerService.instance.consumePendingAlertActions();
    for (final act in actions) {
      await _handleNativeAlertAction(act);
    }
  }

  Future<void> _handleNativeAlertAction(Map<String, String> act) async {
    final type = (act['action'] ?? '').trim();
    final target = (act['target'] ?? '').trim();
    final title = (act['title'] ?? '').trim();
    final snippet = (act['snippet'] ?? '').trim();
    if (type == 'mute_item') {
      await _reminderService.setMessageMuted(
        targetName: target,
        title: title,
        snippet: snippet,
        muted: true,
      );
      await muteItemFromNotification(
        targetName: target,
        title: title,
        snippet: snippet,
      );
      notifyListeners();
    } else if (type == 'mark_done') {
      await _reminderService.setMessageMuted(
        targetName: target,
        title: title,
        snippet: snippet,
        muted: true,
      );
      await completeItemFromNotification(
        targetName: target,
        title: title,
      );
      notifyListeners();
    } else if (type == 'cancel_item') {
      await _reminderService.setMessageMuted(
        targetName: target,
        title: title,
        snippet: snippet,
        muted: true,
      );
      await cancelItemFromNotification(
        targetName: target,
        title: title,
      );
      notifyListeners();
    }
  }

  bool isTaskNotificationMuted(WorkTask task) {
    return _reminderService.isMessageMutedSync(
      task.sourceTarget,
      task.title,
      task.description,
    );
  }

  Future<bool> toggleTaskNotificationMuted(WorkTask task) async {
    final nextMuted = !isTaskNotificationMuted(task);
    await _reminderService.setMessageMuted(
      targetName: task.sourceTarget,
      title: task.title,
      snippet: task.description,
      muted: nextMuted,
    );
    final normTarget = task.sourceTarget.trim().toLowerCase();
    final normTitle = task.title.trim().toLowerCase();
    var remChanged = false;
    reminders = reminders.map((r) {
      final rt = r.title.trim().toLowerCase();
      final rs = r.sourceTarget.trim().toLowerCase();
      final match = normTitle.isNotEmpty &&
          (rt == normTitle || rt.contains(normTitle) || normTitle.contains(rt)) &&
          (normTarget.isEmpty || rs == normTarget);
      if (!match) return r;
      if (nextMuted && r.enabled) {
        remChanged = true;
        unawaited(_reminderService.cancelReminder(r.notificationId, sourceTarget: r.sourceTarget));
        return r.copyWith(enabled: false);
      } else if (!nextMuted && !r.enabled && !r.isClosed) {
        remChanged = true;
        return r.copyWith(enabled: true);
      }
      return r;
    }).toList();
    if (remChanged) {
      await _storage.saveReminders(reminders);
      if (!nextMuted) {
        await _reminderService.rescheduleAll(reminders, settings);
      }
    }
    if (nextMuted && task.sourceTarget.trim().isNotEmpty) {
      final convId = ReminderService.conversationNotificationId(task.sourceTarget);
      unawaited(_reminderService.cancelReminder(convId, sourceTarget: task.sourceTarget));
    }
    notifyListeners();
    return nextMuted;
  }

  Future<void> syncBackgroundCompletedItems() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dirty = prefs.getBool('zalo_ai_bg_action_dirty') ?? false;
      if (!dirty) return;
      await prefs.setBool('zalo_ai_bg_action_dirty', false);
      tasks = await _storage.loadTasks();
      reminders = await _storage.loadReminders();
      await _reminderService.rescheduleAll(reminders, settings);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> muteItemFromNotification({
    String? reminderId,
    String? targetName,
    String? title,
    String? snippet,
    int? notificationId,
  }) async {
    final normTarget = (targetName ?? '').trim().toLowerCase();
    final normTitle = (title ?? '').trim().toLowerCase();
    var remChanged = false;
    reminders = reminders.map((r) {
      final idMatch = reminderId != null && reminderId.isNotEmpty && r.id == reminderId;
      final notifMatch = notificationId != null && r.notificationId == notificationId;
      final rt = r.title.trim().toLowerCase();
      final rs = r.sourceTarget.trim().toLowerCase();
      final textMatch = normTitle.isNotEmpty &&
          (rt == normTitle || rt.contains(normTitle) || normTitle.contains(rt)) &&
          (normTarget.isEmpty || rs == normTarget);
      if (idMatch || notifMatch || textMatch) {
        remChanged = true;
        unawaited(_reminderService.cancelReminder(r.notificationId, sourceTarget: r.sourceTarget));
        return r.copyWith(enabled: false);
      }
      return r;
    }).toList();
    if (remChanged) {
      await _storage.saveReminders(reminders);
    }
    if (targetName != null && targetName.trim().isNotEmpty) {
      await markTargetNotificationsRead(targetName);
    }
    if (remChanged) {
      notifyListeners();
    }
  }

  Future<void> completeItemFromNotification({
    String? reminderId,
    String? taskId,
    String? targetName,
    String? title,
    int? notificationId,
  }) async {
    final normTarget = (targetName ?? '').trim().toLowerCase();
    final normTitle = (title ?? '').trim().toLowerCase();
    var remChanged = false;
    reminders = reminders.map((r) {
      final idMatch = reminderId != null && reminderId.isNotEmpty && r.id == reminderId;
      final notifMatch = notificationId != null && r.notificationId == notificationId;
      final rt = r.title.trim().toLowerCase();
      final rs = r.sourceTarget.trim().toLowerCase();
      final textMatch = normTitle.isNotEmpty &&
          (rt == normTitle || rt.contains(normTitle) || normTitle.contains(rt)) &&
          (normTarget.isEmpty || rs == normTarget);
      if (idMatch || notifMatch || textMatch) {
        remChanged = true;
        unawaited(_reminderService.cancelReminder(r.notificationId, sourceTarget: r.sourceTarget));
        return r.copyWith(status: ReminderStatus.completed, enabled: false);
      }
      return r;
    }).toList();
    if (remChanged) {
      await _storage.saveReminders(reminders);
    }

    var taskChanged = false;
    tasks = tasks.map((t) {
      final idMatch = taskId != null && taskId.isNotEmpty && t.id == taskId;
      final tt = t.title.trim().toLowerCase();
      final ts = t.sourceTarget.trim().toLowerCase();
      final textMatch = normTitle.isNotEmpty &&
          (tt == normTitle || tt.contains(normTitle) || normTitle.contains(tt)) &&
          (normTarget.isEmpty || ts == normTarget);
      if (idMatch || textMatch) {
        taskChanged = true;
        return t.copyWith(status: TaskStatus.done);
      }
      return t;
    }).toList();
    if (taskChanged) {
      await _storage.saveTasks(tasks);
    }
    if (targetName != null && targetName.trim().isNotEmpty) {
      await markTargetNotificationsRead(targetName);
    }
    if (remChanged || taskChanged) {
      notifyListeners();
    }
  }

  Future<void> cancelItemFromNotification({
    String? reminderId,
    String? taskId,
    String? targetName,
    String? title,
    int? notificationId,
  }) async {
    final normTarget = (targetName ?? '').trim().toLowerCase();
    final normTitle = (title ?? '').trim().toLowerCase();
    var remChanged = false;
    reminders = reminders.map((r) {
      final idMatch = reminderId != null && reminderId.isNotEmpty && r.id == reminderId;
      final notifMatch = notificationId != null && r.notificationId == notificationId;
      final rt = r.title.trim().toLowerCase();
      final rs = r.sourceTarget.trim().toLowerCase();
      final textMatch = normTitle.isNotEmpty &&
          (rt == normTitle || rt.contains(normTitle) || normTitle.contains(rt)) &&
          (normTarget.isEmpty || rs == normTarget);
      if (idMatch || notifMatch || textMatch) {
        remChanged = true;
        unawaited(_reminderService.cancelReminder(r.notificationId, sourceTarget: r.sourceTarget));
        return r.copyWith(status: ReminderStatus.cancelled, enabled: false);
      }
      return r;
    }).toList();
    if (remChanged) {
      await _storage.saveReminders(reminders);
    }

    var taskChanged = false;
    tasks = tasks.map((t) {
      final idMatch = taskId != null && taskId.isNotEmpty && t.id == taskId;
      final tt = t.title.trim().toLowerCase();
      final ts = t.sourceTarget.trim().toLowerCase();
      final textMatch = normTitle.isNotEmpty &&
          (tt == normTitle || tt.contains(normTitle) || normTitle.contains(tt)) &&
          (normTarget.isEmpty || ts == normTarget);
      if (idMatch || textMatch) {
        taskChanged = true;
        return t.copyWith(status: TaskStatus.cancelled);
      }
      return t;
    }).toList();
    if (taskChanged) {
      await _storage.saveTasks(tasks);
    }
    if (targetName != null && targetName.trim().isNotEmpty) {
      await markTargetNotificationsRead(targetName);
    }
    if (remChanged || taskChanged) {
      notifyListeners();
    }
  }

  InAppWebViewController? _webController;
  Timer? _scanTimer;
  Timer? _proactiveCheckInTimer;
  bool _runningProactiveCheckIns = false;
  final Set<String> _processedMessageIds = {};
  final Set<String> _processedFileKeys = {};
  final Set<String> _autoRepliedFileKeys = {};
  final Set<String> _messageSignatures = {};
  final Map<String, DateTime> _lastAutoOpenAt = {};
  final Map<String, String> _lastSeenPreviewByTarget = {};
  final Map<String, DateTime> _recentPhoneNotifAt = {};
  final Map<String, List<ZaloMessage>> _phoneDebounceBuffers = {};
  final Map<String, Timer> _phoneDebounceTimers = {};
  final Map<String, PhoneZaloNotifEvent> _phoneLatestEventByTarget = {};
  final Map<String, DateTime> _recentlySentReplies = {};
  final Map<String, DateTime> _recentSmartAlertAt = {};
  final Map<String, Timer> _deferredReplyTimers = {};
  final Map<String, List<ZaloMessage>> _deferredReplyMessages = {};
  final Map<String, Timer> _webDebounceTimers = {};
  final Map<String, List<ZaloMessage>> _webDebounceBuffers = {};
  final Map<String, List<ZaloMessage>> _webDebounceAllScreen = {};
  final Map<String, bool> _webDebounceBgFlag = {};
  final Set<String> _analyzingTargetKeys = {};
  final Set<String> _pendingAutoOpenKeys = {};
  String _pendingWebReplyTarget = '';
  String _pendingWebReplyText = '';
  String _pendingWebReplyTrigger = '';
  String _pendingWebReplyApi = '';
  String _pendingJumpTarget = '';
  List<String> _pendingJumpSnippets = const [];
  final Set<String> learningPersonaTargetIds = {};
  bool isImportingKnowledge = false;
  String _pendingLearnTargetId = '';
  String _pendingLearnTargetName = '';
  bool _restoreWebPausedAfterLearn = false;
  Timer? _pendingLearnTimeout;
  final List<MonitoredTarget> _pendingWakeSharedSources = [];
  final List<_PendingWakeFileJob> _pendingWakeFileJobs = [];
  bool _restoreWebPausedAfterWake = false;
  bool _pendingSilentCatalogSync = false;
  bool _wakeCatalogLoaded = false;
  bool _wakeFinalMsgCheckDone = false;
  DateTime? _lastSilentCatalogWakeAt;
  DateTime? _webLastUnpausedAt;
  Timer? _wakeRepauseTimer;
  Timer? _wakeIdlePollTimer;

  bool get isBackgroundWakeActive => _restoreWebPausedAfterWake;

  bool isLearningPersona(String targetId) =>
      learningPersonaTargetIds.contains(targetId);

  Future<void> init() async {
    settings = await _storage.loadSettings();
    targets = await _storage.loadTargets();
    final cleanedTargets = _sanitizeTargetsList(targets);
    if (cleanedTargets.length != targets.length) {
      targets = cleanedTargets;
      await _storage.saveTargets(targets);
    }
    for (final t in targets) {
      if (t.lastMessagePreview.trim().isNotEmpty) {
        _lastSeenPreviewByTarget[t.name.toLowerCase()] =
            t.lastMessagePreview.trim();
      }
    }
    final legacyMessages = await _storage.loadMessages();
    final cleanLegacy =
        MessageFilterService.sanitizeAndFilterMessages(legacyMessages);
    if (cleanLegacy.isNotEmpty) {
      await _vault.appendMessages(cleanLegacy);
    }
    final vaultHot = await _vault.loadRecentHotMessages(
      perTargetLimit: 300,
      totalMax: 6000,
    );
    messages = vaultHot.isNotEmpty ? vaultHot : cleanLegacy;
    await sanitizeAndResortSavedMessages(saveImmediately: true);
    vaultStats = await _vault.getStats();
    unawaited(OfflineSttService.instance.getStatus());
    await _localSearch.init();
    unawaited(_seedLocalSearchIndex());
    tasks = await _storage.loadTasks();
    reminders = await _storage.loadReminders();
    _dismissedSignatures
      ..clear()
      ..addAll(await _storage.loadDismissedSignatures());
    fileAnalyses = await _storage.loadFileAnalyses();
    notificationLogs = await _storage.loadNotificationLogs();
    aiChatMessages = await _storage.loadAiChatMessages();
    dailySummary = await _storage.loadDailySummary();

    for (final m in messages) {
      _processedMessageIds.add('${m.targetName}::${m.id}');
      _messageSignatures.add(MessageFilterService.contentSignature(m));
    }
    for (final f in fileAnalyses) {
      _processedFileKeys.add('${f.sourceTarget}::${f.fileName}');
    }

    _reminderService.onNotificationTap = (targetName, snippet) {
      unawaited(
        openTargetInWebView(
          targetName,
          highlightSnippets: [if (snippet.trim().isNotEmpty) snippet.trim()],
        ),
      );
    };
    _reminderService.onAcknowledgeTarget = (targetName) {
      unawaited(markTargetNotificationsRead(targetName));
    };
    _reminderService.onCompleteFromNotification = ({
      String? reminderId,
      String? taskId,
      String? targetName,
      String? title,
      int? notificationId,
    }) {
      unawaited(
        completeItemFromNotification(
          reminderId: reminderId,
          taskId: taskId,
          targetName: targetName,
          title: title,
          notificationId: notificationId,
        ),
      );
    };
    _reminderService.onMuteMessageFromNotification = ({
      String? reminderId,
      String? targetName,
      String? title,
      String? snippet,
      int? notificationId,
    }) {
      unawaited(
        muteItemFromNotification(
          reminderId: reminderId,
          targetName: targetName,
          title: title,
          snippet: snippet,
          notificationId: notificationId,
        ),
      );
    };
    _reminderService.onCancelFromNotification = ({
      String? reminderId,
      String? taskId,
      String? targetName,
      String? title,
      int? notificationId,
    }) {
      cancelItemFromNotification(
        reminderId: reminderId,
        taskId: taskId,
        targetName: targetName,
        title: title,
        notificationId: notificationId,
      );
    };
    await _reminderService.initialize();
    await _reminderService.rescheduleAll(reminders, settings);
    permissions = await _permissionService.checkPermissions();

    if (settings.autoPauseZaloWeb &&
        !settings.pauseZaloWebForPhoneNotif) {
      settings = settings.copyWith(pauseZaloWebForPhoneNotif: true);
      await _storage.saveSettings(settings);
    }
    await PhoneZaloListenerService.instance.initialize(
      onNotification: _handlePhoneZaloNotification,
      onQuickControlsChanged: (st) => unawaited(_applyQuickControlsFromNative(st)),
      onOpenQuickTarget: _handleOpenQuickTarget,
      onNativeAlertAction: _handleNativeAlertAction,
      onAccessibilityMessages: (items) =>
          unawaited(_handleAccessibilityMessages(items)),
    );
    unawaited(refreshAccessibilityStatus());
    await PhoneZaloListenerService.instance.syncQuickControls(
      autoReplyPaused: settings.globalAutoReplyPaused,
    );
    await PhoneZaloListenerService.instance
        .setKeepAliveService(settings.phoneNotifListenerEnabled);
    final pendingTarget =
        await PhoneZaloListenerService.instance.consumePendingOpenTarget();
    if (pendingTarget != null) {
      _handleOpenQuickTarget(pendingTarget);
    }
    if (settings.phoneNotifListenerEnabled) {
      unawaited(PhoneZaloListenerService.instance.rebindNotificationListener());
      unawaited(syncTargetsFromPhoneNotifications());
      unawaited(drainNativeReplyLogs());
    }
    Future.delayed(const Duration(seconds: 4), () {
      unawaited(autoLearnMissingPersonas());
    _startProactiveCheckInLoop();
    });

    isInitialized = true;
    _restartTimer();
    notifyListeners();

    // Tự động kiểm tra lúc khởi động: nếu thiếu danh bạ RAM hoặc nhiều avatar đã hết hạn, tự đánh thức ngầm 1 nhịp để cập nhật
    if (settings.pauseZaloWebForPhoneNotif && settings.autoScanEnabled) {
      final ramCount = targets.where((t) => t.zaloId.trim().isNotEmpty).length;
      final httpAvatars = targets
          .where((t) => t.avatarUrl.trim().startsWith('http'))
          .toList();
      final expiredCount =
          httpAvatars.where((t) => _isAvatarUrlExpired(t.avatarUrl)).length;
      final needsRefresh = ramCount < 15 ||
          (httpAvatars.isNotEmpty && expiredCount * 3 >= httpAvatars.length);
      if (needsRefresh) {
        Future.delayed(const Duration(seconds: 2), () {
          unawaited(scheduleSilentCatalogWake(
            reason: 'tự cập nhật danh bạ & ảnh đại diện mới',
          ));
        });
      }
    }
  }

  void setTabIndex(int index) {
    if (index != 0 &&
        settings.autoPauseZaloWeb &&
        !settings.pauseZaloWebForPhoneNotif &&
        _pendingLearnTargetId.isEmpty &&
        !_restoreWebPausedAfterWake) {
      final justOpened = _webLastUnpausedAt != null &&
          DateTime.now().difference(_webLastUnpausedAt!).inSeconds < 10;
      final isWorking = isSyncingTargets ||
          isAnalyzing ||
          isDownloadingFile ||
          _webDebounceBuffers.isNotEmpty ||
          justOpened;
      if (isWorking) {
        // Đợi tải/phân tích xong hẳn (và quét nốt tin mới) rồi mới tự ngắt
        _restoreWebPausedAfterWake = true;
        _wakeCatalogLoaded = !isSyncingTargets && !justOpened;
        _wakeFinalMsgCheckDone = false;
        _armWakeSafetyTimeout(seconds: 60);
        _scheduleWakeCompletionCheck();
      } else {
        unawaited(setPauseZaloWebForPhoneNotif(true));
      }
    }
    currentTabIndex = index;
    if (index == 5 && unreadNotificationCount > 0) {
      unawaited(markAllNotificationsRead());
    }
    notifyListeners();
  }

  Future<void> logError(
    String title,
    String detail, {
    String targetName = '',
  }) async {
    final entry = AppNotificationLog(
      id: '${DateTime.now().microsecondsSinceEpoch}_err',
      type: AppNotificationType.error,
      title: title,
      targetName: targetName,
      content: detail,
      createdAt: DateTime.now(),
      isRead: currentTabIndex == 5,
    );
    notificationLogs = [entry, ...notificationLogs];
    if (notificationLogs.length > 200) {
      notificationLogs = notificationLogs.sublist(0, 200);
    }
    await _storage.saveNotificationLogs(notificationLogs);
    notifyListeners();
  }

  Future<void> logAutoReply({
    required String targetName,
    required String replyText,
    String triggerSummary = '',
    String usedApiName = '',
    bool showPhoneNotification = true,
  }) async {
    final entry = AppNotificationLog(
      id: '${DateTime.now().microsecondsSinceEpoch}_rep',
      type: AppNotificationType.autoReply,
      title: 'AI đã tự động trả lời',
      targetName: targetName,
      content: replyText,
      triggerSummary: triggerSummary,
      usedApiName: usedApiName,
      createdAt: DateTime.now(),
      isRead: currentTabIndex == 5,
    );
    notificationLogs = [entry, ...notificationLogs];
    if (notificationLogs.length > 200) {
      notificationLogs = notificationLogs.sublist(0, 200);
    }
    await _storage.saveNotificationLogs(notificationLogs);
    notifyListeners();
    if (!usedApiName.contains('Hỏi thăm')) {
      unawaited(
        _registerFollowUpFromReply(
          targetName: targetName,
          replyText: replyText,
          triggerSummary: triggerSummary,
        ),
      );
    }
    if (showPhoneNotification) {
      unawaited(() async {
        if (await PhoneZaloListenerService.instance.isNotificationsTempMuted()) {
          return;
        }
        await _reminderService.showAutoReplyNotification(
          targetName: targetName,
          replyText: replyText,
          incomingSummary: triggerSummary,
          usedApiName: usedApiName,
        );
      }());
    }
  }


  Future<void> _registerFollowUpFromReply({
    required String targetName,
    required String replyText,
    String triggerSummary = '',
  }) async {
    final commitment = FollowUpLoopService.extractCommitmentFromReply(
      targetName: targetName,
      replyText: replyText,
      triggerSummary: triggerSummary,
    );
    if (commitment == null) return;
    final task = FollowUpLoopService.toWorkTask(commitment);
    final rem = FollowUpLoopService.toReminderItem(commitment);
    await _mergeExtractedTasks([task]);
    await _mergeExtractedReminders([rem]);
    statusLog =
        'Đã tạo nhắc giữ lời hứa với "$targetName" (${commitment.deadlineLabel}).';
    notifyListeners();
  }

  Future<void> _processSelfMessagesForFollowUp(
    String targetName,
    List<ZaloMessage> selfMsgs,
  ) async {
    if (selfMsgs.isEmpty) return;
    final tKey = targetName.trim().toLowerCase();
    var anyClosed = false;
    final updatedTasks = List<WorkTask>.from(tasks);

    for (final m in selfMsgs) {
      var fulfilledOpen = false;
      for (var i = 0; i < updatedTasks.length; i++) {
        final t = updatedTasks[i];
        if (t.isClosed) continue;
        if (t.sourceTarget.trim().toLowerCase() != tKey) continue;
        if (!t.title.startsWith('[Giữ lời hứa]')) continue;
        if (FollowUpLoopService.isFulfillmentMessage(m, t)) {
          final doneTask = t.copyWith(
            status: TaskStatus.done,
            isCompleted: true,
          );
          updatedTasks[i] = doneTask;
          anyClosed = true;
          fulfilledOpen = true;
          await _syncLinkedRemindersForClosedTask(
            doneTask,
            targetStatus: ReminderStatus.completed,
            recordDismissed: false,
          );
        }
      }
      if (!fulfilledOpen) {
        await _registerFollowUpFromReply(
          targetName: targetName,
          replyText: m.text,
          triggerSummary: 'Bạn trực tiếp nhắn hứa trên Zalo',
        );
      }
    }

    if (anyClosed) {
      tasks = updatedTasks;
      await _storage.saveTasks(tasks);
      statusLog =
          'Đã tự động đóng thẻ [Giữ lời hứa] với "$targetName" vì bạn đã gửi phản hồi hoàn tất.';
      notifyListeners();
    }
  }

  Future<void> markAllNotificationsRead() async {
    if (unreadNotificationCount == 0) return;
    notificationLogs =
        notificationLogs.map((n) => n.copyWith(isRead: true)).toList();
    await _storage.saveNotificationLogs(notificationLogs);
    notifyListeners();
  }

  Future<void> deleteNotificationLog(String id) async {
    notificationLogs = notificationLogs.where((n) => n.id != id).toList();
    await _storage.saveNotificationLogs(notificationLogs);
    notifyListeners();
  }

  Future<void> clearNotificationLogs({AppNotificationType? onlyType}) async {
    if (onlyType == null) {
      notificationLogs = [];
    } else {
      notificationLogs =
          notificationLogs.where((n) => n.type != onlyType).toList();
    }
    await _storage.saveNotificationLogs(notificationLogs);
    notifyListeners();
  }

  void attachWebView(InAppWebViewController controller) {
    _webController = controller;
  }

  Future<void> refreshPermissions() async {
    permissions = await _permissionService.checkPermissions();
    notifyListeners();
  }

  Future<void> requestAllPermissions() async {
    await _reminderService.requestPluginPermissions();
    await _permissionService.requestNotificationPermission();
    await _permissionService.requestStoragePermission();
    final snap = await _permissionService.checkPermissions();
    if (!snap.canScheduleExactAlarms) {
      await _permissionService.requestExactAlarmPermission();
    }
    if (!snap.ignoringBatteryOptimizations) {
      await _permissionService.requestIgnoreBatteryOptimizations();
    }
    if (!snap.canUseFullScreenIntent) {
      await _permissionService.requestFullScreenIntentPermission();
    }
    if (!snap.notificationListenerGranted) {
      await _permissionService.requestNotificationListenerPermission();
    }
    await refreshPermissions();
  }

  Future<void> requestSinglePermission(String kind) async {
    switch (kind) {
      case 'notifications':
        await _reminderService.requestPluginPermissions();
        await _permissionService.requestNotificationPermission();
        final after = await _permissionService.checkPermissions();
        if (!after.notificationsGranted) {
          await _permissionService.openAppNotificationSettings();
        }
        break;
      case 'exact_alarm':
        await _permissionService.requestExactAlarmPermission();
        break;
      case 'battery':
        await _permissionService.requestIgnoreBatteryOptimizations();
        break;
      case 'autostart':
        await _permissionService.openAppBatterySettings();
        break;
      case 'fullscreen':
        await _permissionService.requestFullScreenIntentPermission();
        break;
      case 'storage':
        await _permissionService.requestStoragePermission();
        break;
      case 'notification_listener':
        await _permissionService.requestNotificationListenerPermission();
        break;
      case 'lockscreen':
        await _permissionService.openLockScreenPermissionSettings();
        break;
    }
    await refreshPermissions();
  }

  void _restartTimer() {
    _scanTimer?.cancel();
    _proactiveCheckInTimer?.cancel();
    if (!settings.autoScanEnabled) return;
    final secs = settings.scanIntervalSeconds.clamp(5, 300);
    _scanTimer = Timer.periodic(Duration(seconds: secs), (_) {
      triggerScanNow(silent: true);
    });
  }

  Future<void> triggerScanNow({bool silent = false}) async {
    if (settings.pauseZaloWebForPhoneNotif) return;
    final wc = _webController;
    if (wc == null) return;
    if (!silent) {
      isSyncingTargets = true;
      loadingMessage = 'Đang tải danh sách hội thoại & ảnh đại diện...';
      statusLog = 'Đang quét hội thoại và tin nhắn Zalo Web...';
      notifyListeners();
    }
    try {
      await wc.evaluateJavascript(source: ZaloJsBridge.initScript);
      if (!silent) {
        await wc.evaluateJavascript(
            source: 'window.__zaloWatchScrollAndScanConversations();');
      } else {
        await wc.evaluateJavascript(
            source: 'window.__zaloWatchScanConversations();');
      }
      await wc.evaluateJavascript(
          source: 'window.__zaloWatchScanActiveChat();');
      final monitoredForBg = targets
          .where((t) => t.isMonitored && t.zaloId.trim().isNotEmpty)
          .map((t) => {
                'zaloId': t.zaloId.trim(),
                'name': t.name,
                'isGroup': t.isGroup,
              })
          .toList();
      if (monitoredForBg.isNotEmpty) {
        await wc.evaluateJavascript(
          source: ZaloJsBridge.buildScanMonitoredBackgroundCall(monitoredForBg),
        );
      }
    } catch (e) {
      if (!silent) {
        statusLog = 'Lỗi quét Zalo Web: $e';
        unawaited(logError('Lỗi quét Zalo Web', '$e'));
        notifyListeners();
      }
    } finally {
      if (!silent) {
        isSyncingTargets = false;
        loadingMessage = '';
        notifyListeners();
      }
    }
  }

  Future<void> openTargetInWebView(
    String targetName, {
    List<String> highlightSnippets = const [],
  }) async {
    final cleanTarget = targetName.trim();
    if (cleanTarget.isEmpty) return;
    final cleanSnippets = highlightSnippets
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    _pendingJumpTarget = cleanTarget;
    _pendingJumpSnippets = cleanSnippets;
    currentTabIndex = 0;

    if (settings.pauseZaloWebForPhoneNotif) {
      statusLog = 'Đang mở Zalo Web để chuyển tới "$cleanTarget"...';
      notifyListeners();
      await setPauseZaloWebForPhoneNotif(false);
      return;
    }

    final wc = _webController;
    if (wc == null) {
      statusLog = 'Đang khởi động Zalo Web để mở "$cleanTarget"...';
      notifyListeners();
      return;
    }

    await wc.evaluateJavascript(source: ZaloJsBridge.initScript);
    if (activeChatTitle.toLowerCase() == cleanTarget.toLowerCase() &&
        cleanSnippets.isNotEmpty) {
      _pendingJumpTarget = '';
      _pendingJumpSnippets = const [];
      statusLog = 'Đang định vị vùng tin nhắn trong "$cleanTarget"...';
      notifyListeners();
      await wc.evaluateJavascript(
        source: ZaloJsBridge.buildHighlightMessageCall(cleanSnippets),
      );
      return;
    }

    await wc.evaluateJavascript(
      source: ZaloJsBridge.buildOpenConversationCall(cleanTarget, zaloId: _findZaloIdForName(cleanTarget)),
    );
    statusLog = 'Đang chuyển tới "$cleanTarget" và định vị thông báo...';
    notifyListeners();
  }

  Future<void> drainNativeReplyLogs() async {
    final logs = await PhoneZaloListenerService.instance.drainNativeReplyLogs();
    if (logs.isEmpty) return;
    for (final item in logs) {
      final isError = item['isError'] == true;
      final targetName = (item['targetName'] ?? '').toString().trim();
      final title = (item['title'] ?? '').toString().trim();
      final content = (item['content'] ?? '').toString().trim();
      final triggerSummary = (item['triggerSummary'] ?? '').toString().trim();
      final usedApi = (item['usedApiName'] ?? 'Zalo ĐT Nền').toString().trim();
      if (content.isEmpty) continue;
      if (isError) {
        await logError(
          title.isNotEmpty ? title : 'Lỗi tự trả lời nền',
          content,
          targetName: targetName,
        );
      } else {
        await logAutoReply(
          targetName: targetName.isNotEmpty ? targetName : 'Zalo ĐT',
          replyText: content,
          triggerSummary: triggerSummary,
          usedApiName: usedApi,
          showPhoneNotification: false,
        );
      }
    }
  }

  Future<int> syncTargetsFromPhoneNotifications() async {
    final active = await PhoneZaloListenerService.instance.getActiveConversations();
    if (active.isEmpty) return 0;
    var added = 0;
    final updated = List<MonitoredTarget>.from(targets);
    for (final item in active) {
      final name = (item['name'] ?? '').toString().trim();
      final preview = (item['preview'] ?? '').toString().trim();
      if (_isCorruptedTargetName(name, preview: preview)) continue;
      final isGroup = item['isGroup'] == true;
      final norm = _normalizeTargetTitle(name);
      final idx = updated.indexWhere((t) => _normalizeTargetTitle(t.name) == norm);
      if (idx < 0) {
        updated.add(
          MonitoredTarget(
            id: name,
            name: name,
            isGroup: isGroup,
            isMonitored: false,
            lastMessagePreview: preview,
            unreadCount: 1,
          ),
        );
        added++;
      } else if (preview.isNotEmpty && updated[idx].lastMessagePreview != preview) {
        updated[idx] = updated[idx].copyWith(lastMessagePreview: preview);
      }
    }
    if (added > 0 || updated.length != targets.length) {
      targets = updated
        ..sort((a, b) {
          if (a.isMonitored != b.isMonitored) return a.isMonitored ? -1 : 1;
          return b.unreadCount.compareTo(a.unreadCount);
        });
      await _storage.saveTargets(targets);
      statusLog = 'Đã nhận nhanh $added hội thoại từ thông báo Zalo máy.';
      notifyListeners();
    }
    return added;
  }

  Future<void> scheduleSilentCatalogWake({
    String reason = 'đồng bộ danh bạ & ảnh đại diện',
    bool force = false,
  }) async {
    final now = DateTime.now();
    if (!force &&
        _lastSilentCatalogWakeAt != null &&
        now.difference(_lastSilentCatalogWakeAt!).inMinutes < 8) {
      return;
    }
    _lastSilentCatalogWakeAt = now;
    _pendingSilentCatalogSync = true;
    if (!settings.pauseZaloWebForPhoneNotif && _webController != null) {
      await triggerScanNow();
      _pendingSilentCatalogSync = false;
      return;
    }
    _restoreWebPausedAfterWake = true;
    _wakeCatalogLoaded = false;
    _wakeFinalMsgCheckDone = false;
    isSyncingTargets = true;
    loadingMessage = 'Đang tự đánh thức ngầm Zalo Web để $reason...';
    statusLog = 'Đang tự đánh thức ngầm Zalo Web để $reason (chờ tải xong mới ngắt)...';
    notifyListeners();
    await setPauseZaloWebForPhoneNotif(false);
    _armWakeSafetyTimeout(seconds: 60);
  }

  Future<void> syncTargetsNow({bool openWebIfPaused = false}) async {
    await syncTargetsFromPhoneNotifications();
    if (!settings.pauseZaloWebForPhoneNotif && _webController != null) {
      await triggerScanNow();
      return;
    }
    // Tự đánh thức ngầm Zalo Web ngay tại tab hiện tại (không bắt người dùng chuyển tab) rồi tự ngắt khi xong
    await scheduleSilentCatalogWake(
      reason: 'cập nhật danh sách & ảnh đại diện',
      force: true,
    );
  }

  Future<void> onWebViewPageReady() async {
    // Kích hoạt lại ngay chế độ nhận thông báo Zalo điện thoại + soát tin mới các nhóm theo dõi
    // ngay sau khi Zalo Web vừa load xong để tránh mất thông báo điện thoại hoặc sót tin.
    if (settings.phoneNotifListenerEnabled) {
      unawaited(PhoneZaloListenerService.instance.setKeepAliveService(true));
      unawaited(PhoneZaloListenerService.instance.rebindNotificationListener());
      unawaited(syncTargetsFromPhoneNotifications());
      unawaited(drainNativeReplyLogs());
    }
    if (settings.keepPhoneZaloNotifications && _webController != null) {
      unawaited(
        _webController!
            .evaluateJavascript(source: ZaloJsBridge.keepPhoneNotifStartScript)
            .catchError((_) => null),
      );
    }

    // Quét soát tin mới các nhóm đang theo dõi ngay sau khi load xong
    // (kể cả khi đang bật chế độ ưu tiên thông báo điện thoại, vẫn soát 1 nhịp an toàn).
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (_webController != null && targets.any((t) => t.isMonitored)) {
        unawaited(triggerScanNow(silent: true));
      }
    });
    for (final delayMs in [3500, 6500, 9500]) {
      Future.delayed(Duration(milliseconds: delayMs), () {
        if (!settings.pauseZaloWebForPhoneNotif && _webController != null) {
          unawaited(triggerScanNow(silent: true));
        }
      });
    }
    Future.delayed(const Duration(seconds: 8), () {
      unawaited(autoLearnMissingPersonas());
    });
    if (_pendingSilentCatalogSync ||
        _pendingWakeSharedSources.isNotEmpty ||
        _pendingWakeFileJobs.isNotEmpty) {
      Future.delayed(const Duration(milliseconds: 2000), () {
        unawaited(_runPendingWakeJobs());
      });
    }
    if (_pendingLearnTargetId.isNotEmpty && _pendingLearnTargetName.isNotEmpty) {
      final learnId = _pendingLearnTargetId;
      final learnName = _pendingLearnTargetName;
      Future.delayed(const Duration(milliseconds: 1800), () async {
        final wc = _webController;
        if (wc == null || _pendingLearnTargetId != learnId) return;
        try {
          await wc.evaluateJavascript(source: ZaloJsBridge.initScript);
          await wc.evaluateJavascript(
            source: ZaloJsBridge.buildCollectHistoryForLearnCall(learnName),
          );
        } catch (_) {}
      });
    }
    if (_pendingJumpTarget.isEmpty) return;
    final target = _pendingJumpTarget;
    Future.delayed(const Duration(milliseconds: 1400), () async {
      final wc = _webController;
      if (wc == null || _pendingJumpTarget != target) return;
      try {
        await wc.evaluateJavascript(source: ZaloJsBridge.initScript);
        await wc.evaluateJavascript(
          source: ZaloJsBridge.buildOpenConversationCall(target, zaloId: _findZaloIdForName(target)),
        );
      } catch (_) {}
    });
  }

  Future<void> handleDirectDownload(DownloadStartRequest req) async {
    final urlStr = req.url.toString();
    final suggested = req.suggestedFilename?.trim();
    final fileName = (suggested != null && suggested.isNotEmpty)
        ? suggested
        : (req.url.pathSegments.isNotEmpty
            ? req.url.pathSegments.last
            : 'zalo_file_${DateTime.now().millisecondsSinceEpoch}');
    final targetName =
        activeChatTitle.isNotEmpty ? activeChatTitle : 'Zalo Web';

    statusLog = 'Đang tải trực tiếp "$fileName" từ Zalo Web...';
    notifyListeners();

    try {
      final bytes = await _downloadWithSessionCookies(urlStr);
      if (bytes != null && bytes.isNotEmpty) {
        await analyzeFileBytes(
          fileName: fileName,
          bytes: bytes,
          targetName: targetName,
          mimeHint: req.mimeType,
        );
      } else {
        statusLog = 'Không tải được file "$fileName" từ Zalo Web.';
        unawaited(logError(
          'Không tải được file',
          'Không thể tải "$fileName" từ Zalo Web.',
          targetName: targetName,
        ));
        notifyListeners();
      }
    } catch (e) {
      statusLog = 'Lỗi tải trực tiếp "$fileName": $e';
      unawaited(logError(
        'Lỗi tải file "$fileName"',
        '$e',
        targetName: targetName,
      ));
      notifyListeners();
    }
  }

  Future<Uint8List?> _downloadWithSessionCookies(String urlStr) async {
    final uri = Uri.tryParse(urlStr);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return null;
    }
    final cookies =
        await CookieManager.instance().getCookies(url: WebUri(urlStr));
    final zaloCookies = await CookieManager.instance()
        .getCookies(url: WebUri('https://chat.zalo.me'));
    final merged = <String, String>{};
    for (final c in zaloCookies) {
      merged[c.name] = '${c.value}';
    }
    for (final c in cookies) {
      merged[c.name] = '${c.value}';
    }
    final cookieHeader =
        merged.entries.map((e) => '${e.key}=${e.value}').join('; ');

    final resp = await http.get(
      uri,
      headers: {
        if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
        'User-Agent': ZaloJsBridge.desktopUserAgent,
        'Referer': 'https://chat.zalo.me/',
      },
    ).timeout(const Duration(seconds: 30));

    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return resp.bodyBytes;
    }
    return null;
  }

  Future<void> _fetchAttachmentSmart({
    required String url,
    required String fileName,
    required String targetName,
    required String sender,
    String? mimeHint,
    bool allowAutoReply = true,
  }) async {
    isDownloadingFile = true;
    loadingMessage = 'Đang tải tệp "$fileName"...';
    notifyListeners();
    try {
      if (url.startsWith('http://') || url.startsWith('https://')) {
        try {
          final bytes = await _downloadWithSessionCookies(url);
          final lowerName = fileName.toLowerCase();
          final expectsImageOrPdf = lowerName.endsWith('.jpg') ||
              lowerName.endsWith('.jpeg') ||
              lowerName.endsWith('.png') ||
              lowerName.endsWith('.webp') ||
              lowerName.endsWith('.pdf');
          final bytesOk = bytes != null &&
              bytes.isNotEmpty &&
              (!expectsImageOrPdf ||
                  FileParserService.isValidMultimodalImageOrPdf(bytes));
          if (bytesOk) {
            isDownloadingFile = false;
            loadingMessage = '';
            notifyListeners();
            await analyzeFileBytes(
              fileName: fileName,
              bytes: bytes,
              targetName: targetName,
              sender: sender,
              mimeHint: mimeHint,
              allowAutoReply: allowAutoReply,
            );
            return;
          }
        } catch (_) {}
      }
      if (!allowAutoReply) {
        _autoRepliedFileKeys.add(
          '${targetName.toLowerCase()}::${fileName.toLowerCase()}',
        );
      }
      await _webController?.evaluateJavascript(
        source: ZaloJsBridge.buildFetchFileCall(
          url: url,
          fileName: fileName,
          targetName: targetName,
          sender: sender,
        ),
      );
    } finally {
      if (isDownloadingFile) {
        isDownloadingFile = false;
        loadingMessage = '';
        notifyListeners();
      }
    }
  }

  Future<void> handleJsMessage(String rawJson) async {
    try {
      final data = jsonDecode(rawJson) as Map<String, dynamic>;
      final type = data['type'] as String? ?? '';

      if (type == 'conversations') {
        _mergeDetectedConversations(data['items'] as List<dynamic>? ?? []);
      } else if (type == 'avatar_refreshed') {
        _handleAvatarRefreshed(data);
      } else if (type == 'active_chat') {
        final targetName = (data['targetName'] as String? ?? '').trim();
        final avatarUrl = (data['avatarUrl'] as String? ?? '').trim();
        final rawMsgs = data['messages'] as List<dynamic>? ?? [];
        await _processActiveChat(targetName, rawMsgs, avatarUrl: avatarUrl);
      } else if (type == 'background_chat') {
        final targetName = (data['targetName'] as String? ?? '').trim();
        final rawMsgs = data['messages'] as List<dynamic>? ?? [];
        await _processActiveChat(
          targetName,
          rawMsgs,
          isBackgroundRamScan: true,
        );
      } else if (type == 'history_backfill') {
        final targetName = (data['targetName'] as String? ?? '').trim();
        final rawMsgs = data['messages'] as List<dynamic>? ?? [];
        await _processHistoryBackfill(targetName, rawMsgs);
      } else if (type == 'history_backfill_done') {
        if (_backfillJsCompleter != null && !_backfillJsCompleter!.isCompleted) {
          _backfillJsCompleter!.complete();
        }
      } else if (type == 'file_locations_verified') {
        final rawRes = data['results'];
        final parsed = <String, List<Map<String, dynamic>>>{};
        if (rawRes is Map) {
          rawRes.forEach((k, v) {
            final key = k.toString().trim().toLowerCase();
            if (v is List) {
              parsed[key] = v
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList();
            }
          });
        }
        final c = _verifyFileLocCompleter;
        if (c != null && !c.isCompleted) {
          c.complete(parsed);
        }
      } else if (type == 'file_data') {
        await _processCapturedFile(data);
      } else if (type == 'file_sent') {
        final ok = data['ok'] == true;
        final fName = (data['fileName'] ?? '').toString().trim();
        final tName = (data['targetName'] ?? '').toString().trim();
        if (ok) {
          statusLog = 'Đã tự động gửi kèm tài liệu "$fName" tới "$tName".';
          unawaited(logAutoReply(
            targetName: tName.isNotEmpty ? tName : activeChatTitle,
            replyText: '📎 Đã gửi kèm tệp: $fName',
            triggerSummary: 'Đính kèm từ Nguồn tin chung',
            usedApiName: 'Zalo Web File',
          ));
        } else {
          final err = (data['error'] ?? 'unknown').toString();
          statusLog = 'Chưa gửi được tệp đính kèm "$fName": $err';
          unawaited(logError(
            'Không gửi được tệp đính kèm',
            'Tệp "$fName" tới "$tName": $err',
            targetName: tName,
          ));
        }
        notifyListeners();
      } else if (type == 'reply_sent') {
        final ok = data['ok'] == true;
        final sentText = (data['text'] ?? _pendingWebReplyText).toString();
        final quoteTxt = (data['quoteText'] ?? '').toString().trim();
        if (ok) {
          final targetName = _pendingWebReplyTarget.isNotEmpty
              ? _pendingWebReplyTarget
              : activeChatTitle;
          final triggerSummary = quoteTxt.isNotEmpty
              ? 'Trả lời tin: "$quoteTxt"'
              : _pendingWebReplyTrigger;
          final viaTag = (data['via'] ?? '').toString() == 'ram_api' ? ' • Zalo API' : '';
          final usedApi = _pendingWebReplyApi.isNotEmpty
              ? (_pendingWebReplyApi.contains('Zalo Web') && viaTag.isNotEmpty
                  ? _pendingWebReplyApi.replaceAll('Zalo Web', 'Zalo API')
                  : _pendingWebReplyApi)
              : (viaTag.isNotEmpty ? 'Zalo API' : 'Zalo Web');
          final idx = targets.indexWhere(
            (t) => t.name.toLowerCase() == targetName.toLowerCase(),
          );
          if (idx >= 0) {
            targets[idx] = targets[idx].copyWith(
              lastAutoReplyAt: DateTime.now(),
            );
            await _storage.saveTargets(targets);
          }
          if (sentText.trim().isNotEmpty) {
            final finalTarget = targetName.isNotEmpty ? targetName : 'Zalo Web';
            unawaited(logAutoReply(
              targetName: finalTarget,
              replyText: sentText,
              triggerSummary: triggerSummary,
              usedApiName: usedApi,
            ));
            if (settings.simulateZaloBubbleAfterReply) {
              unawaited(
                PhoneZaloListenerService.instance.showSimulatedBubble(
                  targetName: finalTarget,
                  incomingSummary: triggerSummary,
                  replyText: sentText.trim(),
                  usedApiName: usedApi,
                  isGroup: idx >= 0 ? targets[idx].isGroup : false,
                ),
              );
            }
          }
          statusLog = 'Đã tự động trả lời: "$sentText"';
        }
        notifyListeners();
      } else if (type == 'open_result') {
        final ok = data['ok'] == true;
        final name = (data['targetName'] ?? '').toString();
        final snippetsToHighlight = List<String>.from(_pendingJumpSnippets);
        _pendingJumpTarget = '';
        _pendingJumpSnippets = const [];
        statusLog = ok
            ? (snippetsToHighlight.isNotEmpty
                ? 'Đã mở "$name", đang đánh dấu khu vực thông báo...'
                : 'Đã mở chính xác hội thoại "$name".')
            : 'Không tìm thấy đúng hội thoại "$name" trên Zalo Web.';
        if (ok) {
          Future.delayed(const Duration(milliseconds: 900), () {
            _webController?.evaluateJavascript(
              source: 'window.__zaloWatchScanActiveChat();',
            );
            if (snippetsToHighlight.isNotEmpty) {
              _webController?.evaluateJavascript(
                source: ZaloJsBridge.buildHighlightMessageCall(
                  snippetsToHighlight,
                ),
              );
            }
          });
        } else {
          unawaited(logError(
            'Không tìm thấy hội thoại',
            'Đã tìm trong danh sách và ô Tìm kiếm Zalo Web nhưng không khớp chính xác "$name".',
            targetName: name,
          ));
        }
        notifyListeners();
      } else if (type == 'highlight_result') {
        if (data['ok'] == true) {
          statusLog = 'Đã định vị và làm nổi bật khu vực tin nhắn thông báo.';
          notifyListeners();
        }
      } else if (type == 'learn_chat_history') {
        final rawMsgs = data['messages'] as List<dynamic>? ?? [];
        await _finishLearnTargetPersona(rawWebMsgs: rawMsgs);
      } else if (type == 'fetch_file_skipped') {
        final fn = (data['fileName'] as String? ?? '').trim();
        statusLog = fn.isNotEmpty
            ? 'Bỏ qua tải tệp "$fn" (hết hạn hoặc bị chặn CORS).'
            : 'Bỏ qua tệp không tải được qua WebView.';
        isDownloadingFile = false;
        loadingMessage = '';
        notifyListeners();
      } else if (type == 'error') {
        final errMsg = '${data['message']}';
        if (errMsg.startsWith('fetchFile:')) {
          statusLog = 'Bỏ qua tệp không tải được ($errMsg).';
          isDownloadingFile = false;
          loadingMessage = '';
          notifyListeners();
          return;
        }
        if (errMsg.contains('chưa bấm Gửi được') ||
            errMsg.contains('Không tìm thấy ô nhập tin nhắn') ||
            errMsg.startsWith('sendReply:')) {
          _pendingWebReplyTarget = '';
          _pendingWebReplyText = '';
          _pendingWebReplyTrigger = '';
          _pendingWebReplyApi = '';
        }
        statusLog = 'JS Bridge: $errMsg';
        unawaited(logError('Lỗi Zalo Web Bridge', errMsg,
            targetName: activeChatTitle));
        notifyListeners();
      }
    } catch (e) {
      statusLog = 'Lỗi xử lý dữ liệu Zalo: $e';
      unawaited(logError('Lỗi xử lý dữ liệu Zalo', '$e',
          targetName: activeChatTitle));
      notifyListeners();
    }
  }

  bool _isCorruptedTargetName(String rawName, {String preview = ''}) {
    final n = rawName.trim();
    if (n.length < 2 || n.length > 100) return true;
    if (n.endsWith(':')) return true;
    final low = n.toLowerCase();
    if (low.startsWith('bạn:') || low.startsWith('tôi:')) return true;
    if (RegExp(r'^\d{1,2}:\d{2}$').hasMatch(n)) return true;
    if (RegExp(r'^\d+\s*(phút|giờ|ngày|tuần|giây)$', caseSensitive: false)
        .hasMatch(n)) {
      return true;
    }
    const exactJunk = {
      'sticker',
      'hình ảnh',
      'video',
      'tập tin',
      'âm thanh',
      'danh thiếp',
      'vị trí',
      'bản đồ',
      'tin nhắn từ người lạ',
      'tin nhắn đã được thu hồi',
      'cuộc gọi nhỡ',
      'cuộc gọi đến',
      'cuộc gọi đi',
      'chưa đọc',
      'tất cả',
      'phân loại',
      'đã gửi 1 ảnh',
      'đã gửi 1 tệp',
      'đã gửi 1 tập tin',
      'đã thu hồi tin nhắn',
    };
    if (exactJunk.contains(low)) return true;
    if (low.contains('bị chặn khỏi cộng đồng') ||
        low.contains('tin nhắn đã được thu hồi') ||
        low.contains('đã rời khỏi nhóm') ||
        low.contains('đã tham gia nhóm') ||
        low.contains('đã gửi một ') ||
        low.contains('đã gửi ảnh') ||
        low.contains('đã gửi tập tin') ||
        low.startsWith('[hình ảnh]') ||
        low.startsWith('[sticker]') ||
        low.startsWith('[file]')) {
      return true;
    }
    final cleanPreview = preview.trim();
    if (cleanPreview.isNotEmpty && low == cleanPreview.toLowerCase()) {
      return true;
    }
    if (n.contains(': ') &&
        (n.endsWith('...') ||
            n.endsWith('…') ||
            RegExp(r'\.(pdf|docx?|xlsx?|pptx?|jpg|jpeg|png|webp|zip|rar)\b',
                    caseSensitive: false)
                .hasMatch(n))) {
      return true;
    }
    return false;
  }

  List<MonitoredTarget> _sanitizeTargetsList(List<MonitoredTarget> rawList) {
    final hasRamCatalog =
        rawList.where((t) => t.zaloId.trim().isNotEmpty).length >= 15;
    final out = <MonitoredTarget>[];
    final seen = <String>{};
    for (final t in rawList) {
      final keepImportant = t.isMonitored ||
          t.isSharedSource ||
          t.canUseSharedSources ||
          t.knowledgeFiles.isNotEmpty ||
          t.aiPersonaNotes.trim().isNotEmpty;
      if (!keepImportant) {
        if (_isCorruptedTargetName(t.name, preview: t.lastMessagePreview)) {
          continue;
        }
        // Khi đã đồng bộ danh bạ thật từ Zalo RAM API, tự dọn sạch mọi dòng rác cũ không có zaloId
        if (hasRamCatalog && t.zaloId.trim().isEmpty) {
          continue;
        }
      }
      final key = t.name.trim().toLowerCase();
      if (key.isEmpty || !seen.add(key)) continue;
      out.add(t);
    }
    return out;
  }

  final Map<String, DateTime> _avatarRefreshRequestedAt = {};

  bool _isAvatarUrlExpired(String url) {
    final trimmed = url.trim();
    if (!trimmed.startsWith('http')) return false;
    final match = RegExp(r'[?&]time=(\d{9,11})\b').firstMatch(trimmed);
    if (match == null) return false;
    final expSec = int.tryParse(match.group(1) ?? '');
    if (expSec == null) return false;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return expSec < nowSec - 30;
  }

  String _findZaloIdForName(String name) {
    final low = name.trim().toLowerCase();
    for (final t in targets) {
      if (t.name.trim().toLowerCase() == low && t.zaloId.isNotEmpty) {
        return t.zaloId;
      }
    }
    return '';
  }

  void requestRefreshTargetAvatar(MonitoredTarget t) {
    if (t.zaloId.trim().isEmpty) return;
    final wc = _webController;
    if (wc == null || settings.pauseZaloWebForPhoneNotif) {
      unawaited(scheduleSilentCatalogWake(
        reason: 'làm mới ảnh đại diện hết hạn',
      ));
      return;
    }
    final key = t.zaloId.trim();
    final last = _avatarRefreshRequestedAt[key];
    final now = DateTime.now();
    if (last != null && now.difference(last).inSeconds < 120) return;
    _avatarRefreshRequestedAt[key] = now;
    unawaited(wc.evaluateJavascript(
      source: ZaloJsBridge.buildRefreshAvatarCall(
        zaloId: t.zaloId,
        isGroup: t.isGroup,
        targetName: t.name,
      ),
    ));
  }

  void _handleAvatarRefreshed(Map<String, dynamic> data) {
    final zaloId = (data['zaloId'] as String? ?? '').trim();
    final targetName = (data['targetName'] as String? ?? '').trim().toLowerCase();
    final freshUrl = (data['avatarUrl'] as String? ?? '').trim();
    final rawUrls = data['avatarUrls'];
    final freshUrls = rawUrls is List
        ? rawUrls.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    if (freshUrl.isEmpty && freshUrls.isEmpty) return;
    final idx = targets.indexWhere((t) =>
        (zaloId.isNotEmpty && t.zaloId == zaloId) ||
        (targetName.isNotEmpty && t.name.toLowerCase() == targetName));
    if (idx < 0) return;
    final cur = targets[idx];
    if (cur.avatarUrl == freshUrl &&
        cur.avatarUrls.join('|') == freshUrls.join('|')) {
      return;
    }
    targets[idx] = cur.copyWith(
      avatarUrl: freshUrl,
      avatarUrls: freshUrls,
    );
    _storage.saveTargets(targets);
    notifyListeners();
  }

  void _mergeDetectedConversations(List<dynamic> items) {
    var changed = false;
    final sanitized = _sanitizeTargetsList(targets);
    if (sanitized.length != targets.length) {
      changed = true;
    }
    final map = <String, MonitoredTarget>{};
    final keyByZaloId = <String, String>{};
    for (final t in sanitized) {
      final k = t.name.toLowerCase();
      map[k] = t;
      if (t.zaloId.trim().isNotEmpty) {
        keyByZaloId[t.zaloId.trim()] = k;
      }
    }

    for (final raw in items) {
      if (raw is! Map<String, dynamic>) continue;
      final name = (raw['name'] as String? ?? '').trim();
      final preview = raw['lastMessagePreview'] as String? ?? '';
      if (_isCorruptedTargetName(name, preview: preview)) continue;
      final key = name.toLowerCase();
      final zaloId = (raw['zaloId'] as String? ?? '').trim();
      final aliasName = (raw['aliasName'] as String? ?? '').trim();
      final fromCatalog = raw['fromCatalog'] as bool? ?? false;
      final isGroupAccurate = raw['isGroupAccurate'] as bool? ?? false;
      final unread = (raw['unreadCount'] as num?)?.toInt() ?? 0;
      final isGroup = raw['isGroup'] as bool? ?? true;
      final memberCount = (raw['memberCount'] as num?)?.toInt() ?? 0;
      final rawMemberIds = raw['memberIds'];
      final memberIds = rawMemberIds is List
          ? rawMemberIds
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
          : const <String>[];
      final isPinned = raw['isPinned'] as bool? ?? false;
      final rawAvatar = (raw['avatarUrl'] as String? ?? '').trim();
      final avatarUrl = _isAvatarUrlExpired(rawAvatar) ? '' : rawAvatar;
      final rawAvatarUrls = raw['avatarUrls'];
      final avatarUrls = rawAvatarUrls is List
          ? rawAvatarUrls
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty && !_isAvatarUrlExpired(e))
              .toList()
          : const <String>[];

      String? existingKey;
      if (zaloId.isNotEmpty && keyByZaloId.containsKey(zaloId)) {
        existingKey = keyByZaloId[zaloId];
      } else if (map.containsKey(key)) {
        existingKey = key;
      }

      if (existingKey != null && map.containsKey(existingKey)) {
        final existing = map[existingKey]!;
        final nextPreview = fromCatalog ? existing.lastMessagePreview : preview;
        final nextUnread = fromCatalog
            ? (unread > existing.unreadCount ? unread : existing.unreadCount)
            : unread;

        if (!fromCatalog) {
          final cleanPreview = preview.trim();
          final prevKnown =
              _lastSeenPreviewByTarget[key] ?? existing.lastMessagePreview.trim();
          final isFromSelfPreview = cleanPreview.toLowerCase().startsWith('bạn:') ||
              cleanPreview.toLowerCase().startsWith('tôi:');
          final previewChanged = cleanPreview.isNotEmpty &&
              prevKnown.isNotEmpty &&
              cleanPreview != prevKnown &&
              !isFromSelfPreview;

          if (cleanPreview.isNotEmpty) {
            _lastSeenPreviewByTarget[key] = cleanPreview;
          }

          if (existing.isMonitored && (unread > 0 || previewChanged)) {
            _pendingAutoOpenKeys.add(key);
          }
        } else if (existing.isMonitored && unread > existing.unreadCount && unread > 0) {
          _pendingAutoOpenKeys.add(key);
        }

        final existingExpired = _isAvatarUrlExpired(existing.avatarUrl);
        final nextAvatar = avatarUrl.isNotEmpty
            ? avatarUrl
            : (avatarUrls.length >= 2 && isGroup
                ? ''
                : (existingExpired ? '' : existing.avatarUrl));
        final nextAvatarUrls = avatarUrls.isNotEmpty
            ? avatarUrls
            : (nextAvatar.isNotEmpty ? const <String>[] : existing.avatarUrls);
        final nextIsGroup = isGroupAccurate ? isGroup : existing.isGroup;
        final nextZaloId = zaloId.isNotEmpty ? zaloId : existing.zaloId;
        final nextAlias = aliasName.isNotEmpty ? aliasName : existing.aliasName;
        final nextMemberCount = memberCount > 0 ? memberCount : existing.memberCount;
        final nextMemberIds = memberIds.isNotEmpty ? memberIds : existing.memberIds;
        final nextPinned = isPinned || existing.isPinned;
        final nextName = (zaloId.isNotEmpty && name.isNotEmpty) ? name : existing.name;

        final avatarUrlsChanged =
            existing.avatarUrls.join('|') != nextAvatarUrls.join('|');
        if (existing.name != nextName ||
            existing.zaloId != nextZaloId ||
            existing.aliasName != nextAlias ||
            existing.lastMessagePreview != nextPreview ||
            existing.unreadCount != nextUnread ||
            existing.avatarUrl != nextAvatar ||
            avatarUrlsChanged ||
            existing.memberCount != nextMemberCount ||
            existing.memberIds.length != nextMemberIds.length ||
            existing.isPinned != nextPinned ||
            existing.isGroup != nextIsGroup) {
          final updated = existing.copyWith(
            name: nextName,
            zaloId: nextZaloId,
            aliasName: nextAlias,
            lastMessagePreview: nextPreview,
            unreadCount: nextUnread,
            avatarUrl: nextAvatar,
            avatarUrls: nextAvatarUrls,
            memberCount: nextMemberCount,
            memberIds: nextMemberIds,
            isPinned: nextPinned,
            isGroup: nextIsGroup,
          );
          if (existingKey != nextName.toLowerCase()) {
            map.remove(existingKey);
          }
          final newMapKey = nextName.toLowerCase();
          map[newMapKey] = updated;
          if (nextZaloId.isNotEmpty) {
            keyByZaloId[nextZaloId] = newMapKey;
          }
          changed = true;
        }
      } else {
        final created = MonitoredTarget(
          id: raw['id'] as String? ?? name,
          zaloId: zaloId,
          name: name,
          aliasName: aliasName,
          avatarUrl: avatarUrl,
          avatarUrls: avatarUrls,
          memberCount: memberCount,
          memberIds: memberIds,
          isPinned: isPinned,
          isGroup: isGroup,
          lastMessagePreview: preview,
          unreadCount: unread,
        );
        map[key] = created;
        if (zaloId.isNotEmpty) {
          keyByZaloId[zaloId] = key;
        }
        changed = true;
      }
    }

    if (changed) {
      targets = map.values.toList()
        ..sort((a, b) {
          if (a.isMonitored != b.isMonitored) {
            return a.isMonitored ? -1 : 1;
          }
          final aHasUnread = a.unreadCount > 0;
          final bHasUnread = b.unreadCount > 0;
          if (aHasUnread != bHasUnread) {
            return aHasUnread ? -1 : 1;
          }
          if (a.isPinned != b.isPinned) {
            return a.isPinned ? -1 : 1;
          }
          final aHasPreview = a.lastMessagePreview.trim().isNotEmpty;
          final bHasPreview = b.lastMessagePreview.trim().isNotEmpty;
          if (aHasPreview != bHasPreview) {
            return aHasPreview ? -1 : 1;
          }
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      targets = _sanitizeTargetsList(targets);
      _storage.saveTargets(targets);
      if (isSyncingTargets) {
        isSyncingTargets = false;
        loadingMessage = '';
      }
      if (_restoreWebPausedAfterWake) {
        _wakeCatalogLoaded = true;
        _scheduleWakeCompletionCheck();
      }
      notifyListeners();
    }

    if (_webController != null) {
      final now = DateTime.now();
      final apiBatch = <Map<String, dynamic>>[];
      MonitoredTarget? fallbackOpenTarget;
      for (final t in targets) {
        final key = t.name.toLowerCase();
        final needsRead = t.unreadCount > 0 || _pendingAutoOpenKeys.contains(key);
        if (!t.isMonitored || !needsRead) continue;
        final prev = _lastAutoOpenAt[t.id];
        if (prev != null && now.difference(prev).inSeconds < 8) continue;
        _lastAutoOpenAt[t.id] = now;
        _pendingAutoOpenKeys.remove(key);
        if (t.zaloId.trim().isNotEmpty) {
          // Đọc ngầm thuần qua RAM API — KHÔNG mở cuộc hội thoại, KHÔNG đánh dấu Đã xem, KHÔNG làm mất bóng chat Zalo ĐT!
          apiBatch.add({
            'zaloId': t.zaloId.trim(),
            'name': t.name,
            'isGroup': t.isGroup,
          });
        } else if (settings.autoOpenUnreadMonitored &&
            !isAnalyzing &&
            key != activeChatTitle.toLowerCase() &&
            fallbackOpenTarget == null) {
          fallbackOpenTarget = t;
        }
      }
      if (apiBatch.isNotEmpty) {
        statusLog =
            'Đọc ngầm qua API ${apiBatch.length} hội thoại có tin mới (không mở chat)...';
        notifyListeners();
        unawaited(_webController!.evaluateJavascript(
          source: ZaloJsBridge.buildScanMonitoredBackgroundCall(apiBatch),
        ));
      } else if (fallbackOpenTarget != null) {
        statusLog =
            'Phát hiện tin mới ở "${fallbackOpenTarget.name}", đang đọc...';
        notifyListeners();
        unawaited(_webController!.evaluateJavascript(
          source: ZaloJsBridge.buildOpenConversationCall(
            fallbackOpenTarget.name,
            zaloId: fallbackOpenTarget.zaloId,
          ),
        ));
      }
    }
  }

  String _normalizeTitleKey(String raw) {
    return LocalSearchService.normalizeVi(raw)
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _areTitlesSimilar(String a, String b) {
    final na = _normalizeTitleKey(a);
    final nb = _normalizeTitleKey(b);
    if (na.isEmpty || nb.isEmpty) return false;
    if (na == nb) return true;
    final shorter = na.length <= nb.length ? na : nb;
    final longer = na.length <= nb.length ? nb : na;
    if (shorter.length >= 8 && longer.contains(shorter)) return true;
    final tokA = na.split(' ').where((t) => t.length >= 2).toSet();
    final tokB = nb.split(' ').where((t) => t.length >= 2).toSet();
    if (tokA.isEmpty || tokB.isEmpty) return false;
    final inter = tokA.intersection(tokB).length;
    final minLen = tokA.length < tokB.length ? tokA.length : tokB.length;
    if (minLen >= 2 && inter / minLen >= 0.78) return true;
    final union = tokA.union(tokB).length;
    return union > 0 && inter / union >= 0.68;
  }

  String _taskDismissSig(String sourceTarget, String title) {
    return 'task::${_normalizeTitleKey(sourceTarget)}::${_normalizeTitleKey(title)}';
  }

  String _reminderDismissSig(
    String sourceTarget,
    String title,
    DateTime scheduledAt,
  ) {
    final day =
        '${scheduledAt.year}-${scheduledAt.month.toString().padLeft(2, '0')}-${scheduledAt.day.toString().padLeft(2, '0')}';
    return 'rem::${_normalizeTitleKey(sourceTarget)}::$day::${_normalizeTitleKey(title)}';
  }

  bool _isTaskDismissed(String sourceTarget, String title) {
    final prefix = 'task::${_normalizeTitleKey(sourceTarget)}::';
    for (final sig in _dismissedSignatures) {
      if (!sig.startsWith(prefix)) continue;
      final savedTitle = sig.substring(prefix.length);
      if (_areTitlesSimilar(savedTitle, title)) return true;
    }
    return false;
  }

  bool _isReminderDismissed(
    String sourceTarget,
    String title,
    DateTime scheduledAt,
  ) {
    final day =
        '${scheduledAt.year}-${scheduledAt.month.toString().padLeft(2, '0')}-${scheduledAt.day.toString().padLeft(2, '0')}';
    final prefix = 'rem::${_normalizeTitleKey(sourceTarget)}::$day::';
    for (final sig in _dismissedSignatures) {
      if (!sig.startsWith(prefix)) continue;
      final savedTitle = sig.substring(prefix.length);
      if (_areTitlesSimilar(savedTitle, title)) return true;
    }
    return _isTaskDismissed(sourceTarget, title);
  }

  Future<void> _recordDismissedSignature(String sig) async {
    if (sig.trim().isEmpty) return;
    if (_dismissedSignatures.add(sig)) {
      await _storage.saveDismissedSignatures(_dismissedSignatures);
    }
  }

  Future<void> _mergeExtractedTasks(List<WorkTask> incoming) async {
    if (incoming.isEmpty) return;
    final toAdd = <WorkTask>[];
    for (final item in incoming) {
      if (item.title.trim().isEmpty) continue;
      if (_isTaskDismissed(item.sourceTarget, item.title)) continue;
      final dupExisting = tasks.any((existing) =>
          existing.sourceTarget.trim().toLowerCase() ==
              item.sourceTarget.trim().toLowerCase() &&
          _areTitlesSimilar(existing.title, item.title));
      if (dupExisting) continue;
      final dupIncoming = toAdd.any((prev) =>
          prev.sourceTarget.trim().toLowerCase() ==
              item.sourceTarget.trim().toLowerCase() &&
          _areTitlesSimilar(prev.title, item.title));
      if (dupIncoming) continue;
      toAdd.add(item);
    }
    if (toAdd.isNotEmpty) {
      tasks = [...toAdd, ...tasks];
      await _storage.saveTasks(tasks);
      for (final item in toAdd.take(3)) {
        final level = _alertLevelForTarget(item.sourceTarget);
        if (level == MonitorAlertLevel.watchOnly) continue;
        final parts = <String>[];
        if (item.deadline.trim().isNotEmpty) {
          parts.add('Hạn: ${item.deadline.trim()}');
        }
        if (item.location.trim().isNotEmpty) {
          parts.add('Địa điểm: ${item.location.trim()}');
        }
        if (item.description.trim().isNotEmpty) {
          parts.add(item.description.trim());
        }
        final body = parts.isNotEmpty
            ? parts.join(' • ')
            : 'Công việc mới từ ${item.sourceTarget}';
        final nid = 61000 + (item.id.hashCode.abs() % 18000);
        unawaited(_reminderService.showTaskOrReminderNotification(
          notifId: nid,
          title: item.title,
          body: body,
          sourceTarget: item.sourceTarget,
          subLabel: '${item.sourceTarget} • Việc mới',
          urgent: item.priority == TaskPriority.high,
        ));
      }
    }
  }

  Future<void> _mergeExtractedReminders(List<ReminderItem> incoming) async {
    if (incoming.isEmpty) return;
    final newlyAdded = <ReminderItem>[];
    for (final item in incoming) {
      if (item.title.trim().isEmpty) continue;
      if (_isReminderDismissed(
          item.sourceTarget, item.title, item.scheduledAt)) {
        continue;
      }
      // Không tạo lịch nhắc nếu công việc tương ứng đã hoàn thành hoặc đã hủy
      final closedTaskExists = tasks.any((t) =>
          t.isClosed &&
          t.sourceTarget.trim().toLowerCase() ==
              item.sourceTarget.trim().toLowerCase() &&
          _areTitlesSimilar(t.title, item.title));
      if (closedTaskExists) continue;

      final duplicate = reminders.any((existing) =>
          existing.sourceTarget.trim().toLowerCase() ==
              item.sourceTarget.trim().toLowerCase() &&
          _areTitlesSimilar(existing.title, item.title) &&
          existing.scheduledAt.difference(item.scheduledAt).abs().inMinutes <=
              30);
      if (duplicate) continue;
      reminders = [item, ...reminders];
      newlyAdded.add(item);
    }
    if (newlyAdded.isNotEmpty) {
      reminders.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
      await _storage.saveReminders(reminders);
      await _reminderService.rescheduleAll(reminders, settings);
      for (final item in newlyAdded.take(3)) {
        final level = _alertLevelForTarget(item.sourceTarget);
        if (level == MonitorAlertLevel.watchOnly) continue;
        final hh = item.scheduledAt.hour.toString().padLeft(2, '0');
        final mm = item.scheduledAt.minute.toString().padLeft(2, '0');
        final dd = item.scheduledAt.day.toString().padLeft(2, '0');
        final mo = item.scheduledAt.month.toString().padLeft(2, '0');
        final body = item.description.trim().isNotEmpty
            ? 'Lúc $hh:$mm ngày $dd/$mo • ${item.description.trim()}'
            : 'Lịch hẹn lúc $hh:$mm ngày $dd/$mo từ ${item.sourceTarget}';
        unawaited(_reminderService.showTaskOrReminderNotification(
          notifId: item.notificationId,
          title: item.title,
          body: body,
          sourceTarget: item.sourceTarget,
          subLabel: '${item.sourceTarget} • Lịch hẹn $hh:$mm $dd/$mo',
          urgent: item.isUrgent,
        ));
      }
    }
  }

  MonitorAlertLevel _alertLevelForTarget(String targetName) {
    final idx = targets.indexWhere(
      (t) => t.name.toLowerCase() == targetName.toLowerCase(),
    );
    if (idx < 0) return MonitorAlertLevel.soundAndVoice;
    return targets[idx].alertLevel;
  }

  String _roleNoteForTarget(String targetName) {
    final idx = targets.indexWhere(
      (t) => t.name.toLowerCase() == targetName.toLowerCase(),
    );
    if (idx < 0) return '';
    return targets[idx].myRoleNote.trim();
  }

  bool _isGroupTargetName(String targetName) {
    final idx = targets.indexWhere(
      (t) => t.name.toLowerCase() == targetName.toLowerCase(),
    );
    if (idx < 0) return true;
    return targets[idx].isGroup;
  }

  String _buildFileVoiceSummary({
    required String targetName,
    required String fileName,
    required String voiceSummary,
    required String summary,
    List<String> keyPoints = const [],
    List<String> extractedTasks = const [],
    bool isRelevantToUser = true,
    bool isGroup = true,
  }) {
    final srcPhrase = isGroup ? 'Nhóm $targetName' : targetName;
    var generalText = summary.trim().isNotEmpty
        ? summary.trim()
        : voiceSummary.trim();
    if (generalText.isEmpty) {
      return isGroup
          ? '$srcPhrase vừa gửi một tài liệu mới.'
          : '$srcPhrase vừa gửi cho bạn một tài liệu mới.';
    }

    String stripFileNames(String raw) {
      var out = raw;
      final cleanName = fileName.trim();
      final dotIdx = cleanName.lastIndexOf('.');
      final baseName = dotIdx > 0 ? cleanName.substring(0, dotIdx) : cleanName;
      if (cleanName.isNotEmpty) {
        out = out.replaceAll(
          RegExp(RegExp.escape(cleanName), caseSensitive: false),
          'văn bản này',
        );
      }
      if (baseName.length >= 4) {
        out = out.replaceAll(
          RegExp(RegExp.escape(baseName), caseSensitive: false),
          'văn bản này',
        );
      }
      return out
          .replaceAll(
              RegExp(r'\b[\w\-]+\.(pdf|docx?|xlsx?|pptx?|csv|txt|zip|rar|jpe?g|png|webp)\b',
                  caseSensitive: false),
              'văn bản')
          .replaceAll(
              RegExp(r'^(file|tệp)\s*["“]?văn bản này["”]?\s*[:\-–]?\s*',
                  caseSensitive: false),
              '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }

    generalText = stripFileNames(generalText);
    final forYouItems = extractedTasks
        .map((e) => stripFileNames(e))
        .where((e) => e.isNotEmpty)
        .take(2)
        .toList();
    if (forYouItems.isEmpty && isRelevantToUser && keyPoints.isNotEmpty) {
      forYouItems.addAll(
        keyPoints.map((e) => stripFileNames(e)).where((e) => e.isNotEmpty).take(1),
      );
    }

    final cleanGeneral = _sanitizeVoiceText(generalText, allowReplyMention: false);
    if (cleanGeneral.isEmpty && forYouItems.isEmpty) {
      return '';
    }
    final parts = <String>[];
    if (cleanGeneral.isNotEmpty) {
      parts.add('$srcPhrase: $cleanGeneral');
    }
    if (forYouItems.isNotEmpty) {
      final cleanForYou = forYouItems
          .map((e) => _sanitizeVoiceText(e, allowReplyMention: false))
          .where((e) => e.isNotEmpty)
          .toList();
      if (cleanForYou.isNotEmpty) {
        parts.add('Việc của bạn: ${cleanForYou.join(". ")}');
      }
    }
    return parts.join('. ').replaceAll('..', '.').trim();
  }

  String _sanitizeVoiceText(
    String raw, {
    required bool allowReplyMention,
  }) {
    var out = raw.trim();
    if (out.isEmpty) return '';
    // Loại bỏ URL, thẻ media ngoặc vuông, tên tệp có phần mở rộng, mã số công văn dài dòng
    out = out
        .replaceAll(RegExp(r'https?://\S+', caseSensitive: false), '')
        .replaceAll(
            RegExp(r'\[(hình ảnh|ảnh|file|tệp|sticker|video|âm thanh|ghi âm|danh thiếp|vị trí)\]',
                caseSensitive: false),
            '')
        .replaceAll(
            RegExp(r'\b[\w\-.]+\.(pdf|docx?|xlsx?|pptx?|csv|txt|zip|rar|7z|jpe?g|png|webp|mp4|mov|mp3)\b',
                caseSensitive: false),
            '')
        .replaceAll(
            RegExp(r'\b(số\s*)?\d{1,5}\s*/\s*[A-ZĐ0-9\-]{2,20}\b',
                caseSensitive: false),
            '')
        .replaceAll(
            RegExp(r'\b(tệp|file|văn bản đính kèm)\s*["“]?[^"”.,;:]{2,60}["”]?',
                caseSensitive: false),
            '');

    // Khi KHÔNG bật tự trả lời: cắt bỏ mọi câu đề xuất/nội dung trả lời bị lọt vào
    if (!allowReplyMention) {
      out = out.replaceAll(
        RegExp(
          r'(đã trả lời|tin trả lời|nội dung trả lời|đề xuất trả lời|gợi ý trả lời|trả lời như sau)\s*[:\-–]?.*$',
          caseSensitive: false,
          dotAll: true,
        ),
        '',
      );
    }

    out = out
        .replaceAll(RegExp(r'[*_`#•▪►▸]+'), ' ')
        .replaceAll(RegExp(r'\s+([.,;:!?])'), r'$1')
        .replaceAll(RegExp(r'\.{2,}'), '.')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    // Bỏ qua nếu chỉ còn lời dẫn trống rỗng hoặc xã giao vô nghĩa
    final norm = LocalSearchService.normalizeVi(out)
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (norm.length < 10) return '';
    if (RegExp(
      r'^(ok|oke|okay|vang|da|da vang|cam on|thanks|da nhan|vua gui mot tai lieu moi|vua gui mot van ban|khong co noi dung|khong co gi moi)$',
    ).hasMatch(norm)) {
      return '';
    }
    return out;
  }

  String _buildIncomingVoiceLead(
    MonitoredTarget target,
    List<ZaloMessage> incoming,
  ) {
    final others = incoming
        .where((m) => !m.isSelf && m.text.trim().isNotEmpty)
        .toList();
    if (others.isEmpty) return '';
    final latest = others.last;
    var text = latest.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.length > 150) {
      text = '${text.substring(0, 150)}...';
    }
    if (target.isGroup) {
      final sender = latest.sender.trim();
      return sender.isNotEmpty
          ? 'Nhóm ${target.name}, $sender vừa nhắn: $text'
          : 'Nhóm ${target.name} vừa nhắn: $text';
    }
    return '${target.name} vừa nhắn: $text';
  }

  String _normalizeAssistantPronouns(String raw) {
    return raw
        .replaceAll(RegExp(r'\b(nhắn|gửi(?:\s+tin(?:\s+nhắn)?)?|báo|hỏi|nói)\s+cho\s+cháu\b', caseSensitive: false), r'$1 cho bạn')
        .replaceAll(RegExp(r'\b(gửi|nhắn)\s+tới\s+cháu\b', caseSensitive: false), r'$1 cho bạn')
        .replaceAll(RegExp(r'\bcủa\s+cháu\b', caseSensitive: false), 'của bạn');
  }

  Future<void> _dispatchSmartAlerts({
    required String targetName,
    required String summary,
    required String voiceSummary,
    required List<WorkTask> newTasks,
    required List<ReminderItem> newReminders,
    MonitorAlertLevel? alertLevel,
    bool isRelevantToUser = true,
    MessageImportance importance = MessageImportance.medium,
    String? fallbackSpoken,
    bool skipPhonePopup = false,
    String spokenReplySuffix = '',
  }) async {
    if (await PhoneZaloListenerService.instance.isNotificationsTempMuted()) {
      return;
    }
    // Chống thông báo liên tục: nếu người dùng vừa bấm "Đã đọc" cho hội thoại này
    // và không có việc gấp mới, hoặc nội dung tóm tắt vừa thông báo trong 5 phút qua -> bỏ qua.
    final nowAlert = DateTime.now();
    _recentSmartAlertAt.removeWhere((_, ts) => nowAlert.difference(ts).inMinutes > 5);
    final alertSig =
        '${targetName.trim().toLowerCase()}::${summary.trim().toLowerCase()}';
    if (_recentSmartAlertAt.containsKey(alertSig)) {
      return;
    }
    if (_reminderService.isTargetAcknowledged(targetName) &&
        newTasks.every((t) => t.priority != TaskPriority.high)) {
      return;
    }
    _recentSmartAlertAt[alertSig] = nowAlert;
    final matchedIdx = targets.indexWhere(
      (t) => t.name.toLowerCase() == targetName.toLowerCase(),
    );
    final matchedTarget = matchedIdx >= 0 ? targets[matchedIdx] : null;
    final isGrp = matchedTarget?.isGroup ?? true;
    final srcQuote = isGrp ? 'Nhóm "$targetName"' : '"$targetName"';
    final hasSpokenReplyPre = spokenReplySuffix.trim().isNotEmpty;
    if (settings.strictPersonalFilter &&
        !isRelevantToUser &&
        !hasSpokenReplyPre) {
      statusLog = '$srcQuote: tin không liên quan trực tiếp đến bạn (đã lọc bỏ khỏi thông báo).';
      notifyListeners();
      return;
    }
    final level = alertLevel ?? matchedTarget?.alertLevel ?? MonitorAlertLevel.phoneNotification;
    final targetSpeakEnabled =
        matchedTarget?.speakNotification ?? level.shouldSpeakVoice;
    final targetVoiceVolume =
        (matchedTarget?.voiceVolume ?? 0.8).clamp(0.1, 1.0);

    final urgentTasks =
        newTasks.where((t) => t.priority == TaskPriority.high).toList();
    final hasUrgentReminder = newReminders.any((r) => r.isUrgent);
    final effectiveImportance =
        (urgentTasks.isNotEmpty || hasUrgentReminder)
            ? MessageImportance.high
            : importance;

    final hasSpokenReply = spokenReplySuffix.trim().isNotEmpty;
    final threshold =
        matchedTarget?.minNotifyImportance ?? settings.minNotifyImportance;
    if (isGrp &&
        settings.strictPersonalFilter &&
        effectiveImportance == MessageImportance.low &&
        newTasks.isEmpty &&
        newReminders.isEmpty &&
        !hasSpokenReply) {
      statusLog =
          '$srcQuote: tin xã giao mức Thấp trong nhóm (đã tự động bỏ qua thông báo).';
      notifyListeners();
      return;
    }
    if (!threshold.allows(effectiveImportance) && !hasSpokenReply) {
      statusLog =
          '$srcQuote: tin mức ${effectiveImportance.shortLabel} (dưới ngưỡng "${threshold.shortLabel}", bỏ qua thông báo).';
      notifyListeners();
      return;
    }

    final allowReplySpoken =
        (matchedTarget?.autoReplyEnabled == true) && !settings.globalAutoReplyPaused;
    final cleanSummaryForVoice = _sanitizeVoiceText(
      summary,
      allowReplyMention: allowReplySpoken,
    );
    final defaultSpoken = (fallbackSpoken != null && fallbackSpoken.trim().isNotEmpty)
        ? fallbackSpoken.trim()
        : (cleanSummaryForVoice.isNotEmpty
            ? (isGrp
                ? 'Nhóm $targetName: $cleanSummaryForVoice'
                : '$targetName: $cleanSummaryForVoice')
            : '');
    final rawBaseSpoken = _normalizeAssistantPronouns(
      settings.smartVoiceSummaryEnabled && voiceSummary.trim().isNotEmpty
          ? voiceSummary.trim()
          : defaultSpoken,
    );
    var baseSpoken = _sanitizeVoiceText(
      rawBaseSpoken,
      allowReplyMention: false,
    );
    final cleanFallback = (fallbackSpoken ?? '').trim();
    if (baseSpoken.isEmpty ||
        RegExp(r'^(đã|tôi đã)\s+(tự động\s+)?trả lời', caseSensitive: false)
            .hasMatch(baseSpoken)) {
      baseSpoken = cleanFallback.isNotEmpty ? cleanFallback : defaultSpoken;
    }
    final cleanReplySuffix = allowReplySpoken ? spokenReplySuffix.trim() : '';
    final spoken = cleanReplySuffix.isNotEmpty
        ? (baseSpoken.isNotEmpty ? '$baseSpoken. $cleanReplySuffix' : cleanReplySuffix)
        : baseSpoken;

    if (spoken.isNotEmpty) {
      lastSmartVoiceSummary = spoken;
    }

    if (!level.shouldNotify && !targetSpeakEnabled) {
      return;
    }

    final allowVoice = spoken.isNotEmpty &&
        targetSpeakEnabled &&
        (settings.instantVoiceNotifyEnabled || settings.smartVoiceSummaryEnabled);

    if ((urgentTasks.isNotEmpty || hasUrgentReminder) &&
        settings.urgentRepeatThreeTimes &&
        (level == MonitorAlertLevel.soundAndVoice || targetSpeakEnabled)) {
      final urgentTitle = urgentTasks.isNotEmpty
          ? urgentTasks.first.title
          : 'Có việc gấp từ $targetName';
      await _reminderService.notifyUrgentThreeTimes(
        title: urgentTitle,
        body: summary,
        spokenText: spoken,
        sourceTarget: targetName,
        taskId: urgentTasks.isNotEmpty ? urgentTasks.first.id : null,
        repeatCount: settings.urgentRepeatCount,
            intervalMinutes: settings.urgentRepeatIntervalMinutes,
        speakVoice: allowVoice,
        speechRate: settings.ttsSpeechRate,
        voiceVolume: targetVoiceVolume,
      );
      return;
    }

    final notifTitle = effectiveImportance == MessageImportance.high
        ? '[Quan trọng] Tin mới từ $targetName'
        : 'Tin mới từ $targetName';

    await _reminderService.notifyInstantVoice(
      title: notifTitle,
      body: summary,
      spokenText: spoken,
      sourceTarget: targetName,
      speakNow: allowVoice,
      showPopup: !skipPhonePopup,
      speechRate: settings.ttsSpeechRate,
      voiceVolume: targetVoiceVolume,
    );
  }

  String _normalizeTargetTitle(String raw) {
    return raw
        .trim()
        .replaceAll(RegExp(r'\s*\(\d+[^)]*\)\s*$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .toLowerCase();
  }

  MonitoredTarget? _matchMonitoredTargetByTitle(String rawTitle) {
    final wanted = _normalizeTargetTitle(rawTitle);
    if (wanted.isEmpty) return null;
    for (final t in targets) {
      if (!t.isMonitored) continue;
      if (_normalizeTargetTitle(t.name) == wanted) return t;
    }
    for (final t in targets) {
      if (!t.isMonitored) continue;
      final tn = _normalizeTargetTitle(t.name);
      if (tn.length >= 2 &&
          (wanted.startsWith('$tn:') ||
              wanted.startsWith('$tn (') ||
              wanted.startsWith('$tn -') ||
              wanted.endsWith('@ $tn') ||
              wanted.endsWith(': $tn'))) {
        return t;
      }
    }
    return null;
  }

  bool _isRecentSelfEcho(String targetKey, String text) {
    final now = DateTime.now();
    _recentlySentReplies.removeWhere((_, ts) => now.difference(ts).inSeconds > 90);
    final normText = text.trim().toLowerCase();
    return _recentlySentReplies.containsKey('$targetKey|$normText');
  }

  void _recordSelfReplyEcho(String targetKey, String text) {
    _recentlySentReplies['$targetKey|${text.trim().toLowerCase()}'] = DateTime.now();
  }

  Future<void> _handlePhoneZaloNotification(PhoneZaloNotifEvent ev) async {
    if (!settings.phoneNotifListenerEnabled) return;

    if (ev.isPendingWebReply) {
      if (DateTime.now().difference(ev.timestamp).inMinutes > 5) return;
      final t = _matchMonitoredTargetByTitle(ev.title);
      final targetName = t?.name ?? ev.title.trim();
      final replyText = ev.text.trim();
      if (targetName.isEmpty || replyText.isEmpty) return;
      if (_webController != null) {
        if ((t?.zaloId.trim().isEmpty ?? true) &&
            activeChatTitle.toLowerCase() != targetName.toLowerCase()) {
          await _webController!.evaluateJavascript(
            source: ZaloJsBridge.buildOpenConversationCall(
              targetName,
              zaloId: t?.zaloId ?? '',
            ),
          );
          await Future.delayed(const Duration(milliseconds: 900));
        }
        _pendingWebReplyTarget = targetName;
        _pendingWebReplyText = replyText;
        _pendingWebReplyTrigger = ev.sender;
        _pendingWebReplyApi = ev.apiName.isNotEmpty
            ? '${ev.apiName} • Zalo Web (Dự phòng)'
            : 'Zalo Web (Dự phòng)';
        await _webController!.evaluateJavascript(
          source: ZaloJsBridge.buildSendRepliesQueueCall([
            {
              'replyText': replyText,
              'quoteMessageId': '',
              'quoteMessageText': '',
              'zaloId': t?.zaloId.trim() ?? '',
              'targetName': targetName,
            }
          ]),
        );
      } else {
        await logError(
          'Chưa gửi được trả lời nhanh (Nền)',
          'Thông báo Zalo từ "$targetName" không có nút Trả lời nhanh hoặc đã hết hạn. Nội dung AI soạn: "$replyText"',
          targetName: targetName,
        );
      }
      return;
    }

    var target = _matchMonitoredTargetByTitle(ev.title);
    if (target == null) {
      // Tự động thêm người/nhóm mới từ thông báo Zalo máy vào danh sách để chọn theo dõi ngay
      final cleanTitle = ev.title.trim();
      if (cleanTitle.isNotEmpty) {
        final normTitle = _normalizeTargetTitle(cleanTitle);
        final existsIdx = targets.indexWhere(
          (t) => _normalizeTargetTitle(t.name) == normTitle,
        );
        if (existsIdx < 0) {
          targets = [
            ...targets,
            MonitoredTarget(
              id: cleanTitle,
              name: cleanTitle,
              isGroup: ev.sender.isNotEmpty &&
                  _normalizeTargetTitle(ev.sender) != normTitle,
              isMonitored: false,
              lastMessagePreview: ev.text.trim(),
              unreadCount: 1,
            ),
          ];
          await _storage.saveTargets(targets);
          notifyListeners();
        } else {
          targets[existsIdx] = targets[existsIdx].copyWith(
            lastMessagePreview: ev.text.trim(),
            unreadCount: targets[existsIdx].unreadCount + 1,
          );
          await _storage.saveTargets(targets);
          notifyListeners();
        }
      }
      return;
    }

    final targetKey = target.name.toLowerCase();
    final now = DateTime.now();
    final rawItems = ev.messages.isNotEmpty
        ? ev.messages
        : (ev.text.trim().isNotEmpty
            ? [
                PhoneZaloMsgItem(
                  sender: ev.sender.isNotEmpty ? ev.sender : target.name,
                  text: ev.text.trim(),
                  timestamp: ev.timestamp,
                )
              ]
            : <PhoneZaloMsgItem>[]);
    if (rawItems.isEmpty) return;

    final newlyBuffered = <ZaloMessage>[];
    for (final item in rawItems) {
      final cleanText = item.text.trim();
      if (cleanText.isEmpty) continue;
      if (_isRecentSelfEcho(targetKey, cleanText)) continue;

      final dedupKey = '$targetKey|${cleanText.toLowerCase()}';
      final prevAt = _recentPhoneNotifAt[dedupKey];
      if (prevAt != null && now.difference(prevAt).inSeconds < 30) {
        continue;
      }
      _recentPhoneNotifAt[dedupKey] = now;

      final hh = item.timestamp.hour.toString().padLeft(2, '0');
      final mm = item.timestamp.minute.toString().padLeft(2, '0');
      final senderName = item.sender.isNotEmpty ? item.sender : target.name;
      final msg = ZaloMessage(
        id: 'pn_${item.timestamp.millisecondsSinceEpoch}_${cleanText.hashCode.abs()}',
        targetName: target.name,
        sender: senderName,
        text: cleanText,
        timeLabel: '$hh:$mm',
        isSelf: false,
        capturedAt: item.timestamp,
        attachments: const [],
      );

      final sig = MessageFilterService.contentSignature(msg);
      if (!_messageSignatures.add(sig)) continue;
      newlyBuffered.add(msg);
    }

    if (_recentPhoneNotifAt.length > 200) {
      _recentPhoneNotifAt.removeWhere((_, v) => now.difference(v).inMinutes > 5);
    }
    if (newlyBuffered.isEmpty) return;

    // v2.4.74: Chỉ lưu tin nhắn có ý nghĩa vào Vault, RAM và chỉ mục SQLite FTS4
    // (loại bỏ tin rác như "ok", "dạ", biểu cảm khỏi kho lịch sử lâu dài).
    final usefulPhoneMsgs =
        newlyBuffered.where(MessageFilterService.isUsefulMessage).toList();
    if (usefulPhoneMsgs.isNotEmpty && !target.disableMessageStorage) {
      unawaited(_vault.appendMessages(usefulPhoneMsgs));
      unawaited(_localSearch.indexMessages(usefulPhoneMsgs));
      unawaited(_maybeAutoLearnPersonaFromLocal(target));
      messages = [...messages, ...usefulPhoneMsgs];
      _trimMessagesBalanced();
      await _storage.saveMessages(messages);
    }
    if (target.isSharedSource && settings.pauseZaloWebForPhoneNotif) {
      final hasFileHint = newlyBuffered.any((m) {
        final low = m.text.toLowerCase();
        return low.contains('tập tin') ||
            low.contains('tệp') ||
            low.contains('file') ||
            low.contains('công văn') ||
            low.contains('văn bản') ||
            low.contains('tài liệu') ||
            low.contains('.pdf') ||
            low.contains('.doc') ||
            low.contains('.xls') ||
            low.contains('hình ảnh') ||
            low.contains('đã gửi ảnh');
      });
      if (hasFileHint) {
        unawaited(_scheduleWakeForSharedSource(target));
      }
    }

    // Gom tin nhắn liên tiếp trong 5 giây trước khi gọi AI để trả lời trọn ý & tiết kiệm API
    final buf = _phoneDebounceBuffers.putIfAbsent(targetKey, () => []);
    buf.addAll(newlyBuffered);
    _phoneLatestEventByTarget[targetKey] = ev;

    final waitMs = LocalQuickReplyService.isPotentialBurstStarter(ev.text) ? 3800 : 2500;
    _phoneDebounceTimers[targetKey]?.cancel();
    _phoneDebounceTimers[targetKey] =
        Timer(Duration(milliseconds: waitMs), () {
      unawaited(_flushPhoneNotifBatch(targetKey));
    });
    statusLog = 'Đang gom ${buf.length} tin Zalo máy từ "${target.name}"...';
    notifyListeners();
  }

  Future<void> _flushPhoneNotifBatch(String targetKey) async {
    _phoneDebounceTimers.remove(targetKey)?.cancel();
    if (_analyzingTargetKeys.contains(targetKey)) {
      _phoneDebounceTimers[targetKey] = Timer(const Duration(seconds: 3), () {
        unawaited(_flushPhoneNotifBatch(targetKey));
      });
      return;
    }

    final batch = List<ZaloMessage>.from(
      _phoneDebounceBuffers.remove(targetKey) ?? const [],
    );
    final latestEv = _phoneLatestEventByTarget.remove(targetKey);
    if (batch.isEmpty || latestEv == null) return;

    final targetIdx = targets.indexWhere(
      (t) => t.name.toLowerCase() == targetKey && t.isMonitored,
    );
    if (targetIdx < 0) return;
    final target = targets[targetIdx];

    if (!settings.hasConfiguredApi) {
      statusLog = 'Nhận ${batch.length} tin Zalo máy (${target.name}) nhưng chưa cấu hình API.';
      notifyListeners();
      return;
    }

    final now = DateTime.now();
    // Nếu Native Kotlin đã đảm nhận tự trả lời nền (màn hình khóa/màn hình chính),
    // Dart chỉ phân tích lịch hẹn/công việc và đồng bộ nhật ký để tránh trả lời trùng 2 lần.
    final effectivePhoneCooldown = target.autoReplyMode == AutoReplyMode.always
        ? settings.autoReplyCooldownSeconds.clamp(3, 5)
        : settings.autoReplyCooldownSeconds;
    final secsSinceLastPhoneReply = target.lastAutoReplyAt == null
        ? 9999
        : now.difference(target.lastAutoReplyAt!).inSeconds;
    if (!latestEv.handledByNative &&
        settings.lockScreenAutoReplyEnabled &&
        target.autoReplyEnabled &&
        secsSinceLastPhoneReply < effectivePhoneCooldown) {
      final waitSec = (effectivePhoneCooldown - secsSinceLastPhoneReply).clamp(1, 10);
      final retryBuf = _phoneDebounceBuffers.putIfAbsent(targetKey, () => <ZaloMessage>[]);
      retryBuf.insertAll(0, batch);
      _phoneDebounceTimers[targetKey]?.cancel();
      _phoneDebounceTimers[targetKey] = Timer(Duration(seconds: waitSec), () {
        unawaited(_flushPhoneNotifBatch(targetKey));
      });
      return;
    }
    final canAutoReply = !settings.globalAutoReplyPaused &&
        !latestEv.handledByNative &&
        settings.lockScreenAutoReplyEnabled &&
        target.autoReplyEnabled;

    // v2.4.74: Chặn gọi trùng API thứ 2 khi dịch vụ nền Kotlin đã tự trả lời
    // và tin nhắn chỉ là trao đổi ngắn/xã giao không chứa lịch hẹn hay tài liệu.
    if (latestEv.handledByNative &&
        !LocalSearchService.needsDeepAnalysisAfterNativeReply(batch)) {
      statusLog =
          'Nền đã trả lời "${target.name}" — bỏ qua lượt phân tích trùng để tiết kiệm API.';
      notifyListeners();
      return;
    }
    final recentTargetMsgs = messages
        .where((m) => m.targetName.toLowerCase() == targetKey)
        .toList();
    final localDecision = LocalQuickReplyService.evaluate(
      target: target,
      batch: batch,
      recentConversationMessages: recentTargetMsgs,
      canAutoReply: canAutoReply,
      userDisplayName: settings.userFullName,
    );
    if (localDecision.shouldSkipSilently) {
      statusLog =
          '${target.name}: ${localDecision.reason} (0-token, không gọi API).';
      notifyListeners();
      return;
    }
    if (localDecision.shouldReplyLocally) {
      final replyText = localDecision.replyText;
      final sent = await PhoneZaloListenerService.instance.sendQuickReply(
        key: latestEv.key,
        title: latestEv.title,
        text: replyText,
      );
      if (sent) {
        _recordSelfReplyEcho(targetKey, replyText);
        final idx = targets.indexWhere((t) => t.id == target.id);
        if (idx >= 0) {
          targets[idx] = targets[idx].copyWith(lastAutoReplyAt: DateTime.now());
          await _storage.saveTargets(targets);
        }
        final sentAt = DateTime.now();
        final selfMsg = ZaloMessage(
          id: 'self_local_${sentAt.millisecondsSinceEpoch}',
          targetName: target.name,
          sender: 'Tôi',
          text: replyText,
          timeLabel:
              '${sentAt.hour.toString().padLeft(2, '0')}:${sentAt.minute.toString().padLeft(2, '0')}',
          isSelf: true,
          capturedAt: sentAt,
        );
        if (!target.disableMessageStorage) {
          if (!target.disableMessageStorage) {
            unawaited(_vault.appendMessages([selfMsg]));
            unawaited(_localSearch.indexMessages([selfMsg]));
            messages = [...messages, selfMsg];
            _trimMessagesBalanced();
            await _storage.saveMessages(messages);
          }
        }
        final triggerSummary = batch
            .map((m) => '${m.sender}: ${m.text}')
            .take(3)
            .join(' | ');
        await logAutoReply(
          targetName: target.name,
          replyText: replyText,
          triggerSummary: triggerSummary,
          usedApiName: 'Local 0-Token • Zalo ĐT',
        );
        statusLog =
            'Đã trả lời nhanh 0-token cho "${target.name}": $replyText';
        notifyListeners();
        return;
      }
    }

    final batchIds = batch.map((m) => m.id).toSet();
    final pnQueryText = batch.map((m) => '${m.sender} ${m.text}').join(' ');
    final contextMessages = await _buildTwoTierContextMessages(
      targetName: target.name,
      queryText: pnQueryText,
      excludeIds: batchIds,
    );
    final pnSessionSummaries =
        (await _localSearch.getRecentSessionSummaries(target.name, limit: 3))
            .join('\n');
    final contextFiles = fileAnalyses
        .where((f) => f.sourceTarget.toLowerCase() == targetKey)
        .take(5)
        .toList();

    _analyzingTargetKeys.add(targetKey);
    isAnalyzing = _analyzingTargetKeys.isNotEmpty;
    statusLog = 'AI đang phân tích ${batch.length} tin Zalo máy từ "${target.name}"...';
    notifyListeners();

    try {
      final sharedBundle = await _buildSharedSourceBundleForTarget(
        target,
        incomingMessages: batch,
      );
      final result = await _ai.analyzeMessages(
        settings: settings,
        targetName: target.name,
        isGroup: target.isGroup,
        memberCount: target.memberCount,
        messages: batch,
        unansweredMessages: batch,
        generateAutoReply: canAutoReply,
        autoReplyInstruction: target.autoReplyPrompt,
        myRoleNote: target.myRoleNote,
        aiPersonaNotes: target.aiPersonaNotes,
        memberAddressingRules: target.memberAddressingRules,
        targetKnowledgeFiles: target.knowledgeFiles,
        autoReplyMode: target.autoReplyMode,
        contextMessages: contextMessages,
        contextFiles: contextFiles,
        sharedSourceContext: sharedBundle.contextText,
        sessionSummariesContext: pnSessionSummaries,
      );
      if (!target.disableMessageStorage) unawaited(
        _localSearch.saveSessionSummary(
          targetName: target.name,
          summary: result.summary,
          keyPoints: [
            ...result.tasks.map((t) => t.title),
            ...result.reminders.map((r) => r.title),
          ],
          msgCount: batch.length,
        ),
      );

      if (target.alertLevel.shouldAnalyzeAndSchedule && result.tasks.isNotEmpty) {
        await _mergeExtractedTasks(result.tasks);
      }
      if (target.alertLevel.shouldAnalyzeAndSchedule &&
          result.reminders.isNotEmpty) {
        await _mergeExtractedReminders(result.reminders);
      }

      final phoneReplies = result.suggestedReplies.isNotEmpty
          ? result.suggestedReplies
          : ((result.suggestedReply != null &&
                  result.suggestedReply!.trim().isNotEmpty)
              ? [AiReplyItem(replyText: result.suggestedReply!.trim())]
              : <AiReplyItem>[]);

      final holdPhoneUnknown = _shouldHoldForUnknownMember(target, batch);
      final holdPhonePromise = _isEmptyPromiseGroupReply(target, phoneReplies);
      if (canAutoReply && phoneReplies.isNotEmpty && holdPhoneUnknown) {
        statusLog =
            'Đã giữ lại gợi ý trả lời trong "${target.name}" vì chưa rõ xưng hô người nhắn: ${phoneReplies.first.replyText.trim()}';
        notifyListeners();
      } else if (canAutoReply && phoneReplies.isNotEmpty && holdPhonePromise) {
        statusLog =
            'Đã giữ lại câu trả lời mang tính hứa hẹn trong "${target.name}" để bạn tự xử lý: ${phoneReplies.first.replyText.trim()}';
        notifyListeners();
      }
      if (!canAutoReply &&
          latestEv.handledByNative &&
          target.autoReplyEnabled &&
          sharedBundle.shareableFiles.isNotEmpty) {
        unawaited(_sendAttachedFilesForReplies(
          target,
          phoneReplies,
          sharedBundle.shareableFiles,
          incomingMessages: batch,
        ));
      }
      if (canAutoReply &&
          phoneReplies.isNotEmpty &&
          !holdPhoneUnknown &&
          !holdPhonePromise) {
        final replyText = phoneReplies.length == 1
            ? phoneReplies.first.replyText.trim()
            : phoneReplies.map((r) {
                if (r.quoteMessageText.trim().isNotEmpty) {
                  final q = r.quoteMessageText.trim();
                  final shortQ = q.length > 40 ? '${q.substring(0, 40)}...' : q;
                  return '↩ "$shortQ": ${r.replyText.trim()}';
                }
                return r.replyText.trim();
              }).join('\n');

        final sent = await PhoneZaloListenerService.instance.sendQuickReply(
          key: latestEv.key,
          title: latestEv.title,
          text: replyText,
        );
        await _dispatchSmartAlerts(
          targetName: target.name,
          summary: result.summary,
          voiceSummary: result.voiceSummary,
          fallbackSpoken: _buildIncomingVoiceLead(target, batch),
          newTasks: result.tasks,
          newReminders: result.reminders,
          alertLevel: target.alertLevel,
          isRelevantToUser: result.isRelevantToUser,
          importance: result.importance,
          skipPhonePopup: sent || _webController != null,
          spokenReplySuffix: (sent || _webController != null)
              ? 'Đã trả lời ${target.name}: $replyText'
              : '',
        );
        if (sent) {
          _recordSelfReplyEcho(targetKey, replyText);
          final idx = targets.indexWhere((t) => t.id == target.id);
          if (idx >= 0) {
            targets[idx] = targets[idx].copyWith(lastAutoReplyAt: DateTime.now());
            await _storage.saveTargets(targets);
          }
          final sentAt = DateTime.now();
          final selfMsg = ZaloMessage(
            id: 'self_pn_${sentAt.millisecondsSinceEpoch}',
            targetName: target.name,
            sender: 'Tôi',
            text: replyText,
            timeLabel:
                '${sentAt.hour.toString().padLeft(2, '0')}:${sentAt.minute.toString().padLeft(2, '0')}',
            isSelf: true,
            capturedAt: sentAt,
          );
          unawaited(_vault.appendMessages([selfMsg]));
          unawaited(_localSearch.indexMessages([selfMsg]));
          messages = [...messages, selfMsg];
          _trimMessagesBalanced();
          await _storage.saveMessages(messages);
          final triggerSummary = batch
              .map((m) => '${m.sender}: ${m.text}')
              .take(3)
              .join(' | ');
          await logAutoReply(
            targetName: target.name,
            replyText: replyText,
            triggerSummary: triggerSummary,
            usedApiName: '${result.usedApiName} • Zalo ĐT',
          );
          statusLog = 'Đã tự trả lời qua Zalo máy cho "${target.name}".';
          if (sharedBundle.shareableFiles.isNotEmpty) {
            unawaited(_sendAttachedFilesForReplies(
              target,
              phoneReplies,
              sharedBundle.shareableFiles,
              incomingMessages: batch,
            ));
          }
        } else if (_webController != null) {
          if (target.zaloId.trim().isEmpty &&
              activeChatTitle.toLowerCase() != target.name.toLowerCase()) {
            await _webController!.evaluateJavascript(
              source: ZaloJsBridge.buildOpenConversationCall(
                target.name,
                zaloId: target.zaloId,
              ),
            );
            await Future.delayed(const Duration(milliseconds: 900));
          }
          final triggerSummary = batch
              .map((m) => '${m.sender}: ${m.text}')
              .take(3)
              .join(' | ');
          _pendingWebReplyTarget = target.name;
          _pendingWebReplyText = replyText;
          _pendingWebReplyTrigger = triggerSummary;
          _pendingWebReplyApi = '${result.usedApiName} • Zalo Web (Dự phòng)';
          await _webController!.evaluateJavascript(
            source: ZaloJsBridge.buildSendRepliesQueueCall([
              {
                'replyText': replyText,
                'quoteMessageId': '',
                'quoteMessageText': '',
                'zaloId': target.zaloId.trim(),
                'targetName': target.name,
              }
            ]),
          );
          statusLog =
              'Thông báo Zalo hết hạn, đã chuyển sang gửi qua Zalo Web cho "${target.name}".';
          if (sharedBundle.shareableFiles.isNotEmpty) {
            unawaited(_sendAttachedFilesForReplies(
              target,
              phoneReplies,
              sharedBundle.shareableFiles,
              incomingMessages: batch,
            ));
          }
        } else {
          await logError(
            'Chưa gửi được trả lời nhanh qua Zalo máy',
            'Thông báo Zalo từ "${target.name}" không có nút Trả lời nhanh hoặc đã hết hạn. Nội dung AI soạn: "$replyText"',
            targetName: target.name,
          );
        }
      } else {
        await _dispatchSmartAlerts(
          targetName: target.name,
          summary: result.summary,
          voiceSummary: result.voiceSummary,
          newTasks: result.tasks,
          newReminders: result.reminders,
          alertLevel: target.alertLevel,
          isRelevantToUser: result.isRelevantToUser,
          importance: result.importance,
        );
        statusLog =
            'Đã xử lý ${batch.length} tin Zalo máy "${target.name}" (${result.usedApiName}): +${result.tasks.length} việc, +${result.reminders.length} hẹn.';
      }
    } catch (e) {
      statusLog = 'Lỗi phân tích tin Zalo máy: $e';
      await logError(
        'Lỗi phân tích AI (Zalo máy)',
        '$e',
        targetName: target.name,
      );
    } finally {
      _analyzingTargetKeys.remove(targetKey);
      isAnalyzing = _analyzingTargetKeys.isNotEmpty;
      unawaited(drainNativeReplyLogs());
      notifyListeners();
    }
  }

  bool _isRealAnalyzableAttachment(ZaloAttachment att) {
    final name = att.name.trim();
    if (name.isEmpty || name.length > 140) return false;
    final lowName = name.toLowerCase();
    if (lowName.contains('http://') || lowName.contains('https://')) {
      return false;
    }
    final lowUrl = att.url.trim().toLowerCase();
    if (lowUrl.contains('shopee.vn') ||
        lowUrl.contains('lazada.') ||
        lowUrl.contains('tiki.vn') ||
        lowUrl.contains('tiktok.com') ||
        lowUrl.contains('facebook.com') ||
        lowUrl.contains('youtube.com') ||
        lowUrl.contains('youtu.be')) {
      return false;
    }
    final validExt = RegExp(
      r'\.(pdf|docx?|xlsx?|pptx?|csv|tsv|txt|rtf|md|json|xml|png|jpe?g|webp)$',
      caseSensitive: false,
    );
    return validExt.hasMatch(name);
  }

  Future<void> _processActiveChat(
    String rawTargetName,
    List<dynamic> rawMsgs, {
    String avatarUrl = '',
    bool isBackgroundRamScan = false,
  }) async {
    var targetName = rawTargetName;
    if (!isBackgroundRamScan) {
      activeChatTitle = targetName;
    }
    if (targetName.isEmpty) {
      notifyListeners();
      return;
    }

    var targetIndex = targets.indexWhere(
      (t) => t.name.toLowerCase() == targetName.toLowerCase(),
    );
    if (targetIndex >= 0 &&
        avatarUrl.isNotEmpty &&
        targets[targetIndex].avatarUrl != avatarUrl) {
      targets[targetIndex] =
          targets[targetIndex].copyWith(avatarUrl: avatarUrl);
      await _storage.saveTargets(targets);
      notifyListeners();
    }
    if (targetIndex == -1 &&
        (targetName.endsWith('...') || targetName.endsWith('…'))) {
      final prefix = targetName
          .replaceAll(RegExp(r'(\.{2,}|…)$'), '')
          .trim()
          .toLowerCase();
      if (prefix.length >= 3) {
        final matches = <int>[];
        for (var i = 0; i < targets.length; i++) {
          if (targets[i].isMonitored &&
              targets[i].name.toLowerCase().startsWith(prefix)) {
            matches.add(i);
          }
        }
        if (matches.length == 1) {
          targetIndex = matches.first;
          targetName = targets[targetIndex].name;
          activeChatTitle = targetName;
        }
      }
    }
    if (targetIndex == -1 || !targets[targetIndex].isMonitored) {
      notifyListeners();
      return;
    }

    final target = targets[targetIndex];
    _pendingAutoOpenKeys.remove(target.name.toLowerCase());
    final now = DateTime.now();
    final allScreenMessages = <ZaloMessage>[];
    final staleMessageIds = <String>{};
    for (final raw in rawMsgs) {
      if (raw is! Map<String, dynamic>) continue;
      final id = (raw['id'] as String? ?? '').trim();
      if (id.isEmpty) continue;
      final rawSentMs = raw['sentAtMs'];
      DateTime msgTime = now;
      if (rawSentMs is num && rawSentMs > 1000000000000) {
        msgTime = DateTime.fromMillisecondsSinceEpoch(rawSentMs.toInt());
        if (now.difference(msgTime).inMinutes > 20) {
          staleMessageIds.add(id);
        }
      }
      final parsedMsg = ZaloMessage.fromJson({
        ...raw,
        'targetName': targetName,
        'capturedAt': msgTime.toIso8601String(),
      });
      allScreenMessages.add(MessageFilterService.sanitizeMessage(parsedMsg));
    }

    var lastSelfIndex = -1;
    for (var i = 0; i < allScreenMessages.length; i++) {
      if (allScreenMessages[i].isSelf) {
        lastSelfIndex = i;
      }
    }
    final lastScreenIsSelf =
        allScreenMessages.isNotEmpty && allScreenMessages.last.isSelf;

    final newMessages = <ZaloMessage>[];
    final unansweredNewIncoming = <ZaloMessage>[];

    for (var i = 0; i < allScreenMessages.length; i++) {
      final msg = allScreenMessages[i];
      final uniqueKey = '$targetName::${msg.id}';
      if (_processedMessageIds.contains(uniqueKey)) continue;

      _processedMessageIds.add(uniqueKey);
      final isStaleMsg = staleMessageIds.contains(msg.id);
      final isEligibleForReply = !lastScreenIsSelf &&
          i > lastSelfIndex &&
          !msg.isSelf &&
          !isStaleMsg;
      if (isEligibleForReply &&
          (msg.text.trim().isNotEmpty || msg.attachments.isNotEmpty)) {
        unansweredNewIncoming.add(msg);
      }
      if (!MessageFilterService.isUsefulMessage(msg)) {
        continue;
      }
      final sig = MessageFilterService.contentSignature(msg);
      if (_messageSignatures.contains(sig)) {
        continue;
      }
      _messageSignatures.add(sig);
      newMessages.add(msg);

      // Không tự tải/phân tích/tự trả lời tệp do chính mình gửi
      if (msg.isSelf) continue;

      for (final att in msg.attachments) {
        if (!_isRealAnalyzableAttachment(att)) continue;
        final fileKey = '$targetName::${att.name}';
        if (_processedFileKeys.contains(fileKey)) continue;
        _processedFileKeys.add(fileKey);
        if (att.url.isNotEmpty) {
          unawaited(
            _fetchAttachmentSmart(
              url: att.url,
              fileName: att.name,
              targetName: targetName,
              sender: msg.sender,
              mimeHint: att.mimeType,
              allowAutoReply: isEligibleForReply,
            ),
          );
        } else if (isEligibleForReply &&
            _webController != null &&
            !att.name.toLowerCase().endsWith('.jpg') &&
            !att.name.toLowerCase().endsWith('.png')) {
          unawaited(
            _webController!.evaluateJavascript(
              source: ZaloJsBridge.buildClickFileDownloadCall(att.name),
            ),
          );
        }
      }
    }

    final targetKeyLow = target.name.toLowerCase();
    final pendingDeferred = _deferredReplyMessages.remove(targetKeyLow);
    if (!lastScreenIsSelf &&
        pendingDeferred != null &&
        pendingDeferred.isNotEmpty) {
      final existingIds = unansweredNewIncoming.map((m) => m.id).toSet();
      for (final dm in pendingDeferred) {
        if (!dm.isSelf &&
            !existingIds.contains(dm.id) &&
            now.difference(dm.capturedAt).inMinutes <= 20) {
          unansweredNewIncoming.insert(0, dm);
        }
      }
    }

    final batchForAi = newMessages.isNotEmpty
        ? newMessages
        : (target.autoReplyEnabled ? unansweredNewIncoming : <ZaloMessage>[]);
    final newSelfMsgs = newMessages.where((m) => m.isSelf).toList();
    if (newSelfMsgs.isNotEmpty) {
      unawaited(_processSelfMessagesForFollowUp(targetName, newSelfMsgs));
    }
    if (newMessages.isEmpty && batchForAi.isEmpty) {
      notifyListeners();
      return;
    }

    if (newMessages.isNotEmpty &&
        settings.offlineSttEnabled &&
        OfflineSttService.instance.isModelReadySync) {
      await _enrichMessagesWithOfflineStt(newMessages);
    }
    if (newMessages.isNotEmpty && settings.autoInspectLinks) {
      await _enrichMessagesWithWebLinks(newMessages);
    }

    if (newMessages.isNotEmpty && !target.disableMessageStorage) {
      unawaited(_vault.appendMessages(newMessages));
      unawaited(_localSearch.indexMessages(newMessages));
      unawaited(_maybeAutoLearnPersonaFromLocal(target));
      messages = [...messages, ...newMessages];
      _trimMessagesBalanced();
      await _storage.saveMessages(messages);
    }

    targets[targetIndex] = target.copyWith(
      lastScannedAt: DateTime.now(),
      unreadCount: 0,
    );
    await _storage.saveTargets(targets);

    if (!target.alertLevel.shouldAnalyzeAndSchedule && !target.autoReplyEnabled) {
      statusLog =
          'Đã lưu ${newMessages.length} tin hữu ích từ "$targetName" (chế độ chỉ theo dõi).';
      notifyListeners();
      return;
    }

    if (!settings.hasConfiguredApi) {
      statusLog =
          'Đã thu thập ${batchForAi.length} tin mới từ "$targetName" (chưa có API Key đang bật).';
      notifyListeners();
      return;
    }

    // Gom tin nhắn đến liên tiếp trong 4 giây trước khi gọi AI (tránh trả lời vội tin 1 khi người gửi đang gõ tin 2)
    if (unansweredNewIncoming.isNotEmpty &&
        target.autoReplyEnabled &&
        !settings.globalAutoReplyPaused) {
      final buf = _webDebounceBuffers.putIfAbsent(targetKeyLow, () => <ZaloMessage>[]);
      final bufIds = buf.map((m) => m.id).toSet();
      for (final um in unansweredNewIncoming) {
        if (!bufIds.contains(um.id)) buf.add(um);
      }
      _webDebounceAllScreen[targetKeyLow] = List<ZaloMessage>.from(allScreenMessages);
      _webDebounceBgFlag[targetKeyLow] = isBackgroundRamScan;
      _webDebounceTimers[targetKeyLow]?.cancel();
      statusLog =
          'Đang gom ${buf.length} tin nhắn mới từ "$targetName" (đợi 4s để trả lời trọn ý)...';
      notifyListeners();
      _webDebounceTimers[targetKeyLow] = Timer(const Duration(seconds: 4), () {
        unawaited(_flushWebDebouncedChat(targetName));
      });
      return;
    }

    await _runWebAiAnalysis(
      targetName: targetName,
      batchForAi: batchForAi,
      unansweredNewIncoming: unansweredNewIncoming,
      allScreenMessages: allScreenMessages,
      isBackgroundRamScan: isBackgroundRamScan,
    );
  }

  Future<void> _flushWebDebouncedChat(String targetName) async {
    final targetKeyLow = targetName.toLowerCase();
    _webDebounceTimers.remove(targetKeyLow);
    final buffered = _webDebounceBuffers.remove(targetKeyLow) ?? <ZaloMessage>[];
    final allScreen = _webDebounceAllScreen.remove(targetKeyLow) ?? <ZaloMessage>[];
    final isBg = _webDebounceBgFlag.remove(targetKeyLow) ?? true;
    if (buffered.isEmpty) return;

    // Nếu AI đang phân tích cuộc trò chuyện này, đẩy vào hàng đợi deferred để xử lý ngay sau đó
    if (_analyzingTargetKeys.contains(targetKeyLow)) {
      final q = _deferredReplyMessages.putIfAbsent(targetKeyLow, () => <ZaloMessage>[]);
      final qIds = q.map((m) => m.id).toSet();
      for (final m in buffered) {
        if (!qIds.contains(m.id)) q.add(m);
      }
      _deferredReplyTimers[targetKeyLow]?.cancel();
      _deferredReplyTimers[targetKeyLow] = Timer(const Duration(seconds: 4), () {
        unawaited(_flushWebDebouncedChat(targetName));
      });
      return;
    }

    await _runWebAiAnalysis(
      targetName: targetName,
      batchForAi: buffered,
      unansweredNewIncoming: buffered,
      allScreenMessages: allScreen,
      isBackgroundRamScan: isBg,
    );
  }

  Future<void> _runWebAiAnalysis({
    required String targetName,
    required List<ZaloMessage> batchForAi,
    required List<ZaloMessage> unansweredNewIncoming,
    required List<ZaloMessage> allScreenMessages,
    required bool isBackgroundRamScan,
  }) async {
    final targetKeyLow = targetName.toLowerCase();
    final targetIndex = targets.indexWhere(
      (t) => t.name.toLowerCase() == targetKeyLow,
    );
    if (targetIndex == -1) return;
    final target = targets[targetIndex];
    _analyzingTargetKeys.add(targetKeyLow);

    final lastScreenIsSelf =
        allScreenMessages.isNotEmpty && allScreenMessages.last.isSelf;
    final hasIncomingFromOthers =
        !lastScreenIsSelf && unansweredNewIncoming.isNotEmpty;
    final effectiveCooldown = target.autoReplyMode == AutoReplyMode.always
        ? settings.autoReplyCooldownSeconds.clamp(3, 5)
        : settings.autoReplyCooldownSeconds;
    final secsSinceReply = target.lastAutoReplyAt == null
        ? 9999
        : DateTime.now().difference(target.lastAutoReplyAt!).inSeconds;
    final inCooldown = target.autoReplyEnabled &&
        hasIncomingFromOthers &&
        secsSinceReply < effectiveCooldown;

    if (inCooldown) {
      final waitSec = (effectiveCooldown - secsSinceReply + 1).clamp(2, 15);
      final q = _deferredReplyMessages.putIfAbsent(targetKeyLow, () => <ZaloMessage>[]);
      final qIds = q.map((m) => m.id).toSet();
      for (final um in unansweredNewIncoming) {
        if (!qIds.contains(um.id)) q.add(um);
      }
      _deferredReplyTimers[targetKeyLow]?.cancel();
      _deferredReplyTimers[targetKeyLow] = Timer(Duration(seconds: waitSec), () {
        final wc = _webController;
        if (wc == null) return;
        if (target.zaloId.trim().isNotEmpty) {
          unawaited(wc.evaluateJavascript(
            source: ZaloJsBridge.buildScanMonitoredBackgroundCall([
              {
                'zaloId': target.zaloId.trim(),
                'name': target.name,
                'isGroup': target.isGroup,
              }
            ]),
          ));
        } else {
          unawaited(wc.evaluateJavascript(
            source: 'window.__zaloWatchScanActiveChat();',
          ));
        }
      });
    }

    final canAutoReply = !settings.globalAutoReplyPaused &&
        target.autoReplyEnabled &&
        hasIncomingFromOthers &&
        !inCooldown;

    if (hasIncomingFromOthers && unansweredNewIncoming.isNotEmpty) {
      final recentWebMsgs = messages
          .where((m) => m.targetName.toLowerCase() == targetName.toLowerCase())
          .toList();
      final webLocalDecision = LocalQuickReplyService.evaluate(
        target: target,
        batch: unansweredNewIncoming,
        recentConversationMessages: recentWebMsgs,
        canAutoReply: canAutoReply,
        userDisplayName: settings.userFullName,
      );
      if (webLocalDecision.shouldSkipSilently) {
        statusLog =
            '$targetName: ${webLocalDecision.reason} (0-token, không gọi API).';
        notifyListeners();
        return;
      }
      if (webLocalDecision.shouldReplyLocally && canAutoReply) {
        final replyText = webLocalDecision.replyText;
        final triggerPreview = unansweredNewIncoming
            .map((m) => '${m.sender}: ${m.text}')
            .take(2)
            .join(' | ');
        var sentFast = false;
        if (settings.phoneNotifListenerEnabled) {
          sentFast = await PhoneZaloListenerService.instance.sendQuickReply(
            key: '',
            title: targetName,
            text: replyText,
          );
        }
        if (sentFast) {
          targets[targetIndex] = targets[targetIndex].copyWith(
            lastAutoReplyAt: DateTime.now(),
          );
          await _storage.saveTargets(targets);
          await logAutoReply(
            targetName: targetName,
            replyText: replyText,
            triggerSummary: triggerPreview,
            usedApiName: 'Local 0-Token • Zalo ĐT',
          );
          statusLog = 'Đã trả lời nhanh 0-token cho "$targetName": $replyText';
          notifyListeners();
          return;
        } else if (_webController != null) {
          _pendingWebReplyTarget = targetName;
          _pendingWebReplyText = replyText;
          _pendingWebReplyTrigger = triggerPreview;
          _pendingWebReplyApi = 'Local 0-Token • Zalo Web';
          await _webController!.evaluateJavascript(
            source: ZaloJsBridge.buildSendReplyCall(replyText),
          );
          statusLog = 'Đang gửi trả lời nhanh 0-token cho "$targetName"...';
          notifyListeners();
          return;
        }
      }
    }

    isAnalyzing = true;
    statusLog =
        'AI đang phân tích ${batchForAi.length} tin nhắn từ "$targetName"...';
    notifyListeners();

    try {
      final newIdSet = batchForAi.map((m) => m.id).toSet();
      final loadAllContext = target.contextMessageCount < 0;
      final shouldLoadContext = loadAllContext || target.contextMessageCount > 0;
      final priorUseful = shouldLoadContext
          ? messages
              .where((m) =>
                  m.targetName.toLowerCase() == targetName.toLowerCase() &&
                  !newIdSet.contains(m.id))
              .toList()
          : <ZaloMessage>[];
      final webQueryText = (unansweredNewIncoming.isNotEmpty
              ? unansweredNewIncoming
              : batchForAi)
          .map((m) => '${m.sender} ${m.text}')
          .join(' ');
      final contextMessages = loadAllContext
          ? priorUseful
          : await _buildTwoTierContextMessages(
              targetName: targetName,
              queryText: webQueryText,
              excludeIds: batchForAi.map((m) => m.id).toSet(),
            );
      final webSessionSummaries =
          (await _localSearch.getRecentSessionSummaries(targetName, limit: 3))
              .join('\n');
      final groupFiles = shouldLoadContext
          ? fileAnalyses
              .where((f) =>
                  f.sourceTarget.toLowerCase() == targetName.toLowerCase())
              .toList()
          : <FileAnalysis>[];
      final contextFiles =
          loadAllContext ? groupFiles : groupFiles.take(5).toList();

      final sharedBundle = await _buildSharedSourceBundleForTarget(
        target,
        incomingMessages: unansweredNewIncoming.isNotEmpty
            ? unansweredNewIncoming
            : batchForAi,
      );
      final result = await _ai.analyzeMessages(
        settings: settings,
        targetName: targetName,
        isGroup: target.isGroup,
        memberCount: target.memberCount,
        messages: batchForAi,
        unansweredMessages: unansweredNewIncoming,
        generateAutoReply: canAutoReply,
        autoReplyInstruction: target.autoReplyPrompt,
        myRoleNote: target.myRoleNote,
        aiPersonaNotes: target.aiPersonaNotes,
        memberAddressingRules: target.memberAddressingRules,
        targetKnowledgeFiles: target.knowledgeFiles,
        autoReplyMode: target.autoReplyMode,
        contextMessages: contextMessages,
        contextFiles: contextFiles,
        sharedSourceContext: sharedBundle.contextText,
        sessionSummariesContext: webSessionSummaries,
      );
      if (!target.disableMessageStorage) unawaited(
        _localSearch.saveSessionSummary(
          targetName: targetName,
          summary: result.summary,
          keyPoints: [
            ...result.tasks.map((t) => t.title),
            ...result.reminders.map((r) => r.title),
          ],
          msgCount: batchForAi.length,
        ),
      );

      if (target.alertLevel.shouldAnalyzeAndSchedule && result.tasks.isNotEmpty) {
        await _mergeExtractedTasks(result.tasks);
      }
      if (target.alertLevel.shouldAnalyzeAndSchedule && result.reminders.isNotEmpty) {
        await _mergeExtractedReminders(result.reminders);
      }

      final repliesToSend = result.suggestedReplies.isNotEmpty
          ? result.suggestedReplies
          : ((result.suggestedReply != null &&
                  result.suggestedReply!.trim().isNotEmpty)
              ? [AiReplyItem(replyText: result.suggestedReply!.trim())]
              : <AiReplyItem>[]);
      unawaited(_learnMemberRulesIncrementally(target, batchForAi));
      final holdWebUnknown = _shouldHoldForUnknownMember(target, batchForAi);
      final holdWebPromise = _isEmptyPromiseGroupReply(target, repliesToSend);
      if (canAutoReply && repliesToSend.isNotEmpty && holdWebUnknown) {
        statusLog =
            'Đã giữ lại gợi ý trả lời trong "$targetName" vì chưa rõ xưng hô người nhắn: ${repliesToSend.first.replyText.trim()}';
      } else if (canAutoReply && repliesToSend.isNotEmpty && holdWebPromise) {
        statusLog =
            'Đã giữ lại câu trả lời mang tính hứa hẹn trong "$targetName" để bạn tự xử lý: ${repliesToSend.first.replyText.trim()}';
      }
      final willSendAutoReply = canAutoReply &&
          repliesToSend.isNotEmpty &&
          !holdWebUnknown &&
          !holdWebPromise;

      if (hasIncomingFromOthers) {
        final combinedReplySpoken = willSendAutoReply
            ? 'Đã trả lời $targetName: ${repliesToSend.map((r) => r.replyText.trim()).join(". ")}'
            : '';
        await _dispatchSmartAlerts(
          targetName: targetName,
          summary: result.summary,
          voiceSummary: result.voiceSummary,
          fallbackSpoken: _buildIncomingVoiceLead(
            target,
            unansweredNewIncoming.isNotEmpty ? unansweredNewIncoming : batchForAi,
          ),
          newTasks: result.tasks,
          newReminders: result.reminders,
          alertLevel: target.alertLevel,
          isRelevantToUser: result.isRelevantToUser,
          importance: result.importance,
          skipPhonePopup: willSendAutoReply,
          spokenReplySuffix: combinedReplySpoken,
        );
      }

      if (willSendAutoReply) {
        final triggerPreview = unansweredNewIncoming
            .map((m) => '${m.sender}: ${m.text}')
            .take(2)
            .join(' | ');

        final isSinglePlainReply = repliesToSend.length == 1 &&
            repliesToSend.first.quoteMessageId.isEmpty;

        var sentViaPhoneNotif = false;
        final webActiveOnScreen = _webController != null &&
            !isAppInBackground &&
            !settings.pauseZaloWebForPhoneNotif;
        if (!webActiveOnScreen &&
            isSinglePlainReply &&
            settings.phoneNotifListenerEnabled) {
          sentViaPhoneNotif =
              await PhoneZaloListenerService.instance.sendQuickReply(
            key: '',
            title: targetName,
            text: repliesToSend.first.replyText.trim(),
          );
        }

        if (sentViaPhoneNotif) {
          targets[targetIndex] = targets[targetIndex].copyWith(
            lastAutoReplyAt: DateTime.now(),
          );
          await _storage.saveTargets(targets);
          unawaited(logAutoReply(
            targetName: targetName,
            replyText: repliesToSend.first.replyText.trim(),
            triggerSummary: triggerPreview,
            usedApiName: '${result.usedApiName} • Zalo ĐT',
          ));
        } else {
          if (isBackgroundRamScan &&
              target.zaloId.trim().isEmpty &&
              activeChatTitle.toLowerCase() != targetName.toLowerCase() &&
              _webController != null) {
            await _webController!.evaluateJavascript(
              source: ZaloJsBridge.buildOpenConversationCall(
                targetName,
                zaloId: target.zaloId,
              ),
            );
            await Future.delayed(const Duration(milliseconds: 900));
          }
          _pendingWebReplyTarget = targetName;
          _pendingWebReplyText = repliesToSend.first.replyText.trim();
          _pendingWebReplyTrigger = triggerPreview;
          _pendingWebReplyApi = '${result.usedApiName} • Zalo Web';
          final queuePayload = repliesToSend
              .map((r) => {
                    'replyText': r.replyText.trim(),
                    'quoteMessageId': r.quoteMessageId.trim(),
                    'quoteMessageText': r.quoteMessageText.trim(),
                    'zaloId': target.zaloId.trim(),
                    'targetName': targetName,
                  })
              .toList();
          await _webController?.evaluateJavascript(
            source: ZaloJsBridge.buildSendRepliesQueueCall(queuePayload),
          );
        }
        if (sharedBundle.shareableFiles.isNotEmpty) {
          unawaited(_sendAttachedFilesForReplies(
            target,
            repliesToSend,
            sharedBundle.shareableFiles,
            incomingMessages: unansweredNewIncoming.isNotEmpty
                ? unansweredNewIncoming
                : batchForAi,
          ));
        }
      }

      final remNote = result.reminders.isNotEmpty
          ? ', +${result.reminders.length} báo thức'
          : '';
      statusLog =
          'Đã phân tích "$targetName" (${result.usedApiName}): +${result.tasks.length} việc$remNote.';
    } catch (e) {
      statusLog = 'Lỗi phân tích AI: $e';
      unawaited(logError('Lỗi phân tích AI', '$e', targetName: targetName));
    } finally {
      _analyzingTargetKeys.remove(targetKeyLow);
      isAnalyzing = _analyzingTargetKeys.isNotEmpty;
      if (_restoreWebPausedAfterWake) {
        _scheduleWakeCompletionCheck();
      }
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
        allowAutoReply: sender.trim().toLowerCase() != 'tôi',
      );
    } catch (e) {
      statusLog = 'Lỗi giải mã file "$fileName": $e';
      unawaited(logError('Lỗi giải mã file "$fileName"', '$e',
          targetName: targetName));
      notifyListeners();
    }
  }

  Future<void> analyzeFileBytes({
    required String fileName,
    required Uint8List bytes,
    required String targetName,
    String sender = '',
    String? mimeHint,
    bool allowAutoReply = true,
    bool silentBackfill = false,
  }) async {
    if (!settings.hasConfiguredApi) {
      statusLog =
          'Cần thêm và bật ít nhất 1 API Key ở tab Cài đặt để phân tích file "$fileName".';
      notifyListeners();
      return;
    }

    isAnalyzing = true;
    statusLog = 'AI đang đọc & phân tích file "$fileName"...';
    notifyListeners();

    try {
      String savedPath = '';
      try {
        savedPath = await _fileChannel.invokeMethod<String>(
              'saveFileToCache',
              {'fileName': fileName, 'bytes': bytes},
            ) ??
            '';
      } catch (_) {}

      final payload =
          FileParserService.parseBytes(fileName, bytes, mimeHint: mimeHint);
      if (payload.isInvalidImageData) {
        if (fileName.toLowerCase().startsWith('anh_')) {
          statusLog =
              'Bỏ qua ảnh "$fileName" (không phải dữ liệu ảnh hợp lệ hoặc đã hết hạn).';
          isAnalyzing = false;
          notifyListeners();
          return;
        }
        throw Exception(
          'File "$fileName" không phải định dạng ảnh/PDF hợp lệ (${payload.mimeType}) hoặc tải về bị lỗi.',
        );
      }
      final targetIsGroup = _isGroupTargetName(targetName);
      final res = await _ai.analyzeFile(
        settings: settings,
        payload: payload,
        targetName: targetName,
        myRoleNote: _roleNoteForTarget(targetName),
        isGroup: targetIsGroup,
      );

      final kbTextBuf = StringBuffer();
      if (payload.extractedText != null &&
          payload.extractedText!.trim().isNotEmpty &&
          !payload.isMultimodalSupported) {
        kbTextBuf.writeln(payload.extractedText!.trim());
      } else {
        kbTextBuf.writeln('Tóm tắt: ${res.summary}');
        if (res.keyPoints.isNotEmpty) {
          kbTextBuf.writeln('Nội dung chính:');
          for (final kp in res.keyPoints) {
            kbTextBuf.writeln('- $kp');
          }
        }
        if (res.extractedTasks.isNotEmpty) {
          kbTextBuf.writeln('Đầu việc / yêu cầu:');
          for (final tk in res.extractedTasks) {
            kbTextBuf.writeln('- $tk');
          }
        }
      }
      final rawKbText = kbTextBuf.toString().trim();
      final cappedKbText = rawKbText.length > 80000
          ? rawKbText.substring(0, 80000)
          : rawKbText;

      final analysis = FileAnalysis(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        fileName: fileName,
        mimeType: payload.mimeType,
        sourceTarget: targetName,
        sender: sender,
        summary: res.summary,
        keyPoints: res.keyPoints,
        extractedTasks: res.extractedTasks,
        extractedText: cappedKbText,
        isRelevantToUser: res.isRelevantToUser,
        isOfficialDocument: res.isOfficialDocument,
        localPath: savedPath,
        analyzedAt: DateTime.now(),
      );

      fileAnalyses = [
        analysis,
        ...fileAnalyses.where((f) =>
            !(f.fileName.toLowerCase() == fileName.toLowerCase() &&
                f.sourceTarget.toLowerCase() == targetName.toLowerCase())),
      ];
      await _storage.saveFileAnalyses(fileAnalyses);

      // Tự động lưu file nhận từ Zalo vào Bộ não nhóm theo cấu hình
      if (targetName != 'Phân tích thủ công' && cappedKbText.isNotEmpty) {
        final mode = settings.autoSaveZaloFileMode;
        final shouldAutoSave = mode == AutoSaveZaloFileMode.allFiles ||
            (mode == AutoSaveZaloFileMode.relevantOnly &&
                res.isRelevantToUser) ||
            (mode == AutoSaveZaloFileMode.relevantAndOfficialDocs &&
                (res.isRelevantToUser || res.isOfficialDocument));
        if (shouldAutoSave) {
          await saveFileAnalysisToKnowledgeBase(
            analysis,
            silent: true,
            isAutoDownloaded: true,
          );
        }
      }

      if (savedPath.isNotEmpty) {
        var msgChanged = false;
        messages = messages.map((m) {
          final hasAtt = m.attachments
              .any((a) => a.name.toLowerCase() == fileName.toLowerCase());
          if (!hasAtt) return m;
          msgChanged = true;
          return m.copyWith(
            attachments: m.attachments
                .map((a) => a.name.toLowerCase() == fileName.toLowerCase()
                    ? a.copyWith(localPath: savedPath, mimeType: payload.mimeType)
                    : a)
                .toList(),
          );
        }).toList();
        if (msgChanged) {
          await _storage.saveMessages(messages);
        }
      }

      final targetLevel = _alertLevelForTarget(targetName);
      final newTasks = <WorkTask>[];
      if (!silentBackfill && targetLevel.shouldAnalyzeAndSchedule && res.extractedTasks.isNotEmpty) {
        for (final t in res.extractedTasks) {
          newTasks.add(
            WorkTask(
              id: '${DateTime.now().microsecondsSinceEpoch}_${t.hashCode}',
              title: t,
              description: 'Trích xuất từ file: $fileName',
              sourceTarget: targetName,
              assignee: sender,
              requiredDocs: fileName,
              category: TaskCategory.submission,
              priority: TaskPriority.medium,
              createdAt: DateTime.now(),
            ),
          );
        }
        await _mergeExtractedTasks(newTasks);
      }

      if (!silentBackfill && targetLevel.shouldAnalyzeAndSchedule && res.reminders.isNotEmpty) {
        await _mergeExtractedReminders(res.reminders);
      }

      final fileSpoken = _buildFileVoiceSummary(
        targetName: targetName,
        fileName: fileName,
        voiceSummary: res.voiceSummary,
        summary: res.summary,
        keyPoints: res.keyPoints,
        extractedTasks: res.extractedTasks,
        isRelevantToUser: res.isRelevantToUser,
        isGroup: targetIsGroup,
      );

      final matchedTargetIdx = targets.indexWhere(
        (t) => t.name.toLowerCase() == targetName.toLowerCase(),
      );
      final matchedTargetObj = matchedTargetIdx >= 0 ? targets[matchedTargetIdx] : null;
      final docReplyKey = '${targetName.toLowerCase()}::${fileName.toLowerCase()}';
      final senderIsSelf = sender.trim().toLowerCase() == 'tôi';
      final shouldDraftDocReply = !silentBackfill &&
          allowAutoReply &&
          !senderIsSelf &&
          targetName != 'Phân tích thủ công' &&
          matchedTargetObj != null &&
          matchedTargetObj.isMonitored &&
          matchedTargetObj.autoReplyEnabled &&
          !settings.globalAutoReplyPaused &&
          !_autoRepliedFileKeys.contains(docReplyKey);

      var docAutoReplied = false;
      var docReplyText = '';
      if (shouldDraftDocReply) {
        _autoRepliedFileKeys.add(docReplyKey);
        try {
          final now = DateTime.now();
          final accompanying = messages
              .where((m) =>
                  m.targetName.toLowerCase() == targetName.toLowerCase() &&
                  !m.isSelf &&
                  m.text.trim().isNotEmpty &&
                  now.difference(m.capturedAt).inMinutes.abs() <= 10)
              .toList();
          final recentAcc = accompanying.length > 6
              ? accompanying.sublist(accompanying.length - 6)
              : accompanying;
          final docSharedBundle = await _buildSharedSourceBundleForTarget(
            matchedTargetObj,
            incomingMessages: recentAcc,
          );
          final drafted = await _ai.draftDocumentAutoReply(
            settings: settings,
            targetName: matchedTargetObj.name,
            isGroup: matchedTargetObj.isGroup,
            fileName: fileName,
            fileSummary: res.summary,
            keyPoints: res.keyPoints,
            extractedTasks: res.extractedTasks,
            extractedText: cappedKbText,
            accompanyingMessages: recentAcc,
            myRoleNote: matchedTargetObj.myRoleNote,
            aiPersonaNotes: matchedTargetObj.aiPersonaNotes,
            autoReplyInstruction: matchedTargetObj.autoReplyPrompt,
            sharedSourceContext: docSharedBundle.contextText,
          );
          final cleanDocReply = drafted.replyText.trim();
          if (cleanDocReply.isNotEmpty &&
              cleanDocReply.toUpperCase() != 'NO_REPLY') {
            docReplyText = cleanDocReply;
            var sentQuick = false;
            if (settings.phoneNotifListenerEnabled) {
              sentQuick = await PhoneZaloListenerService.instance.sendQuickReply(
                key: '',
                title: matchedTargetObj.name,
                text: cleanDocReply,
              );
            }
            if (sentQuick) {
              docAutoReplied = true;
              _recordSelfReplyEcho(
                  _normalizeTargetTitle(matchedTargetObj.name), cleanDocReply);
              targets[matchedTargetIdx] = matchedTargetObj.copyWith(
                lastAutoReplyAt: DateTime.now(),
              );
              await _storage.saveTargets(targets);
              await logAutoReply(
                targetName: matchedTargetObj.name,
                replyText: cleanDocReply,
                triggerSummary: res.summary,
                usedApiName: '${drafted.usedApiName} • Tài liệu',
              );
            } else if (_webController != null) {
              docAutoReplied = true;
              if (matchedTargetObj.zaloId.trim().isEmpty &&
                  activeChatTitle.toLowerCase() !=
                      matchedTargetObj.name.toLowerCase()) {
                await _webController!.evaluateJavascript(
                  source: ZaloJsBridge.buildOpenConversationCall(
                    matchedTargetObj.name,
                    zaloId: matchedTargetObj.zaloId,
                  ),
                );
                await Future.delayed(const Duration(milliseconds: 900));
              }
              _pendingWebReplyTarget = matchedTargetObj.name;
              _pendingWebReplyText = cleanDocReply;
              _pendingWebReplyTrigger = res.summary;
              _pendingWebReplyApi = '${drafted.usedApiName} • Tài liệu (Web)';
              await _webController!.evaluateJavascript(
                source: ZaloJsBridge.buildSendRepliesQueueCall([
                  {
                    'replyText': cleanDocReply,
                    'quoteMessageId': '',
                    'quoteMessageText': '',
                    'zaloId': matchedTargetObj.zaloId.trim(),
                    'targetName': matchedTargetObj.name,
                  }
                ]),
              );
            }
          }
        } catch (docErr) {
          debugPrint('draftDocumentAutoReply warning: $docErr');
        }
      }

      if (!silentBackfill) {
        await _dispatchSmartAlerts(
          targetName: targetName,
          summary: res.summary,
          voiceSummary: fileSpoken,
          fallbackSpoken: fileSpoken,
          newTasks: newTasks,
          newReminders: res.reminders,
          alertLevel: targetLevel,
          isRelevantToUser: res.isRelevantToUser,
          importance: res.importance,
          skipPhonePopup: docAutoReplied,
          spokenReplySuffix: docAutoReplied && docReplyText.isNotEmpty
              ? 'Đã trả lời $targetName: $docReplyText'
              : '',
        );
      }

      if (savedPath.isNotEmpty &&
          _pendingOpenFileName.isNotEmpty &&
          fileName.toLowerCase().contains(_pendingOpenFileName.toLowerCase())) {
        _pendingOpenFileName = '';
        await openLocalFile(savedPath, mimeType: payload.mimeType);
      }

      statusLog = 'Đã phân tích xong file "$fileName" (${res.usedApiName}).';
    } catch (e) {
      statusLog = 'Lỗi phân tích file "$fileName": $e';
      unawaited(logError('Lỗi phân tích file "$fileName"', '$e',
          targetName: targetName));
    } finally {
      isAnalyzing = false;
      notifyListeners();
    }
  }

  Future<void> refreshDailySummary() async {
    if (!settings.hasConfiguredApi) {
      statusLog = 'Vui lòng thêm ít nhất 1 API Key để tóm tắt công việc.';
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
      unawaited(logError('Lỗi tóm tắt công việc', '$e'));
    } finally {
      isAnalyzing = false;
      notifyListeners();
    }
  }

  // --- Quản lý nhiều AI API ---
  Future<void> addOrUpdateApiProfile(AiApiProfile profile) async {
    final idx = settings.apiProfiles.indexWhere((p) => p.id == profile.id);
    final updatedList = List<AiApiProfile>.from(settings.apiProfiles);
    if (idx >= 0) {
      updatedList[idx] = profile;
    } else {
      updatedList.add(profile);
    }
    final nextActive =
        settings.activeApiId.isEmpty ? profile.id : settings.activeApiId;
    await updateSettings(
      settings.copyWith(apiProfiles: updatedList, activeApiId: nextActive),
    );
  }

  Future<void> deleteApiProfile(String id) async {
    final updatedList = settings.apiProfiles.where((p) => p.id != id).toList();
    final nextActive = settings.activeApiId == id
        ? (updatedList.isNotEmpty ? updatedList.first.id : '')
        : settings.activeApiId;
    await updateSettings(
      settings.copyWith(apiProfiles: updatedList, activeApiId: nextActive),
    );
  }

  Future<void> setActiveApiProfile(String id) async {
    await updateSettings(settings.copyWith(activeApiId: id));
  }

  Future<void> toggleApiProfileEnabled(String id, bool enabled) async {
    final updatedList = settings.apiProfiles
        .map((p) => p.id == id ? p.copyWith(enabled: enabled) : p)
        .toList();
    await updateSettings(settings.copyWith(apiProfiles: updatedList));
  }

  // --- Quản lý Lịch hẹn & Báo thức ---
  Future<void> addOrUpdateReminder(ReminderItem item) async {
    final idx = reminders.indexWhere((r) => r.id == item.id);
    if (idx >= 0) {
      reminders[idx] = item;
    } else {
      reminders = [item, ...reminders];
    }
    reminders.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    await _storage.saveReminders(reminders);
    await _reminderService.rescheduleAll(reminders, settings);
    notifyListeners();
  }

  Future<void> toggleReminderEnabled(String id, bool enabled) async {
    reminders = reminders
        .map((r) => r.id == id ? r.copyWith(enabled: enabled) : r)
        .toList();
    await _storage.saveReminders(reminders);
    await _reminderService.rescheduleAll(reminders, settings);
    notifyListeners();
  }


  Future<void> updateReminderStatus(String id, ReminderStatus newStatus) async {
    final target = reminders.where((r) => r.id == id).toList();
    if (newStatus != ReminderStatus.active) {
      for (final r in target) {
        await _reminderService.cancelReminder(
          r.notificationId,
          sourceTarget: r.sourceTarget,
        );
      }
    }
    reminders = reminders
        .map((r) => r.id == id
            ? r.copyWith(
                status: newStatus,
                enabled: newStatus == ReminderStatus.active,
              )
            : r)
        .toList();
    await _storage.saveReminders(reminders);
    await _reminderService.rescheduleAll(reminders, settings);
    notifyListeners();
  }

  Future<void> deleteReminder(String id) async {
    final target = reminders.where((r) => r.id == id).toList();
    for (final r in target) {
      await _reminderService.cancelReminder(
        r.notificationId,
        sourceTarget: r.sourceTarget,
      );
      await _recordDismissedSignature(
        _reminderDismissSig(r.sourceTarget, r.title, r.scheduledAt),
      );
    }
    reminders = reminders.where((r) => r.id != id).toList();
    await _storage.saveReminders(reminders);
    await _reminderService.rescheduleAll(reminders, settings);
    notifyListeners();
  }

  Future<void> clearAllReminders() async {
    for (final r in reminders) {
      await _reminderService.cancelReminder(
        r.notificationId,
        sourceTarget: r.sourceTarget,
      );
      _dismissedSignatures.add(
        _reminderDismissSig(r.sourceTarget, r.title, r.scheduledAt),
      );
    }
    await _storage.saveDismissedSignatures(_dismissedSignatures);
    reminders = [];
    await _storage.saveReminders(reminders);
    await _reminderService.rescheduleAll(reminders, settings);
    notifyListeners();
  }

  Future<void> testReminder(ReminderItem item) async {
    await _reminderService.testReminder(
      item,
      speechRate: settings.ttsSpeechRate,
    );
  }

  Future<void> testUrgentThreeTimes() async {
    await _reminderService.notifyUrgentThreeTimes(
      title: 'Thử nhắc việc gấp 3 lần',
      body:
          'Hệ thống sẽ nhắc lại ${settings.urgentRepeatCount} lần cách nhau ${settings.urgentRepeatIntervalMinutes} phút (thẻ mới tự thay thẻ cũ) kèm giọng đọc Tiếng Việt.',
      spokenText:
          'Đây là thông báo thử nghiệm cho công việc gấp. Hệ thống sẽ nhắc lại ${settings.urgentRepeatCount} lần cách nhau ${settings.urgentRepeatIntervalMinutes} phút.',
      sourceTarget: 'Kiểm tra hệ thống',
      repeatCount: settings.urgentRepeatCount,
            intervalMinutes: settings.urgentRepeatIntervalMinutes,
      speakVoice: true,
      speechRate: settings.ttsSpeechRate,
    );
  }

  Future<void> speakSampleVietnamese() async {
    await _reminderService.speakVietnamese(
      'Xin chào! Đây là giọng đọc tiếng Việt nhắc nhở công việc và tóm tắt thông minh từ Zalo Tools DNT.',
      speechRate: settings.ttsSpeechRate,
    );
  }

  Future<void> speakText(String text) async {
    await _reminderService.speakVietnamese(
      text,
      speechRate: settings.ttsSpeechRate,
    );
  }

  Future<void> stopSpeaking() async {
    await _reminderService.stopSpeaking();
  }

  Future<void> speakLatestVoiceSummary() async {
    final text = lastSmartVoiceSummary.trim().isNotEmpty
        ? lastSmartVoiceSummary.trim()
        : (dailySummary.trim().isNotEmpty
            ? dailySummary.trim()
            : 'Hiện chưa có nội dung tóm tắt mới nào từ Zalo.');
    await speakText(text);
  }

  // --- Quản lý nhóm & công việc ---
  Future<void> addManualTarget(
    String name, {
    bool isGroup = true,
    String myRoleNote = '',
  }) async {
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
        myRoleNote: myRoleNote.trim(),
      ),
      ...targets,
    ];
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  List<String> _extractQueryKeywords(
    List<ZaloMessage> incomingMessages,
    MonitoredTarget target,
  ) {
    final raw = StringBuffer();
    for (final m in incomingMessages) {
      raw.write(' ${m.text} ${m.sender}');
    }
    raw.write(' ${settings.userFullName} ${target.myRoleNote}');
    const stopWords = {
      'có', 'không', 'ko', 'k', 'là', 'của', 'và', 'cho', 'với', 'này',
      'đó', 'thì', 'mà', 'bị', 'được', 'trong', 'ngoài', 'như', 'vậy',
      'nhé', 'nha', 'ạ', 'ơi', 'anh', 'chị', 'em', 'bạn', 'tôi', 'mình',
      'hỏi', 'xem', 'gì', 'nào', 'đâu', 'sao', 'về', 'từ', 'đến', 'lúc',
    };
    final tokens = raw
        .toString()
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2 && !stopWords.contains(w))
        .toSet()
        .toList();
    return tokens;
  }

  String _extractRelevantTextSnippet(
    String fullText,
    List<String> keywords, {
    int maxChars = 2200,
  }) {
    final clean = fullText.trim();
    if (clean.isEmpty) return '';
    if (clean.length <= maxChars) return clean;
    final lines = clean.split('\n');
    final matchedIndices = <int>{};
    if (keywords.isNotEmpty) {
      for (var i = 0; i < lines.length; i++) {
        final low = lines[i].toLowerCase();
        var hits = 0;
        for (final kw in keywords) {
          if (low.contains(kw)) hits++;
        }
        if (hits > 0) {
          for (var j = (i - 1).clamp(0, lines.length - 1);
              j <= (i + 2).clamp(0, lines.length - 1);
              j++) {
            matchedIndices.add(j);
          }
        }
      }
    }
    if (matchedIndices.isNotEmpty) {
      final sortedIdx = matchedIndices.toList()..sort();
      final buf = StringBuffer();
      for (final idx in sortedIdx) {
        final line = lines[idx].trim();
        if (line.isEmpty) continue;
        if (buf.length + line.length + 1 > maxChars) break;
        buf.writeln(line);
      }
      final res = buf.toString().trim();
      if (res.isNotEmpty) return res;
    }
    return '${clean.substring(0, maxChars)}...';
  }

  bool _isMutualGroupWithPerson(MonitoredTarget group, MonitoredTarget person) {
    if (!group.isGroup || person.isGroup) return false;
    final pZid = person.zaloId.trim();
    if (pZid.isNotEmpty && group.memberIds.contains(pZid)) {
      return true;
    }
    final pName = _normalizeTargetTitle(person.name);
    final pAlias = _normalizeTargetTitle(person.aliasName);
    if (pName.length < 2 && pAlias.length < 2) return false;
    final gLow = group.name.toLowerCase();
    for (final m in messages) {
      if (m.isSelf || m.targetName.toLowerCase() != gLow) continue;
      final sNorm = _normalizeTargetTitle(m.sender);
      if (sNorm.isEmpty) continue;
      if ((pName.length >= 2 && sNorm == pName) ||
          (pAlias.length >= 2 && sNorm == pAlias)) {
        return true;
      }
    }
    return false;
  }

  bool _isShortChitchatMessage(String raw) {
    final clean = raw.trim().toLowerCase();
    if (clean.isEmpty) return true;
    if (clean.contains('?')) return false;
    if (RegExp(
      r'(trường|thcs|lịch|họp|thi đua|báo cáo|công văn|kế hoạch|nghỉ|dạy|lớp|học sinh|tổ|chuyên môn|giáo viên|\bgv\b|bgh|nộp|hạn|mấy giờ|khi nào|ở đâu|bao nhiêu|ai |gì|sao|thế nào)',
      caseSensitive: false,
    ).hasMatch(clean)) {
      return false;
    }
    if (clean.length <= 12) return true;
    return RegExp(
      r'^(ok|oke|okay|ừ|ư|vâng|dạ|cảm ơn|cam on|thanks|thank you|tốt quá|được rồi|ăn cơm chưa|ngủ ngon|chào|hello|hi|haha|hihi|hehe|👍|❤️|🙏)+[!.,\s]*$',
      caseSensitive: false,
    ).hasMatch(clean);
  }

  Future<_SharedSourceBundle> _buildSharedSourceBundleForTarget(
    MonitoredTarget target, {
    List<ZaloMessage> incomingMessages = const [],
  }) async {
    final latestIncomingText = incomingMessages.map((m) => m.text).join(' ').trim();
    final latestLow = latestIncomingText.toLowerCase();
    if (incomingMessages.isNotEmpty && _isShortChitchatMessage(latestLow)) {
      return const _SharedSourceBundle();
    }
    // Bổ sung 4 tin gần nhất trong hội thoại để các câu hỏi nối tiếp ("cụ thể hơn xem nào", "như nào vậy") giữ đủ từ khóa chủ đề
    final recentPeerContext = messages
        .where((m) => m.targetName.toLowerCase() == target.name.toLowerCase())
        .toList();
    final tailContextText = recentPeerContext.length > 4
        ? recentPeerContext
            .sublist(recentPeerContext.length - 4)
            .map((m) => m.text)
            .join(' ')
        : recentPeerContext.map((m) => m.text).join(' ');
    final incomingCombined =
        '$latestIncomingText $tailContextText'.trim().toLowerCase();
    final mentionedPeople =
        LocalSearchService.extractMentionedPeople(incomingCombined);
    final isDocumentQuestion = RegExp(
      r'(công văn|văn bản|tài liệu|quyết định|kế hoạch|hướng dẫn|tờ trình|biểu mẫu|mẫu|file|pdf|word|excel|báo cáo|thông báo|nghị định|quy chế|cuộc thi|khởi nghiệp|nội dung|cụ thể|chi tiết|như nào|ra sao)',
      caseSensitive: false,
    ).hasMatch(incomingCombined);
    final isSchoolOrWorkQuestion = mentionedPeople.isNotEmpty ||
        isDocumentQuestion ||
        RegExp(
          r'(trường|thcs|lịch|họp|thi đua|báo cáo|công văn|kế hoạch|nghỉ|dạy|lớp|học sinh|tổ|chuyên môn|giáo viên|\bgv\b|bgh|công đoàn|chi bộ|nộp|hạn|phụ huynh|điểm|thi|kiểm tra|cơ quan|hôm nay|ngày mai|tuần này|tuần trước|tuần rồi|tháng trước|tháng rồi|thời điểm này|gần đây|dạo này|tổng kết|hoạt động|sự kiện|có tin gì|việc gì|năm ngoái|đ/c|đồng chí|nhắn gì|gửi gì|vụ gì|chuyện gì|tình hình|thông báo|khen thưởng|xem nào|thế nào)',
          caseSensitive: false,
        ).hasMatch(incomingCombined);
    final allowedIds = target.allowedSharedSourceIds.toSet();
    final mutualGroupIds = <String>{};
    if (!target.isGroup) {
      final mutualGroups = targets
          .where((s) =>
              s.id != target.id &&
              s.name.toLowerCase() != target.name.toLowerCase() &&
              _isMutualGroupWithPerson(s, target))
          .toList();
      mutualGroups.sort((a, b) {
        final scoreA = (a.isSharedSource ? 4 : 0) + (a.isMonitored ? 2 : 0);
        final scoreB = (b.isSharedSource ? 4 : 0) + (b.isMonitored ? 2 : 0);
        return scoreB.compareTo(scoreA);
      });
      for (final mg in mutualGroups.take(6)) {
        mutualGroupIds.add(mg.id);
      }
    }
    final sources = targets.where((s) {
      if (s.id == target.id ||
          s.name.toLowerCase() == target.name.toLowerCase()) {
        return false;
      }
      if (mutualGroupIds.contains(s.id)) {
        return true;
      }
      if (target.canUseSharedSources && s.isSharedSource) {
        if (allowedIds.isEmpty || allowedIds.contains(s.id)) return true;
      }
      if (mentionedPeople.isNotEmpty && s.isGroup && (s.isMonitored || s.isSharedSource)) {
        return true;
      }
      if (isSchoolOrWorkQuestion && (s.isMonitored || s.isSharedSource)) {
        if (s.isGroup || s.isSharedSource) return true;
        final lowS = s.name.toLowerCase();
        if (RegExp(r'(trường|thcs|thpt|mường bám|gv|giáo viên|hội đồng|chuyên môn|tổ|bgh|công đoàn|chi bộ|lớp|phụ huynh|cơ quan|mb)').hasMatch(lowS)) {
          return true;
        }
      }
      return false;
    }).toList();

    // Bước 1 (v2.4.83): Dự kiến & ưu tiên đúng nhóm mục tiêu theo ngữ cảnh câu hỏi
    // (VD: hỏi về "trường" -> ưu tiên nhóm Trường/Hội đồng/BGH/GV lên đầu).
    int domainPriority(MonitoredTarget s) {
      final lowS = s.name.toLowerCase();
      var score = 0;
      if (RegExp(r'(trường|thcs|bgh|hội đồng|cơ quan)').hasMatch(incomingCombined) &&
          RegExp(r'(trường|thcs|hội đồng|bgh|gv|giáo viên|mb)').hasMatch(lowS)) {
        score += 10;
      }
      if (RegExp(r'(tổ|chuyên môn)').hasMatch(incomingCombined) &&
          RegExp(r'(tổ|chuyên môn|khtn|khxh)').hasMatch(lowS)) {
        score += 10;
      }
      if (RegExp(r'(công đoàn)').hasMatch(incomingCombined) &&
          lowS.contains('công đoàn')) {
        score += 10;
      }
      if (RegExp(r'(chi bộ|đảng)').hasMatch(incomingCombined) &&
          RegExp(r'(chi bộ|đảng)').hasMatch(lowS)) {
        score += 10;
      }
      if (RegExp(r'(lớp|phụ huynh|học sinh)').hasMatch(incomingCombined) &&
          RegExp(r'(lớp|phụ huynh|phhs|gvcn)').hasMatch(lowS)) {
        score += 10;
      }
      if (s.isSharedSource) score += 3;
      if (mutualGroupIds.contains(s.id)) score += 2;
      if (s.isGroup) score += 1;
      return score;
    }
    sources.sort((a, b) => domainPriority(b).compareTo(domainPriority(a)));

    final timeRange =
        LocalSearchService.parseVietnameseTimeRange(incomingCombined, DateTime.now());
    final isBroadOverview = LocalSearchService.isBroadOverviewQuery(incomingCombined);

    final myPendingTasks = tasks.where((t) => !t.isCompleted).take(8).toList();
    final myPendingReminders = reminders
        .where((r) => r.status == ReminderStatus.active)
        .take(8)
        .toList();
    if (sources.isEmpty && myPendingTasks.isEmpty && myPendingReminders.isEmpty) {
      return const _SharedSourceBundle();
    }

    final keywords = _extractQueryKeywords(incomingMessages, target);
    final buf = StringBuffer();
    final shareableFiles = <String, _ShareableDoc>{};
    final seenPaths = <String>{};
    var docCounter = 1;

    String registerDoc({
      required String fileName,
      required String mimeType,
      required String localPath,
      required String sourceTarget,
      bool isOfficialDocument = false,
      String summary = '',
      String extractedText = '',
    }) {
      final p = localPath.trim();
      if (p.isEmpty || seenPaths.contains(p)) return '';
      if (!File(p).existsSync()) return '';
      seenPaths.add(p);
      final id = 'DOC_${docCounter++}';
      shareableFiles[id] = _ShareableDoc(
        docId: id,
        fileName: fileName,
        mimeType: mimeType.isNotEmpty ? mimeType : 'application/octet-stream',
        localPath: p,
        sourceTarget: sourceTarget,
        isOfficialDocument: isOfficialDocument,
        summary: summary,
        extractedText: extractedText,
      );
      return id;
    }

    const maxTotalChars = 15000;
    final queryText = '$latestIncomingText $tailContextText'.trim();

    if (isSchoolOrWorkQuestion && (myPendingTasks.isNotEmpty || myPendingReminders.isNotEmpty)) {
      buf.writeln('[VIỆC ĐANG CÓ THỰC TẾ HIỆN TẠI (ƯU TIÊN NÊU CỤ THỂ KHI ĐƯỢC HỎI)]:');
      for (final tk in myPendingTasks) {
        buf.writeln(
            '- Việc: ${tk.title}${tk.deadline.isNotEmpty ? " (Hạn: ${tk.deadline})" : ""}${tk.sourceTarget.isNotEmpty ? " [Nhóm: ${tk.sourceTarget}]" : ""}');
      }
      for (final rm in myPendingReminders) {
        final dt = rm.scheduledAt;
        final dtStr =
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} ${dt.day}/${dt.month}';
        buf.writeln('- Lịch: ${rm.title} lúc $dtStr${rm.description.isNotEmpty ? " (${rm.description})" : ""}');
      }
      buf.writeln();
    }
    if (isSchoolOrWorkQuestion && fileAnalyses.isNotEmpty) {
      final allowedSourceNames = sources.map((s) => s.name.toLowerCase()).toSet();
      final recentFiles = fileAnalyses
          .where((f) =>
              allowedSourceNames.isEmpty ||
              allowedSourceNames.contains(f.sourceTarget.toLowerCase()) ||
              f.isOfficialDocument)
          .toList()
        ..sort((a, b) => b.analyzedAt.compareTo(a.analyzedAt));
      if (recentFiles.isNotEmpty) {
        buf.writeln('[CÔNG VĂN / FILE TÀI LIỆU MỚI NHẤT ĐÃ NHẬN GẦN ĐÂY]:');
        // Đăng ký tất cả file liên quan & chấm điểm để đọc sâu nội dung chi tiết bên trong file khớp câu hỏi
        final scoredFiles = <({FileAnalysis file, double score, String fullText})>[];
        for (final f in recentFiles) {
          var bodyText = f.extractedText.trim();
          if (bodyText.isEmpty && f.localPath.trim().isNotEmpty) {
            try {
              final diskFile = File(f.localPath.trim());
              if (diskFile.existsSync() && diskFile.lengthSync() <= 8 * 1024 * 1024) {
                final parsed = FileParserService.parseBytes(
                  f.fileName,
                  diskFile.readAsBytesSync(),
                  mimeHint: f.mimeType,
                );
                if (parsed.extractedText != null && parsed.extractedText!.trim().isNotEmpty) {
                  bodyText = parsed.extractedText!.trim();
                }
              }
            } catch (_) {}
          }
          final searchBlob = '${f.fileName} ${f.summary} ${f.keyPoints.join(" ")} ${bodyText.length > 6000 ? bodyText.substring(0, 6000) : bodyText}';
          final sc = LocalSearchService.scoreBm25Text(
            queryText,
            searchBlob,
            candidateTitle: f.fileName,
          );
          scoredFiles.add((file: f, score: sc, fullText: bodyText));
        }
        final topDeepFiles = scoredFiles
            .where((e) => e.score >= 1.2 && (e.fullText.isNotEmpty || e.file.summary.isNotEmpty))
            .toList()
          ..sort((a, b) => b.score.compareTo(a.score));

        if (topDeepFiles.isNotEmpty) {
          buf.writeln('[NỘI DUNG CHI TIẾT ĐỌC TRỰC TIẾP TỪ FILE KHỚP CÂU HỎI]:');
          for (final hit in topDeepFiles.take(2)) {
            final f = hit.file;
            final docId = registerDoc(
              fileName: f.fileName,
              mimeType: f.mimeType,
              localPath: f.localPath,
              sourceTarget: f.sourceTarget,
              isOfficialDocument: f.isOfficialDocument,
              summary: f.summary,
              extractedText: hit.fullText,
            );
            final docTag = docId.isNotEmpty ? ' [$docId]' : '';
            final rawContent = hit.fullText.isNotEmpty
                ? hit.fullText
                : '${f.summary}\n${f.keyPoints.join("\n")}';
            final excerpt = rawContent.length > 4200
                ? rawContent.substring(0, 4200)
                : rawContent;
            buf.writeln('=== FILE$docTag: "${f.fileName}" (từ ${f.sourceTarget}) ===');
            buf.writeln(excerpt);
            buf.writeln();
          }
        }

        for (final f in recentFiles.take(isDocumentQuestion ? 8 : 5)) {
          final topDocId = registerDoc(
            fileName: f.fileName,
            mimeType: f.mimeType,
            localPath: f.localPath,
            sourceTarget: f.sourceTarget,
            isOfficialDocument: f.isOfficialDocument,
            summary: f.summary,
            extractedText: f.extractedText,
          );
          final topDocTag = topDocId.isNotEmpty ? ' [$topDocId]' : '';
          final dtTag =
              '${f.analyzedAt.day.toString().padLeft(2, '0')}/${f.analyzedAt.month.toString().padLeft(2, '0')}';
          final offTag = f.isOfficialDocument ? ' [CÔNG VĂN]' : '';
          buf.writeln(
              '- ($dtTag)$topDocTag$offTag "${f.fileName}" [từ ${f.sourceTarget}]: ${f.summary.trim()}');
          if (f.keyPoints.isNotEmpty) {
            buf.writeln('  Ý chính: ${f.keyPoints.take(3).join(" | ")}');
          }
        }
        buf.writeln();
      }
    }

    if (mentionedPeople.isNotEmpty && sources.isNotEmpty) {
      final personHits = <ZaloMessage>[];
      final personSeenIds = <String>{};
      for (final src in sources) {
        final srcLow = src.name.toLowerCase();
        final vaultMsgs = await _vault.loadTargetMessages(src.name);
        final pool = vaultMsgs.isNotEmpty
            ? vaultMsgs
            : messages.where((m) => m.targetName.toLowerCase() == srcLow).toList();
        for (final m in pool) {
          if (m.isSelf) continue;
          if (timeRange != null &&
              (m.capturedAt.isBefore(timeRange.from) ||
                  m.capturedAt.isAfter(timeRange.to))) {
            continue;
          }
          final matchedSender = mentionedPeople.any(
            (p) => LocalSearchService.senderMatchesPerson(
              m.sender,
              p,
              senderRole: m.senderRole,
            ),
          );
          final matchedText = mentionedPeople.any(
            (p) => !p.startsWith('__role_') &&
                LocalSearchService.senderMatchesPerson(m.text, p),
          );
          if (matchedSender || matchedText) {
            if (personSeenIds.add(m.id)) {
              personHits.add(m);
            }
          }
        }
      }
      if (personHits.isNotEmpty) {
        personHits.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
        final tailHits = personHits.length > 18
            ? personHits.sublist(personHits.length - 18)
            : personHits;
        final readablePeople = mentionedPeople
            .map(LocalSearchService.describeMentionedPerson)
            .join(', ');
        buf.writeln(
          '[TIN NHẮN / THÔNG BÁO TỪ NGƯỜI ĐƯỢC NHẮC ($readablePeople)'
          '${timeRange != null ? " — ${timeRange.label}" : ""}]:',
        );
        for (final m in tailHits) {
          final dtLabel =
              '${m.capturedAt.day.toString().padLeft(2, '0')}/${m.capturedAt.month.toString().padLeft(2, '0')}/${m.capturedAt.year} ${m.timeLabel}';
          final attNote = m.attachments.isEmpty
              ? ''
              : ' [Đính kèm: ${m.attachments.map((a) => a.name).join(", ")}]';
          buf.writeln('  • [${m.targetName} | $dtLabel] ${m.sender}: ${m.text}$attNote');
        }
        buf.writeln();
      }
    }

    for (final src in sources) {
      if (buf.length >= maxTotalChars) break;
      final srcLow = src.name.toLowerCase();
      final isMutual = mutualGroupIds.contains(src.id);

      // Bước 2 (v2.4.83): Ưu tiên đọc TÓM TẮT PHIÊN & TÓM TẮT TÀI LIỆU trong nhóm dự kiến
      // (lọc đúng khoảng thời gian nếu hỏi "tháng rồi / tuần trước / tháng X").
      // Chỉ đào sâu vào đoạn chat thô & trích đoạn văn bản khi câu hỏi cần tra cứu chi tiết!
      final srcSessions = await _localSearch.getSessionSummariesInRange(
        src.name,
        fromMs: timeRange?.from.millisecondsSinceEpoch,
        toMs: timeRange?.to.millisecondsSinceEpoch,
        limit: isBroadOverview ? 8 : 3,
      );

      final allSrcFiles = fileAnalyses
          .where((f) => f.sourceTarget.toLowerCase() == srcLow)
          .toList()
        ..sort((a, b) => b.analyzedAt.compareTo(a.analyzedAt));

      List<FileAnalysis> srcFiles;
      if (isBroadOverview) {
        final inRangeFiles = timeRange != null
            ? allSrcFiles
                .where((f) =>
                    !f.analyzedAt.isBefore(timeRange.from) &&
                    !f.analyzedAt.isAfter(timeRange.to))
                .toList()
            : allSrcFiles;
        srcFiles = (inRangeFiles.isNotEmpty ? inRangeFiles : allSrcFiles)
            .take(6)
            .toList();
      } else {
        final scoredFiles = allSrcFiles
            .map((f) => (
                  file: f,
                  score: LocalSearchService.scoreBm25Text(
                    queryText,
                    '${f.summary} ${f.keyPoints.join(" ")} ${f.extractedText}',
                    candidateTitle: f.fileName,
                  ),
                ))
            .where((e) => e.score > 0)
            .toList()
          ..sort((a, b) => b.score.compareTo(a.score));
        srcFiles = scoredFiles.isNotEmpty
            ? scoredFiles.take(4).map((e) => e.file).toList()
            : (isSchoolOrWorkQuestion
                ? allSrcFiles.take(2).toList()
                : <FileAnalysis>[]);
      }

      // Bước 3: Chỉ tra cứu chi tiết vào đoạn chat gốc khi KHÔNG phải câu hỏi tổng quan
      // (hoặc khi nhóm đó chưa có bất kỳ tóm tắt phiên / tóm tắt tài liệu nào).
      List<ZaloMessage> selectedMsgs = <ZaloMessage>[];
      final needRawDetail = true;
      if (needRawDetail) {
        if (!isBroadOverview) {
          selectedMsgs = await _localSearch.searchMessagesWithContext(
            targetName: src.name,
            query: queryText,
            topK: 4,
            neighborWindow: 2,
          );
        }
        if (selectedMsgs.isEmpty) {
          final vaultMsgs = await _vault.loadTargetMessages(src.name);
          final srcMsgs = (vaultMsgs.isNotEmpty
                  ? vaultMsgs
                  : messages
                      .where((m) => m.targetName.toLowerCase() == srcLow)
                      .toList())
              .where((m) => m.isSelf || MessageFilterService.isUsefulMessage(m))
              .toList();

          if (srcMsgs.isNotEmpty) {
            if (!isBroadOverview && queryText.isNotEmpty) {
              final scoredIdx = <({int idx, double score})>[];
              for (var i = 0; i < srcMsgs.length; i++) {
                final m = srcMsgs[i];
                final hay =
                    '${m.sender} ${m.text} ${m.attachments.map((a) => a.name).join(" ")}';
                final s = LocalSearchService.scoreBm25Text(queryText, hay);
                if (s > 0) scoredIdx.add((idx: i, score: s));
              }
              if (scoredIdx.isNotEmpty) {
                scoredIdx.sort((a, b) => b.score.compareTo(a.score));
                final picked = <int>{};
                for (final hit in scoredIdx.take(4)) {
                  for (var j = (hit.idx - 2).clamp(0, srcMsgs.length - 1);
                      j <= (hit.idx + 2).clamp(0, srcMsgs.length - 1);
                      j++) {
                    picked.add(j);
                  }
                }
                final sortedIdx = picked.toList()..sort();
                selectedMsgs = sortedIdx.map((i) => srcMsgs[i]).toList();
              }
            }
            if (selectedMsgs.isEmpty && (!isMutual || isSchoolOrWorkQuestion)) {
              final pool = timeRange != null
                  ? srcMsgs
                      .where((m) =>
                          !m.capturedAt.isBefore(timeRange.from) &&
                          !m.capturedAt.isAfter(timeRange.to))
                      .toList()
                  : srcMsgs;
              final base = pool.isNotEmpty ? pool : srcMsgs;
              final takeCount = (isBroadOverview || isSchoolOrWorkQuestion) ? 8 : 4;
              final start = base.length > takeCount ? base.length - takeCount : 0;
              selectedMsgs = base.sublist(start);
            } else if (isSchoolOrWorkQuestion && srcMsgs.isNotEmpty) {
              // Luôn bổ sung thêm các tin thông báo mới nhất của nhóm trường để AI không bỏ sót sự kiện gần đây
              final recentPool = timeRange != null
                  ? srcMsgs
                      .where((m) =>
                          !m.capturedAt.isBefore(timeRange.from) &&
                          !m.capturedAt.isAfter(timeRange.to))
                      .toList()
                  : srcMsgs;
              final base = recentPool.isNotEmpty ? recentPool : srcMsgs;
              final tailStart = base.length > 6 ? base.length - 6 : 0;
              final existingIds = selectedMsgs.map((m) => m.id).toSet();
              for (final m in base.sublist(tailStart)) {
                if (existingIds.add(m.id)) {
                  selectedMsgs.add(m);
                }
              }
            }
          }
        }
      }

      // Bộ não tài liệu nhóm: tổng quan thì chỉ lấy tiêu đề + tóm lược ngắn, chi tiết thì BM25.
      final List<({String fileName, String content})> rankedKb = isBroadOverview
          ? src.knowledgeFiles
              .take(3)
              .map((kf) => (
                    fileName: kf.name,
                    content: kf.contentText.trim().length > 260
                        ? '${kf.contentText.trim().substring(0, 260)}...'
                        : kf.contentText.trim(),
                  ))
              .where((e) => e.content.isNotEmpty)
              .toList()
          : LocalSearchService.rankKnowledgeFilesInMemory(
              targetFiles: src.knowledgeFiles,
              globalFiles: const [],
              queryText: queryText,
              maxChunks: 3,
              maxTotalChars: 1800,
            )
              .map((ch) => (fileName: ch.fileName, content: ch.content))
              .toList();

      if (selectedMsgs.isEmpty &&
          srcFiles.isEmpty &&
          rankedKb.isEmpty &&
          srcSessions.isEmpty) {
        continue;
      }

      final mutualTag = isMutual ? ' [NHÓM CHUNG VỚI ${target.name}]' : '';
      final periodTag =
          timeRange != null ? ' [Giai đoạn: ${timeRange.label}]' : '';
      buf.writeln('--- Nguồn: "${src.name}"$mutualTag$periodTag ---');
      if (srcSessions.isNotEmpty) {
        buf.writeln('Tóm tắt các sự kiện/thông tin trong nhóm:');
        for (final s in srcSessions) {
          if (buf.length >= maxTotalChars) break;
          buf.writeln('• $s');
        }
      }
      for (final f in srcFiles) {
        if (buf.length >= maxTotalChars) break;
        final docId = registerDoc(
          fileName: f.fileName,
          mimeType: f.mimeType,
          localPath: f.localPath,
          sourceTarget: src.name,
          isOfficialDocument: f.isOfficialDocument,
        );
        final docTag = docId.isNotEmpty ? ' [$docId]' : '';
        final officialTag = f.isOfficialDocument ? ' [CÔNG VĂN / VĂN BẢN]' : '';
        final dateTag =
            '(${f.analyzedAt.day.toString().padLeft(2, '0')}/${f.analyzedAt.month.toString().padLeft(2, '0')})';
        final sum = f.summary.trim();
        if (sum.isNotEmpty) {
          buf.writeln('- Tài liệu $dateTag$docTag$officialTag "${f.fileName}": $sum');
        }
        if (f.keyPoints.isNotEmpty && buf.length < maxTotalChars) {
          buf.writeln('  Ý chính: ${f.keyPoints.take(4).join(" | ")}');
        }
        // Chỉ trích đoạn văn bản chi tiết khi câu hỏi cần tra cứu cụ thể
        if (!isBroadOverview &&
            f.extractedText.trim().isNotEmpty &&
            buf.length < maxTotalChars) {
          final snippet = _extractRelevantTextSnippet(
            f.extractedText,
            keywords,
            maxChars: 1100,
          );
          if (snippet.isNotEmpty) {
            buf.writeln('  Trích đoạn "${f.fileName}": $snippet');
          }
        }
      }
      for (final ch in rankedKb) {
        if (buf.length >= maxTotalChars) break;
        final matchedKf = src.knowledgeFiles
            .where((k) => k.name == ch.fileName)
            .toList();
        final docId = matchedKf.isNotEmpty
            ? registerDoc(
                fileName: matchedKf.first.name,
                mimeType: matchedKf.first.mimeType,
                localPath: matchedKf.first.localPath,
                sourceTarget: src.name,
              )
            : '';
        final docTag = docId.isNotEmpty ? ' [$docId]' : '';
        buf.writeln('- Kho tài liệu$docTag "${ch.fileName}": ${ch.content}');
      }
      for (final m in selectedMsgs) {
        if (buf.length >= maxTotalChars) break;
        for (final att in m.attachments) {
          if (att.localPath.trim().isNotEmpty) {
            registerDoc(
              fileName: att.name,
              mimeType: att.mimeType,
              localPath: att.localPath,
              sourceTarget: src.name,
            );
          }
        }
        final roleTag = (!m.isSelf && m.senderRole.trim().isNotEmpty)
            ? ' [${m.senderRole.trim()}]'
            : '';
        final atts = m.attachments.isNotEmpty
            ? ' (File: ${m.attachments.map((a) => a.name).join(", ")})'
            : '';
        buf.writeln('[${m.timeLabel}] ${m.sender}$roleTag: ${m.text}$atts');
      }
    }

    if (shareableFiles.isNotEmpty) {
      buf.writeln('\nDANH SÁCH FILE / CÔNG VĂN CÓ SẴN ĐỂ GỬI KÈM (chỉ điền vào attachFileIds khi thực sự cần thiết):');
      for (final doc in shareableFiles.values) {
        final official = doc.isOfficialDocument ? ' [Công văn]' : '';
        buf.writeln('- [${doc.docId}] ${doc.fileName}$official (từ "${doc.sourceTarget}")');
      }
    }

    if (myPendingTasks.isNotEmpty || myPendingReminders.isNotEmpty) {
      buf.writeln('\n[LỊCH VIỆC & NHẮC HẸN HIỆN TẠI CỦA TÔI (Việc của mình)]:');
      for (final tk in myPendingTasks) {
        buf.writeln(
            '- Công việc: ${tk.title}${tk.deadline.isNotEmpty ? " (Hạn: ${tk.deadline})" : ""}${tk.sourceTarget.isNotEmpty ? " [Từ: ${tk.sourceTarget}]" : ""}');
      }
      for (final rm in myPendingReminders) {
        final dt = rm.scheduledAt;
        final dtStr =
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} ${dt.day}/${dt.month}';
        buf.writeln('- Lịch hẹn: ${rm.title} lúc $dtStr${rm.description.isNotEmpty ? " (${rm.description})" : ""}');
      }
    }

    var out = buf.toString().trim();
    if (out.length > maxTotalChars) {
      out = out.substring(0, maxTotalChars);
    }
    return _SharedSourceBundle(
      contextText: out,
      shareableFiles: shareableFiles,
    );
  }

  Future<void> _scheduleWakeForSharedSource(MonitoredTarget source) async {
    if (!_pendingWakeSharedSources.any((s) => s.id == source.id)) {
      _pendingWakeSharedSources.add(source);
    }
    if (settings.pauseZaloWebForPhoneNotif || _webController == null) {
      _restoreWebPausedAfterWake = true;
      _wakeCatalogLoaded = true;
      _wakeFinalMsgCheckDone = false;
      statusLog =
          'Đánh thức nhanh Zalo Web để tải công văn mới từ nguồn "${source.name}"...';
      notifyListeners();
      await setPauseZaloWebForPhoneNotif(false);
      _armWakeSafetyTimeout(seconds: 60);
    } else {
      await _runPendingWakeJobs();
    }
  }

  void _armWakeSafetyTimeout({int seconds = 60}) {
    _wakeRepauseTimer?.cancel();
    if (!_restoreWebPausedAfterWake) return;
    // Chỉ là bảo hiểm tối đa nếu mạng đơ; bình thường sẽ ngắt ngay khi tải xong hoàn toàn
    _wakeRepauseTimer = Timer(Duration(seconds: seconds), () async {
      if (!_restoreWebPausedAfterWake) return;
      _restoreWebPausedAfterWake = false;
      _pendingSilentCatalogSync = false;
      isSyncingTargets = false;
      loadingMessage = '';
      if (_pendingLearnTargetId.isEmpty &&
          settings.autoPauseZaloWeb &&
          currentTabIndex != 0) {
        await setPauseZaloWebForPhoneNotif(true);
        statusLog = 'Đã hoàn tất phiên đồng bộ ngầm và tự ngắt Zalo Web.';
        notifyListeners();
      }
    });
  }

  void _scheduleWakeCompletionCheck() {
    _wakeIdlePollTimer?.cancel();
    if (!_restoreWebPausedAfterWake) return;
    _wakeIdlePollTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_tryCompleteWakeAndRepause());
    });
  }

  Future<void> _tryCompleteWakeAndRepause() async {
    if (!_restoreWebPausedAfterWake) return;
    // Chưa xong nếu còn tác vụ đồng bộ, phân tích AI, tải file, gom tin nhắn hay gửi công văn
    final stillBusy = _pendingSilentCatalogSync ||
        _pendingWakeSharedSources.isNotEmpty ||
        _pendingWakeFileJobs.isNotEmpty ||
        isSyncingTargets ||
        _analyzingTargetKeys.isNotEmpty ||
        isDownloadingFile ||
        _webDebounceBuffers.isNotEmpty ||
        _deferredReplyMessages.isNotEmpty ||
        !_wakeCatalogLoaded;
    if (stillBusy) {
      _scheduleWakeCompletionCheck();
      return;
    }

    // Quét chốt 1 vòng tất cả hội thoại đang theo dõi qua RAM API để KHÔNG BỎ LỠ tin nhắn mới nào xuất hiện trong lúc Zalo Web đang mở!
    if (!_wakeFinalMsgCheckDone && _webController != null) {
      _wakeFinalMsgCheckDone = true;
      try {
        final monitoredForBg = targets
            .where((t) =>
                (t.isMonitored || t.isSharedSource) && t.zaloId.trim().isNotEmpty)
            .map((t) => {
                  'zaloId': t.zaloId.trim(),
                  'name': t.name,
                  'isGroup': t.isGroup,
                })
            .toList();
        if (monitoredForBg.isNotEmpty) {
          await _webController!.evaluateJavascript(
            source: ZaloJsBridge.buildScanMonitoredBackgroundCall(monitoredForBg),
          );
        }
      } catch (_) {}
      // Chờ 3 giây để nếu có tin mới vừa đọc ra thì AI/thông báo kịp chạy rồi mới kiểm tra lại
      _wakeIdlePollTimer?.cancel();
      _wakeIdlePollTimer = Timer(const Duration(seconds: 3), () {
        unawaited(_tryCompleteWakeAndRepause());
      });
      return;
    }

    // Mọi thứ đã tải xong, đọc xong & báo tin xong hoàn toàn -> giờ mới tự ngắt Zalo Web!
    _wakeRepauseTimer?.cancel();
    _wakeIdlePollTimer?.cancel();
    _restoreWebPausedAfterWake = false;
    if (_pendingLearnTargetId.isEmpty &&
        settings.autoPauseZaloWeb &&
        currentTabIndex != 0) {
      await setPauseZaloWebForPhoneNotif(true);
      statusLog = 'Đã tải xong danh bạ, kiểm tra tin mới và tự ngắt Zalo Web.';
      notifyListeners();
    }
  }

  Future<void> _runPendingWakeJobs() async {
    final wc = _webController;
    if (wc == null) return;
    if (_pendingSilentCatalogSync) {
      _pendingSilentCatalogSync = false;
      try {
        await wc.evaluateJavascript(source: ZaloJsBridge.initScript);
        await wc.evaluateJavascript(
          source: 'window.__zaloWatchScanConversations(true);',
        );
        final monitoredForBg = targets
            .where((t) =>
                (t.isMonitored || t.isSharedSource) && t.zaloId.trim().isNotEmpty)
            .map((t) => {
                  'zaloId': t.zaloId.trim(),
                  'name': t.name,
                  'isGroup': t.isGroup,
                })
            .toList();
        if (monitoredForBg.isNotEmpty) {
          await wc.evaluateJavascript(
            source: ZaloJsBridge.buildScanMonitoredBackgroundCall(monitoredForBg),
          );
        }
      } catch (_) {}
      isSyncingTargets = false;
      loadingMessage = '';
      notifyListeners();
    }
    if (_pendingWakeSharedSources.isNotEmpty) {
      final batch = List<MonitoredTarget>.from(_pendingWakeSharedSources);
      _pendingWakeSharedSources.clear();
      try {
        await wc.evaluateJavascript(source: ZaloJsBridge.initScript);
        final payload = batch
            .where((t) => t.zaloId.trim().isNotEmpty)
            .map((t) => {
                  'zaloId': t.zaloId.trim(),
                  'name': t.name,
                  'isGroup': t.isGroup,
                })
            .toList();
        if (payload.isNotEmpty) {
          await wc.evaluateJavascript(
            source: ZaloJsBridge.buildScanMonitoredBackgroundCall(payload),
          );
        }
      } catch (_) {}
    }
    if (_pendingWakeFileJobs.isNotEmpty) {
      final jobs = List<_PendingWakeFileJob>.from(_pendingWakeFileJobs);
      _pendingWakeFileJobs.clear();
      for (final job in jobs) {
        await _executeSendDocsNow(job.target, job.docs);
      }
    }
    if (_restoreWebPausedAfterWake) {
      _scheduleWakeCompletionCheck();
    }
  }

  Future<void> _enqueueHeadlessFileSend(
    MonitoredTarget target,
    List<_ShareableDoc> docs,
  ) async {
    if (docs.isEmpty) return;
    _headlessFileQueue.add(_PendingWakeFileJob(target: target, docs: docs));
    if (_isHeadlessFileSending) return;
    _isHeadlessFileSending = true;
    try {
      while (_headlessFileQueue.isNotEmpty) {
        final job = _headlessFileQueue.removeAt(0);
        final ok = await _sendDocsViaHeadlessZaloWeb(job.target, job.docs);
        if (!ok) {
          // Dự phòng: xếp lại vào hàng đợi đánh thức khi mở app
          _pendingWakeFileJobs.add(job);
          if (!isAppInBackground &&
              (settings.pauseZaloWebForPhoneNotif || _webController == null)) {
            _restoreWebPausedAfterWake = true;
            _wakeCatalogLoaded = true;
            _wakeFinalMsgCheckDone = false;
            await setPauseZaloWebForPhoneNotif(false);
            _armWakeSafetyTimeout(seconds: 60);
          }
        }
      }
    } finally {
      _isHeadlessFileSending = false;
    }
  }

  /// Mở phiên Zalo Web ẩn (HeadlessInAppWebView) dùng chung cookie để gửi file công văn ngay cả khi app đang chạy nền.
  Future<bool> _sendDocsViaHeadlessZaloWeb(
    MonitoredTarget target,
    List<_ShareableDoc> docs,
  ) async {
    if (kIsWeb || !Platform.isAndroid || docs.isEmpty) return false;
    HeadlessInAppWebView? headless;
    InAppWebViewController? ctrl;
    final loadedCompleter = Completer<void>();
    var sentCount = 0;

    statusLog =
        'Đang mở phiên Zalo Web ẩn để gửi ${docs.length} công văn tới "${target.name}"...';
    notifyListeners();

    try {
      headless = HeadlessInAppWebView(
        initialSize: const Size(1280, 900),
        initialUrlRequest: URLRequest(url: WebUri('https://chat.zalo.me/')),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          databaseEnabled: true,
          thirdPartyCookiesEnabled: true,
          mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
          preferredContentMode: UserPreferredContentMode.DESKTOP,
          userAgent: ZaloJsBridge.desktopUserAgent,
          useHybridComposition: true,
        ),
        onWebViewCreated: (controller) {
          ctrl = controller;
          controller.addJavaScriptHandler(
            handlerName: 'ZaloWatch',
            callback: (args) {
              return null;
            },
          );
        },
        onLoadStop: (controller, url) {
          ctrl = controller;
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
      await loadedCompleter.future
          .timeout(const Duration(seconds: 15), onTimeout: () {});

      final wc = ctrl;
      if (wc == null) return false;

      if (settings.keepPhoneZaloNotifications) {
        try {
          await wc.evaluateJavascript(
              source: ZaloJsBridge.keepPhoneNotifStartScript);
        } catch (_) {}
      }

      // Chờ Zalo Web SPA hoàn tất đăng nhập từ cookie sẵn có (tối đa ~16s)
      var zaloReady = false;
      for (var i = 0; i < 22; i++) {
        await Future.delayed(const Duration(milliseconds: 700));
        try {
          final state = await wc.evaluateJavascript(source: """
            (function() {
              if (document.querySelector('[data-id="div_Conv_Item"], .conv-item, #contact-search-input, #richInput, #input_line_0')) return 'READY';
              if (document.querySelector('.qrcode, canvas[aria-label*="QR"], [class*="qrcode"]')) return 'QR';
              return 'LOADING';
            })();
          """);
          final st = (state ?? '').toString().replaceAll('"', '').trim();
          if (st == 'READY') {
            zaloReady = true;
            break;
          }
          if (st == 'QR') {
            unawaited(logError(
              'Không thể gửi file ngầm (chưa đăng nhập Zalo Web)',
              'Hãy mở tab Zalo Web đăng nhập 1 lần để app tự gửi file công văn khi chạy ẩn.',
              targetName: target.name,
            ));
            for (final doc in docs) {
              unawaited(_notifyQuickShareToZaloApp(doc, target.name));
            }
            return false;
          }
        } catch (_) {}
      }
      if (!zaloReady) {
        for (final doc in docs) {
          unawaited(_notifyQuickShareToZaloApp(doc, target.name));
        }
        return false;
      }

      await wc.evaluateJavascript(source: ZaloJsBridge.initScript);
      await Future.delayed(const Duration(milliseconds: 600));

      await wc.evaluateJavascript(
        source: ZaloJsBridge.buildOpenConversationCall(
          target.name,
          zaloId: target.zaloId.trim(),
        ),
      );
      await Future.delayed(const Duration(milliseconds: 1400));

      for (final doc in docs) {
        try {
          final file = File(doc.localPath);
          if (!await file.exists()) continue;
          final bytes = await file.readAsBytes();
          if (bytes.isEmpty || bytes.length > 15 * 1024 * 1024) continue;
          final b64 = base64Encode(bytes);
          await wc.evaluateJavascript(
            source: ZaloJsBridge.buildSendFileCall(
              zaloId: target.zaloId.trim(),
              targetName: target.name,
              fileName: doc.fileName,
              mimeType: doc.mimeType,
              base64Data: b64,
            ),
          );
          sentCount++;
          await Future.delayed(const Duration(milliseconds: 3000));
        } catch (e) {
          unawaited(logError(
            'Lỗi gửi kèm tệp ở chế độ ẩn',
            'Tệp "${doc.fileName}": $e',
            targetName: target.name,
          ));
        }
      }

      if (sentCount > 0) {
        statusLog =
            'Đã gửi ngầm $sentCount công văn/văn bản tới "${target.name}".';
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      unawaited(logError(
        'Lỗi khởi tạo Zalo Web ẩn gửi file',
        '$e',
        targetName: target.name,
      ));
      return false;
    } finally {
      try {
        await headless?.dispose();
      } catch (_) {}
    }
  }

  Future<void> _executeSendDocsNow(
    MonitoredTarget target,
    List<_ShareableDoc> docs,
  ) async {
    final wc = _webController;
    if (wc == null || docs.isEmpty) return;
    for (final doc in docs) {
      try {
        final file = File(doc.localPath);
        if (!await file.exists()) {
          unawaited(logError(
            'Không tìm thấy tệp công văn để gửi kèm',
            'Tệp "${doc.fileName}" không còn trên bộ nhớ máy.',
            targetName: target.name,
          ));
          continue;
        }
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty || bytes.length > 15 * 1024 * 1024) {
          unawaited(logError(
            'Tệp quá lớn để tự động gửi kèm',
            'Tệp "${doc.fileName}" vượt quá giới hạn 15MB (${(bytes.length / (1024 * 1024)).toStringAsFixed(1)}MB).',
            targetName: target.name,
          ));
          continue;
        }
        final b64 = base64Encode(bytes);
        await wc.evaluateJavascript(
          source: ZaloJsBridge.buildSendFileCall(
            zaloId: target.zaloId.trim(),
            targetName: target.name,
            fileName: doc.fileName,
            mimeType: doc.mimeType,
            base64Data: b64,
          ),
        );
        await Future.delayed(const Duration(milliseconds: 1800));
      } catch (e) {
        unawaited(logError(
          'Lỗi khi chuẩn bị gửi kèm tệp',
          'Tệp "${doc.fileName}": $e',
          targetName: target.name,
        ));
      }
    }
  }

  Future<void> _notifyQuickShareToZaloApp(
    _ShareableDoc doc,
    String targetName,
  ) async {
    try {
      await _fileChannel.invokeMethod<bool>('notifyShareFileToZalo', {
        'path': doc.localPath,
        'fileName': doc.fileName,
        'mimeType': doc.mimeType,
        'targetName': targetName,
      });
    } catch (_) {}
  }

  Future<String> shareFileAnalysisToZaloApp(FileAnalysis f) async {
    final path = f.localPath.trim();
    if (path.isEmpty || !File(path).existsSync()) {
      return 'Tệp "${f.fileName}" chưa có bản lưu trên máy để gửi thẳng qua app Zalo.';
    }
    try {
      final ok = await _fileChannel.invokeMethod<bool>('shareFileToZalo', {
        'path': path,
        'mimeType': f.mimeType,
      });
      if (ok == true) {
        return 'Đã mở app Zalo để gửi "${f.fileName}" (không cần đăng nhập Zalo Web).';
      }
      return 'Không thể mở app Zalo để chia sẻ "${f.fileName}".';
    } catch (e) {
      return 'Lỗi chia sẻ tệp qua app Zalo: $e';
    }
  }

  Future<void> _sendAttachedFilesForReplies(
    MonitoredTarget target,
    List<AiReplyItem> replies,
    Map<String, _ShareableDoc> shareableFiles, {
    List<ZaloMessage> incomingMessages = const [],
  }) async {
    final docs = <_ShareableDoc>[];
    final seenIds = <String>{};
    final seenFileKeys = <String>{};
    bool tryAddDoc(String id, _ShareableDoc doc) {
      final nameKey = doc.fileName.trim().toLowerCase();
      final pathKey = doc.localPath.trim().toLowerCase();
      if (!seenIds.add(id)) return false;
      if (nameKey.isNotEmpty && !seenFileKeys.add('n:$nameKey')) return false;
      if (pathKey.isNotEmpty && !seenFileKeys.add('p:$pathKey')) return false;
      docs.add(doc);
      return true;
    }
    for (final r in replies) {
      for (final id in r.attachFileIds) {
        final doc = shareableFiles[id];
        if (doc != null && tryAddDoc(id, doc)) {
          if (docs.length >= 2) break;
        }
      }
      if (docs.length >= 2) break;
    }
    // Tự động chọn văn bản/công văn THỰC SỰ KHỚP nội dung nếu AI chưa điền attachFileIds hoặc Kotlin đã trả lời chữ trước đó
    if (docs.isEmpty && shareableFiles.isNotEmpty && incomingMessages.isNotEmpty) {
      final qText = incomingMessages.map((m) => m.text).join(' ').trim();
      final normQ = LocalSearchService.normalizeVi(qText);
      final asksForDoc = RegExp(
        r'(cong van|van ban|tai lieu|file|gui em|gui anh|gui chi|gui co|gui chu|gui bac|gui lai|file dau|ke hoach|quyet dinh|bieu mau|huong dan|bao cao|thong bao)',
      ).hasMatch(normQ);
      if (asksForDoc) {
        final replyHint = replies.map((r) => r.replyText).join(' ');
        final recentChat = messages
            .where((m) => m.targetName.toLowerCase() == target.name.toLowerCase())
            .toList();
        final histSnippet = recentChat.length > 3
            ? recentChat.sublist(recentChat.length - 3).map((m) => m.text).join(' ')
            : recentChat.map((m) => m.text).join(' ');
        final combinedQuery = '$qText $replyHint $histSnippet'.trim();
        final scored = shareableFiles.entries.map((e) {
          final d = e.value;
          final bodySnippet = d.extractedText.length > 2500
              ? d.extractedText.substring(0, 2500)
              : d.extractedText;
          final s = LocalSearchService.scoreBm25Text(
            combinedQuery,
            '${d.fileName} ${d.summary} $bodySnippet ${d.sourceTarget}',
            candidateTitle: d.fileName,
          );
          return (id: e.key, doc: d, rawScore: s, totalScore: s + (d.isOfficialDocument && s >= 1.5 ? 1.0 : 0.0));
        }).toList()
          ..sort((a, b) => b.totalScore.compareTo(a.totalScore));
        // BẮT BUỘC có độ khớp nội dung thực sự (rawScore >= 1.5) — KHÔNG bao giờ gửi bừa file không liên quan!
        for (final item in scored) {
          if (item.rawScore >= 1.5 && tryAddDoc(item.id, item.doc)) {
            if (docs.length >= 2) break;
          }
        }
      }
    }
    if (docs.isEmpty) return;

    // Chống gửi trùng cùng 1 tệp cho cùng 1 nhóm trong vòng 60 giây
    final now = DateTime.now();
    _recentSentFilesByKey.removeWhere((_, ts) => now.difference(ts).inSeconds > 120);
    final freshDocs = <_ShareableDoc>[];
    for (final d in docs) {
      final k = '${target.name.trim().toLowerCase()}||${d.fileName.trim().toLowerCase()}';
      final lastTs = _recentSentFilesByKey[k];
      if (lastTs != null && now.difference(lastTs).inSeconds < 60) {
        continue;
      }
      _recentSentFilesByKey[k] = now;
      freshDocs.add(d);
    }
    if (freshDocs.isEmpty) return;

    // Khi app đang chạy ẩn hoặc Zalo Web đang tạm ngắt -> thử gửi ngầm bằng Headless WebView; nếu chưa đăng nhập Zalo Web -> báo thông báo 1 chạm gửi thẳng qua app Zalo Android
    if (isAppInBackground ||
        settings.pauseZaloWebForPhoneNotif ||
        _webController == null) {
      unawaited(_enqueueHeadlessFileSend(target, freshDocs));
      return;
    }

    // Đợi tin nhắn chữ gửi xong hoàn toàn trước khi gửi file đính kèm
    await Future.delayed(const Duration(milliseconds: 2400));
    await _executeSendDocsNow(target, freshDocs);
  }

  Future<void> toggleGlobalAutoReplyPaused() async {
    final next = !settings.globalAutoReplyPaused;
    await updateSettings(settings.copyWith(globalAutoReplyPaused: next));
    statusLog = next
        ? 'Đã TẠM DỪNG toàn bộ Tự trả lời.'
        : 'Đã BẬT LẠI Tự trả lời cho các nhóm đã cấu hình.';
    notifyListeners();
  }

  Future<void> refreshVaultStats() async {
    vaultStats = await _vault.getStats();
    notifyListeners();
  }

  bool isTargetStorageDisabled(String targetName) {
    final norm = targetName.trim().toLowerCase();
    if (norm.isEmpty) return false;
    for (final t in targets) {
      if (t.name.trim().toLowerCase() == norm) {
        return t.disableMessageStorage;
      }
    }
    return false;
  }

  Future<({bool ok, String reason})> authenticateDeviceLock({
    String title = 'Xác nhận khóa màn hình',
    String subtitle = 'Xác thực khóa màn hình điện thoại để xóa tin nhắn đã lưu',
  }) {
    return _vault.authenticateDeviceLock(title: title, subtitle: subtitle);
  }

  Future<void> setTargetDisableMessageStorage(
    String targetId,
    bool disabled,
  ) async {
    targets = targets
        .map((t) =>
            t.id == targetId ? t.copyWith(disableMessageStorage: disabled) : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<String> deleteStoredMessagesForTarget(String targetName) async {
    final clean = targetName.trim();
    if (clean.isEmpty) return 'Không xác định được hội thoại cần xóa.';
    final low = clean.toLowerCase();
    await _vault.deleteTargetVault(clean);
    await _localSearch.deleteTargetData(clean);
    final before = messages.length;
    messages = messages
        .where((m) => m.targetName.trim().toLowerCase() != low)
        .toList();
    if (messages.length != before) {
      await _storage.saveMessages(messages);
    }
    await refreshVaultStats();
    statusLog = 'Đã xóa toàn bộ tin nhắn đã lưu của "$clean".';
    notifyListeners();
    return statusLog;
  }

  Future<String> deleteAllStoredMessages() async {
    final removedVaults = await _vault.clearAllVaults();
    await _localSearch.clearAllMessagesAndSummaries();
    messages = [];
    await _storage.saveMessages(messages);
    await refreshVaultStats();
    statusLog =
        'Đã xóa toàn bộ kho tin nhắn đã lưu ($removedVaults hội thoại).';
    notifyListeners();
    return statusLog;
  }

  Future<String> _saveBytesToLocalCache(String fileName, Uint8List bytes) async {
    try {
      final saved = await _fileChannel.invokeMethod<String>(
        'saveFileToCache',
        {'fileName': fileName, 'bytes': bytes},
      );
      return (saved ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> _enrichMessagesWithOfflineStt(List<ZaloMessage> msgs) async {
    if (!settings.offlineSttEnabled ||
        !OfflineSttService.instance.isModelReadySync) {
      return;
    }
    for (var i = 0; i < msgs.length; i++) {
      final m = msgs[i];
      if (m.attachments.isEmpty) continue;
      if (m.text.contains('[Phiên âm thoại]') ||
          m.text.contains('[Phiên âm video]') ||
          m.text.contains('[Phân tích video')) {
        continue;
      }
      for (var ai = 0; ai < m.attachments.length; ai++) {
        final att = m.attachments[ai];
        final url = att.url.trim();
        if (url.isEmpty || !url.startsWith('http')) continue;
        final isVideo = OfflineSttService.isVideoFileName(att.name) ||
            att.mimeType.toLowerCase().startsWith('video/');
        final isAudio = !isVideo &&
            (OfflineSttService.isAudioOrVideoFileName(att.name) ||
                att.mimeType.toLowerCase().startsWith('audio/'));
        if (!isAudio && !(isVideo && settings.offlineSttAutoTranscribeVideos)) {
          continue;
        }
        try {
          final resp = await http
              .get(Uri.parse(url))
              .timeout(const Duration(seconds: 30));
          if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) continue;
          // Lưu bản gốc vào máy để người dùng ấn mở trực tiếp được
          final savedPath = await _saveBytesToLocalCache(att.name, resp.bodyBytes);
          final updatedAtts = List<ZaloAttachment>.from(m.attachments);
          if (savedPath.isNotEmpty) {
            updatedAtts[ai] = att.copyWith(localPath: savedPath);
          }

          final ext = att.name.contains('.')
              ? att.name.split('.').last.toLowerCase()
              : (isVideo ? 'mp4' : 'm4a');
          final sttRes = savedPath.isNotEmpty
              ? await OfflineSttService.instance.transcribeFile(savedPath)
              : await OfflineSttService.instance.transcribeBytes(
                  resp.bodyBytes,
                  ext: ext,
                );
          final transcript = sttRes.ok ? sttRes.text.trim() : '';

          String extraInfo = '';
          if (isVideo && savedPath.isNotEmpty) {
            final kfRes = await OfflineSttService.instance
                .extractVideoKeyframes(savedPath, count: 3);
            String videoSummary = '';
            if ((kfRes.frames.isNotEmpty || transcript.isNotEmpty) &&
                settings.orderedActiveProfiles.isNotEmpty) {
              videoSummary = await _ai.summarizeVideoFromFramesAndTranscript(
                settings: settings,
                fileName: att.name,
                frames: kfRes.frames,
                transcript: transcript,
                targetName: m.targetName,
              );
            }
            if (videoSummary.isNotEmpty) {
              extraInfo = '[Phân tích video (${kfRes.frames.length} ảnh + thoại)]: $videoSummary';
              if (transcript.isNotEmpty) {
                extraInfo += '\n[Lời nói trích xuất]: $transcript';
              }
            } else if (transcript.isNotEmpty) {
              extraInfo = '[Phiên âm video]: $transcript';
            }
            if (extraInfo.isNotEmpty) {
              final fa = FileAnalysis(
                id: 'vid_${DateTime.now().microsecondsSinceEpoch}',
                fileName: att.name,
                mimeType: att.mimeType.isNotEmpty ? att.mimeType : 'video/mp4',
                sourceTarget: m.targetName,
                sender: m.sender,
                summary: videoSummary.isNotEmpty ? videoSummary : transcript,
                keyPoints: [
                  if (kfRes.frames.isNotEmpty)
                    'Đã trích xuất ${kfRes.frames.length} khung hình + phiên âm offline',
                ],
                extractedTasks: const [],
                extractedText: transcript,
                localPath: savedPath,
                analyzedAt: DateTime.now(),
              );
              fileAnalyses = [fa, ...fileAnalyses];
              if (fileAnalyses.length > 250) {
                fileAnalyses = fileAnalyses.sublist(0, 250);
              }
              await _storage.saveFileAnalyses(fileAnalyses);
            }
          } else if (transcript.isNotEmpty) {
            extraInfo = '[Phiên âm thoại]: $transcript';
          }

          if (extraInfo.isNotEmpty || savedPath.isNotEmpty) {
            final mergedText = extraInfo.isEmpty
                ? m.text
                : (m.text.trim().isEmpty
                    ? extraInfo
                    : '${m.text.trim()}\n$extraInfo');
            msgs[i] = ZaloMessage(
              id: m.id,
              targetName: m.targetName,
              sender: m.sender,
              senderRole: m.senderRole,
              replyToSender: m.replyToSender,
              text: mergedText,
              timeLabel: m.timeLabel,
              isSelf: m.isSelf,
              capturedAt: m.capturedAt,
              attachments: updatedAtts,
            );
            if (extraInfo.isNotEmpty) {
              statusLog =
                  'Đã phân tích ${isVideo ? "video (ảnh + thoại)" : "tin nhắn thoại"} của ${m.sender}.';
            }
            break;
          }
        } catch (_) {}
      }
    }
  }

  Future<void> _enrichMessagesWithWebLinks(List<ZaloMessage> msgs) async {
    if (!settings.autoInspectLinks) return;
    var inspectedCount = 0;
    for (var i = 0; i < msgs.length && inspectedCount < 1; i++) {
      final m = msgs[i];
      if (m.isSelf || m.text.trim().isEmpty) continue;
      if (m.text.contains('[Nội dung link')) continue;
      final urls = WebLinkInspectorService.extractInspectableUrls(m.text);
      if (urls.isEmpty) continue;
      final url = urls.first;
      inspectedCount++;
      try {
        statusLog = 'Đang mở ngầm đường link qua WebView để phân tích...';
        notifyListeners();
        final insp = await WebLinkInspectorService.instance.inspectUrl(url);
        if (!insp.ok) continue;
        String summary = '';
        if (settings.orderedActiveProfiles.isNotEmpty &&
            (insp.screenshotBytes != null || insp.textExcerpt.length > 360)) {
          summary = await _ai.summarizeWebLink(
            settings: settings,
            inspection: insp,
          );
        }
        if (summary.isEmpty) {
          final fallbackParts = <String>[
            if (insp.title.isNotEmpty) insp.title,
            if (insp.textExcerpt.isNotEmpty)
              (insp.textExcerpt.length > 420
                  ? '${insp.textExcerpt.substring(0, 420)}...'
                  : insp.textExcerpt),
          ];
          summary = fallbackParts.join(' — ');
        }
        if (summary.trim().isEmpty) continue;
        final titleTag = insp.title.isNotEmpty ? ' (${insp.title})' : '';
        final shotTag = insp.screenshotBytes != null ? ' [đã chụp ảnh màn hình]' : '';
        final enrichedText =
            '${m.text.trim()}\n[Nội dung link$titleTag$shotTag]: ${summary.trim()}';
        msgs[i] = ZaloMessage(
          id: m.id,
          targetName: m.targetName,
          sender: m.sender,
          senderRole: m.senderRole,
          replyToSender: m.replyToSender,
          text: enrichedText,
          timeLabel: m.timeLabel,
          isSelf: m.isSelf,
          capturedAt: m.capturedAt,
          attachments: m.attachments,
        );
        statusLog = 'Đã đọc & phân tích nội dung đường link$titleTag.';
      } catch (_) {}
    }
  }

  Future<({
    bool ok,
    String fileName,
    String text,
    String summary,
    List<Uint8List> frames,
    double durationSec,
    String error,
  })> pickAndTranscribeMediaOffline({
    void Function(String stage)? onStage,
  }) async {
    final st = await OfflineSttService.instance.getStatus();
    if (!st.isReady) {
      return (
        ok: false,
        fileName: '',
        text: '',
        summary: '',
        frames: <Uint8List>[],
        durationSec: 0.0,
        error: 'Bạn cần tải mô hình tiếng Việt Offline (~74 MB) trước khi trích xuất.',
      );
    }
    onStage?.call('Đang mở trình chọn tệp âm thanh / video...');
    final picked = await OfflineSttService.instance.pickMediaFileToTempPath();
    if (picked == null) {
      return (
        ok: false,
        fileName: '',
        text: '',
        summary: '',
        frames: <Uint8List>[],
        durationSec: 0.0,
        error: 'Đã hủy chọn tệp.',
      );
    }
    try {
      final isVideo = OfflineSttService.isVideoFileName(picked.name);
      List<Uint8List> frames = <Uint8List>[];
      if (isVideo) {
        onStage?.call('Đang trích xuất 3 khung hình đại diện từ "${picked.name}"...');
        final kf = await OfflineSttService.instance
            .extractVideoKeyframes(picked.path, count: 3);
        frames = kf.frames;
      }
      onStage?.call('Đang tách âm thanh & phiên âm offline "${picked.name}"...');
      final res = await OfflineSttService.instance.transcribeFile(picked.path);
      String summary = '';
      if (isVideo &&
          (frames.isNotEmpty || res.text.trim().isNotEmpty) &&
          settings.orderedActiveProfiles.isNotEmpty) {
        onStage?.call('Đang tổng hợp hình ảnh + lời nói từ video...');
        summary = await _ai.summarizeVideoFromFramesAndTranscript(
          settings: settings,
          fileName: picked.name,
          frames: frames,
          transcript: res.text,
        );
      }
      return (
        ok: res.ok || frames.isNotEmpty,
        fileName: picked.name,
        text: res.text,
        summary: summary,
        frames: frames,
        durationSec: res.durationSec,
        error: res.ok || frames.isNotEmpty ? '' : res.error,
      );
    } finally {
      try {
        final f = File(picked.path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<String> cleanOldCachedFiles({int olderThanDays = 30}) async {
    final res = await _vault.cleanOldCachedFiles(olderThanDays: olderThanDays);
    final deleted = res['deletedCount'] ?? 0;
    final freedBytes = res['freedBytes'] ?? 0;
    await refreshVaultStats();
    if (deleted == 0) {
      return 'Không có tệp gốc nào cũ hơn $olderThanDays ngày cần dọn.';
    }
    final mb = (freedBytes / (1024 * 1024)).toStringAsFixed(2);
    return 'Đã dọn $deleted tệp gốc cũ hơn $olderThanDays ngày (giải phóng $mb MB). Toàn bộ tin nhắn mã hóa & tóm tắt vẫn được giữ nguyên.';
  }

  Future<void> updateTargetAllowShareAttachments(
      String targetId, bool value) async {
    targets = targets
        .map((t) =>
            t.id == targetId ? t.copyWith(allowShareAttachments: value) : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> updateTargetSharedSource(String targetId, bool value) async {
    targets = targets.map((t) {
      if (t.id != targetId) return t;
      return t.copyWith(
        isSharedSource: value,
        isMonitored: value ? true : t.isMonitored,
      );
    }).toList();
    await _storage.saveTargets(targets);
    statusLog = value
        ? 'Đã bật trích xuất làm Nguồn tin chung (tự bật theo dõi để cập nhật liên tục).'
        : 'Đã tắt Nguồn tin chung.';
    notifyListeners();
  }

  Future<void> updateTargetCanUseSharedSources(
      String targetId, bool value) async {
    targets = targets
        .map((t) =>
            t.id == targetId ? t.copyWith(canUseSharedSources: value) : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> toggleAllowedSharedSourceForTarget(
      String targetId, String sourceId) async {
    targets = targets.map((t) {
      if (t.id != targetId) return t;
      final list = List<String>.from(t.allowedSharedSourceIds);
      if (list.contains(sourceId)) {
        list.remove(sourceId);
      } else {
        list.add(sourceId);
      }
      return t.copyWith(allowedSharedSourceIds: list);
    }).toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> updateTargetAlertLevel(
      String targetId, MonitorAlertLevel level) async {
    targets = targets
        .map((t) => t.id == targetId
            ? t.copyWith(
                alertLevel: level,
                speakNotification: level == MonitorAlertLevel.soundAndVoice,
              )
            : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> updateTargetMinNotifyImportance(
      String targetId, MessageNotifyThreshold? threshold) async {
    targets = targets
        .map((t) => t.id == targetId
            ? t.copyWith(
                minNotifyImportance: threshold,
                clearMinNotifyImportance: threshold == null,
              )
            : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> updateTargetVoiceSettings(
    String targetId, {
    bool? speakNotification,
    double? voiceVolume,
  }) async {
    targets = targets
        .map((t) => t.id == targetId
            ? t.copyWith(
                speakNotification: speakNotification ?? t.speakNotification,
                voiceVolume: voiceVolume != null
                    ? voiceVolume.clamp(0.1, 1.0)
                    : t.voiceVolume,
              )
            : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> testTargetVoiceVolume(String targetName, double volume) async {
    final pct = (volume.clamp(0.1, 1.0) * 100).round();
    await _reminderService.speakVietnamese(
      'Thử đọc thông báo cho $targetName ở mức âm lượng $pct phần trăm.',
      speechRate: settings.ttsSpeechRate,
      volume: volume.clamp(0.1, 1.0),
    );
  }

  Future<void> updateTargetRoleNote(String targetId, String roleNote) async {
    targets = targets
        .map((t) =>
            t.id == targetId ? t.copyWith(myRoleNote: roleNote.trim()) : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  FileAnalysis? findFileAnalysis(String fileName, {String? targetName}) {
    final lower = fileName.trim().toLowerCase();
    for (final f in fileAnalyses) {
      if (f.fileName.trim().toLowerCase() == lower &&
          (targetName == null ||
              targetName.isEmpty ||
              f.sourceTarget.toLowerCase() == targetName.toLowerCase())) {
        return f;
      }
    }
    for (final f in fileAnalyses) {
      if (f.fileName.trim().toLowerCase() == lower) {
        return f;
      }
    }
    return null;
  }

  Future<bool> openLocalFile(String path, {String mimeType = ''}) async {
    if (path.trim().isEmpty) return false;
    try {
      final ok = await _fileChannel.invokeMethod<bool>(
        'openLocalFile',
        {'path': path, 'mimeType': mimeType},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  KnowledgeFile? _findKnowledgeFileByName(String fileName, {String? targetName}) {
    final lower = fileName.trim().toLowerCase();
    if (lower.isEmpty) return null;
    if (targetName != null && targetName.trim().isNotEmpty) {
      final tLower = targetName.trim().toLowerCase();
      for (final t in targets) {
        if (t.name.trim().toLowerCase() == tLower) {
          for (final kf in t.knowledgeFiles) {
            if (kf.name.trim().toLowerCase() == lower) return kf;
          }
        }
      }
    }
    for (final kf in settings.globalKnowledgeFiles) {
      if (kf.name.trim().toLowerCase() == lower) return kf;
    }
    for (final t in targets) {
      for (final kf in t.knowledgeFiles) {
        if (kf.name.trim().toLowerCase() == lower) return kf;
      }
    }
    return null;
  }

  Future<String> openOrFetchAttachment({
    required ZaloAttachment attachment,
    required String targetName,
    required String sender,
  }) async {
    final analysis = findFileAnalysis(attachment.name, targetName: targetName);
    final kbFile = _findKnowledgeFileByName(attachment.name, targetName: targetName);
    final candidates = <MapEntry<String, String>>[
      if (attachment.localPath.isNotEmpty)
        MapEntry(attachment.localPath, attachment.mimeType),
      if (analysis != null && analysis.localPath.isNotEmpty)
        MapEntry(analysis.localPath, analysis.mimeType),
      if (kbFile != null && kbFile.localPath.isNotEmpty)
        MapEntry(kbFile.localPath, kbFile.mimeType),
    ];
    for (final c in candidates) {
      final opened = await openLocalFile(
        c.key,
        mimeType: c.value.isNotEmpty ? c.value : attachment.mimeType,
      );
      if (opened) return 'opened';
    }

    _pendingOpenFileName = attachment.name;
    if (attachment.url.isNotEmpty) {
      await _fetchAttachmentSmart(
        url: attachment.url,
        fileName: attachment.name,
        targetName: targetName,
        sender: sender,
        mimeHint: attachment.mimeType,
      );
      return 'fetched';
    }

    if (_webController != null) {
      if (activeChatTitle.toLowerCase() != targetName.toLowerCase() &&
          targetName.isNotEmpty) {
        await openTargetInWebView(targetName);
        await Future.delayed(const Duration(milliseconds: 900));
      }
      await _webController!.evaluateJavascript(
        source: ZaloJsBridge.buildClickFileDownloadCall(attachment.name),
      );
      return 'triggered';
    }

    if (targetName.trim().isNotEmpty) {
      await openTargetInWebView(targetName);
      return 'opened_chat';
    }
    return 'unavailable';
  }

  Future<String> openFileAnalysis(FileAnalysis f) async {
    if (f.localPath.isNotEmpty) {
      final opened = await openLocalFile(f.localPath, mimeType: f.mimeType);
      if (opened) return 'opened';
    }

    final kbFile = _findKnowledgeFileByName(f.fileName, targetName: f.sourceTarget);
    if (kbFile != null && kbFile.localPath.isNotEmpty) {
      final opened = await openLocalFile(kbFile.localPath, mimeType: kbFile.mimeType);
      if (opened) return 'opened';
    }

    final lowerName = f.fileName.trim().toLowerCase();
    for (final m in messages.reversed) {
      for (final att in m.attachments) {
        if (att.name.trim().toLowerCase() == lowerName) {
          if (att.localPath.isNotEmpty && att.localPath != f.localPath) {
            final opened = await openLocalFile(
              att.localPath,
              mimeType: att.mimeType.isNotEmpty ? att.mimeType : f.mimeType,
            );
            if (opened) return 'opened';
          }
          if (att.url.isNotEmpty) {
            return openOrFetchAttachment(
              attachment: att,
              targetName: m.targetName.isNotEmpty ? m.targetName : f.sourceTarget,
              sender: m.sender.isNotEmpty ? m.sender : f.sender,
            );
          }
        }
      }
    }

    return 'view_text';
  }

  Future<bool> openKnowledgeFile(KnowledgeFile kf) async {
    if (kf.localPath.isNotEmpty) {
      final opened = await openLocalFile(kf.localPath, mimeType: kf.mimeType);
      if (opened) return true;
    }
    final analysis = findFileAnalysis(kf.name);
    if (analysis != null && analysis.localPath.isNotEmpty) {
      final opened = await openLocalFile(
        analysis.localPath,
        mimeType: analysis.mimeType.isNotEmpty ? analysis.mimeType : kf.mimeType,
      );
      if (opened) return true;
    }
    return false;
  }

  List<String> _extractTaskDocCandidates(WorkTask task) {
    final out = <String>[];
    final seen = <String>{};
    void addName(String raw) {
      final clean = raw.trim();
      if (clean.isEmpty) return;
      final low = clean.toLowerCase();
      if (seen.add(low)) out.add(clean);
    }

    if (task.requiredDocs.trim().isNotEmpty) {
      for (final part in task.requiredDocs.split(RegExp(r'[,;\n]+'))) {
        addName(part);
      }
    }
    final desc = task.description.trim();
    const prefix = 'trích xuất từ file:';
    final idx = desc.toLowerCase().indexOf(prefix);
    if (idx >= 0) {
      addName(desc.substring(idx + prefix.length));
    }
    return out;
  }

  String _baseFileNameNoExt(String name) {
    final clean = name.trim().toLowerCase();
    final dot = clean.lastIndexOf('.');
    return dot > 0 ? clean.substring(0, dot) : clean;
  }

  FileAnalysis? findFileAnalysisForTask(WorkTask task) {
    final candidates = _extractTaskDocCandidates(task);
    if (candidates.isEmpty) return null;
    final srcLow = task.sourceTarget.trim().toLowerCase();

    for (final cName in candidates) {
      final exact = findFileAnalysis(cName, targetName: task.sourceTarget);
      if (exact != null) return exact;
    }

    // Khớp mờ theo tên chứa nhau hoặc bỏ phần mở rộng
    for (final cName in candidates) {
      final cLow = cName.toLowerCase();
      final cBase = _baseFileNameNoExt(cName);
      if (cBase.length < 3) continue;
      for (final f in fileAnalyses) {
        final fLow = f.fileName.trim().toLowerCase();
        final fBase = _baseFileNameNoExt(f.fileName);
        final sameTarget =
            srcLow.isEmpty || f.sourceTarget.trim().toLowerCase() == srcLow;
        if (sameTarget &&
            (fLow.contains(cLow) ||
                cLow.contains(fLow) ||
                fBase == cBase ||
                fBase.contains(cBase) ||
                cBase.contains(fBase))) {
          return f;
        }
      }
      for (final f in fileAnalyses) {
        final fLow = f.fileName.trim().toLowerCase();
        final fBase = _baseFileNameNoExt(f.fileName);
        if (fLow.contains(cLow) ||
            cLow.contains(fLow) ||
            fBase == cBase ||
            (cBase.length >= 5 && (fBase.contains(cBase) || cBase.contains(fBase)))) {
          return f;
        }
      }
    }
    return null;
  }

  Future<Map<String, String>> openTaskDocument(WorkTask task) async {
    final analysis = findFileAnalysisForTask(task);
    if (analysis != null) {
      final st = await openFileAnalysis(analysis);
      final body = analysis.extractedText.trim().isNotEmpty
          ? analysis.extractedText.trim()
          : [
              if (analysis.summary.trim().isNotEmpty)
                'Tóm tắt:\n${analysis.summary.trim()}',
              if (analysis.keyPoints.isNotEmpty)
                'Ý chính:\n${analysis.keyPoints.map((e) => '• $e').join('\n')}',
              if (analysis.extractedTasks.isNotEmpty)
                'Đầu việc:\n${analysis.extractedTasks.map((e) => '✓ $e').join('\n')}',
            ].join('\n\n');
      return {
        'status': st,
        'title': analysis.fileName,
        'summary': analysis.summary.trim(),
        'text': body,
      };
    }

    final candidates = _extractTaskDocCandidates(task);
    for (final cName in candidates) {
      final kf = _findKnowledgeFileByName(cName, targetName: task.sourceTarget);
      if (kf != null) {
        final opened = await openKnowledgeFile(kf);
        return {
          'status': opened ? 'opened' : 'view_text',
          'title': kf.name,
          'summary': '',
          'text': kf.contentText.trim(),
        };
      }
    }

    // Tìm trực tiếp trong đính kèm tin nhắn Zalo để mở hoặc tải lại
    for (final cName in candidates) {
      final cLow = cName.toLowerCase();
      final cBase = _baseFileNameNoExt(cName);
      for (final m in messages.reversed) {
        for (final att in m.attachments) {
          final aLow = att.name.trim().toLowerCase();
          final aBase = _baseFileNameNoExt(att.name);
          if (aLow == cLow ||
              (cBase.length >= 4 &&
                  (aLow.contains(cBase) || aBase == cBase))) {
            final st = await openOrFetchAttachment(
              attachment: att,
              targetName: m.targetName.isNotEmpty ? m.targetName : task.sourceTarget,
              sender: m.sender,
            );
            return {
              'status': st,
              'title': att.name,
              'summary': '',
              'text': '',
            };
          }
        }
      }
    }

    // Nếu không tìm thấy file cục bộ, mở đúng cuộc trò chuyện nguồn trên Zalo Web
    if (task.sourceTarget.trim().isNotEmpty &&
        task.sourceTarget.trim() != 'Thủ công') {
      await openTargetInWebView(task.sourceTarget.trim());
      return {
        'status': 'opened_chat',
        'title': candidates.isNotEmpty ? candidates.first : task.requiredDocs,
        'summary': '',
        'text': '',
      };
    }

    return {
      'status': 'unavailable',
      'title': candidates.isNotEmpty ? candidates.first : task.requiredDocs,
      'summary': '',
      'text': '',
    };
  }

  Future<Map<String, String>?> openSourceByLabel(String sourceLabel) async {
    final label = sourceLabel.trim();
    if (label.isEmpty) return null;

    if (label.startsWith('Tài liệu:')) {
      final name = label.substring('Tài liệu:'.length).trim();
      final f = findFileAnalysis(name);
      if (f != null) {
        final st = await openFileAnalysis(f);
        if (st == 'view_text') {
          final body = f.extractedText.trim().isNotEmpty
              ? f.extractedText.trim()
              : [
                  if (f.summary.trim().isNotEmpty) 'Tóm tắt:\n${f.summary.trim()}',
                  if (f.keyPoints.isNotEmpty)
                    'Ý chính:\n${f.keyPoints.map((e) => '• $e').join('\n')}',
                  if (f.extractedTasks.isNotEmpty)
                    'Đầu việc:\n${f.extractedTasks.map((e) => '✓ $e').join('\n')}',
                ].join('\n\n');
          return {'status': 'view_text', 'title': f.fileName, 'text': body};
        }
        return {'status': st, 'title': f.fileName, 'text': ''};
      }
    }

    String? kbName;
    String? targetHint;
    if (label.startsWith('Dữ liệu dùng chung:')) {
      kbName = label.substring('Dữ liệu dùng chung:'.length).trim();
    } else if (label.startsWith('Bộ não chung:')) {
      kbName = label.substring('Bộ não chung:'.length).trim();
    } else if (label.startsWith('Bộ não (')) {
      final sep = label.indexOf('):');
      if (sep > 0) {
        targetHint = label.substring('Bộ não ('.length, sep).trim();
        kbName = label.substring(sep + 2).trim();
      }
    }

    if (kbName != null && kbName.isNotEmpty) {
      final kf = _findKnowledgeFileByName(kbName, targetName: targetHint);
      if (kf != null) {
        final opened = await openKnowledgeFile(kf);
        if (opened) return {'status': 'opened', 'title': kf.name, 'text': ''};
        return {'status': 'view_text', 'title': kf.name, 'text': kf.contentText};
      }
      final f = findFileAnalysis(kbName, targetName: targetHint);
      if (f != null) {
        final st = await openFileAnalysis(f);
        return {'status': st, 'title': f.fileName, 'text': f.extractedText.isNotEmpty ? f.extractedText : f.summary};
      }
    }

    return null;
  }

  Future<void> toggleMonitor(String targetId, bool value) async {
    MonitoredTarget? updated;
    targets = targets.map((t) {
      if (t.id == targetId) {
        updated = t.copyWith(isMonitored: value);
        return updated!;
      }
      return t;
    }).toList();
    await _storage.saveTargets(targets);
    notifyListeners();
    if (value &&
        updated != null &&
        updated!.aiPersonaNotes.trim().isEmpty &&
        !learningPersonaTargetIds.contains(targetId)) {
      unawaited(autoLearnMissingPersonas());
    }
  }

  Future<void> toggleAutoReply(String targetId, bool value) async {
    MonitoredTarget? updatedTarget;
    targets = targets.map((t) {
      if (t.id == targetId) {
        updatedTarget = t.copyWith(autoReplyEnabled: value);
        return updatedTarget!;
      }
      return t;
    }).toList();
    await _storage.saveTargets(targets);
    notifyListeners();

    if (value &&
        updatedTarget != null &&
        updatedTarget!.aiPersonaNotes.trim().isEmpty &&
        settings.hasConfiguredApi &&
        !learningPersonaTargetIds.contains(targetId)) {
      unawaited(learnTargetPersonaFromMessages(targetId));
    }
  }

  Future<void> updateTargetPersonaNotes(String targetId, String notes) async {
    final clean = notes.trim();
    targets = targets
        .map((t) => t.id == targetId
            ? t.copyWith(
                aiPersonaNotes: clean,
                personaLearnedAt: clean.isNotEmpty ? DateTime.now() : null,
                clearPersonaLearnedAt: clean.isEmpty,
              )
            : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  /// Chặn các câu hứa hẹn/khất lần chung chung không chứa thông tin hữu ích
  /// ở nhóm tự động trả lời (chế độ Khi cần), tránh spam nhóm bằng lời hứa suông.
  bool _isEmptyPromiseGroupReply(
    MonitoredTarget target,
    List<AiReplyItem> replies,
  ) {
    if (!target.isGroup || target.autoReplyMode != AutoReplyMode.whenNeeded) {
      return false;
    }
    if (replies.isEmpty) return false;
    if (replies.any((r) => r.attachFileIds.isNotEmpty)) return false;
    final combined = replies.map((r) => r.replyText.trim()).join(' ').trim();
    if (combined.isEmpty || combined.length > 130) return false;
    // Nếu câu trả lời có số liệu/ngày giờ cụ thể (VD: 14h30, 18/12, 25 HS...) -> là câu giải quyết thực tế, cho gửi
    if (RegExp(r'\d').hasMatch(combined)) return false;
    final low = combined.toLowerCase();
    final hasStallingPromise = RegExp(
      r'(sẽ xử lý sớm|sẽ kiểm tra lại|để (mình|em|tôi|anh|chị|thầy)\s*(kiểm tra|xem|check)\s*lại|'
      r'rồi (báo|nhắn|phản hồi|gửi)\s*(lại|sau)|sẽ (báo|nhắn|phản hồi|gửi)\s*(lại|sau|sớm)|'
      r'lát nữa\s*(mình|em|tôi|anh|chị|thầy)?\s*(gửi|báo|nhắn|xem)|để (mình|em|tôi) xem xét)',
      caseSensitive: false,
    ).hasMatch(low);
    return hasStallingPromise;
  }

  bool _shouldHoldForUnknownMember(
    MonitoredTarget target,
    List<ZaloMessage> incomingBatch,
  ) {
    if (!target.isGroup || !target.holdAutoReplyIfUnknownMember) return false;
    final latestSender = incomingBatch
        .where((m) => !m.isSelf && m.sender.trim().isNotEmpty)
        .map((m) => m.sender.trim())
        .fold<String>('', (prev, s) => s);
    if (latestSender.isEmpty) return false;
    if (target.findMemberRule(latestSender) != null) return false;
    if (MonitoredTarget.hasClearRolePrefix(latestSender)) return false;
    return true;
  }

  List<MemberAddressingRule> _mergeMemberRules(
    List<MemberAddressingRule> existing,
    List<MemberAddressingRule> incoming,
  ) {
    final merged = List<MemberAddressingRule>.from(existing);
    for (final nr in incoming) {
      final norm = nr.memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (norm.length < 2) continue;
      final idx = merged.indexWhere(
        (e) => e.memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') == norm,
      );
      if (idx >= 0) {
        if (!merged[idx].isManual) {
          merged[idx] = nr;
        }
      } else {
        merged.add(nr);
      }
    }
    return merged.length > 60 ? merged.sublist(merged.length - 60) : merged;
  }

  Future<void> _learnMemberRulesIncrementally(
    MonitoredTarget target,
    List<ZaloMessage> msgs,
  ) async {
    if (!target.isGroup || msgs.isEmpty) return;
    final found = <MemberAddressingRule>[];
    for (final m in msgs) {
      if (!m.isSelf) continue;
      final r = AiService.extractMemberRuleFromSelfMessage(m);
      if (r != null) found.add(r);
    }
    if (found.isEmpty) return;
    final idx = targets.indexWhere((t) => t.id == target.id);
    if (idx < 0) return;
    final nextRules = _mergeMemberRules(targets[idx].memberAddressingRules, found);
    if (nextRules.length != targets[idx].memberAddressingRules.length) {
      targets[idx] = targets[idx].copyWith(memberAddressingRules: nextRules);
      await _storage.saveTargets(targets);
      notifyListeners();
    }
  }

  Future<void> upsertMemberAddressingRule(
    String targetId,
    MemberAddressingRule rule,
  ) async {
    final idx = targets.indexWhere((t) => t.id == targetId);
    if (idx < 0 || rule.memberName.trim().isEmpty) return;
    final norm = rule.memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final list = List<MemberAddressingRule>.from(targets[idx].memberAddressingRules);
    final existingIdx = list.indexWhere(
      (e) => e.memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') == norm,
    );
    final cleanRule = rule.copyWith(isManual: true);
    if (existingIdx >= 0) {
      list[existingIdx] = cleanRule;
    } else {
      list.add(cleanRule);
    }
    targets[idx] = targets[idx].copyWith(memberAddressingRules: list);
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> deleteMemberAddressingRule(
    String targetId,
    String memberName,
  ) async {
    final idx = targets.indexWhere((t) => t.id == targetId);
    if (idx < 0) return;
    final norm = memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final list = targets[idx]
        .memberAddressingRules
        .where((e) => e.memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') != norm)
        .toList();
    targets[idx] = targets[idx].copyWith(memberAddressingRules: list);
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> setHoldAutoReplyIfUnknownMember(
    String targetId,
    bool hold,
  ) async {
    final idx = targets.indexWhere((t) => t.id == targetId);
    if (idx < 0) return;
    targets[idx] = targets[idx].copyWith(holdAutoReplyIfUnknownMember: hold);
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  final Map<String, int> _lastAutoLearnedMsgCount = {};
  bool isBatchLearningPersonas = false;

  Future<List<ZaloMessage>> _loadLocalMessagesForTarget(String targetName) async {
    final low = targetName.toLowerCase();
    final seen = <String>{};
    final merged = <ZaloMessage>[];

    void addAllClean(Iterable<ZaloMessage> list) {
      for (final m in list) {
        if (m.targetName.toLowerCase() != low) continue;
        final txt = m.text.trim();
        if (txt.isEmpty) continue;
        final sig = '${m.sender.toLowerCase()}|${txt.toLowerCase()}';
        if (seen.add(sig)) merged.add(m);
      }
    }

    try {
      final vaultMsgs = await _vault.loadTargetMessages(targetName);
      addAllClean(vaultMsgs);
    } catch (_) {}
    addAllClean(messages);
    merged.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    if (merged.length > 45) {
      return merged.sublist(merged.length - 45);
    }
    return merged;
  }

  String _inferInitialPersonaFromTarget(MonitoredTarget target) {
    final name = target.name.trim();
    final low = LocalSearchService.normalizeVi(name);
    final roleHint = target.myRoleNote.trim();
    final roleLine = roleHint.isNotEmpty ? ' Vai trò ghi chú: $roleHint.' : '';

    if (target.isGroup) {
      if (RegExp(r'\b(phu huynh|phhs|lop\s*\d|gvcn)\b').hasMatch(low)) {
        return '[Tự khởi tạo] Xưng "thầy" hoặc "em" lịch sự, tôn trọng phụ huynh; giọng văn tận tâm, rõ ràng, ngắn gọn, thông báo cụ thể.$roleLine';
      }
      if (RegExp(r'\b(bgh|ban giam hieu|hieu truong|hieu pho|chi bo|dang)\b')
          .hasMatch(low)) {
        return '[Tự khởi tạo] Xưng "em" với lãnh đạo/cấp trên, giọng văn trang trọng, ngắn gọn, đúng mực, báo cáo rõ ràng.$roleLine';
      }
      if (RegExp(r'\b(truong|thcs|thpt|hoi dong|to|chuyen mon|cong doan|gv|giao vien)\b')
          .hasMatch(low)) {
        return '[Tự khởi tạo] Phong cách đồng nghiệp giáo viên lịch sự, khiêm tốn, xưng "em" với anh/chị lớn tuổi hoặc "mình" với đồng nghiệp ngang hàng; trao đổi công việc ngắn gọn, rõ ý.$roleLine';
      }
      if (RegExp(r'\b(gia dinh|nha|ho|anh em)\b').hasMatch(low)) {
        return '[Tự khởi tạo] Giao tiếp gần gũi, ấm áp, tự nhiên theo đúng vai vế trong gia đình; trả lời ngắn gọn, thân tình.$roleLine';
      }
      return '[Tự khởi tạo] Giao tiếp lịch sự, tự nhiên, ngắn gọn, thân thiện với các thành viên trong nhóm; tránh dùng từ quá cứng nhắc.$roleLine';
    }

    // Chat 1-1: suy luận xưng hô tự nhiên theo tên danh bạ tiếng Việt
    if (RegExp(r'^(chu|bac|di|cau|mo|ong|ba)\b').hasMatch(low)) {
      final addr = RegExp(r'^(chu|bac|di|cau|mo|ong|ba)\b').firstMatch(low)?.group(1) ?? 'chú';
      final addrVi = {
        'chu': 'chú',
        'bac': 'bác',
        'di': 'dì',
        'cau': 'cậu',
        'mo': 'mợ',
        'ong': 'ông',
        'ba': 'bà',
      }[addr] ?? 'chú';
      return '[Tự khởi tạo] Xưng "cháu" - gọi "$addrVi", có "dạ/vâng/ạ" lễ phép, kính trọng nhưng vẫn gần gũi, trả lời ngắn gọn đúng trọng tâm.$roleLine';
    }
    if (RegExp(r'^(bo|ba|me|ma)\b').hasMatch(low)) {
      return '[Tự khởi tạo] Xưng "con", lễ phép, ấm áp, gần gũi, trả lời tự nhiên.$roleLine';
    }
    if (RegExp(r'^(thay|co)\b').hasMatch(low) ||
        RegExp(r'\b(hieu truong|hieu pho)\b').hasMatch(low)) {
      final addrVi = low.startsWith('co') ? 'cô' : 'thầy';
      return '[Tự khởi tạo] Xưng "em" - gọi "$addrVi", có "dạ/vâng/ạ" lịch sự, tôn trọng, ngắn gọn và rõ ràng.$roleLine';
    }
    if (RegExp(r'^(anh|a\.?\s|chi|c\.?\s)').hasMatch(low)) {
      final addrVi = (low.startsWith('chi') || low.startsWith('c')) ? 'chị' : 'anh';
      return '[Tự khởi tạo] Xưng "em" - gọi "$addrVi", thân thiện, tôn trọng, trao đổi tự nhiên, ngắn gọn.$roleLine';
    }
    if (RegExp(r'^(em|chau)\b').hasMatch(low)) {
      final addrVi = low.startsWith('chau') ? 'cháu' : 'em';
      return '[Tự khởi tạo] Gọi "$addrVi", xưng "anh/thầy" phù hợp ngữ cảnh; giọng văn thân thiện, cởi mở, ngắn gọn.$roleLine';
    }
    if (RegExp(r'\b(gv|giao vien|mb|thcs)\b').hasMatch(low)) {
      return '[Tự khởi tạo] Giao tiếp kiểu đồng nghiệp giáo viên thân thiện, lịch sự, ngắn gọn, tự nhiên.$roleLine';
    }
    return '[Tự khởi tạo] Giao tiếp lịch sự, tự nhiên, thân thiện và ngắn gọn; sẽ tự tinh chỉnh thêm ngay khi có thêm tin nhắn trò chuyện.$roleLine';
  }

  /// Tự động học sẵn phong cách giao tiếp cho các mục đang trống `aiPersonaNotes`.
  /// - Nếu có >= 2 tin nhắn cục bộ & có API AI -> gọi AI phân tích trực tiếp.
  /// - Nếu chưa có đủ tin nhắn -> tự khởi tạo phong cách chuẩn theo tên/nhóm/vai trò
  ///   (và sẽ tự tinh chỉnh lại bằng AI ngay khi có >= 3 tin nhắn thật).
  Future<int> autoLearnMissingPersonas({bool allTargets = false}) async {
    if (isBatchLearningPersonas) return 0;
    final candidates = targets.where((t) {
      if (t.aiPersonaNotes.trim().isNotEmpty) return false;
      if (learningPersonaTargetIds.contains(t.id)) return false;
      if (allTargets) return true;
      return t.isMonitored || t.autoReplyEnabled;
    }).toList();

    if (candidates.isEmpty) return 0;

    // Ưu tiên mục đang bật Tự trả lời -> Đang theo dõi -> Các mục khác
    candidates.sort((a, b) {
      final sa = (a.autoReplyEnabled ? 4 : 0) + (a.isMonitored ? 2 : 0);
      final sb = (b.autoReplyEnabled ? 4 : 0) + (b.isMonitored ? 2 : 0);
      return sb.compareTo(sa);
    });

    isBatchLearningPersonas = true;
    notifyListeners();
    var learnedCount = 0;
    var aiUsedCount = 0;

    try {
      for (final target in candidates) {
        final curIdx = targets.indexWhere((t) => t.id == target.id);
        if (curIdx < 0) continue;
        if (targets[curIdx].aiPersonaNotes.trim().isNotEmpty) continue;

        final localMsgs = await _loadLocalMessagesForTarget(target.name);
        String? notes;

        if (settings.hasConfiguredApi && localMsgs.length >= 2) {
          learningPersonaTargetIds.add(target.id);
          notifyListeners();
          try {
            final detailed = await _ai.learnConversationPersonaDetailed(
              settings: settings,
              targetName: target.name,
              isGroup: target.isGroup,
              messages: localMsgs,
            );
            if (detailed.groupNotes.trim().isNotEmpty) {
              notes = detailed.groupNotes.trim();
              if (detailed.memberRules.isNotEmpty) {
                final tIdx = targets.indexWhere((t) => t.id == target.id);
                if (tIdx >= 0) {
                  targets[tIdx] = targets[tIdx].copyWith(
                    memberAddressingRules: _mergeMemberRules(
                      targets[tIdx].memberAddressingRules,
                      detailed.memberRules,
                    ),
                  );
                }
              }
              _lastAutoLearnedMsgCount[target.id] = localMsgs.length;
              aiUsedCount++;
            }
          } catch (_) {
            // Fallback sang khởi tạo cục bộ nếu API tạm lỗi/quá tải
          } finally {
            learningPersonaTargetIds.remove(target.id);
          }
          if (aiUsedCount > 0) {
            await Future.delayed(const Duration(milliseconds: 900));
          }
        }

        notes ??= _inferInitialPersonaFromTarget(target);

        final saveIdx = targets.indexWhere((t) => t.id == target.id);
        if (saveIdx >= 0 && targets[saveIdx].aiPersonaNotes.trim().isEmpty) {
          targets[saveIdx] = targets[saveIdx].copyWith(
            aiPersonaNotes: notes,
            personaLearnedAt: DateTime.now(),
          );
          learnedCount++;
        }
      }

      if (learnedCount > 0) {
        await _storage.saveTargets(targets);
        statusLog =
            'Đã tự học sẵn phong cách giao tiếp cho $learnedCount mục trống'
            '${aiUsedCount > 0 ? " ($aiUsedCount bằng AI từ lịch sử chat)" : ""}.';
      }
    } finally {
      isBatchLearningPersonas = false;
      notifyListeners();
    }
    return learnedCount;
  }

  Future<void> _maybeAutoLearnPersonaFromLocal(MonitoredTarget target) async {
    if (!settings.hasConfiguredApi) return;
    if (!target.isMonitored && !target.autoReplyEnabled) return;
    if (learningPersonaTargetIds.contains(target.id)) return;
    final localMsgs = await _loadLocalMessagesForTarget(target.name);
    final prevCount = _lastAutoLearnedMsgCount[target.id] ?? 0;
    final isBaselineOnly =
        target.aiPersonaNotes.trim().isEmpty ||
        target.aiPersonaNotes.startsWith('[Tự khởi tạo]');
    final needsInitial = isBaselineOnly && localMsgs.length >= 3;
    final needsRefresh = !isBaselineOnly &&
        localMsgs.length >= prevCount + 15;
    if (!needsInitial && !needsRefresh) return;
    _lastAutoLearnedMsgCount[target.id] = localMsgs.length;
    unawaited(learnTargetPersonaFromMessages(target.id, forceReloadWeb: false));
  }

  Future<void> learnTargetPersonaFromMessages(
    String targetId, {
    bool forceReloadWeb = false,
  }) async {
    final idx = targets.indexWhere((t) => t.id == targetId);
    if (idx < 0) return;
    final target = targets[idx];
    if (!settings.hasConfiguredApi) {
      statusLog = 'Cần bật ít nhất 1 AI API ở tab Cài đặt để AI tự học phong cách.';
      notifyListeners();
      return;
    }

    learningPersonaTargetIds.add(targetId);
    notifyListeners();

    // Ưu tiên học tức thì từ tin nhắn đã tải về (Vault + bộ nhớ đệm) chỉ mất 1-2 giây
    final localMsgs = await _loadLocalMessagesForTarget(target.name);
    if (!forceReloadWeb && localMsgs.length >= 3) {
      _pendingLearnTargetId = target.id;
      _pendingLearnTargetName = target.name;
      _restoreWebPausedAfterLearn = false;
      _lastAutoLearnedMsgCount[target.id] = localMsgs.length;
      await _finishLearnTargetPersona(
        rawWebMsgs: const [],
        preloadedLocalMsgs: localMsgs,
      );
      return;
    }

    statusLog = 'Đang tải tin nhắn của "${target.name}" từ Zalo Web để AI học phong cách...';
    notifyListeners();

    _pendingLearnTimeout?.cancel();
    _pendingLearnTargetId = target.id;
    _pendingLearnTargetName = target.name;

    _pendingLearnTimeout = Timer(const Duration(seconds: 12), () {
      if (_pendingLearnTargetId == target.id) {
        unawaited(_finishLearnTargetPersona(rawWebMsgs: const [], timedOut: true));
      }
    });

    if (settings.pauseZaloWebForPhoneNotif) {
      _restoreWebPausedAfterLearn = true;
      await setPauseZaloWebForPhoneNotif(false);
      return;
    }

    final wc = _webController;
    if (wc != null) {
      try {
        await wc.evaluateJavascript(source: ZaloJsBridge.initScript);
        await wc.evaluateJavascript(
          source: ZaloJsBridge.buildCollectHistoryForLearnCall(target.name),
        );
        return;
      } catch (_) {}
    }
    await _finishLearnTargetPersona(
      rawWebMsgs: const [],
      preloadedLocalMsgs: localMsgs,
    );
  }

  Future<void> _finishLearnTargetPersona({
    required List<dynamic> rawWebMsgs,
    bool timedOut = false,
    List<ZaloMessage> preloadedLocalMsgs = const [],
  }) async {
    _pendingLearnTimeout?.cancel();
    _pendingLearnTimeout = null;

    final targetId = _pendingLearnTargetId;
    final targetName = _pendingLearnTargetName;
    final shouldRestorePause = _restoreWebPausedAfterLearn;
    _pendingLearnTargetId = '';
    _pendingLearnTargetName = '';
    _restoreWebPausedAfterLearn = false;

    if (shouldRestorePause && currentTabIndex != 0 && settings.autoPauseZaloWeb) {
      unawaited(setPauseZaloWebForPhoneNotif(true));
    }

    if (targetId.isEmpty) return;
    final idx = targets.indexWhere((t) => t.id == targetId);
    if (idx < 0) {
      learningPersonaTargetIds.remove(targetId);
      notifyListeners();
      return;
    }
    final target = targets[idx];

    final collected = <ZaloMessage>[];
    for (final raw in rawWebMsgs) {
      if (raw is! Map<String, dynamic>) continue;
      final parsed = ZaloMessage.fromJson({
        ...raw,
        'targetName': target.name,
        'capturedAt': DateTime.now().toIso8601String(),
      });
      if (parsed.text.trim().isNotEmpty) {
        collected.add(parsed);
      }
    }

    if (collected.length < 3) {
      final local = preloadedLocalMsgs.isNotEmpty
          ? preloadedLocalMsgs
          : await _loadLocalMessagesForTarget(target.name);
      if (local.length > collected.length) {
        collected
          ..clear()
          ..addAll(local);
      }
    }

    if (collected.isEmpty) {
      learningPersonaTargetIds.remove(targetId);
      statusLog = timedOut
          ? 'Chưa tải được tin nhắn cũ của "$targetName" từ Zalo Web. Hãy mở tab Zalo Web đăng nhập trước rồi bấm Tự học lại.'
          : 'Chưa có tin nhắn trong "$targetName" để AI học phong cách.';
      notifyListeners();
      return;
    }

    try {
      statusLog = 'AI đang phân tích ${collected.length} tin nhắn của "${target.name}"...';
      notifyListeners();
      final detailed = await _ai.learnConversationPersonaDetailed(
        settings: settings,
        targetName: target.name,
        isGroup: target.isGroup,
        messages: collected,
      );
      final curIdx = targets.indexWhere((t) => t.id == targetId);
      if (curIdx >= 0 && detailed.groupNotes.trim().isNotEmpty) {
        final mergedRules = _mergeMemberRules(
          targets[curIdx].memberAddressingRules,
          detailed.memberRules,
        );
        targets[curIdx] = targets[curIdx].copyWith(
          aiPersonaNotes: detailed.groupNotes.trim(),
          memberAddressingRules: mergedRules,
          personaLearnedAt: DateTime.now(),
        );
        await _storage.saveTargets(targets);
        statusLog = target.isGroup && mergedRules.isNotEmpty
            ? 'AI đã học xong phong cách nhóm "${target.name}" + ${mergedRules.length} thành viên.'
            : 'AI đã tự học xong vai trò & phong cách cho "${target.name}".';
      }
    } catch (e) {
      statusLog = 'Lỗi AI học phong cách "${target.name}": $e';
      unawaited(logError('Lỗi AI tự học phong cách', '$e', targetName: target.name));
    } finally {
      learningPersonaTargetIds.remove(targetId);
      notifyListeners();
    }
  }

  Future<String> pickAndAddKnowledgeFile({String? targetId}) async {
    try {
      final res = await _fileChannel.invokeMapMethod<String, dynamic>('pickFile');
      if (res == null) return '';
      final name = (res['name'] as String?)?.trim() ?? '';
      final bytes = res['bytes'] as Uint8List?;
      if (name.isEmpty || bytes == null || bytes.isEmpty) {
        return 'Không đọc được dữ liệu file đã chọn.';
      }

      isImportingKnowledge = true;
      statusLog = 'Đang nạp tài liệu "$name" vào bộ não AI...';
      notifyListeners();

      final payload = FileParserService.parseBytes(name, bytes);
      final extracted = await _ai.extractKnowledgeTextFromPayload(
        settings: settings,
        payload: payload,
      );
      if (extracted.trim().isEmpty) {
        return 'Không trích xuất được chữ từ "$name". Hãy kiểm tra API Key (đối với file PDF/ảnh) hoặc dùng file DOCX/XLSX/TXT.';
      }

      String savedPath = '';
      try {
        savedPath = await _fileChannel.invokeMethod<String>(
              'saveFileToCache',
              {'fileName': name, 'bytes': bytes},
            ) ??
            '';
      } catch (_) {}

      final item = KnowledgeFile(
        id: 'kb_${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        mimeType: payload.mimeType,
        sizeBytes: bytes.length,
        contentText: extracted.trim(),
        localPath: savedPath,
        addedAt: DateTime.now(),
      );

      if (targetId == null) {
        final next = [
          item,
          ...settings.globalKnowledgeFiles
              .where((f) => f.name.toLowerCase() != name.toLowerCase()),
        ];
        await updateSettings(settings.copyWith(globalKnowledgeFiles: next));
        statusLog = 'Đã nạp "$name" vào Dữ liệu dùng chung.';
      } else {
        targets = targets.map((t) {
          if (t.id != targetId) return t;
          final next = [
            item,
            ...t.knowledgeFiles
                .where((f) => f.name.toLowerCase() != name.toLowerCase()),
          ];
          return t.copyWith(knowledgeFiles: next);
        }).toList();
        await _storage.saveTargets(targets);
        statusLog = 'Đã nạp "$name" vào Bộ não riêng của nhóm.';
      }
      notifyListeners();
      return 'Đã nạp "$name" (${extracted.trim().length} ký tự) vào bộ não AI.';
    } catch (e) {
      statusLog = 'Lỗi nạp tài liệu bộ não: $e';
      return 'Lỗi nạp tài liệu: $e';
    } finally {
      isImportingKnowledge = false;
      notifyListeners();
    }
  }

  Future<void> addManualKnowledgeNote({
    required String title,
    required String content,
    String? targetId,
  }) async {
    final cleanTitle = title.trim().isEmpty ? 'Ghi chú dữ liệu' : title.trim();
    final cleanContent = content.trim();
    if (cleanContent.isEmpty) return;
    final trimmed = cleanContent.length > 80000
        ? cleanContent.substring(0, 80000)
        : cleanContent;
    final item = KnowledgeFile(
      id: 'kb_note_${DateTime.now().microsecondsSinceEpoch}',
      name: cleanTitle,
      mimeType: 'text/plain',
      sizeBytes: utf8.encode(trimmed).length,
      contentText: trimmed,
      addedAt: DateTime.now(),
    );
    if (targetId == null) {
      await updateSettings(
        settings.copyWith(
          globalKnowledgeFiles: [item, ...settings.globalKnowledgeFiles],
        ),
      );
    } else {
      targets = targets.map((t) {
        if (t.id != targetId) return t;
        return t.copyWith(knowledgeFiles: [item, ...t.knowledgeFiles]);
      }).toList();
      await _storage.saveTargets(targets);
      notifyListeners();
    }
  }

  Future<void> updateKnowledgeFileContent({
    required String fileId,
    required String name,
    required String content,
    String? targetId,
  }) async {
    final cleanName = name.trim().isEmpty ? 'Tài liệu' : name.trim();
    final cleanContent = content.trim();
    if (cleanContent.isEmpty) return;
    final trimmed = cleanContent.length > 80000
        ? cleanContent.substring(0, 80000)
        : cleanContent;
    if (targetId == null) {
      final next = settings.globalKnowledgeFiles
          .map((f) => f.id == fileId
              ? f.copyWith(
                  name: cleanName,
                  contentText: trimmed,
                  sizeBytes: utf8.encode(trimmed).length,
                )
              : f)
          .toList();
      await updateSettings(settings.copyWith(globalKnowledgeFiles: next));
    } else {
      targets = targets.map((t) {
        if (t.id != targetId) return t;
        final next = t.knowledgeFiles
            .map((f) => f.id == fileId
                ? f.copyWith(
                    name: cleanName,
                    contentText: trimmed,
                    sizeBytes: utf8.encode(trimmed).length,
                  )
                : f)
            .toList();
        return t.copyWith(knowledgeFiles: next);
      }).toList();
      await _storage.saveTargets(targets);
      notifyListeners();
    }
  }

  Future<void> deleteKnowledgeFile({
    required String fileId,
    String? targetId,
  }) async {
    if (targetId == null) {
      final next = settings.globalKnowledgeFiles
          .where((f) => f.id != fileId)
          .toList();
      await updateSettings(settings.copyWith(globalKnowledgeFiles: next));
    } else {
      targets = targets.map((t) {
        if (t.id != targetId) return t;
        final next = t.knowledgeFiles.where((f) => f.id != fileId).toList();
        return t.copyWith(knowledgeFiles: next);
      }).toList();
      await _storage.saveTargets(targets);
      notifyListeners();
    }
  }

  bool _isAutoZaloKbFile(KnowledgeFile f) {
    return f.isAutoDownloaded || f.id.startsWith('kb_zalo_');
  }

  Future<int> clearAutoDownloadedKnowledgeFiles() async {
    var removed = 0;
    final nextGlobal = settings.globalKnowledgeFiles.where((f) {
      if (_isAutoZaloKbFile(f)) {
        removed++;
        return false;
      }
      return true;
    }).toList();

    var targetsChanged = false;
    final nextTargets = targets.map((t) {
      final before = t.knowledgeFiles.length;
      final kept = t.knowledgeFiles.where((f) => !_isAutoZaloKbFile(f)).toList();
      if (kept.length != before) {
        removed += (before - kept.length);
        targetsChanged = true;
        return t.copyWith(knowledgeFiles: kept);
      }
      return t;
    }).toList();

    _processedFileKeys.clear();
    _autoRepliedFileKeys.clear();

    if (nextGlobal.length != settings.globalKnowledgeFiles.length) {
      await updateSettings(settings.copyWith(globalKnowledgeFiles: nextGlobal));
    }
    if (targetsChanged) {
      targets = nextTargets;
      await _storage.saveTargets(targets);
      notifyListeners();
    }
    return removed;
  }

  /// Giữ tối đa [maxTotal] tin nhắn trong RAM và cân bằng tối đa [maxPerTarget] tin/nhóm
  /// để nhóm nhiều tin không đẩy mất lịch sử cũ của nhóm ít tin hơn.
  void _trimMessagesBalanced({int maxPerTarget = 400, int maxTotal = 6000}) {
    if (messages.length <= maxTotal) return;
    final byTarget = <String, List<ZaloMessage>>{};
    for (final m in messages) {
      final key = m.targetName.trim().toLowerCase();
      byTarget.putIfAbsent(key, () => <ZaloMessage>[]).add(m);
    }
    final kept = <ZaloMessage>[];
    for (final list in byTarget.values) {
      if (list.length > maxPerTarget) {
        kept.addAll(list.sublist(list.length - maxPerTarget));
      } else {
        kept.addAll(list);
      }
    }
    kept.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    messages = kept.length > maxTotal
        ? kept.sublist(kept.length - maxTotal)
        : kept;
  }

  void stopHistoryBackfill() {
    if (!isBackfillingHistory) return;
    _cancelBackfillRequested = true;
    backfillStatusText = 'Đang dừng nạp dữ liệu cũ...';
    notifyListeners();
  }

  Future<void> _processHistoryBackfill(
    String rawTargetName,
    List<dynamic> rawMsgs,
  ) async {
    final targetName = rawTargetName.trim();
    if (targetName.isEmpty || rawMsgs.isEmpty) return;
    final targetIdx = targets.indexWhere(
      (t) => t.name.toLowerCase() == targetName.toLowerCase(),
    );
    if (targetIdx == -1 || !targets[targetIdx].isMonitored) return;

    final now = DateTime.now();
    final added = <ZaloMessage>[];
    for (final raw in rawMsgs) {
      if (raw is! Map<String, dynamic>) continue;
      final id = (raw['id'] as String? ?? '').trim();
      if (id.isEmpty) continue;
      final rawSentMs = raw['sentAtMs'];
      DateTime msgTime = now;
      if (rawSentMs is num && rawSentMs > 1000000000000) {
        msgTime = DateTime.fromMillisecondsSinceEpoch(rawSentMs.toInt());
      }
      final parsed = MessageFilterService.sanitizeMessage(
        ZaloMessage.fromJson({
          ...raw,
          'targetName': targets[targetIdx].name,
          'capturedAt': msgTime.toIso8601String(),
        }),
      );
      final uniqueKey = '${targets[targetIdx].name}::${parsed.id}';
      _processedMessageIds.add(uniqueKey);
      if (!MessageFilterService.isUsefulMessage(parsed)) continue;
      final sig = MessageFilterService.contentSignature(parsed);
      if (parsed.attachments.isNotEmpty) {
        _freshBackfillMessages.add(parsed);
      }
      if (_messageSignatures.contains(sig)) {
        // Cập nhật URL đính kèm nếu tin cũ trong bộ nhớ bị thiếu URL
        if (parsed.attachments.isNotEmpty) {
          final existingIdx = messages.indexWhere(
            (m) =>
                m.targetName.toLowerCase() ==
                    targets[targetIdx].name.toLowerCase() &&
                MessageFilterService.contentSignature(m) == sig,
          );
          if (existingIdx >= 0 && messages[existingIdx].attachments.isEmpty) {
            messages[existingIdx] = messages[existingIdx].copyWith(
              attachments: parsed.attachments,
            );
          }
        }
        continue;
      }
      _freshBackfillMessages.add(parsed);
      _messageSignatures.add(sig);
      added.add(parsed);
    }

    final storableAdded =
        added.where((m) => !isTargetStorageDisabled(m.targetName)).toList();
    if (storableAdded.isNotEmpty) {
      unawaited(_vault.appendMessages(storableAdded));
      unawaited(_localSearch.indexMessages(storableAdded));
      messages = [...messages, ...storableAdded]
        ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
      if (messages.length > 800) {
        messages = messages.sublist(messages.length - 800);
      }
      await _storage.saveMessages(messages);
      statusLog =
          'Đã đồng bộ thêm ${added.length} tin nhắn lịch sử từ "${targets[targetIdx].name}".';
      notifyListeners();
    }
  }

  int _attachmentPriority(String fileName) {
    final low = fileName.toLowerCase();
    if (low.endsWith('.pdf') ||
        low.endsWith('.docx') ||
        low.endsWith('.doc') ||
        low.endsWith('.xlsx') ||
        low.endsWith('.xls') ||
        low.endsWith('.txt') ||
        low.endsWith('.csv')) {
      return 0;
    }
    return 1;
  }

  Future<({int newFiles, int skipped})> syncOldMessagesAndFilesFromHistory({
    int maxFilesPerRun = 40,
    int maxMsgsPerGroup = 350,
  }) async {
    if (isBackfillingHistory) {
      return (newFiles: 0, skipped: 0);
    }
    if (!settings.hasConfiguredApi) {
      statusLog =
          'Cần cấu hình ít nhất 1 API Key ở tab Cài đặt trước khi nạp lại tài liệu cũ.';
      notifyListeners();
      return (newFiles: 0, skipped: 0);
    }

    isBackfillingHistory = true;
    _cancelBackfillRequested = false;
    backfillFilesDone = 0;
    backfillFilesTotal = 0;
    backfillStatusText = 'Đang kéo tin nhắn lịch sử từ Zalo Web...';
    notifyListeners();

    var loadedCount = 0;
    var skippedCount = 0;
    try {
      // Bước 1: Kéo lịch sử sâu từ Zalo Web (tự mở & cuộn nhóm nếu RAM chưa đủ)
      _freshBackfillMessages.clear();
      if (!settings.pauseZaloWebForPhoneNotif && _webController != null) {
        final monitoredForBg = targets
            .where((t) => t.isMonitored)
            .map((t) => {
                  'zaloId': t.zaloId.trim(),
                  'name': t.name,
                  'isGroup': t.isGroup,
                })
            .toList();
        if (monitoredForBg.isNotEmpty) {
          try {
            backfillStatusText =
                'Đang quét & cuộn lịch sử ${monitoredForBg.length} nhóm trên Zalo Web...';
            notifyListeners();
            _backfillJsCompleter = Completer<void>();
            await _webController!.evaluateJavascript(
              source: ZaloJsBridge.initScript,
            );
            await _webController!.evaluateJavascript(
              source: ZaloJsBridge.buildBackfillMonitoredHistoryCall(
                monitoredForBg,
                maxPerGroup: maxMsgsPerGroup,
              ),
            );
            await _backfillJsCompleter!.future.timeout(
              const Duration(seconds: 120),
              onTimeout: () {},
            );
            await Future.delayed(const Duration(milliseconds: 500));
          } catch (_) {} finally {
            _backfillJsCompleter = null;
          }
        }
      }

      if (_cancelBackfillRequested) {
        return (newFiles: 0, skipped: 0);
      }

      // Bước 2: Quét tất cả file đính kèm (ưu tiên tin mới kéo chuẩn nhóm từ Zalo Web trước, chống nhân bản chéo nhóm)
      final existingKeys = fileAnalyses
          .map((f) =>
              '${f.sourceTarget.trim().toLowerCase()}::${f.fileName.trim().toLowerCase()}')
          .toSet();
      final existingFileSenderKeys = fileAnalyses
          .map((f) =>
              '${f.sender.trim().toLowerCase()}::${f.fileName.trim().toLowerCase()}')
          .toSet();
      final monitoredNames = targets
          .where((t) => t.isMonitored)
          .map((t) => t.name.trim().toLowerCase())
          .toSet();

      final candidates = <({
        String targetName,
        String sender,
        ZaloAttachment att,
        DateTime at,
        bool isFresh,
      })>[];
      final seenCandKeys = <String>{};
      final seenFileSenderKeys = <String>{...existingFileSenderKeys};

      void collectFromList(List<ZaloMessage> srcList, {required bool isFresh}) {
        final sorted = List<ZaloMessage>.from(srcList)
          ..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
        for (final m in sorted) {
          if (m.isSelf || m.attachments.isEmpty) continue;
          final tName = m.targetName.trim();
          if (tName.isEmpty) continue;
          if (monitoredNames.isNotEmpty &&
              !monitoredNames.contains(tName.toLowerCase())) {
            continue;
          }
          for (final att in m.attachments) {
            if (!_isRealAnalyzableAttachment(att)) continue;
            final fLow = att.name.trim().toLowerCase();
            final key = '${tName.toLowerCase()}::$fLow';
            final fsKey = '${m.sender.trim().toLowerCase()}::$fLow';
            if (existingKeys.contains(key) || !seenCandKeys.add(key)) continue;
            // Chặn cùng 1 file + 1 người gửi bị lưu nhầm sang nhiều nhóm khác nhau
            if (!fLow.startsWith('anh_') &&
                !fLow.startsWith('image_') &&
                !seenFileSenderKeys.add(fsKey)) {
              continue;
            }
            if (att.localPath.trim().isEmpty &&
                !(att.url.startsWith('http://') ||
                    att.url.startsWith('https://'))) {
              skippedCount++;
              continue;
            }
            candidates.add((
              targetName: tName,
              sender: m.sender,
              att: att,
              at: m.capturedAt,
              isFresh: isFresh,
            ));
          }
        }
      }

      // Ưu tiên nguồn chuẩn mới kéo từ Zalo Web trước, rồi mới tới tin đã lưu cũ
      if (_freshBackfillMessages.isNotEmpty) {
        collectFromList(_freshBackfillMessages, isFresh: true);
      }
      collectFromList(messages, isFresh: false);

      // Ưu tiên công văn/PDF/Word/Excel trước, sau đó đến ảnh mới nhất
      candidates.sort((a, b) {
        final pa = _attachmentPriority(a.att.name);
        final pb = _attachmentPriority(b.att.name);
        if (pa != pb) return pa.compareTo(pb);
        return b.at.compareTo(a.at);
      });

      final batch = candidates.take(maxFilesPerRun).toList();
      backfillFilesTotal = batch.length;
      if (batch.isEmpty) {
        backfillStatusText = 'Đã đồng bộ xong (không còn tệp cũ nào cần nạp thêm).';
        statusLog = backfillStatusText;
        notifyListeners();
        return (newFiles: 0, skipped: skippedCount);
      }

      for (var i = 0; i < batch.length; i++) {
        if (_cancelBackfillRequested) break;
        final item = batch[i];
        backfillFilesDone = i + 1;
        backfillStatusText =
            'Đang nạp tệp ${i + 1}/${batch.length}: ${item.att.name} (${item.targetName})';
        notifyListeners();

        Uint8List? bytes;
        // Tầng 1: Đọc thẳng từ bộ nhớ máy (0 MB mạng) nếu file vẫn còn
        if (item.att.localPath.trim().isNotEmpty) {
          try {
            final f = File(item.att.localPath.trim());
            if (await f.exists()) {
              bytes = await f.readAsBytes();
            }
          } catch (_) {}
        }

        // Tầng 2: Tải ngầm bằng Cookie Zalo Web nếu chưa có file trên máy
        if ((bytes == null || bytes.isEmpty) &&
            (item.att.url.startsWith('http://') ||
                item.att.url.startsWith('https://'))) {
          try {
            final downloaded = await _downloadWithSessionCookies(item.att.url);
            if (downloaded != null && downloaded.isNotEmpty) {
              final low = item.att.name.toLowerCase();
              final expectsMedia = low.endsWith('.jpg') ||
                  low.endsWith('.jpeg') ||
                  low.endsWith('.png') ||
                  low.endsWith('.webp') ||
                  low.endsWith('.pdf');
              if (!expectsMedia ||
                  FileParserService.isValidMultimodalImageOrPdf(downloaded)) {
                bytes = downloaded;
              }
            }
          } catch (_) {}
        }

        if (bytes == null || bytes.isEmpty) {
          skippedCount++;
          continue;
        }

        _processedFileKeys.add('${item.targetName}::${item.att.name}');
        try {
          await analyzeFileBytes(
            fileName: item.att.name,
            bytes: bytes,
            targetName: item.targetName,
            sender: item.sender,
            mimeHint: item.att.mimeType,
            allowAutoReply: false,
            silentBackfill: true,
          );
          loadedCount++;
        } catch (_) {
          skippedCount++;
        }

        if (!_cancelBackfillRequested && i + 1 < batch.length) {
          await Future.delayed(const Duration(milliseconds: 650));
        }
      }

      statusLog = _cancelBackfillRequested
          ? 'Đã dừng nạp dữ liệu cũ (đã nạp $loadedCount tệp).'
          : 'Hoàn tất nạp lại $loadedCount tệp cũ đúng nhóm (bỏ qua $skippedCount tệp hết hạn/không tải được).';
      backfillStatusText = statusLog;
      notifyListeners();
      return (newFiles: loadedCount, skipped: skippedCount);
    } finally {
      isBackfillingHistory = false;
      _cancelBackfillRequested = false;
      notifyListeners();
    }
  }

  Future<int> clearAllFileAnalysesAndReload({
    bool alsoClearAutoKb = true,
    bool triggerRescan = true,
  }) async {
    final analysisCount = fileAnalyses.length;
    fileAnalyses = [];
    await _storage.saveFileAnalyses(fileAnalyses);
    _processedFileKeys.clear();
    _autoRepliedFileKeys.clear();

    var kbRemoved = 0;
    if (alsoClearAutoKb) {
      kbRemoved = await clearAutoDownloadedKnowledgeFiles();
    }

    statusLog =
        'Đã xóa $analysisCount tài liệu phân tích ($kbRemoved tệp Bộ não tự tải). Đang nạp lại dữ liệu cũ đúng nhóm...';
    notifyListeners();

    if (triggerRescan) {
      unawaited(syncOldMessagesAndFilesFromHistory());
    }
    return analysisCount;
  }

  bool isFileInKnowledgeBase(FileAnalysis analysis) {
    final lowerName = analysis.fileName.trim().toLowerCase();
    if (lowerName.isEmpty) return false;
    final idx = targets.indexWhere(
      (t) => t.name.toLowerCase() == analysis.sourceTarget.trim().toLowerCase(),
    );
    if (idx >= 0) {
      if (targets[idx]
          .knowledgeFiles
          .any((f) => f.name.trim().toLowerCase() == lowerName)) {
        return true;
      }
    }
    return settings.globalKnowledgeFiles
        .any((f) => f.name.trim().toLowerCase() == lowerName);
  }

  Future<String> saveFileAnalysisToKnowledgeBase(
    FileAnalysis analysis, {
    bool toGlobal = false,
    bool silent = false,
    bool isAutoDownloaded = false,
  }) async {
    final content = analysis.extractedText.trim().isNotEmpty
        ? analysis.extractedText.trim()
        : [
            'Tóm tắt: ${analysis.summary}',
            if (analysis.keyPoints.isNotEmpty)
              'Ý chính:\n${analysis.keyPoints.map((e) => '- $e').join('\n')}',
            if (analysis.extractedTasks.isNotEmpty)
              'Đầu việc:\n${analysis.extractedTasks.map((e) => '- $e').join('\n')}',
          ].join('\n');
    if (content.trim().isEmpty) {
      return 'Tài liệu "${analysis.fileName}" chưa có nội dung văn bản để lưu.';
    }
    final trimmed =
        content.length > 80000 ? content.substring(0, 80000) : content;
    final item = KnowledgeFile(
      id: 'kb_zalo_${DateTime.now().microsecondsSinceEpoch}',
      name: analysis.fileName,
      mimeType: analysis.mimeType,
      sizeBytes: utf8.encode(trimmed).length,
      contentText: trimmed,
      localPath: analysis.localPath,
      isAutoDownloaded: isAutoDownloaded,
      sourceGroup: analysis.sourceTarget.trim(),
      addedAt: DateTime.now(),
    );

    final targetIdx = toGlobal
        ? -1
        : targets.indexWhere(
            (t) =>
                t.name.toLowerCase() ==
                analysis.sourceTarget.trim().toLowerCase(),
          );

    if (targetIdx >= 0) {
      final t = targets[targetIdx];
      final next = [
        item,
        ...t.knowledgeFiles.where(
          (f) => f.name.trim().toLowerCase() != item.name.trim().toLowerCase(),
        ),
      ];
      targets[targetIdx] = t.copyWith(knowledgeFiles: next);
      await _storage.saveTargets(targets);
      if (!silent) {
        statusLog = 'Đã lưu "${item.name}" vào Bộ não nhóm "${t.name}".';
      }
      notifyListeners();
      return 'Đã lưu "${item.name}" vào Bộ não nhóm "${t.name}".';
    } else {
      final next = [
        item,
        ...settings.globalKnowledgeFiles.where(
          (f) => f.name.trim().toLowerCase() != item.name.trim().toLowerCase(),
        ),
      ];
      await updateSettings(settings.copyWith(globalKnowledgeFiles: next));
      if (!silent) {
        statusLog = 'Đã lưu "${item.name}" vào Dữ liệu dùng chung.';
      }
      notifyListeners();
      return 'Đã lưu "${item.name}" vào Dữ liệu dùng chung.';
    }
  }

  // --- Sao lưu & Khôi phục toàn bộ cấu hình + Bộ não ---
  Future<String> exportBackupToFile() async {
    try {
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final fileName = 'ZaloTools_DNT_Backup_$stamp.json';
      final payload = {
        'backupVersion': 1,
        'appVersion': kAppVersion,
        'exportedAt': now.toIso8601String(),
        'settings': settings.toJson(),
        'targets': targets.map((t) => t.toJson()).toList(),
        'tasks': tasks.map((t) => t.toJson()).toList(),
        'reminders': reminders.map((r) => r.toJson()).toList(),
        'fileAnalyses': fileAnalyses.map((f) => f.toJson()).toList(),
      };
      final jsonStr = const JsonEncoder.withIndent('  ').convert(payload);
      final bytes = Uint8List.fromList(utf8.encode(jsonStr));
      final savedName = await _fileChannel.invokeMethod<String>(
        'saveBackupFile',
        {'fileName': fileName, 'bytes': bytes},
      );
      if (savedName == null || savedName.trim().isEmpty) {
        return '';
      }
      statusLog = 'Đã sao lưu toàn bộ dữ liệu ra file "$savedName".';
      notifyListeners();
      return 'Đã sao lưu thành công ra "$savedName" (${targets.length} nhóm, ${settings.globalKnowledgeFiles.length} file bộ não chung).';
    } catch (e) {
      return 'Lỗi sao lưu dữ liệu: $e';
    }
  }

  Future<Map<String, dynamic>?> pickAndInspectBackupFile() async {
    final res = await _fileChannel.invokeMapMethod<String, dynamic>('pickFile');
    if (res == null) return null;
    final name = (res['name'] as String?)?.trim() ?? 'backup.json';
    final bytes = res['bytes'] as Uint8List?;
    if (bytes == null || bytes.isEmpty) {
      throw Exception('File sao lưu trống.');
    }
    final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    if (decoded is! Map<String, dynamic> ||
        (!decoded.containsKey('settings') && !decoded.containsKey('targets'))) {
      throw Exception('File không đúng định dạng sao lưu của Zalo Tools - DNT.');
    }
    final rawSettings = decoded['settings'] as Map<String, dynamic>? ?? {};
    final rawTargets = decoded['targets'] as List<dynamic>? ?? [];
    final rawTasks = decoded['tasks'] as List<dynamic>? ?? [];
    final rawReminders = decoded['reminders'] as List<dynamic>? ?? [];
    final apiList = rawSettings['apiProfiles'] as List<dynamic>? ?? [];
    final globalKb = rawSettings['globalKnowledgeFiles'] as List<dynamic>? ?? [];
    var groupKbCount = 0;
    for (final t in rawTargets.whereType<Map<String, dynamic>>()) {
      final kfs = t['knowledgeFiles'];
      if (kfs is List) groupKbCount += kfs.length;
    }
    return {
      'fileName': name,
      'appVersion': (decoded['appVersion'] ?? '').toString(),
      'exportedAt': (decoded['exportedAt'] ?? '').toString(),
      'apiCount': apiList.length,
      'targetCount': rawTargets.length,
      'globalKbCount': globalKb.length,
      'groupKbCount': groupKbCount,
      'taskCount': rawTasks.length,
      'reminderCount': rawReminders.length,
      'data': decoded,
    };
  }

  Future<String> restoreFromBackupData(Map<String, dynamic> decoded) async {
    if (decoded['settings'] is Map<String, dynamic>) {
      settings =
          AppSettings.fromJson(decoded['settings'] as Map<String, dynamic>);
      await _storage.saveSettings(settings);
    }
    if (decoded['targets'] is List) {
      targets = (decoded['targets'] as List)
          .whereType<Map<String, dynamic>>()
          .map(MonitoredTarget.fromJson)
          .toList();
      await _storage.saveTargets(targets);
    }
    if (decoded['tasks'] is List) {
      tasks = (decoded['tasks'] as List)
          .whereType<Map<String, dynamic>>()
          .map(WorkTask.fromJson)
          .toList();
      await _storage.saveTasks(tasks);
    }
    if (decoded['reminders'] is List) {
      reminders = (decoded['reminders'] as List)
          .whereType<Map<String, dynamic>>()
          .map(ReminderItem.fromJson)
          .toList();
      await _storage.saveReminders(reminders);
    }
    if (decoded['fileAnalyses'] is List) {
      fileAnalyses = (decoded['fileAnalyses'] as List)
          .whereType<Map<String, dynamic>>()
          .map(FileAnalysis.fromJson)
          .toList();
      await _storage.saveFileAnalyses(fileAnalyses);
    }
    _restartTimer();
    await _reminderService.rescheduleAll(reminders, settings);
    await PhoneZaloListenerService.instance
        .setKeepAliveService(settings.phoneNotifListenerEnabled);
    statusLog =
        'Đã khôi phục xong dữ liệu (${targets.length} nhóm, ${settings.apiProfiles.length} API, ${settings.globalKnowledgeFiles.length} file bộ não chung).';
    notifyListeners();
    return statusLog;
  }


  Future<void> updateTargetProactiveCheckIn(
    String targetId, {
    bool? enabled,
    int? intervalHours,
    String? topic,
  }) async {
    targets = targets
        .map((t) => t.id == targetId
            ? t.copyWith(
                proactiveCheckInEnabled: enabled ?? t.proactiveCheckInEnabled,
                proactiveCheckInIntervalHours: intervalHours != null
                    ? intervalHours.clamp(1, 168)
                    : t.proactiveCheckInIntervalHours,
                proactiveCheckInTopic: topic ?? t.proactiveCheckInTopic,
              )
            : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  void _startProactiveCheckInLoop() {
    _proactiveCheckInTimer?.cancel();
    _proactiveCheckInTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => unawaited(_checkAndRunProactiveCheckIns()),
    );
    Future.delayed(const Duration(seconds: 25), () {
      unawaited(_checkAndRunProactiveCheckIns());
    });
  }

  Future<void> _checkAndRunProactiveCheckIns() async {
    if (_runningProactiveCheckIns) return;
    final now = DateTime.now();
    // Khung giờ lịch sự 07:00 - 21:30, tránh nhắn hỏi thăm lúc đêm khuya
    if (now.hour < 7 || (now.hour == 21 && now.minute > 30) || now.hour >= 22) {
      return;
    }
    final dueTargets = targets.where((t) => t.proactiveCheckInEnabled).toList();
    if (dueTargets.isEmpty) return;

    _runningProactiveCheckIns = true;
    try {
      for (final target in dueTargets) {
        final intervalH = target.proactiveCheckInIntervalHours.clamp(1, 168);
        final lastCheck = target.lastProactiveCheckInAt;
        if (lastCheck != null &&
            now.difference(lastCheck).inMinutes < intervalH * 60) {
          continue;
        }
        // Nếu 2 bên vừa nhắn qua lại gần đây (< nửa chu kỳ) thì dời lại để tự nhiên
        final tKey = target.name.toLowerCase();
        final recentTargetMsgs = messages
            .where((m) => m.targetName.toLowerCase() == tKey)
            .toList();
        if (recentTargetMsgs.isNotEmpty) {
          final lastMsgAt = recentTargetMsgs.last.capturedAt;
          final halfCycleMins = (intervalH * 30).clamp(30, 360);
          if (now.difference(lastMsgAt).inMinutes < halfCycleMins) {
            continue;
          }
        }
        await sendProactiveCheckInNow(target.id, manualTest: false);
        await Future.delayed(const Duration(seconds: 3));
      }
    } finally {
      _runningProactiveCheckIns = false;
    }
  }

  Future<String> sendProactiveCheckInNow(
    String targetId, {
    bool manualTest = true,
  }) async {
    final idx = targets.indexWhere((t) => t.id == targetId);
    if (idx < 0) return 'Không tìm thấy đối tượng.';
    final target = targets[idx];
    final tKey = target.name.toLowerCase();
    final recentTargetMsgs = messages
        .where((m) => m.targetName.toLowerCase() == tKey)
        .toList();

    String msgText = '';
    String usedApi = 'Local 0-Token (Hỏi thăm)';
    if (settings.hasConfiguredApi) {
      try {
        final aiRes = await _ai.generateProactiveCheckInMessage(
          settings: settings,
          target: target,
          recentMessages: recentTargetMsgs,
        );
        if (aiRes.text.trim().isNotEmpty) {
          msgText = aiRes.text.trim();
          usedApi = '${aiRes.usedApiName} • Hỏi thăm';
        }
      } catch (_) {}
    }
    if (msgText.isEmpty) {
      msgText = LocalQuickReplyService.buildProactiveCheckInFallback(
        target: target,
      );
    }

    var sent = false;
    if (settings.phoneNotifListenerEnabled) {
      sent = await PhoneZaloListenerService.instance.sendQuickReply(
        key: '',
        title: target.name,
        text: msgText,
      );
    }

    if (!sent && _webController != null) {
      if (activeChatTitle.toLowerCase() != tKey) {
        await _webController!.evaluateJavascript(
          source: ZaloJsBridge.buildOpenConversationCall(
            target.name,
            zaloId: target.zaloId,
          ),
        );
        await Future.delayed(const Duration(milliseconds: 950));
      }
      _pendingWebReplyTarget = target.name;
      _pendingWebReplyText = msgText;
      _pendingWebReplyTrigger = manualTest
          ? 'Hỏi thăm chủ động (Gửi thử)'
          : 'Hỏi thăm định kỳ mỗi ${target.proactiveCheckInIntervalHours}h';
      _pendingWebReplyApi = usedApi;
      await _webController!.evaluateJavascript(
        source: ZaloJsBridge.buildSendReplyCall(msgText),
      );
      sent = true;
    }

    if (sent) {
      final now = DateTime.now();
      _recordSelfReplyEcho(tKey, msgText);
      targets = targets
          .map((t) => t.id == target.id
              ? t.copyWith(lastProactiveCheckInAt: now)
              : t)
          .toList();
      await _storage.saveTargets(targets);
      final selfMsg = ZaloMessage(
        id: 'self_checkin_${now.millisecondsSinceEpoch}',
        targetName: target.name,
        sender: 'Tôi',
        text: msgText,
        timeLabel:
            '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
        isSelf: true,
        capturedAt: now,
      );
      if (!target.disableMessageStorage) {
        unawaited(_vault.appendMessages([selfMsg]));
        unawaited(_localSearch.indexMessages([selfMsg]));
        messages = [...messages, selfMsg];
        _trimMessagesBalanced();
        await _storage.saveMessages(messages);
      }
      await logAutoReply(
        targetName: target.name,
        replyText: msgText,
        triggerSummary: manualTest
            ? 'Hỏi thăm chủ động (Gửi thử)'
            : 'Hỏi thăm định kỳ mỗi ${target.proactiveCheckInIntervalHours}h',
        usedApiName: usedApi,
      );
      statusLog = 'Đã gửi hỏi thăm "${target.name}": $msgText';
      notifyListeners();
      return 'Đã gửi hỏi thăm: $msgText';
    }

    statusLog =
        'Chưa gửi được hỏi thăm "${target.name}" (cần có thông báo Zalo gần đây hoặc bật Zalo Web).';
    notifyListeners();
    return 'Chưa gửi được: cần có thông báo Zalo của người này hoặc bật Zalo Web.';
  }

  Future<void> updateTargetAutoReplyMode(
      String targetId, AutoReplyMode mode) async {
    targets = targets
        .map((t) => t.id == targetId ? t.copyWith(autoReplyMode: mode) : t)
        .toList();
    await _storage.saveTargets(targets);
    notifyListeners();
  }

  Future<void> updateTargetContextCount(String targetId, int count) async {
    final normalized = count < 0 ? -1 : count.clamp(0, 500);
    targets = targets
        .map((t) =>
            t.id == targetId ? t.copyWith(contextMessageCount: normalized) : t)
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


  // --- Hỏi đáp AI trực tiếp với Bộ não & dữ liệu đã lưu ---
  Future<void> askAiDirect({
    required String question,
    String? scopeTargetName,
  }) async {
    final cleanQ = question.trim();
    if (cleanQ.isEmpty || isAskingAi) return;

    final scopeLabel = (scopeTargetName == null || scopeTargetName.trim().isEmpty)
        ? 'Tất cả dữ liệu'
        : scopeTargetName.trim();
    final now = DateTime.now();
    final userMsg = AiChatMessage(
      id: 'q_${now.microsecondsSinceEpoch}',
      isUser: true,
      text: cleanQ,
      timestamp: now,
      scopeLabel: scopeLabel,
    );

    final historySnapshot = List<AiChatMessage>.from(aiChatMessages);
    aiChatMessages = [...aiChatMessages, userMsg];
    isAskingAi = true;
    notifyListeners();
    await _storage.saveAiChatMessages(aiChatMessages);

    try {
      // Nạp thêm toàn bộ lịch sử tin nhắn đã lưu trong Vault của nhóm liên quan
      // (tránh thiếu tin mốc hoặc ảnh gửi sau tin mốc khi bộ nhớ RAM chỉ giữ 60 tin/nhóm).
      final mergedById = <String, ZaloMessage>{
        for (final m in messages) m.id: m,
      };
      final vaultTargetsToLoad = <String>{};
      if (scopeTargetName != null && scopeTargetName.trim().isNotEmpty) {
        vaultTargetsToLoad.add(scopeTargetName.trim());
      } else {
        final normQ = LocalSearchService.normalizeVi(cleanQ);
        final mentionedPeopleQ =
            LocalSearchService.extractMentionedPeople(cleanQ);
        final timeRangeQ =
            LocalSearchService.parseVietnameseTimeRange(cleanQ, DateTime.now());
        final isSchoolQ = RegExp(
          r'(nhom nha truong|nhom truong|nha truong|thcs|muong bam|\bbgh\b|truong|hoat dong|tong ket)',
          caseSensitive: false,
        ).hasMatch(normQ);
        for (final t in targets) {
          final tNorm = LocalSearchService.normalizeVi(t.name);
          if (tNorm.length >= 3 && normQ.contains(tNorm)) {
            vaultTargetsToLoad.add(t.name);
          } else if (isSchoolQ &&
              (t.isSharedSource ||
                  tNorm.contains('thcs') ||
                  tNorm.contains('muong bam') ||
                  tNorm.contains('nha truong') ||
                  tNorm.contains('bgh'))) {
            vaultTargetsToLoad.add(t.name);
          } else if ((mentionedPeopleQ.isNotEmpty || timeRangeQ != null) &&
              t.isGroup &&
              (t.isSharedSource || t.isMonitored)) {
            vaultTargetsToLoad.add(t.name);
          }
          if (vaultTargetsToLoad.length >= 6) break;
        }
      }
      for (final tName in vaultTargetsToLoad) {
        try {
          final vMsgs = await _vault.loadTargetMessages(tName);
          final tail =
              vMsgs.length > 350 ? vMsgs.sublist(vMsgs.length - 350) : vMsgs;
          for (final vm in tail) {
            mergedById[vm.id] = vm;
          }
        } catch (_) {}
      }
      final enrichedMessages = mergedById.values.toList()
        ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));

      final res = await _ai.askDirectQuestion(
        settings: settings,
        question: cleanQ,
        history: historySnapshot,
        targets: targets,
        messages: enrichedMessages,
        tasks: tasks,
        reminders: reminders,
        fileAnalyses: fileAnalyses,
        scopeTargetName: scopeTargetName,
      );
      final botMsg = AiChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: res.answer.isEmpty ? 'AI không trả về nội dung.' : res.answer,
        timestamp: DateTime.now(),
        scopeLabel: scopeLabel,
        sources: res.usedSources,
        usedApiName: res.usedApiName,
      );
      aiChatMessages = [...aiChatMessages, botMsg];
      await _storage.saveAiChatMessages(aiChatMessages);
    } catch (e) {
      final errMsg = AiChatMessage(
        id: 'err_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: 'Không thể trả lời lúc này: $e',
        timestamp: DateTime.now(),
        scopeLabel: scopeLabel,
        isError: true,
      );
      aiChatMessages = [...aiChatMessages, errMsg];
      await _storage.saveAiChatMessages(aiChatMessages);
    } finally {
      isAskingAi = false;
      notifyListeners();
    }
  }

  Future<void> clearAiChatHistory() async {
    aiChatMessages = [];
    await _storage.saveAiChatMessages(aiChatMessages);
    notifyListeners();
  }

  Future<void> addOrUpdateTask(WorkTask task) async {
    final idx = tasks.indexWhere((t) => t.id == task.id);
    if (idx >= 0) {
      tasks[idx] = task;
    } else {
      tasks = [task, ...tasks];
    }
    await _storage.saveTasks(tasks);
    notifyListeners();
  }

  Future<void> _syncLinkedRemindersForClosedTask(
    WorkTask task, {
    required ReminderStatus targetStatus,
    bool recordDismissed = false,
  }) async {
    if (recordDismissed) {
      await _recordDismissedSignature(
        _taskDismissSig(task.sourceTarget, task.title),
      );
    }
    var changed = false;
    final srcLow = task.sourceTarget.trim().toLowerCase();
    final updated = <ReminderItem>[];
    for (final r in reminders) {
      final sameSrc = srcLow.isEmpty ||
          r.sourceTarget.trim().toLowerCase() == srcLow;
      if (!r.isClosed && sameSrc && _areTitlesSimilar(r.title, task.title)) {
        await _reminderService.cancelReminder(
          r.notificationId,
          sourceTarget: r.sourceTarget,
        );
        if (recordDismissed) {
          _dismissedSignatures.add(
            _reminderDismissSig(r.sourceTarget, r.title, r.scheduledAt),
          );
        }
        updated.add(r.copyWith(status: targetStatus, enabled: false));
        changed = true;
      } else {
        updated.add(r);
      }
    }
    if (changed) {
      reminders = updated;
      if (recordDismissed) {
        await _storage.saveDismissedSignatures(_dismissedSignatures);
      }
      await _storage.saveReminders(reminders);
      await _reminderService.rescheduleAll(reminders, settings);
    }
  }

  Future<void> updateTaskStatus(String taskId, TaskStatus newStatus) async {
    final matched = tasks.where((t) => t.id == taskId).toList();
    tasks = tasks
        .map((t) => t.id == taskId ? t.copyWith(status: newStatus) : t)
        .toList();
    await _storage.saveTasks(tasks);
    if (newStatus == TaskStatus.done || newStatus == TaskStatus.cancelled) {
      for (final t in matched) {
        await _syncLinkedRemindersForClosedTask(
          t,
          targetStatus: newStatus == TaskStatus.done
              ? ReminderStatus.completed
              : ReminderStatus.cancelled,
          recordDismissed: newStatus == TaskStatus.cancelled,
        );
      }
    }
    notifyListeners();
  }

  Future<void> toggleTaskCompleted(String taskId) async {
    final matched = tasks.where((t) => t.id == taskId).toList();
    tasks = tasks
        .map((t) =>
            t.id == taskId ? t.copyWith(isCompleted: !t.isCompleted) : t)
        .toList();
    await _storage.saveTasks(tasks);
    for (final t in matched) {
      if (!t.isCompleted) {
        await _syncLinkedRemindersForClosedTask(
          t,
          targetStatus: ReminderStatus.completed,
        );
      }
    }
    notifyListeners();
  }

  Future<void> deleteTask(String taskId) async {
    final matched = tasks.where((t) => t.id == taskId).toList();
    tasks = tasks.where((t) => t.id != taskId).toList();
    await _storage.saveTasks(tasks);
    for (final t in matched) {
      await _syncLinkedRemindersForClosedTask(
        t,
        targetStatus: ReminderStatus.cancelled,
        recordDismissed: true,
      );
    }
    notifyListeners();
  }

  Future<void> deleteMessage(String messageId) async {
    messages = messages.where((m) => m.id != messageId).toList();
    await _storage.saveMessages(messages);
    notifyListeners();
  }

  Future<void> clearAllMessages() async {
    messages = [];
    _messageSignatures.clear();
    await _storage.saveMessages(messages);
    notifyListeners();
  }

  Future<int> cleanAndFilterMessages() async {
    final before = messages.length;
    messages = MessageFilterService.sanitizeAndFilterMessages(messages);
    _messageSignatures
      ..clear()
      ..addAll(messages.map(MessageFilterService.contentSignature));
    await _storage.saveMessages(messages);
    notifyListeners();
    return before - messages.length;
  }

  Future<void> updateSettings(AppSettings newSettings) async {
    settings = newSettings;
    await _storage.saveSettings(newSettings);
    _restartTimer();
    await _reminderService.rescheduleAll(reminders, settings);
    await PhoneZaloListenerService.instance.syncQuickControls(
      autoReplyPaused: settings.globalAutoReplyPaused,
    );
    await PhoneZaloListenerService.instance
        .setKeepAliveService(settings.phoneNotifListenerEnabled);
    notifyListeners();
  }

  Future<void> setPhoneNotifListenerEnabled(bool enabled) async {
    await updateSettings(settings.copyWith(phoneNotifListenerEnabled: enabled));
    statusLog = enabled
        ? 'Đã BẬT nhận thông báo từ Zalo máy (kể cả màn hình khóa).'
        : 'Đã TẮT nhận thông báo từ Zalo máy.';
    notifyListeners();
  }

  Future<void> setLockScreenAutoReplyEnabled(bool enabled) async {
    await updateSettings(settings.copyWith(lockScreenAutoReplyEnabled: enabled));
    statusLog = enabled
        ? 'Đã BẬT tự động trả lời AI (kể cả màn hình khóa).'
        : 'Đã TẮT tự động trả lời AI.';
    notifyListeners();
  }

  Future<void> enableContinuousZaloWebWithBubbleMode() async {
    await updateSettings(
      settings.copyWith(
        pauseZaloWebForPhoneNotif: false,
        autoPauseZaloWeb: false,
        simulateZaloBubbleAfterReply: true,
      ),
    );
    statusLog =
        'Đã bật Zalo Web liên tục + Bóng chat giả lập sau mỗi lần trả lời.';
    notifyListeners();
  }

  Future<void> setPauseZaloWebForPhoneNotif(bool paused) async {
    if (!paused) {
      _webLastUnpausedAt = DateTime.now();
    }
    if (paused) {
      final wc = _webController;
      _webController = null;
      if (wc != null) {
        try {
          await wc.stopLoading();
          await wc.loadUrl(urlRequest: URLRequest(url: WebUri('about:blank')));
        } catch (_) {}
      }
    }
    await updateSettings(settings.copyWith(pauseZaloWebForPhoneNotif: paused));
    statusLog = paused
        ? 'Đã ngắt Zalo Web để không chiếm thông báo Zalo điện thoại.'
        : 'Đã bật lại Zalo Web.';
    notifyListeners();
  }

  Future<void> setAutoPauseZaloWeb(bool enabled) async {
    await updateSettings(settings.copyWith(autoPauseZaloWeb: enabled));
    statusLog = enabled
        ? 'Đã BẬT tự động ngắt Zalo Web khi rời tab hoặc ẩn app.'
        : 'Đã TẮT tự động ngắt Zalo Web (giữ kết nối khi chuyển tab/ẩn app).';
    notifyListeners();
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    _pendingLearnTimeout?.cancel();
    for (final t in _phoneDebounceTimers.values) {
      t.cancel();
    }
    _phoneDebounceTimers.clear();
    _reminderService.dispose();
    super.dispose();
  }

  Future<void> _seedLocalSearchIndex() async {
    try {
      if (messages.isNotEmpty) {
        await _localSearch.indexMessages(messages);
      }
      if (settings.globalKnowledgeFiles.isNotEmpty) {
        await _localSearch.syncKnowledgeFiles(
          scopeKey: '__global__',
          files: settings.globalKnowledgeFiles,
        );
      }
      for (final t in targets) {
        if (t.knowledgeFiles.isNotEmpty) {
          await _localSearch.syncKnowledgeFiles(
            scopeKey: t.name,
            files: t.knowledgeFiles,
          );
        }
      }
    } catch (_) {}
  }

  /// Mô hình ngữ cảnh 2 tầng: giữ 8 tin hữu ích mới nhất để giữ mạch & văn phong,
  /// ghép thêm tối đa 4 tin cũ khớp BM25 từ SQLite FTS4 khi hỏi chi tiết cũ.
  Future<List<ZaloMessage>> _buildTwoTierContextMessages({
    required String targetName,
    required String queryText,
    required Set<String> excludeIds,
  }) async {
    final targetKey = targetName.toLowerCase();
    final priorUseful = messages
        .where((m) =>
            m.targetName.toLowerCase() == targetKey &&
            !excludeIds.contains(m.id) &&
            (m.isSelf || MessageFilterService.isUsefulMessage(m)))
        .toList();
    final recent = priorUseful.length > 8
        ? priorUseful.sublist(priorUseful.length - 8)
        : priorUseful;

    final byId = <String, ZaloMessage>{for (final m in recent) m.id: m};
    final bm25Hits = await _localSearch.searchMessagesWithContext(
      targetName: targetName,
      query: queryText,
      topK: 3,
      neighborWindow: 1,
      excludeIds: {...excludeIds, ...byId.keys},
    );
    for (final m in bm25Hits.take(6)) {
      byId[m.id] = m;
    }
    final merged = byId.values.toList()
      ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    return merged;
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    if (settings.themeMode == mode) return;
    settings = settings.copyWith(themeMode: mode);
    await _storage.saveSettings(settings);
    notifyListeners();
  }

  bool _scrubAttachmentFromMessages(String targetName, String fileName) {
    final tLow = targetName.trim().toLowerCase();
    final fLow = fileName.trim().toLowerCase();
    if (tLow.isEmpty || fLow.isEmpty) return false;
    var changed = false;
    final updated = <ZaloMessage>[];
    for (final m in messages) {
      if (m.targetName.trim().toLowerCase() == tLow &&
          m.attachments.any((a) => a.name.trim().toLowerCase() == fLow)) {
        final keptAtts = m.attachments
            .where((a) => a.name.trim().toLowerCase() != fLow)
            .toList();
        changed = true;
        if (m.text.trim().isNotEmpty || keptAtts.isNotEmpty) {
          updated.add(m.copyWith(attachments: keptAtts));
        }
      } else {
        updated.add(m);
      }
    }
    if (changed) {
      messages = updated;
    }
    return changed;
  }

  Future<String> recheckFileLocations({FileAnalysis? onlyFile}) async {
    if (isVerifyingFileLocations) {
      return 'Đang kiểm tra vị trí tài liệu, vui lòng chờ...';
    }
    final pool =
        onlyFile != null ? [onlyFile] : List<FileAnalysis>.from(fileAnalyses);
    final checkList = pool
        .where((f) =>
            f.fileName.trim().isNotEmpty &&
            f.sourceTarget.trim() != 'Phân tích thủ công')
        .toList();
    if (checkList.isEmpty) {
      return 'Không có tài liệu Zalo nào cần kiểm tra vị trí.';
    }

    isVerifyingFileLocations = true;
    statusLog = onlyFile != null
        ? 'Đang kiểm tra lại vị trí "${onlyFile.fileName}"...'
        : 'Đang kiểm tra lại vị trí ${checkList.length} tài liệu...';
    notifyListeners();

    try {
      final wantedNames = checkList
          .map((f) => f.fileName.trim().toLowerCase())
          .toSet()
          .toList();

      Map<String, List<Map<String, dynamic>>> verifiedMap = {};
      var verifiedFromWeb = false;

      if (!settings.pauseZaloWebForPhoneNotif && _webController != null) {
        final monitoredPayload = targets
            .where((t) => t.isMonitored && t.zaloId.trim().isNotEmpty)
            .map((t) => {
                  'name': t.name,
                  'zaloId': t.zaloId,
                  'isGroup': t.isGroup,
                })
            .toList();
        if (monitoredPayload.isNotEmpty) {
          _verifyFileLocCompleter =
              Completer<Map<String, List<Map<String, dynamic>>>>();
          try {
            final hasFn = await _webController!
                .evaluateJavascript(
                  source:
                      "typeof window.__zaloWatchVerifyFileLocations === 'function'",
                )
                .timeout(const Duration(seconds: 2));
            if (hasFn != true) {
              await _webController!
                  .evaluateJavascript(source: ZaloJsBridge.initScript)
                  .timeout(const Duration(seconds: 3));
            }
            await _webController!
                .evaluateJavascript(
                  source: ZaloJsBridge.buildVerifyFileLocationsCall(
                    wantedNames,
                    monitoredPayload,
                  ),
                )
                .timeout(const Duration(seconds: 3));
            verifiedMap = await _verifyFileLocCompleter!.future
                .timeout(const Duration(seconds: 8));
            verifiedFromWeb = true;
          } catch (_) {
            verifiedMap = {};
          } finally {
            _verifyFileLocCompleter = null;
          }
        }
      }

      int scoreCandidateGroup(
        String groupName,
        String senderLow,
        String fileTextLow,
        int sentAtMs,
        int earliestMs,
      ) {
        final gLow = groupName.trim().toLowerCase();
        var sc = 0;
        // 1. Hoạt động nhắn tin thật (không đính kèm) của người gửi trong nhóm đó
        if (senderLow.isNotEmpty &&
            senderLow != 'người gửi' &&
            senderLow != 'bạn') {
          var msgHits = 0;
          for (final m in messages) {
            if (m.targetName.trim().toLowerCase() == gLow &&
                m.sender.trim().toLowerCase() == senderLow &&
                m.attachments.isEmpty &&
                m.text.trim().isNotEmpty) {
              msgHits++;
              if (msgHits >= 12) break;
            }
          }
          sc += msgHits * 5;
        }
        // 2. Độ khớp từ khóa giữa nội dung/tên file với tên nhóm & quy tắc nhóm
        final tMatch = targets.where((t) => t.name.trim().toLowerCase() == gLow);
        final groupContext = tMatch.isNotEmpty
            ? '${tMatch.first.name} ${tMatch.first.aliasName} ${tMatch.first.myRoleNote} ${tMatch.first.aiPersonaNotes}'
                .toLowerCase()
            : gLow;
        final tokens = groupContext
            .split(RegExp(r'[^a-z0-9àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]+'))
            .where((w) => w.length >= 2)
            .toSet();
        var kwHits = 0;
        for (final tk in tokens) {
          if (fileTextLow.contains(tk)) {
            kwHits++;
            if (kwHits >= 4) break;
          }
        }
        sc += kwHits * 25;
        // 3. Ưu tiên nhóm xuất hiện sớm nhất (nhóm gốc trước khi bị nhân bản sang nhóm khác)
        if (sentAtMs > 0 && earliestMs > 0 && sentAtMs == earliestMs) {
          sc += 15;
        }
        return sc;
      }

      final webConfirmedKeys = <String>{};
      final dedupOnlyKeys = <String>{};
      var unverifiedSingleCount = 0;

      for (final fKey in wantedNames) {
        final webHits = verifiedMap[fKey] ?? const [];
        if (webHits.isNotEmpty) {
          webConfirmedKeys.add(fKey);
          continue;
        }

        // Không có dữ liệu Zalo Web RAM cho file này -> CHỈ xử lý dọn bản trùng nhiều nhóm,
        // TUYỆT ĐỐI không tự khẳng định "đúng nhóm" cho file đơn lẻ chỉ dựa vào lịch sử máy (vốn có thể bị lưu sai từ trước).
        final faDupes = fileAnalyses
            .where((f) =>
                f.fileName.trim().toLowerCase() == fKey &&
                f.sourceTarget.trim() != 'Phân tích thủ công')
            .toList();

        // Thu thập tất cả nhóm ứng viên từ cả fileAnalyses và messages
        final candByGroup = <String, Map<String, dynamic>>{};
        for (final f in faDupes) {
          final g = f.sourceTarget.trim();
          if (g.isEmpty) continue;
          final gLow = g.toLowerCase();
          final ts = f.analyzedAt.millisecondsSinceEpoch;
          if (!candByGroup.containsKey(gLow) ||
              ts < ((candByGroup[gLow]!['sentAtMs'] as int?) ?? ts)) {
            candByGroup[gLow] = {
              'targetName': g,
              'sender': f.sender.trim(),
              'sentAtMs': ts,
            };
          }
        }
        for (final m in messages) {
          if (!m.attachments.any((a) => a.name.trim().toLowerCase() == fKey)) {
            continue;
          }
          final g = m.targetName.trim();
          if (g.isEmpty) continue;
          final gLow = g.toLowerCase();
          final ts = m.capturedAt.millisecondsSinceEpoch;
          if (!candByGroup.containsKey(gLow)) {
            candByGroup[gLow] = {
              'targetName': g,
              'sender': m.sender.trim(),
              'sentAtMs': ts,
            };
          }
        }

        final candidates = candByGroup.values.toList();
        if (candidates.length >= 2) {
          // Cùng 1 tên file nằm ở >= 2 nhóm khác nhau -> kiểm tra nhân bản sai nhóm (cùng người gửi hoặc gửi trong vòng 7 ngày)
          final realSenders = candidates
              .map((h) => (h['sender'] ?? '').toString().trim().toLowerCase())
              .where((s) =>
                  s.isNotEmpty && s != 'người gửi' && s != 'bạn')
              .toSet();
          final times = candidates
              .map((h) => (h['sentAtMs'] as int?) ?? 0)
              .where((t) => t > 0)
              .toList()
            ..sort();
          final within7Days = times.length >= 2 &&
              (times.last - times.first).abs() <= 7 * 24 * 60 * 60 * 1000;
          if (realSenders.length <= 1 || within7Days) {
            final senderLow = realSenders.isNotEmpty ? realSenders.first : '';
            final earliestMs = times.isNotEmpty ? times.first : 0;
            final fileTextLow = faDupes
                .map((f) => '${f.fileName} ${f.summary}')
                .join(' ')
                .toLowerCase();
            candidates.sort((a, b) {
              final sb = scoreCandidateGroup(
                (b['targetName'] ?? '').toString(),
                senderLow,
                fileTextLow,
                (b['sentAtMs'] as int?) ?? 0,
                earliestMs,
              ).compareTo(scoreCandidateGroup(
                (a['targetName'] ?? '').toString(),
                senderLow,
                fileTextLow,
                (a['sentAtMs'] as int?) ?? 0,
                earliestMs,
              ));
              if (sb != 0) return sb;
              return ((a['sentAtMs'] as int?) ?? 0)
                  .compareTo((b['sentAtMs'] as int?) ?? 0);
            });
            verifiedMap[fKey] = [candidates.first];
            dedupOnlyKeys.add(fKey);
          } else {
            unverifiedSingleCount++;
          }
        } else {
          unverifiedSingleCount++;
        }
      }

      final wantedSet = wantedNames.toSet();
      final byFileName = <String, List<FileAnalysis>>{};
      final untouched = <FileAnalysis>[];
      for (final f in fileAnalyses) {
        final fKey = f.fileName.trim().toLowerCase();
        if (wantedSet.contains(fKey) &&
            f.sourceTarget.trim() != 'Phân tích thủ công') {
          byFileName.putIfAbsent(fKey, () => []).add(f);
        } else {
          untouched.add(f);
        }
      }

      var movedCount = 0;
      var removedDupCount = 0;
      var targetsChanged = false;
      var messagesChanged = false;
      final rebuilt = <FileAnalysis>[];

      void removeAutoSavedFromGroup(String targetName, String fileName) {
        final tIdx = targets.indexWhere(
          (t) => t.name.toLowerCase() == targetName.toLowerCase(),
        );
        if (tIdx >= 0) {
          final oldKb = targets[tIdx].knowledgeFiles;
          final newKb = oldKb
              .where((k) =>
                  !(k.isAutoDownloaded &&
                      k.name.trim().toLowerCase() ==
                          fileName.trim().toLowerCase()))
              .toList();
          if (newKb.length != oldKb.length) {
            targets[tIdx] = targets[tIdx].copyWith(knowledgeFiles: newKb);
            targetsChanged = true;
          }
        }
        if (_scrubAttachmentFromMessages(targetName, fileName)) {
          messagesChanged = true;
        }
      }

      for (final entry in byFileName.entries) {
        final fKey = entry.key;
        final existingList = entry.value;
        final realHits = verifiedMap[fKey] ?? const [];

        if (realHits.isEmpty) {
          rebuilt.addAll(existingList);
          continue;
        }

        existingList.sort((a, b) {
          final aScore = (a.localPath.isNotEmpty ? 100 : 0) +
              (a.extractedText.isNotEmpty ? 50 : 0) +
              a.summary.length;
          final bScore = (b.localPath.isNotEmpty ? 100 : 0) +
              (b.extractedText.isNotEmpty ? 50 : 0) +
              b.summary.length;
          return bScore.compareTo(aScore);
        });
        final template = existingList.first;
        final realTargetLow = realHits
            .map((h) => (h['targetName'] ?? '').toString().trim().toLowerCase())
            .where((s) => s.isNotEmpty)
            .toSet();

        for (final old in existingList) {
          final oldLow = old.sourceTarget.trim().toLowerCase();
          if (!realTargetLow.contains(oldLow)) {
            removedDupCount++;
            removeAutoSavedFromGroup(old.sourceTarget, old.fileName);
          }
        }

        for (final hit in realHits) {
          final tName = (hit['targetName'] ?? '').toString().trim();
          if (tName.isEmpty) continue;
          final senderName = (hit['sender'] ?? '').toString().trim();
          final matchedExisting = existingList.firstWhere(
            (e) => e.sourceTarget.trim().toLowerCase() == tName.toLowerCase(),
            orElse: () => template,
          );
          final wasMoved = matchedExisting.sourceTarget.trim().toLowerCase() !=
              tName.toLowerCase();
          if (wasMoved) {
            movedCount++;
            removeAutoSavedFromGroup(matchedExisting.sourceTarget, matchedExisting.fileName);
          }
          final updated = matchedExisting.copyWith(
            sourceTarget: tName,
            sender: senderName.isNotEmpty ? senderName : matchedExisting.sender,
          );
          rebuilt.add(updated);
          if (wasMoved &&
              settings.autoSaveZaloFileMode != AutoSaveZaloFileMode.off) {
            await saveFileAnalysisToKnowledgeBase(
              updated,
              silent: true,
              isAutoDownloaded: true,
            );
          }
        }
      }

      if (movedCount > 0 || removedDupCount > 0) {
        fileAnalyses = [...rebuilt, ...untouched]
          ..sort((a, b) => b.analyzedAt.compareTo(a.analyzedAt));
        await _storage.saveFileAnalyses(fileAnalyses);
      }
      if (targetsChanged) {
        await _storage.saveTargets(targets);
      }
      if (messagesChanged) {
        await _storage.saveMessages(messages);
      }

      final parts = <String>[];
      if (movedCount > 0 || removedDupCount > 0) {
        parts.add(
          'Đã xử lý xong: sửa vị trí $movedCount tài liệu, gỡ $removedDupCount bản trùng sai nhóm${verifiedFromWeb ? ' (đối chiếu từ Zalo Web)' : ' (lọc trùng nhiều nhóm trên máy)'}.',
        );
      }
      if (verifiedFromWeb) {
        if (movedCount == 0 && removedDupCount == 0) {
          if (webConfirmedKeys.isNotEmpty) {
            parts.add(
              onlyFile != null
                  ? 'Đã đối chiếu trực tiếp trên Zalo Web: "${onlyFile.fileName}" khớp với nhóm hiện tại.'
                  : 'Đã đối chiếu ${webConfirmedKeys.length}/${wantedNames.length} tài liệu trực tiếp trên Zalo Web: đều khớp nhóm gốc.',
            );
          }
          if (unverifiedSingleCount > 0) {
            parts.add(
              'Có $unverifiedSingleCount tài liệu cũ không còn trong bộ nhớ gần đây của Zalo Web nên chưa thể tự xác minh — bạn hãy bấm "Đổi nhóm" trên thẻ tài liệu nếu thấy sai nhóm.',
            );
          }
        }
      } else {
        if (movedCount == 0 && removedDupCount == 0) {
          parts.add(
            onlyFile != null
                ? 'Chưa thể tự xác minh nhóm gốc của "${onlyFile.fileName}" vì Zalo Web đang tạm ngắt (không đối chiếu trực tiếp được với Zalo).'
                : 'Không phát hiện bản trùng chéo nhiều nhóm, nhưng chưa thể tự xác minh nhóm gốc của $unverifiedSingleCount tài liệu đơn lẻ vì Zalo Web đang tạm ngắt.',
          );
        } else if (unverifiedSingleCount > 0) {
          parts.add(
            'Còn $unverifiedSingleCount tài liệu đơn lẻ chưa thể đối chiếu trực tiếp vì Zalo Web đang tạm ngắt.',
          );
        }
        parts.add(
          'Mẹo: Bấm "Mở Zalo Web" bên dưới để đối chiếu trực tiếp với tin nhắn gốc trên Zalo, hoặc bấm "Đổi nhóm" ngay trên thẻ tài liệu để chuyển thủ công.',
        );
      }

      final resultMsg = parts.join('\n\n');
      statusLog = resultMsg;
      return resultMsg;
    } finally {
      isVerifyingFileLocations = false;
      notifyListeners();
    }
  }

  Future<String> moveFileAnalysisToTarget(
    FileAnalysis f,
    String newTargetName,
  ) async {
    final dest = newTargetName.trim();
    if (dest.isEmpty) return 'Chưa chọn nhóm đích.';
    final oldTarget = f.sourceTarget.trim();
    if (oldTarget.toLowerCase() == dest.toLowerCase()) {
      return 'Tài liệu "${f.fileName}" đã nằm trong "$dest".';
    }
    var targetsChanged = false;
    final oldIdx = targets.indexWhere(
      (t) => t.name.toLowerCase() == oldTarget.toLowerCase(),
    );
    if (oldIdx >= 0) {
      final oldKb = targets[oldIdx].knowledgeFiles;
      final newKb = oldKb
          .where((k) =>
              k.name.trim().toLowerCase() != f.fileName.trim().toLowerCase())
          .toList();
      if (newKb.length != oldKb.length) {
        targets[oldIdx] = targets[oldIdx].copyWith(knowledgeFiles: newKb);
        targetsChanged = true;
      }
    }
    final scrubbedMsg = _scrubAttachmentFromMessages(oldTarget, f.fileName);
    final updated = f.copyWith(sourceTarget: dest);
    fileAnalyses = [
      updated,
      ...fileAnalyses.where((x) =>
          x.id != f.id &&
          !(x.fileName.toLowerCase() == f.fileName.toLowerCase() &&
              x.sourceTarget.toLowerCase() == dest.toLowerCase())),
    ];
    await _storage.saveFileAnalyses(fileAnalyses);
    if (targetsChanged) {
      await _storage.saveTargets(targets);
    }
    if (scrubbedMsg) {
      await _storage.saveMessages(messages);
    }
    if (settings.autoSaveZaloFileMode != AutoSaveZaloFileMode.off) {
      await saveFileAnalysisToKnowledgeBase(
        updated,
        silent: true,
        isAutoDownloaded: true,
      );
    }
    statusLog = 'Đã chuyển "${f.fileName}" sang nhóm "$dest".';
    notifyListeners();
    return statusLog;
  }

  Future<String> deleteFileAnalysis(FileAnalysis f) async {
    fileAnalyses = fileAnalyses.where((x) => x.id != f.id).toList();
    await _storage.saveFileAnalyses(fileAnalyses);
    final tIdx = targets.indexWhere(
      (t) => t.name.toLowerCase() == f.sourceTarget.trim().toLowerCase(),
    );
    if (tIdx >= 0) {
      final oldKb = targets[tIdx].knowledgeFiles;
      final newKb = oldKb
          .where((k) =>
              !(k.isAutoDownloaded &&
                  k.name.trim().toLowerCase() ==
                      f.fileName.trim().toLowerCase()))
          .toList();
      if (newKb.length != oldKb.length) {
        targets[tIdx] = targets[tIdx].copyWith(knowledgeFiles: newKb);
        await _storage.saveTargets(targets);
      }
    }
    if (_scrubAttachmentFromMessages(f.sourceTarget, f.fileName)) {
      await _storage.saveMessages(messages);
    }
    statusLog = 'Đã xóa "${f.fileName}" khỏi "${f.sourceTarget}".';
    notifyListeners();
    return statusLog;
  }

  Future<void> markTargetNotificationsRead(String targetName) async {
    final key = targetName.trim().toLowerCase();
    if (key.isEmpty) return;
    var changed = false;
    notificationLogs = notificationLogs.map((n) {
      if (!n.isRead && n.targetName.trim().toLowerCase() == key) {
        changed = true;
        return n.copyWith(isRead: true);
      }
      return n;
    }).toList();
    if (changed) {
      await _storage.saveNotificationLogs(notificationLogs);
      notifyListeners();
    }
  }
}
