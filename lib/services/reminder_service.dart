import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../models/app_settings.dart';
import '../models/reminder_item.dart';

@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse resp) async {
  WidgetsFlutterBinding.ensureInitialized();
  await ReminderService.handleBackgroundNotificationAction(resp);
}

class ReminderService {
  ReminderService._();
  static final ReminderService instance = ReminderService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterTts _tts = FlutterTts();

  bool _initialized = false;
  Timer? _foregroundTimer;
  void Function(String targetName, String snippet)? onNotificationTap;
  void Function(String targetName)? onAcknowledgeTarget;
  void Function({
    String? reminderId,
    String? taskId,
    String? targetName,
    String? title,
    int? notificationId,
  })? onCompleteFromNotification;
  void Function({
    String? reminderId,
    String? targetName,
    String? title,
    String? snippet,
    int? notificationId,
  })? onMuteMessageFromNotification;
  void Function({
    String? reminderId,
    String? taskId,
    String? targetName,
    String? title,
    int? notificationId,
  })? onCancelFromNotification;
  final Set<String> _mutedMessageSigs = {};
  final List<Timer> _urgentVoiceTimers = [];
  final Map<String, List<Timer>> _urgentTimersByTarget = {};
  final Map<int, List<Timer>> _urgentTimersByBaseId = {};
  final Map<String, int> _urgentBaseIdByTarget = {};
  final Map<String, DateTime> _acknowledgedUntilByTarget = {};
  List<ReminderItem> _trackedReminders = const [];
  final Set<String> _spokenKeys = {};
  static const MethodChannel _nativeTtsChannel =
      MethodChannel('zalo_tools_dnt/zalo_notif');
  double _speechRate = 0.48;
  TtsAudioStream _audioStream = TtsAudioStream.alarm;
  int _boostDb = 10;
  bool _maxStreamVolume = true;
  bool _urgentRepeatEnabled = true;
  int _urgentRepeatCount = 3;
  int _urgentRepeatIntervalMinutes = 2;

  static const String _alarmSoundUri = 'content://settings/system/alarm_alert';

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      tz_data.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Ho_Chi_Minh'));
    } catch (e) {
      debugPrint('Timezone init warning: $e');
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: iosInit,
    );

    try {
      await _plugin.initialize(
        initSettings,
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
        onDidReceiveNotificationResponse: (resp) {
          final payload = resp.payload?.trim() ?? '';
          var target = '';
          var title = '';
          var snippet = '';
          var spoken = '';
          var reminderId = '';
          var taskId = '';
          int? urgentBaseId;
          int? notifBaseId;
          try {
            if (payload.startsWith('{')) {
              final map = jsonDecode(payload) as Map<String, dynamic>;
              target = (map['target'] ?? '').toString().trim();
              title = (map['title'] ?? '').toString().trim();
              snippet = (map['snippet'] ?? '').toString().trim();
              spoken = (map['spoken'] ?? '').toString().trim();
              reminderId = (map['reminderId'] ?? '').toString().trim();
              taskId = (map['taskId'] ?? '').toString().trim();
              urgentBaseId = (map['urgentBaseId'] as num?)?.toInt();
              notifBaseId = (map['notificationId'] as num?)?.toInt();
            }
          } catch (_) {}

          if (resp.actionId == 'ack_read') {
            acknowledgeNotification(
              targetName: target,
              baseUrgentId: urgentBaseId ?? notifBaseId,
            );
            if (notifBaseId != null) {
              cancelReminder(notifBaseId, sourceTarget: target);
            }
            if (resp.id != null) {
              try {
                _plugin.cancel(resp.id!);
              } catch (_) {}
            }
            _rememberMutedMessageSig(target, title, snippet);
            if (onMuteMessageFromNotification != null) {
              onMuteMessageFromNotification!.call(
                reminderId: reminderId.isNotEmpty ? reminderId : null,
                targetName: target.isNotEmpty ? target : null,
                title: title.isNotEmpty ? title : null,
                snippet: snippet.isNotEmpty ? snippet : null,
                notificationId: notifBaseId,
              );
            } else {
              unawaited(
                _persistMutedMessageInPrefs(
                  reminderId: reminderId,
                  notificationId: notifBaseId,
                  targetName: target,
                  title: title,
                  snippet: snippet,
                ),
              );
            }
            return;
          }

          if (resp.actionId == 'cancel_item') {
            acknowledgeNotification(
              targetName: target,
              baseUrgentId: urgentBaseId ?? notifBaseId,
            );
            if (notifBaseId != null) {
              cancelReminder(notifBaseId, sourceTarget: target);
            }
            if (resp.id != null) {
              try {
                _plugin.cancel(resp.id!);
              } catch (_) {}
            }
            _rememberMutedMessageSig(target, title, snippet);
            if (onCancelFromNotification != null) {
              onCancelFromNotification!.call(
                reminderId: reminderId.isNotEmpty ? reminderId : null,
                taskId: taskId.isNotEmpty ? taskId : null,
                targetName: target.isNotEmpty ? target : null,
                title: title.isNotEmpty ? title : null,
                notificationId: notifBaseId,
              );
            } else {
              unawaited(
                _persistCancelledInPrefs(
                  reminderId: reminderId,
                  taskId: taskId,
                  targetName: target,
                  title: title,
                ),
              );
            }
            return;
          }

          if (resp.actionId == 'mark_done') {
            acknowledgeNotification(
              targetName: target,
              baseUrgentId: urgentBaseId ?? notifBaseId,
            );
            if (notifBaseId != null) {
              cancelReminder(notifBaseId, sourceTarget: target);
            }
            if (resp.id != null) {
              try {
                _plugin.cancel(resp.id!);
              } catch (_) {}
            }
            if (onCompleteFromNotification != null) {
              onCompleteFromNotification!.call(
                reminderId: reminderId.isNotEmpty ? reminderId : null,
                taskId: taskId.isNotEmpty ? taskId : null,
                targetName: target.isNotEmpty ? target : null,
                title: title.isNotEmpty ? title : null,
                notificationId: notifBaseId,
              );
            } else {
              unawaited(
                _persistCompletedInPrefs(
                  reminderId: reminderId,
                  taskId: taskId,
                  targetName: target,
                  title: title,
                ),
              );
            }
            return;
          }

          if (resp.actionId == 'temp_mute') {
            acknowledgeNotification(
              targetName: target,
              baseUrgentId: urgentBaseId ?? notifBaseId,
            );
            unawaited(cancelAllUrgentChains());
            try {
              _nativeTtsChannel.invokeMethod('setNotificationsTempMuted', {'muted': true});
            } catch (_) {}
            return;
          }

          if (target.isNotEmpty) {
            acknowledgeNotification(
              targetName: target,
              baseUrgentId: urgentBaseId,
              stopVoice: false,
            );
            if (onNotificationTap != null) {
              onNotificationTap!.call(target, snippet);
              return;
            }
          }
          if (spoken.isNotEmpty) {
            speakVietnamese(spoken, speechRate: _speechRate);
          } else if (payload.isNotEmpty && !payload.startsWith('{')) {
            speakVietnamese(payload, speechRate: _speechRate);
          }
        },
      );
    } catch (e) {
      debugPrint('Notification init warning: $e');
    }

    try {
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(_speechRate);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
    } catch (e) {
      debugPrint('TTS init warning: $e');
    }

    _startForegroundVoiceWatcher();
    await syncMutedSigsFromStorage();
    _initialized = true;
  }

  /// Xử lý nút "✓ Đã xem", "✅ Hoàn thành", "🔕 Tắt TB" ngay ở nền khi app đang đóng
  static Future<void> handleBackgroundNotificationAction(
    NotificationResponse resp,
  ) async {
    final payload = resp.payload?.trim() ?? '';
    var target = '';
    var title = '';
    var reminderId = '';
    var taskId = '';
    int? urgentBaseId;
    int? notifBaseId;
    try {
      if (payload.startsWith('{')) {
        final map = jsonDecode(payload) as Map<String, dynamic>;
        target = (map['target'] ?? '').toString().trim();
        title = (map['title'] ?? '').toString().trim();
        reminderId = (map['reminderId'] ?? '').toString().trim();
        taskId = (map['taskId'] ?? '').toString().trim();
        urgentBaseId = (map['urgentBaseId'] as num?)?.toInt();
        notifBaseId = (map['notificationId'] as num?)?.toInt();
      }
    } catch (_) {}

    var snippet = '';
    try {
      if (payload.startsWith('{')) {
        final map = jsonDecode(payload) as Map<String, dynamic>;
        snippet = (map['snippet'] ?? '').toString().trim();
      }
    } catch (_) {}

    final plugin = FlutterLocalNotificationsPlugin();
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      await plugin.initialize(const InitializationSettings(android: androidInit));
    } catch (_) {}

    final idsToCancel = <int>{};
    if (resp.id != null) idsToCancel.add(resp.id!);
    if (urgentBaseId != null) {
      for (var k = 0; k < 4; k++) {
        idsToCancel.add(urgentBaseId + k);
      }
    }
    if (notifBaseId != null) {
      for (var k = 0; k < 4; k++) {
        idsToCancel.add(notifBaseId + k);
      }
    }
    for (final id in idsToCancel) {
      try {
        await plugin.cancel(id);
      } catch (_) {}
    }

    try {
      await _nativeTtsChannel.invokeMethod('stopTts');
    } catch (_) {}

    if (resp.actionId == 'ack_read') {
      await _persistMutedMessageInPrefs(
        reminderId: reminderId,
        notificationId: notifBaseId,
        targetName: target,
        title: title,
        snippet: snippet,
      );
    } else if (resp.actionId == 'cancel_item') {
      await _persistCancelledInPrefs(
        reminderId: reminderId,
        taskId: taskId,
        targetName: target,
        title: title,
      );
      await _persistMutedMessageInPrefs(
        reminderId: reminderId,
        notificationId: notifBaseId,
        targetName: target,
        title: title,
        snippet: snippet,
      );
    } else if (resp.actionId == 'mark_done') {
      await _persistCompletedInPrefs(
        reminderId: reminderId,
        taskId: taskId,
        targetName: target,
        title: title,
      );
      await _persistMutedMessageInPrefs(
        reminderId: reminderId,
        notificationId: notifBaseId,
        targetName: target,
        title: title,
        snippet: snippet,
      );
    } else if (resp.actionId == 'temp_mute') {
      try {
        await _nativeTtsChannel
            .invokeMethod('setNotificationsTempMuted', {'muted': true});
      } catch (_) {}
    }
  }

  static Future<void> _persistCompletedInPrefs({
    required String reminderId,
    required String taskId,
    required String targetName,
    required String title,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final normTarget = targetName.trim().toLowerCase();
      final normTitle = title.trim().toLowerCase();
      var changed = false;

      final remRaw = prefs.getString('zalo_ai_reminders_v1');
      if (remRaw != null && remRaw.isNotEmpty) {
        final decoded = jsonDecode(remRaw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final id = (item['id'] ?? '').toString().trim();
              final t = (item['title'] ?? '').toString().trim().toLowerCase();
              final src =
                  (item['sourceTarget'] ?? '').toString().trim().toLowerCase();
              final idMatch = reminderId.isNotEmpty && id == reminderId;
              final textMatch = normTitle.isNotEmpty &&
                  (t == normTitle ||
                      t.contains(normTitle) ||
                      normTitle.contains(t)) &&
                  (normTarget.isEmpty || src == normTarget);
              if (idMatch || textMatch) {
                item['status'] = 'completed';
                item['enabled'] = false;
                changed = true;
              }
            }
          }
          if (changed) {
            await prefs.setString('zalo_ai_reminders_v1', jsonEncode(decoded));
          }
        }
      }

      var taskChanged = false;
      final taskRaw = prefs.getString('zalo_ai_tasks_v1');
      if (taskRaw != null && taskRaw.isNotEmpty) {
        final decoded = jsonDecode(taskRaw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final id = (item['id'] ?? '').toString().trim();
              final t = (item['title'] ?? '').toString().trim().toLowerCase();
              final src =
                  (item['sourceTarget'] ?? '').toString().trim().toLowerCase();
              final idMatch = taskId.isNotEmpty && id == taskId;
              final textMatch = normTitle.isNotEmpty &&
                  (t == normTitle ||
                      t.contains(normTitle) ||
                      normTitle.contains(t)) &&
                  (normTarget.isEmpty || src == normTarget);
              if (idMatch || textMatch) {
                item['status'] = 'done';
                taskChanged = true;
              }
            }
          }
          if (taskChanged) {
            await prefs.setString('zalo_ai_tasks_v1', jsonEncode(decoded));
          }
        }
      }

      if (changed || taskChanged) {
        await prefs.setBool('zalo_ai_bg_action_dirty', true);
      }
    } catch (_) {}
  }

  static Future<void> _persistCancelledInPrefs({
    required String reminderId,
    required String taskId,
    required String targetName,
    required String title,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final normTarget = targetName.trim().toLowerCase();
      final normTitle = title.trim().toLowerCase();
      var changed = false;

      final remRaw = prefs.getString('zalo_ai_reminders_v1');
      if (remRaw != null && remRaw.isNotEmpty) {
        final decoded = jsonDecode(remRaw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final id = (item['id'] ?? '').toString().trim();
              final t = (item['title'] ?? '').toString().trim().toLowerCase();
              final src =
                  (item['sourceTarget'] ?? '').toString().trim().toLowerCase();
              final idMatch = reminderId.isNotEmpty && id == reminderId;
              final textMatch = normTitle.isNotEmpty &&
                  (t == normTitle ||
                      t.contains(normTitle) ||
                      normTitle.contains(t)) &&
                  (normTarget.isEmpty || src == normTarget);
              if (idMatch || textMatch) {
                item['status'] = 'cancelled';
                item['enabled'] = false;
                changed = true;
              }
            }
          }
          if (changed) {
            await prefs.setString('zalo_ai_reminders_v1', jsonEncode(decoded));
          }
        }
      }

      var taskChanged = false;
      final taskRaw = prefs.getString('zalo_ai_tasks_v1');
      if (taskRaw != null && taskRaw.isNotEmpty) {
        final decoded = jsonDecode(taskRaw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final id = (item['id'] ?? '').toString().trim();
              final t = (item['title'] ?? '').toString().trim().toLowerCase();
              final src =
                  (item['sourceTarget'] ?? '').toString().trim().toLowerCase();
              final idMatch = taskId.isNotEmpty && id == taskId;
              final textMatch = normTitle.isNotEmpty &&
                  (t == normTitle ||
                      t.contains(normTitle) ||
                      normTitle.contains(t)) &&
                  (normTarget.isEmpty || src == normTarget);
              if (idMatch || textMatch) {
                item['status'] = 'cancelled';
                taskChanged = true;
              }
            }
          }
          if (taskChanged) {
            await prefs.setString('zalo_ai_tasks_v1', jsonEncode(decoded));
          }
        }
      }

      if (changed || taskChanged) {
        await prefs.setBool('zalo_ai_bg_action_dirty', true);
      }
    } catch (_) {}
  }

  static String _buildMsgMuteSig(String target, String title, String snippet) {
    final t = target.trim().toLowerCase();
    final raw = (title.trim().isNotEmpty ? title.trim() : snippet.trim())
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
    final clipped = raw.length > 80 ? raw.substring(0, 80) : raw;
    return '$t::$clipped';
  }

  void _rememberMutedMessageSig(String target, String title, String snippet) {
    final sig = _buildMsgMuteSig(target, title, snippet);
    if (sig.length > 3) {
      _mutedMessageSigs.add(sig);
    }
  }

  Future<void> syncMutedSigsFromStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList('zalo_ai_muted_msg_sigs_v1') ?? const [];
      _mutedMessageSigs.addAll(list.where((e) => e.trim().length > 3));
    } catch (_) {}
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final nativeList = await _nativeTtsChannel
            .invokeMethod<List<dynamic>>('getNativeMutedSigs');
        if (nativeList != null) {
          for (final item in nativeList) {
            final s = item.toString().trim();
            if (s.length > 3) _mutedMessageSigs.add(s);
          }
        }
      } catch (_) {}
    }
  }

  bool isMessageMutedSync(String targetName, String title, String snippet) {
    final sig = _buildMsgMuteSig(targetName, title, snippet);
    if (sig.length <= 3) return false;
    return _mutedMessageSigs.contains(sig);
  }

  Future<void> setMessageMuted({
    required String targetName,
    required String title,
    required String snippet,
    required bool muted,
  }) async {
    final sig = _buildMsgMuteSig(targetName, title, snippet);
    if (sig.length <= 3) return;
    if (muted) {
      _mutedMessageSigs.add(sig);
    } else {
      _mutedMessageSigs.remove(sig);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = List<String>.from(
        prefs.getStringList('zalo_ai_muted_msg_sigs_v1') ?? const [],
      );
      if (muted) {
        if (!existing.contains(sig)) {
          existing.add(sig);
          if (existing.length > 200) {
            existing.removeRange(0, existing.length - 200);
          }
        }
      } else {
        existing.removeWhere((e) => e == sig);
      }
      await prefs.setStringList('zalo_ai_muted_msg_sigs_v1', existing);
    } catch (_) {}
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _nativeTtsChannel.invokeMethod('setNativeMessageMuted', {
          'sig': sig,
          'muted': muted,
        });
      } catch (_) {}
    }
  }

  Future<bool> _showNativeAlertWithInlineButtons({
    required int notifId,
    required String channelId,
    required String channelName,
    required String title,
    required String body,
    required String summary,
    required String target,
    required String rawTitle,
    required String snippet,
    bool includeDone = true,
    bool urgent = false,
    bool onlyAlertOnce = false,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final sig = _buildMsgMuteSig(target, rawTitle, snippet);
      final ok = await _nativeTtsChannel.invokeMethod<bool>(
        'showAlertWithInlineButtons',
        {
          'notifId': notifId,
          'channelId': channelId,
          'channelName': channelName,
          'title': title,
          'body': body,
          'summary': summary,
          'target': target,
          'rawTitle': rawTitle,
          'snippet': snippet,
          'sig': sig,
          'includeDone': includeDone,
          'urgent': urgent,
          'onlyAlertOnce': onlyAlertOnce,
        },
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _scheduleNativeAlertWithInlineButtons({
    required int alarmRequestCode,
    required int notifId,
    required DateTime triggerAt,
    required String channelId,
    required String channelName,
    required String title,
    required String body,
    required String summary,
    required String target,
    required String rawTitle,
    required String snippet,
    bool includeDone = true,
    bool urgent = false,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final sig = _buildMsgMuteSig(target, rawTitle, snippet);
      final ok = await _nativeTtsChannel.invokeMethod<bool>(
        'scheduleNativeAlertWithInlineButtons',
        {
          'alarmRequestCode': alarmRequestCode,
          'notifId': notifId,
          'triggerAtMs': triggerAt.millisecondsSinceEpoch,
          'channelId': channelId,
          'channelName': channelName,
          'title': title,
          'body': body,
          'summary': summary,
          'target': target,
          'rawTitle': rawTitle,
          'snippet': snippet,
          'sig': sig,
          'includeDone': includeDone,
          'urgent': urgent,
        },
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _cancelNativeScheduledAlerts(int baseId, {int maxSlots = 10}) async {
    if (kIsWeb || !Platform.isAndroid || baseId <= 0) return;
    try {
      await _nativeTtsChannel.invokeMethod('cancelNativeScheduledAlerts', {
        'baseId': baseId,
        'maxSlots': maxSlots,
      });
    } catch (_) {}
  }

  Future<bool> isMessageMuted(
    String targetName,
    String title,
    String snippet,
  ) async {
    final sig = _buildMsgMuteSig(targetName, title, snippet);
    if (sig.length <= 3) return false;
    if (_mutedMessageSigs.contains(sig)) return true;
    await syncMutedSigsFromStorage();
    return _mutedMessageSigs.contains(sig);
  }

  static Future<void> _persistMutedMessageInPrefs({
    required String reminderId,
    required int? notificationId,
    required String targetName,
    required String title,
    required String snippet,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final sig = _buildMsgMuteSig(targetName, title, snippet);
      if (sig.length > 3) {
        final existing =
            List<String>.from(prefs.getStringList('zalo_ai_muted_msg_sigs_v1') ?? const []);
        if (!existing.contains(sig)) {
          existing.add(sig);
          if (existing.length > 200) {
            existing.removeRange(0, existing.length - 200);
          }
          await prefs.setStringList('zalo_ai_muted_msg_sigs_v1', existing);
        }
      }

      final normTarget = targetName.trim().toLowerCase();
      final normTitle = title.trim().toLowerCase();
      final remRaw = prefs.getString('zalo_ai_reminders_v1');
      if (remRaw != null && remRaw.isNotEmpty) {
        final decoded = jsonDecode(remRaw);
        var changed = false;
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final id = (item['id'] ?? '').toString().trim();
              final nId = (item['notificationId'] as num?)?.toInt();
              final t = (item['title'] ?? '').toString().trim().toLowerCase();
              final src =
                  (item['sourceTarget'] ?? '').toString().trim().toLowerCase();
              final idMatch = reminderId.isNotEmpty && id == reminderId;
              final nIdMatch = notificationId != null && nId == notificationId;
              final textMatch = normTitle.isNotEmpty &&
                  (t == normTitle ||
                      t.contains(normTitle) ||
                      normTitle.contains(t)) &&
                  (normTarget.isEmpty || src == normTarget);
              if (idMatch || nIdMatch || textMatch) {
                item['enabled'] = false;
                changed = true;
              }
            }
          }
          if (changed) {
            await prefs.setString('zalo_ai_reminders_v1', jsonEncode(decoded));
          }
        }
      }
      await prefs.setBool('zalo_ai_bg_action_dirty', true);
    } catch (_) {}
  }

  Future<void> requestPluginPermissions() async {
    await initialize();
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      await android?.requestExactAlarmsPermission();
    } catch (e) {
      debugPrint('Plugin permission request warning: $e');
    }
    try {
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      await ios?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (_) {}
  }

  void _startForegroundVoiceWatcher() {
    _foregroundTimer?.cancel();
    _foregroundTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      final now = DateTime.now();
      for (final item in _trackedReminders) {
        if (!item.enabled || item.isClosed || !item.alertMode.usesVoice) continue;
        final baseTrigger = _nextTriggerForForeground(item, now);
        if (baseTrigger == null) continue;

        final repeatCount =
            (item.isUrgent && _urgentRepeatEnabled) ? 3 : 1;
        for (var k = 0; k < repeatCount; k++) {
          final trigger = baseTrigger
              .add(Duration(minutes: k * _urgentRepeatIntervalMinutes));
          final diffSec = now.difference(trigger).inSeconds;
          if (diffSec >= 0 && diffSec <= 45) {
            final key =
                '${item.id}_r${k}_${trigger.year}_${trigger.month}_${trigger.day}_${trigger.hour}_${trigger.minute}';
            if (_spokenKeys.add(key)) {
              final suffix =
                  repeatCount > 1 ? ' (Nhắc khẩn cấp lần ${k + 1} trên 3).' : '';
              speakVietnamese('${item.effectiveSpokenMessage}$suffix',
                  speechRate: _speechRate);
            }
          }
        }
      }
    });
  }

  DateTime? _nextTriggerForForeground(ReminderItem item, DateTime now) {
    final base = item.triggerAt;
    if (item.repeat == ReminderRepeat.once) {
      return base;
    }
    if (item.repeat == ReminderRepeat.daily) {
      return DateTime(now.year, now.month, now.day, base.hour, base.minute);
    }
    if (item.repeat == ReminderRepeat.weekly) {
      if (now.weekday == base.weekday) {
        return DateTime(now.year, now.month, now.day, base.hour, base.minute);
      }
      return null;
    }
    return base;
  }

  void setAudioStream(TtsAudioStream stream) {
    _audioStream = stream;
  }

  Future<void> speakVietnamese(
    String text, {
    double? speechRate,
    double volume = 1.0,
    TtsAudioStream? audioStream,
  }) async {
    if (text.trim().isEmpty) return;
    await initialize();
    if (speechRate != null) {
      _speechRate = speechRate.clamp(0.25, 0.85);
    }
    final safeVol = volume.clamp(0.05, 1.0);
    final stream = audioStream ?? _audioStream;
    final spokenClean = _normalizeVietnameseForTts(text);
    if (spokenClean.isEmpty) return;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final notifMuted = await _nativeTtsChannel
            .invokeMethod<bool>('isNotificationsTempMuted');
        final voiceMuted =
            await _nativeTtsChannel.invokeMethod<bool>('isVoiceTempMuted');
        if (notifMuted == true || voiceMuted == true) return;
      } catch (_) {}
      try {
        final ok = await _nativeTtsChannel.invokeMethod<bool>('speakTts', {
          'text': spokenClean,
          'volume': safeVol,
          'speechRate': _speechRate,
          'stream': stream.name,
          'boostDb': _boostDb,
          'maxStreamVolume': _maxStreamVolume,
        });
        if (ok == true) return;
      } catch (e) {
        debugPrint('Native TTS speak fallback: $e');
      }
    }
    try {
      await _tts.stop();
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(_speechRate);
      await _tts.setPitch(1.0);
      await _tts.setVolume(safeVol);
      await _tts.speak(spokenClean);
    } catch (e) {
      debugPrint('TTS speak error: $e');
    }
  }

  static const Map<String, String> _viLetterPronunciation = {
    'a': 'a',
    'b': 'bê',
    'c': 'xê',
    'd': 'dê',
    'đ': 'đê',
    'e': 'e',
    'f': 'ép',
    'g': 'gờ',
    'h': 'hát',
    'i': 'i',
    'k': 'ca',
    'l': 'lờ',
    'm': 'mờ',
    'n': 'nờ',
    'o': 'o',
    'p': 'pê',
    'q': 'quy',
    'r': 'rờ',
    's': 'ét',
    't': 'tê',
    'u': 'u',
    'v': 'vê',
    'w': 'vê đúp',
    'x': 'ích',
    'y': 'i',
    'z': 'dét',
  };

  static String _formatVietnameseClassCode(String grade, String letter, String? sub) {
    final vi = _viLetterPronunciation[letter.toLowerCase()] ?? letter.toLowerCase();
    final suffix = (sub != null && sub.isNotEmpty) ? ' $sub' : '';
    return '$grade $vi$suffix';
  }

  static String _normalizeVietnameseForTts(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    const lb = r'(?<![A-Za-z0-9À-ỹĐđ°])';
    const la = r'(?![A-Za-z0-9À-ỹĐđ])';

    // 1. Chuẩn hóa tên lớp/khối/phòng/tổ kèm danh sách (vd: "lớp 8A 6A2", "các lớp 6A1, 7B, 8H và 9K", "lớp 8 A")
    final contextClassListRe = RegExp(
      '$lb(các\\s+lớp|lớp|khối|phòng|tổ|nhóm|chi\\s+đội)(\\s+(?:\\d{1,2}\\s*[A-ZĐ](?:\\s*\\d{1,2})?|\\d{1,2}[a-zđ]\\d{0,2})(?:(?:\\s*[,/&\\-]\\s*|\\s+và\\s+|\\s+)(?:\\d{1,2}\\s*[A-ZĐ](?:\\s*\\d{1,2})?|\\d{1,2}[a-zđ]\\d{0,2}))*)$la',
      caseSensitive: false,
    );
    final innerClassTokenRe = RegExp(
      '(\\d{1,2})(?:\\s*([A-ZĐ])|([a-zđ]))(?:\\s*(\\d{1,2}))?$la',
    );
    s = s.replaceAllMapped(contextClassListRe, (m) {
      final prefix = m.group(1) ?? '';
      final listPart = m.group(2) ?? '';
      final converted = listPart.replaceAllMapped(innerClassTokenRe, (tm) {
        final grade = tm.group(1) ?? '';
        final letter = tm.group(2) ?? tm.group(3) ?? '';
        final sub = tm.group(4);
        if (grade.isEmpty || letter.isEmpty) return tm.group(0) ?? '';
        return _formatVietnameseClassCode(grade, letter, sub);
      });
      return '$prefix$converted';
    });

    // 2. Chuẩn hóa giờ/phút trước khi xử lý mã lớp đứng độc lập (tránh nhầm 7H30, 8h, 15p)
    s = s.replaceAllMapped(
      RegExp('$lb([01]?\\d|2[0-3])[hH]([0-5]\\d)$la'),
      (m) {
        final hh = m.group(1) ?? '';
        final mm = m.group(2) ?? '';
        return mm == '00' ? '$hh giờ' : '$hh giờ $mm';
      },
    );
    s = s.replaceAllMapped(
      RegExp('$lb([01]?\\d|2[0-3])h$la'),
      (m) => '${m.group(1)} giờ',
    );
    s = s.replaceAllMapped(
      RegExp('$lb(\\d{1,3})p$la'),
      (m) => '${m.group(1)} phút',
    );

    // 3. Chuẩn hóa mã lớp đứng độc lập không có từ "lớp" phía trước (vd: 8A, 6A2, 7B1, 9C, 8D, 6E, 7G)
    const alwaysSafeLetters = {'a', 'b', 'c', 'e', 'đ'};
    const upperSafeLetters = {'D', 'G', 'I', 'L', 'N', 'Q', 'V'};
    const upperWithSubLetters = {'H', 'K', 'M', 'P', 'R', 'S', 'T', 'X'};
    s = s.replaceAllMapped(
      RegExp('$lb(1[0-2]|[1-9])([A-Za-zĐđ])(\\d{1,2})?$la'),
      (m) {
        final grade = m.group(1) ?? '';
        final letter = m.group(2) ?? '';
        final sub = m.group(3);
        final lower = letter.toLowerCase();
        final hasSub = sub != null && sub.isNotEmpty;
        final shouldConvert = alwaysSafeLetters.contains(lower) ||
            upperSafeLetters.contains(letter) ||
            (hasSub && (upperWithSubLetters.contains(letter) || lower == 'd'));
        if (!shouldConvert) return m.group(0) ?? '';
        return _formatVietnameseClassCode(grade, letter, sub);
      },
    );

    // 4. Chuẩn hóa chữ cái in hoa đơn sau danh từ phân loại (vd: khu A, dãy B, tổ C, loại D)
    s = s.replaceAllMapped(
      RegExp(
        '$lb(lớp|khối|phòng|tổ|nhóm|khu|dãy|bảng|phần|mục|câu|loại|hạng|mức|bậc|nhà)\\s+([A-ZĐ])$la',
        caseSensitive: false,
      ),
      (m) {
        final label = m.group(1) ?? '';
        final letter = m.group(2) ?? '';
        if (letter.isEmpty || letter != letter.toUpperCase()) {
          return m.group(0) ?? '';
        }
        final vi = _viLetterPronunciation[letter.toLowerCase()] ?? letter.toLowerCase();
        return '$label $vi';
      },
    );

    // 5. Chuẩn hóa các ký hiệu viết tắt phổ biến sang tiếng Việt tự nhiên để TTS đọc trôi chảy
    s = s.replaceAll(RegExp('$lb[Đđ]/[Cc]$la'), 'đồng chí');
    final replacements = <MapEntry<RegExp, String>>[
      MapEntry(RegExp('${lb}gvcn$la', caseSensitive: false), 'giáo viên chủ nhiệm'),
      MapEntry(RegExp('${lb}cbgvnv$la', caseSensitive: false), 'cán bộ giáo viên nhân viên'),
      MapEntry(RegExp('${lb}cbgv$la', caseSensitive: false), 'cán bộ giáo viên'),
      MapEntry(RegExp('${lb}gv$la', caseSensitive: false), 'giáo viên'),
      MapEntry(RegExp('${lb}bgh$la', caseSensitive: false), 'ban giám hiệu'),
      MapEntry(RegExp('${lb}pht$la', caseSensitive: false), 'phó hiệu trưởng'),
      MapEntry(RegExp('${lb}ht$la', caseSensitive: false), 'hiệu trưởng'),
      MapEntry(RegExp('${lb}phhs$la', caseSensitive: false), 'phụ huynh học sinh'),
      MapEntry(RegExp('${lb}hs$la', caseSensitive: false), 'học sinh'),
      MapEntry(RegExp('${lb}ph$la', caseSensitive: false), 'phụ huynh'),
      MapEntry(RegExp('${lb}thcs$la', caseSensitive: false), 'trung học cơ sở'),
      MapEntry(RegExp('${lb}thpt$la', caseSensitive: false), 'trung học phổ thông'),
      MapEntry(RegExp('${lb}pgdđt$la', caseSensitive: false), 'phòng giáo dục và đào tạo'),
      MapEntry(RegExp('${lb}pgd$la', caseSensitive: false), 'phòng giáo dục'),
      MapEntry(RegExp('${lb}sgdđt$la', caseSensitive: false), 'sở giáo dục và đào tạo'),
      MapEntry(RegExp('${lb}sgd$la', caseSensitive: false), 'sở giáo dục'),
      MapEntry(RegExp('${lb}ubnd$la', caseSensitive: false), 'ủy ban nhân dân'),
      MapEntry(RegExp('${lb}tcm$la', caseSensitive: false), 'tổ chuyên môn'),
      MapEntry(RegExp('${lb}tpt$la', caseSensitive: false), 'tổng phụ trách'),
      MapEntry(RegExp('${lb}bch$la', caseSensitive: false), 'ban chấp hành'),
      MapEntry(RegExp('${lb}đtn$la', caseSensitive: false), 'đoàn thanh niên'),
      MapEntry(RegExp('${lb}sđb$la', caseSensitive: false), 'sổ đầu bài'),
      MapEntry(RegExp('${lb}lbg$la', caseSensitive: false), 'lịch báo giảng'),
      MapEntry(RegExp('${lb}tkb$la', caseSensitive: false), 'thời khóa biểu'),
      MapEntry(RegExp('${lb}sđt$la', caseSensitive: false), 'số điện thoại'),
      MapEntry(RegExp('${lb}sdt$la', caseSensitive: false), 'số điện thoại'),
      MapEntry(RegExp('${lb}khtn$la', caseSensitive: false), 'khoa học tự nhiên'),
      MapEntry(RegExp('${lb}khxh$la', caseSensitive: false), 'khoa học xã hội'),
      MapEntry(RegExp('${lb}cntt$la', caseSensitive: false), 'công nghệ thông tin'),
      MapEntry(RegExp('${lb}gdcd$la', caseSensitive: false), 'giáo dục công dân'),
      MapEntry(RegExp('${lb}gdtc$la', caseSensitive: false), 'giáo dục thể chất'),
      MapEntry(RegExp('${lb}hk1$la', caseSensitive: false), 'học kỳ 1'),
      MapEntry(RegExp('${lb}hki$la', caseSensitive: false), 'học kỳ 1'),
      MapEntry(RegExp('${lb}hk2$la', caseSensitive: false), 'học kỳ 2'),
      MapEntry(RegExp('${lb}hkii$la', caseSensitive: false), 'học kỳ 2'),
      MapEntry(RegExp('${lb}cccd$la', caseSensitive: false), 'căn cước công dân'),
      MapEntry(RegExp('${lb}cmnd$la', caseSensitive: false), 'chứng minh nhân dân'),
      MapEntry(RegExp('${lb}ko$la', caseSensitive: false), 'không'),
      MapEntry(RegExp('${lb}đc$la', caseSensitive: false), 'được'),
      MapEntry(RegExp('${lb}dc$la', caseSensitive: false), 'được'),
      MapEntry(RegExp('${lb}mn$la', caseSensitive: false), 'mọi người'),
      MapEntry(RegExp('${lb}đt$la', caseSensitive: false), 'điện thoại'),
      MapEntry(RegExp('${lb}dt$la', caseSensitive: false), 'điện thoại'),
    ];
    for (final entry in replacements) {
      s = s.replaceAll(entry.key, entry.value);
    }
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<void> stopSpeaking() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _nativeTtsChannel.invokeMethod('stopTts');
      } catch (_) {}
    }
    try {
      await _tts.stop();
    } catch (_) {}
  }

  NotificationDetails _buildDetails({
    required String title,
    required String body,
    required String summaryText,
    required ReminderAlertMode mode,
    bool onlyAlertOnce = false,
    bool includeAckAction = true,
  }) {
    final useAlarm = mode.usesAlarmStream;
    final useFullScreen = mode.usesFullScreen;
    final channelId = useFullScreen
        ? 'zalo_dnt_alarm_fullscreen'
        : (useAlarm ? 'zalo_dnt_alarm_sound' : 'zalo_dnt_reminder_normal');
    final channelName = useFullScreen
        ? 'Báo thức toàn màn hình Zalo DNT'
        : (useAlarm
            ? 'Chuông nhắc việc Zalo DNT'
            : 'Thông báo nhắc việc Zalo DNT');

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: 'Nhắc nhở công việc và lịch hẹn từ các hội thoại Zalo',
      importance: useAlarm || useFullScreen ? Importance.max : Importance.high,
      priority: useAlarm || useFullScreen ? Priority.max : Priority.high,
      playSound: true,
      sound:
          useAlarm ? const UriAndroidNotificationSound(_alarmSoundUri) : null,
      enableVibration: true,
      vibrationPattern: useAlarm
          ? Int64List.fromList([0, 500, 250, 500, 250, 700])
          : null,
      audioAttributesUsage: useAlarm
          ? AudioAttributesUsage.alarm
          : AudioAttributesUsage.notification,
      fullScreenIntent: useFullScreen,
      category: useAlarm
          ? AndroidNotificationCategory.alarm
          : AndroidNotificationCategory.reminder,
      autoCancel: true,
      onlyAlertOnce: onlyAlertOnce,
      visibility: NotificationVisibility.public,
      actions: includeAckAction
          ? const [
              AndroidNotificationAction(
                'ack_read',
                '🔕 Tắt thông báo',
                cancelNotification: true,
                showsUserInterface: false,
              ),
              AndroidNotificationAction(
                'cancel_item',
                '❌ Hủy lịch hẹn',
                cancelNotification: true,
                showsUserInterface: false,
              ),
              AndroidNotificationAction(
                'mark_done',
                '✅ Hoàn thành',
                cancelNotification: true,
                showsUserInterface: false,
              ),
            ]
          : null,
      styleInformation: BigTextStyleInformation(
        body,
        contentTitle: title,
        summaryText: summaryText,
      ),
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    return NotificationDetails(android: androidDetails, iOS: iosDetails);
  }

  NotificationDetails _buildNotificationDetails(ReminderItem item) {
    final bodyText = item.description.isNotEmpty
        ? '${item.description}\nNguồn: ${item.sourceTarget}'
        : item.effectiveSpokenMessage;
    return _buildDetails(
      title: item.isUrgent ? '🚨 GẤP: ${item.title}' : '🔔 ${item.title}',
      body: bodyText,
      summaryText: '${item.sourceTarget} • ${item.alertMode.shortLabel}',
      mode: item.alertMode,
    );
  }

  /// ID thông báo cố định theo từng hội thoại (khớp 100% với Native Kotlin)
  /// để cập nhật gọn trên cùng 1 thẻ thông báo khi AI trả lời xong, tránh lặp nhiều thẻ.
  static int conversationNotificationId(String targetName) {
    final key = targetName.trim().toLowerCase();
    var h = 0;
    for (var i = 0; i < key.length; i++) {
      h = ((h * 31) + key.codeUnitAt(i)) & 0x7fffffff;
    }
    return 700000 + (h % 20000);
  }

  /// Thông báo tức thời kèm đọc giọng nói Tiếng Việt ngay lập tức
  Future<void> notifyInstantVoice({
    required String title,
    required String body,
    required String spokenText,
    required String sourceTarget,
    bool speakNow = true,
    bool showPopup = true,
    double speechRate = 0.48,
    double voiceVolume = 1.0,
  }) async {
    await initialize();
    if (await isMessageMuted(sourceTarget, title, body)) return;
    _speechRate = speechRate.clamp(0.25, 0.85);
    if (showPopup) {
      final notifId = conversationNotificationId(
        sourceTarget.trim().isNotEmpty ? sourceTarget : title,
      );
      final formattedBody = body.trim().startsWith('📩') ? body.trim() : '📩 ${body.trim()}';
      final details = _buildDetails(
        title: '💬 $title',
        body: formattedBody,
        summaryText: '$sourceTarget • Tin nhắn mới',
        mode: ReminderAlertMode.voiceVi,
        onlyAlertOnce: true,
        includeAckAction: true,
      );
      final shownNative = await _showNativeAlertWithInlineButtons(
        notifId: notifId,
        channelId: 'zalo_dnt_voice_vi_v3',
        channelName: 'Đọc giọng nói Tiếng Việt Zalo',
        title: '💬 $title',
        body: formattedBody,
        summary: '$sourceTarget • Tin nhắn mới',
        target: sourceTarget,
        rawTitle: title,
        snippet: body,
        includeDone: true,
        urgent: false,
        onlyAlertOnce: true,
      );
      if (!shownNative) {
        try {
          await _plugin.show(
            notifId,
            '💬 $title',
            formattedBody,
            details,
            payload: jsonEncode({'target': sourceTarget, 'title': title, 'snippet': body, 'spoken': spokenText}),
          );
        } catch (e) {
          debugPrint('notifyInstantVoice show error: $e');
        }
      }
    }
    if (speakNow && spokenText.trim().isNotEmpty) {
      await speakVietnamese(
        spokenText,
        speechRate: _speechRate,
        volume: voiceVolume,
      );
    }
  }

  /// Hiển thị / cập nhật thông báo hợp nhất (Tin đến + AI đã trả lời) trên điện thoại
  Future<void> showTaskOrReminderNotification({
    required int notifId,
    required String title,
    required String body,
    required String sourceTarget,
    required String subLabel,
    bool urgent = false,
  }) async {
    await initialize();
    if (await isMessageMuted(
      targetName: sourceTarget,
      title: title,
      snippet: body,
    )) {
      return;
    }
    final ok = await _showNativeAlertWithInlineButtons(
      notifId: notifId,
      channelId: 'zalo_dnt_task_reminder_v1',
      channelName: 'Công việc & Lịch hẹn Zalo',
      title: title,
      body: body,
      summary: subLabel,
      target: sourceTarget,
      rawTitle: title,
      snippet: body,
      includeDone: true,
      urgent: urgent,
      onlyAlertOnce: false,
    );
    if (!ok) {
      final androidDetails = AndroidNotificationDetails(
        'zalo_dnt_task_reminder_v1',
        'Công việc & Lịch hẹn Zalo',
        channelDescription: 'Thông báo nổi cho công việc và lịch hẹn mới có nút thao tác nhanh',
        importance: Importance.high,
        priority: Priority.high,
        subText: subLabel,
        styleInformation: BigTextStyleInformation(
          body,
          contentTitle: title,
          summaryText: subLabel,
        ),
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction('mark_done', 'Hoàn thành', showsUserInterface: false, cancelNotification: true),
          AndroidNotificationAction('cancel_item', 'Hủy', showsUserInterface: false, cancelNotification: true),
          AndroidNotificationAction('ack_read', 'Tắt TB', showsUserInterface: false, cancelNotification: true),
        ],
      );
      await _plugin.show(
        notifId,
        title,
        body,
        NotificationDetails(android: androidDetails),
        payload: jsonEncode({
          'target': sourceTarget,
          'title': title,
          'snippet': body,
          'notificationId': notifId,
        }),
      );
    }
  }

  Future<void> showAutoReplyNotification({
    required String targetName,
    required String replyText,
    String incomingSummary = '',
    String usedApiName = '',
  }) async {
    final cleanTarget = targetName.trim();
    final cleanReply = replyText.trim();
    if (cleanTarget.isEmpty || cleanReply.isEmpty) return;
    await initialize();
    final notifId = conversationNotificationId(cleanTarget);
    final cleanIncoming = incomingSummary.trim();
    final title = '🤖 Đã trả lời • $cleanTarget';
    final compactLine = '💬 $cleanReply';
    final bigBody = cleanIncoming.isNotEmpty
        ? '📩 Tin đến: $cleanIncoming\n💬 AI đã trả lời: $cleanReply'
        : '💬 AI đã trả lời: $cleanReply';
    final summary = usedApiName.trim().isNotEmpty
        ? '$cleanTarget • $usedApiName'
        : '$cleanTarget • Đã tự trả lời';

    final androidDetails = AndroidNotificationDetails(
      'zalo_dnt_auto_reply_v1',
      'Tin nhắn & Phản hồi AI Zalo',
      channelDescription:
          'Hiển thị gọn gàng cả tin nhắn đến và nội dung AI đã tự động trả lời',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      playSound: false,
      enableVibration: false,
      autoCancel: true,
      onlyAlertOnce: true,
      visibility: NotificationVisibility.public,
      actions: const [
        AndroidNotificationAction(
          'ack_read',
          '🔕 Tắt thông báo',
          cancelNotification: true,
          showsUserInterface: false,
        ),
      ],
      styleInformation: BigTextStyleInformation(
        bigBody,
        contentTitle: title,
        summaryText: summary,
      ),
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: false,
      presentSound: false,
    );
    final shownNative = await _showNativeAlertWithInlineButtons(
      notifId: notifId,
      channelId: 'zalo_dnt_auto_reply_v1',
      channelName: 'Tin nhắn & Phản hồi AI Zalo',
      title: title,
      body: bigBody,
      summary: summary,
      target: cleanTarget,
      rawTitle: title,
      snippet: cleanReply,
      includeDone: false,
      urgent: false,
      onlyAlertOnce: true,
    );
    if (!shownNative) {
    try {
      await _plugin.show(
        notifId,
        title,
        compactLine,
        NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: jsonEncode({
          'target': cleanTarget,
          'snippet': cleanReply,
        }),
      );
    } catch (e) {
      debugPrint('showAutoReplyNotification error: $e');
    }
    }
  }

  /// Hủy toàn bộ chuỗi nhắc việc gấp (2/3, 3/3) đang chờ hoặc đang hiển thị
  Future<void> cancelAllUrgentChains() async {
    for (final t in _urgentVoiceTimers) {
      try {
        t.cancel();
      } catch (_) {}
    }
    _urgentVoiceTimers.clear();
    _urgentTimersByTarget.clear();
    final ids = <int>{..._urgentTimersByBaseId.keys, ..._urgentBaseIdByTarget.values};
    _urgentTimersByBaseId.clear();
    _urgentBaseIdByTarget.clear();
    for (final baseId in ids) {
      await _cancelNativeScheduledAlerts(baseId, maxSlots: 10);
      for (var k = 0; k < 6; k++) {
        try {
          await _plugin.cancel(baseId + k);
        } catch (_) {}
      }
    }
  }

  /// Thông báo 3 lần liên tiếp cho việc gấp (Lần 1 ngay lập tức, Lần 2 & 3 cập nhật đè lên thẻ cũ để không chồng 3 thẻ)
  Future<void> notifyUrgentThreeTimes({
    required String title,
    required String body,
    required String spokenText,
    required String sourceTarget,
    String? taskId,
    String? reminderId,
    int repeatCount = 3,
    int intervalMinutes = 2,
    bool speakVoice = true,
    double speechRate = 0.48,
    double voiceVolume = 1.0,
  }) async {
    await initialize();
    if (await isMessageMuted(sourceTarget, title, body)) return;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final muted = await _nativeTtsChannel
            .invokeMethod<bool>('isNotificationsTempMuted');
        if (muted == true) return;
      } catch (_) {}
    }
    _speechRate = speechRate.clamp(0.25, 0.85);
    final totalRepeats = repeatCount.clamp(1, 5);
    final safeGap = intervalMinutes.clamp(1, 30);
    final baseId = 950000 + ((DateTime.now().millisecondsSinceEpoch ~/ 1000) % 10000) * 6;
    final details = _buildDetails(
      title: '🚨 VIỆC GẤP: $title',
      body: body,
      summaryText: '$sourceTarget • Nhắc khẩn cấp $totalRepeats lần',
      mode: ReminderAlertMode.alarmFullScreenVoice,
    );

    final tKey = sourceTarget.trim().toLowerCase();
    // Hủy chuỗi nhắc gấp cũ của cùng hội thoại trước khi tạo chuỗi mới (tránh chồng chéo).
    await _cancelUrgentChainForTarget(tKey);
    if (tKey.isNotEmpty) {
      _urgentBaseIdByTarget[tKey] = baseId;
    }
    final basePayload = jsonEncode({
      'target': sourceTarget,
      'title': title,
      'snippet': body,
      'spoken': spokenText,
      'urgentBaseId': baseId,
      if (taskId != null && taskId.isNotEmpty) 'taskId': taskId,
      if (reminderId != null && reminderId.isNotEmpty) 'reminderId': reminderId,
    });

    final firstTitle = totalRepeats > 1
        ? '🚨 VIỆC GẤP (1/$totalRepeats): $title'
        : '🚨 VIỆC GẤP: $title';

    // Lần 1: phát ngay lập tức với 3 nút hiển thị trực tiếp bên ngoài thông báo
    final shownUrgentNative = await _showNativeAlertWithInlineButtons(
      notifId: baseId,
      channelId: 'zalo_dnt_alarm_vi_v3',
      channelName: 'Báo thức khẩn cấp Zalo',
      title: firstTitle,
      body: body,
      summary: '$sourceTarget • Nhắc khẩn cấp',
      target: sourceTarget,
      rawTitle: title,
      snippet: body,
      includeDone: true,
      urgent: true,
      onlyAlertOnce: false,
    );
    if (!shownUrgentNative) {
      try {
        await _plugin.show(
          baseId,
          firstTitle,
          body,
          details,
          payload: basePayload,
        );
      } catch (e) {
        debugPrint('Urgent alert 1 failed: $e');
      }
    }
    if (speakVoice && spokenText.trim().isNotEmpty) {
      await speakVietnamese(
        totalRepeats > 1
            ? 'Thông báo việc gấp lần 1: $spokenText'
            : 'Thông báo việc gấp: $spokenText',
        speechRate: _speechRate,
        volume: voiceVolume,
      );
    }

    // Các lần lặp 2..totalRepeats: dùng CÙNG notifId = baseId để thẻ mới tự thay thế/xóa thẻ cũ (không bao giờ chồng nhiều thẻ)
    final now = DateTime.now();
    for (var k = 1; k < totalRepeats; k++) {
      final fireAt = now.add(Duration(minutes: k * safeGap));
      final attemptTitle = '🚨 VIỆC GẤP (${k + 1}/$totalRepeats): $title';
      final attemptSpoken = 'Nhắc lại việc gấp lần ${k + 1}: $spokenText';
      final reqCode = (baseId & 0x1FFFF) * 10 + k;
      final scheduledNative = await _scheduleNativeAlertWithInlineButtons(
        alarmRequestCode: reqCode,
        notifId: baseId,
        triggerAt: fireAt,
        channelId: 'zalo_dnt_alarm_vi_v3',
        channelName: 'Báo thức khẩn cấp Zalo',
        title: attemptTitle,
        body: body,
        summary: '$sourceTarget • Nhắc lần ${k + 1}/$totalRepeats',
        target: sourceTarget,
        rawTitle: title,
        snippet: body,
        includeDone: true,
        urgent: true,
      );
      if (!scheduledNative) {
        await _zonedScheduleSafe(
          id: baseId,
          title: attemptTitle,
          body: body,
          when: fireAt,
          details: details,
          payload: jsonEncode({
            'target': sourceTarget,
            'title': title,
            'snippet': body,
            'spoken': attemptSpoken,
            'urgentBaseId': baseId,
            if (taskId != null && taskId.isNotEmpty) 'taskId': taskId,
            if (reminderId != null && reminderId.isNotEmpty) 'reminderId': reminderId,
          }),
        );
      }

      final timer = Timer(Duration(minutes: k * safeGap), () async {
        if (await isMessageMuted(sourceTarget, title, body)) {
          await _cancelNativeScheduledAlerts(baseId, maxSlots: totalRepeats + 2);
          return;
        }
        if (!kIsWeb && Platform.isAndroid) {
          try {
            final muted = await _nativeTtsChannel
                .invokeMethod<bool>('isNotificationsTempMuted');
            if (muted == true) {
              await _cancelNativeScheduledAlerts(baseId, maxSlots: totalRepeats + 2);
              return;
            }
          } catch (_) {}
        }
        if (isTargetAcknowledged(sourceTarget)) {
          await _cancelNativeScheduledAlerts(baseId, maxSlots: totalRepeats + 2);
          return;
        }
        if (speakVoice && spokenText.trim().isNotEmpty) {
          await speakVietnamese(
            attemptSpoken,
            speechRate: _speechRate,
            volume: voiceVolume,
          );
        }
      });
      _urgentVoiceTimers.add(timer);
      _urgentTimersByBaseId.putIfAbsent(baseId, () => <Timer>[]).add(timer);
      if (tKey.isNotEmpty) {
        _urgentTimersByTarget.putIfAbsent(tKey, () => <Timer>[]).add(timer);
      }
    }
  }

  Future<bool> _zonedScheduleSafe({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required NotificationDetails details,
    required String payload,
    DateTimeComponents? matchComponents,
  }) async {
    final tzDate = tz.TZDateTime.from(when, tz.local);
    try {
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        tzDate,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: matchComponents,
        payload: payload,
      );
      return true;
    } catch (_) {
      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          tzDate,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: matchComponents,
          payload: payload,
        );
        return true;
      } catch (e2) {
        debugPrint('Schedule notification failed: $e2');
        return false;
      }
    }
  }

  Future<bool> scheduleReminder(
    ReminderItem item, {
    double speechRate = 0.48,
    bool urgentRepeatEnabled = true,
    int urgentRepeatCount = 3,
    int urgentRepeatIntervalMinutes = 2,
  }) async {
    await initialize();
    _speechRate = speechRate.clamp(0.25, 0.85);
    _urgentRepeatEnabled = urgentRepeatEnabled;
    _urgentRepeatCount = urgentRepeatCount.clamp(1, 5);
    _urgentRepeatIntervalMinutes = urgentRepeatIntervalMinutes.clamp(1, 30);
    await cancelReminder(item.notificationId);
    if (!item.enabled || item.isClosed) return false;

    var target = item.triggerAt;
    final now = DateTime.now();

    if (item.repeat == ReminderRepeat.once) {
      if (target.isBefore(now.add(const Duration(seconds: 3)))) {
        return false;
      }
    } else if (item.repeat == ReminderRepeat.daily) {
      target =
          DateTime(now.year, now.month, now.day, target.hour, target.minute);
      if (!target.isAfter(now.add(const Duration(seconds: 3)))) {
        target = target.add(const Duration(days: 1));
      }
    } else if (item.repeat == ReminderRepeat.weekly) {
      var candidate =
          DateTime(now.year, now.month, now.day, target.hour, target.minute);
      final deltaDays = (target.weekday - now.weekday + 7) % 7;
      candidate = candidate.add(Duration(days: deltaDays));
      if (!candidate.isAfter(now.add(const Duration(seconds: 3)))) {
        candidate = candidate.add(const Duration(days: 7));
      }
      target = candidate;
    }

    final details = _buildNotificationDetails(item);
    final matchComponents = item.repeat == ReminderRepeat.daily
        ? DateTimeComponents.time
        : (item.repeat == ReminderRepeat.weekly
            ? DateTimeComponents.dayOfWeekAndTime
            : null);

    final repeatCount =
        (item.isUrgent && _urgentRepeatEnabled) ? _urgentRepeatCount.clamp(1, 5) : 1;
    var anyScheduled = false;

    for (var k = 0; k < repeatCount; k++) {
      final fireAt =
          target.add(Duration(minutes: k * _urgentRepeatIntervalMinutes));
      final attemptTag = repeatCount > 1 ? ' (${k + 1}/$repeatCount)' : '';
      final title = item.isUrgent
          ? '🚨 GẤP$attemptTag: ${item.title}'
          : '🔔 ${item.title}';
      final body = item.effectiveSpokenMessage;
      final reqCode = (item.notificationId & 0x1FFFF) * 10 + k;
      // Dùng AlarmManager native + RemoteViews (cùng notifId = item.notificationId để lần sau tự thay thẻ lần trước, luôn hiện sẵn 3 nút bên ngoài không cần ấn lì)
      final scheduledNative = await _scheduleNativeAlertWithInlineButtons(
        alarmRequestCode: reqCode,
        notifId: item.notificationId,
        triggerAt: fireAt,
        channelId: item.isUrgent ? 'zalo_dnt_alarm_vi_v3' : 'zalo_dnt_voice_vi_v3',
        channelName: item.isUrgent ? 'Báo thức khẩn cấp Zalo' : 'Đọc giọng nói Tiếng Việt Zalo',
        title: title,
        body: body,
        summary: '${item.sourceTarget} • ${item.alertMode.shortLabel}',
        target: item.sourceTarget,
        rawTitle: item.title,
        snippet: body,
        includeDone: true,
        urgent: item.isUrgent,
      );
      if (scheduledNative) {
        anyScheduled = true;
      } else {
        final ok = await _zonedScheduleSafe(
          id: item.notificationId + k,
          title: title,
          body: body,
          when: fireAt,
          details: details,
          payload: jsonEncode({
            'reminderId': item.id,
            'notificationId': item.notificationId,
            'target': item.sourceTarget,
            'title': item.title,
            'snippet': body,
            'spoken': item.alertMode.usesVoice ? body : '',
          }),
          matchComponents: matchComponents,
        );
        if (ok) anyScheduled = true;
      }
    }
    return anyScheduled;
  }

  Future<void> cancelReminder(int notificationId, {String? sourceTarget}) async {
    final baseTimers = _urgentTimersByBaseId.remove(notificationId);
    if (baseTimers != null) {
      for (final t in baseTimers) {
        try {
          t.cancel();
        } catch (_) {}
        _urgentVoiceTimers.remove(t);
      }
    }
    final tKey = (sourceTarget ?? '').trim().toLowerCase();
    if (tKey.isNotEmpty) {
      final targetTimers = _urgentTimersByTarget.remove(tKey);
      if (targetTimers != null) {
        for (final t in targetTimers) {
          try {
            t.cancel();
          } catch (_) {}
          _urgentVoiceTimers.remove(t);
        }
      }
    }
    await _cancelNativeScheduledAlerts(notificationId, maxSlots: 10);
    for (var k = 0; k < 6; k++) {
      try {
        await _plugin.cancel(notificationId + k);
      } catch (_) {}
    }
  }

  Future<int> rescheduleAll(
    List<ReminderItem> items,
    AppSettings settings,
  ) async {
    await initialize();
    _trackedReminders =
        items.where((i) => i.enabled && !i.isClosed).toList();
    if (_trackedReminders.isEmpty) {
      for (final t in _urgentVoiceTimers) {
        try {
          t.cancel();
        } catch (_) {}
      }
      _urgentVoiceTimers.clear();
      _urgentTimersByTarget.clear();
      _urgentTimersByBaseId.clear();
    }
    _speechRate = settings.ttsSpeechRate;
    _audioStream = settings.ttsAudioStream;
    _boostDb = settings.ttsBoostDb;
    _maxStreamVolume = settings.ttsMaxStreamVolume;
    _urgentRepeatEnabled = settings.urgentRepeatThreeTimes;
    _urgentRepeatCount = settings.urgentRepeatCount.clamp(1, 5);
    _urgentRepeatIntervalMinutes = settings.urgentRepeatIntervalMinutes;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
    var count = 0;
    for (final item in items) {
      if (item.enabled && !item.isClosed) {
        final ok = await scheduleReminder(
          item,
          speechRate: settings.ttsSpeechRate,
          urgentRepeatEnabled: settings.urgentRepeatThreeTimes,
          urgentRepeatCount: settings.urgentRepeatCount,
          urgentRepeatIntervalMinutes: settings.urgentRepeatIntervalMinutes,
        );
        if (ok) count++;
      }
    }
    return count;
  }

  Future<void> testReminder(
    ReminderItem item, {
    double speechRate = 0.48,
  }) async {
    await initialize();
    _speechRate = speechRate.clamp(0.25, 0.85);
    try {
      await _plugin.show(
        998811,
        '🔔 Thử báo thức: ${item.title}',
        item.effectiveSpokenMessage,
        _buildNotificationDetails(item),
        payload: jsonEncode({'target': item.sourceTarget, 'snippet': item.title, 'spoken': item.effectiveSpokenMessage}),
      );
    } catch (e) {
      debugPrint('Show test reminder failed: $e');
    }
    if (item.alertMode.usesVoice) {
      await speakVietnamese(item.effectiveSpokenMessage,
          speechRate: _speechRate);
    }
  }

  void dispose() {
    _foregroundTimer?.cancel();
    for (final t in _urgentVoiceTimers) {
      t.cancel();
    }
    _urgentVoiceTimers.clear();
  }

  bool isTargetAcknowledged(String targetName) {
    final key = targetName.trim().toLowerCase();
    if (key.isEmpty) return false;
    final until = _acknowledgedUntilByTarget[key];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _acknowledgedUntilByTarget.remove(key);
      return false;
    }
    return true;
  }

  Future<void> _cancelUrgentChainForTarget(String targetKey) async {
    if (targetKey.isEmpty) return;
    final timers = _urgentTimersByTarget.remove(targetKey);
    if (timers != null) {
      for (final tm in timers) {
        tm.cancel();
      }
    }
    final oldBase = _urgentBaseIdByTarget.remove(targetKey);
    if (oldBase != null) {
      await cancelReminder(oldBase);
    }
  }

  Future<void> acknowledgeNotification({
    String targetName = '',
    int? baseUrgentId,
    bool stopVoice = true,
  }) async {
    if (stopVoice) {
      try {
        await _tts.stop();
      } catch (_) {}
    }
    final cleanTarget = targetName.trim();
    final tKey = cleanTarget.toLowerCase();
    if (tKey.isNotEmpty) {
      // Tạm chặn nhắc lại liên tục trong 8 phút sau khi người dùng đã xác nhận đọc.
      _acknowledgedUntilByTarget[tKey] =
          DateTime.now().add(const Duration(minutes: 8));
      try {
        await _plugin.cancel(conversationNotificationId(cleanTarget));
      } catch (_) {}
      await _cancelUrgentChainForTarget(tKey);
      onAcknowledgeTarget?.call(cleanTarget);
    }
    if (baseUrgentId != null) {
      await cancelReminder(baseUrgentId);
    }
  }
}
