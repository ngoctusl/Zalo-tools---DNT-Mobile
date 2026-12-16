import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ai_chat_message.dart';
import '../models/app_notification_log.dart';
import '../models/app_settings.dart';
import '../models/file_analysis.dart';
import '../models/monitored_target.dart';
import '../models/reminder_item.dart';
import '../models/work_task.dart';
import '../models/zalo_message.dart';

class StorageService {
  static const _kSettings = 'zalo_ai_settings_v1';
  static const _kTargets = 'zalo_ai_targets_v1';
  static const _kMessages = 'zalo_ai_messages_v1';
  static const _kTasks = 'zalo_ai_tasks_v1';
  static const _kFiles = 'zalo_ai_files_v1';
  static const _kDailySummary = 'zalo_ai_daily_summary_v1';
  static const _kReminders = 'zalo_ai_reminders_v1';
  static const _kNotifications = 'zalo_ai_notifications_v1';
  static const _kAiChat = 'zalo_ai_chat_v1';

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kSettings);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSettings, jsonEncode(settings.toJson()));
  }

  Future<List<MonitoredTarget>> loadTargets() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kTargets);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(MonitoredTarget.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveTargets(List<MonitoredTarget> targets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kTargets,
      jsonEncode(targets.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<ZaloMessage>> loadMessages() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kMessages);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(ZaloMessage.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveMessages(List<ZaloMessage> messages) async {
    final prefs = await SharedPreferences.getInstance();
    final capped = messages.length > 1000
        ? messages.sublist(messages.length - 1000)
        : messages;
    await prefs.setString(
      _kMessages,
      jsonEncode(capped.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<WorkTask>> loadTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kTasks);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(WorkTask.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveTasks(List<WorkTask> tasks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kTasks,
      jsonEncode(tasks.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<ReminderItem>> loadReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kReminders);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(ReminderItem.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveReminders(List<ReminderItem> reminders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kReminders,
      jsonEncode(reminders.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<FileAnalysis>> loadFileAnalyses() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kFiles);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(FileAnalysis.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveFileAnalyses(List<FileAnalysis> analyses) async {
    final prefs = await SharedPreferences.getInstance();
    final capped =
        analyses.length > 300 ? analyses.sublist(analyses.length - 300) : analyses;
    await prefs.setString(
      _kFiles,
      jsonEncode(capped.map((e) => e.toJson()).toList()),
    );
  }

  Future<String> loadDailySummary() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kDailySummary) ?? '';
  }

  Future<void> saveDailySummary(String summary) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDailySummary, summary);
  }

  Future<List<AppNotificationLog>> loadNotificationLogs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kNotifications);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(AppNotificationLog.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveNotificationLogs(List<AppNotificationLog> logs) async {
    final prefs = await SharedPreferences.getInstance();
    final capped = logs.length > 200 ? logs.sublist(0, 200) : logs;
    await prefs.setString(
      _kNotifications,
      jsonEncode(capped.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<AiChatMessage>> loadAiChatMessages() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kAiChat);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(AiChatMessage.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveAiChatMessages(List<AiChatMessage> messages) async {
    final prefs = await SharedPreferences.getInstance();
    final capped =
        messages.length > 80 ? messages.sublist(messages.length - 80) : messages;
    await prefs.setString(
      _kAiChat,
      jsonEncode(capped.map((e) => e.toJson()).toList()),
    );
  }

  static const String _kDismissedSignaturesKey = 'dismissed_task_rem_sigs_v1';

  Future<Set<String>> loadDismissedSignatures() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_kDismissedSignaturesKey);
    if (list == null || list.isEmpty) return <String>{};
    return list.toSet();
  }

  Future<void> saveDismissedSignatures(Set<String> signatures) async {
    final prefs = await SharedPreferences.getInstance();
    final list = signatures.toList();
    final trimmed =
        list.length > 400 ? list.sublist(list.length - 400) : list;
    await prefs.setStringList(_kDismissedSignaturesKey, trimmed);
  }
}
