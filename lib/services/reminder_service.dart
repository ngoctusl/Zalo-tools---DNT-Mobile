import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../models/app_settings.dart';
import '../models/reminder_item.dart';

class ReminderService {
  ReminderService._();
  static final ReminderService instance = ReminderService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterTts _tts = FlutterTts();

  bool _initialized = false;
  Timer? _foregroundTimer;
  List<ReminderItem> _trackedReminders = const [];
  final Set<String> _spokenKeys = {};
  double _speechRate = 0.48;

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
        onDidReceiveNotificationResponse: (resp) {
          final payload = resp.payload?.trim() ?? '';
          if (payload.isNotEmpty) {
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
    _initialized = true;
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
        if (!item.enabled || !item.alertMode.usesVoice) continue;
        final trigger = _nextTriggerForForeground(item, now);
        if (trigger == null) continue;
        final diffSec = now.difference(trigger).inSeconds;
        if (diffSec >= 0 && diffSec <= 45) {
          final key =
              '${item.id}_${trigger.year}_${trigger.month}_${trigger.day}_${trigger.hour}_${trigger.minute}';
          if (_spokenKeys.add(key)) {
            speakVietnamese(item.effectiveSpokenMessage,
                speechRate: _speechRate);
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

  Future<void> speakVietnamese(String text, {double? speechRate}) async {
    if (text.trim().isEmpty) return;
    await initialize();
    if (speechRate != null) {
      _speechRate = speechRate.clamp(0.25, 0.85);
    }
    try {
      await _tts.stop();
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(_speechRate);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.speak(text.trim());
    } catch (e) {
      debugPrint('TTS speak error: $e');
    }
  }

  NotificationDetails _buildNotificationDetails(ReminderItem item) {
    final mode = item.alertMode;
    final useAlarm = mode.usesAlarmStream;
    final useFullScreen = mode.usesFullScreen;
    final channelId = useFullScreen
        ? 'zalo_dnt_alarm_fullscreen'
        : (useAlarm ? 'zalo_dnt_alarm_sound' : 'zalo_dnt_reminder_normal');
    final channelName = useFullScreen
        ? 'Báo thức toàn màn hình Zalo DNT'
        : (useAlarm ? 'Chuông nhắc việc Zalo DNT' : 'Thông báo nhắc việc Zalo DNT');

    final bodyText = item.description.isNotEmpty
        ? '${item.description}\nNguồn: ${item.sourceTarget}'
        : item.effectiveSpokenMessage;

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: 'Nhắc nhở công việc và lịch hẹn từ các nhóm Zalo',
      importance: useAlarm || useFullScreen ? Importance.max : Importance.high,
      priority: useAlarm || useFullScreen ? Priority.max : Priority.high,
      playSound: true,
      sound: useAlarm ? const UriAndroidNotificationSound(_alarmSoundUri) : null,
      enableVibration: true,
      vibrationPattern: useAlarm
          ? Int64List.fromList([0, 500, 250, 500, 250, 700])
          : null,
      audioAttributesUsage: useAlarm
          ? AudioAttributesUsage.alarm
          : AudioAttributesUsage.notification,
      fullScreenIntent: useFullScreen,
      category:
          useAlarm ? AndroidNotificationCategory.alarm : AndroidNotificationCategory.reminder,
      autoCancel: true,
      styleInformation: BigTextStyleInformation(
        bodyText,
        contentTitle: '🔔 ${item.title}',
        summaryText: '${item.sourceTarget} • ${mode.shortLabel}',
      ),
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    return NotificationDetails(android: androidDetails, iOS: iosDetails);
  }

  Future<bool> scheduleReminder(
    ReminderItem item, {
    double speechRate = 0.48,
  }) async {
    await initialize();
    _speechRate = speechRate.clamp(0.25, 0.85);
    await cancelReminder(item.notificationId);
    if (!item.enabled) return false;

    var target = item.triggerAt;
    final now = DateTime.now();

    if (item.repeat == ReminderRepeat.once) {
      if (target.isBefore(now.add(const Duration(seconds: 3)))) {
        return false;
      }
    } else if (item.repeat == ReminderRepeat.daily) {
      target = DateTime(now.year, now.month, now.day, target.hour, target.minute);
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

    final tzDate = tz.TZDateTime.from(target, tz.local);
    final details = _buildNotificationDetails(item);
    final matchComponents = item.repeat == ReminderRepeat.daily
        ? DateTimeComponents.time
        : (item.repeat == ReminderRepeat.weekly
            ? DateTimeComponents.dayOfWeekAndTime
            : null);

    final title = '🔔 ${item.title}';
    final body = item.effectiveSpokenMessage;

    try {
      await _plugin.zonedSchedule(
        item.notificationId,
        title,
        body,
        tzDate,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: matchComponents,
        payload: item.alertMode.usesVoice ? item.effectiveSpokenMessage : '',
      );
      return true;
    } catch (_) {
      try {
        await _plugin.zonedSchedule(
          item.notificationId,
          title,
          body,
          tzDate,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: matchComponents,
          payload: item.alertMode.usesVoice ? item.effectiveSpokenMessage : '',
        );
        return true;
      } catch (e2) {
        debugPrint('Schedule reminder failed: $e2');
        return false;
      }
    }
  }

  Future<void> cancelReminder(int notificationId) async {
    try {
      await _plugin.cancel(notificationId);
    } catch (_) {}
  }

  Future<int> rescheduleAll(
    List<ReminderItem> items,
    AppSettings settings,
  ) async {
    await initialize();
    _trackedReminders = List<ReminderItem>.from(items);
    _speechRate = settings.ttsSpeechRate;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
    var count = 0;
    for (final item in items) {
      if (item.enabled) {
        final ok =
            await scheduleReminder(item, speechRate: settings.ttsSpeechRate);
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
        payload: item.effectiveSpokenMessage,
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
  }
}
