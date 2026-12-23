import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PhoneZaloMsgItem {
  final String sender;
  final String text;
  final DateTime timestamp;

  const PhoneZaloMsgItem({
    required this.sender,
    required this.text,
    required this.timestamp,
  });
}

class PhoneZaloNotifEvent {
  final String key;
  final String title;
  final String sender;
  final String text;
  final List<PhoneZaloMsgItem> messages;
  final bool hasReplyAction;
  final bool handledByNative;
  final bool isPendingWebReply;
  final String apiName;
  final DateTime timestamp;

  const PhoneZaloNotifEvent({
    required this.key,
    required this.title,
    required this.sender,
    required this.text,
    this.messages = const [],
    required this.hasReplyAction,
    this.handledByNative = false,
    this.isPendingWebReply = false,
    this.apiName = '',
    required this.timestamp,
  });

  factory PhoneZaloNotifEvent.fromMap(Map<dynamic, dynamic> map) {
    final tsMs = (map['timestamp'] as num?)?.toInt();
    final baseTs = tsMs != null && tsMs > 0
        ? DateTime.fromMillisecondsSinceEpoch(tsMs)
        : DateTime.now();
    final title = (map['title'] ?? '').toString().trim();
    final sender = (map['sender'] ?? '').toString().trim();
    final text = (map['text'] ?? '').toString().trim();

    final parsedItems = <PhoneZaloMsgItem>[];
    final rawMsgs = map['messages'];
    if (rawMsgs is List) {
      for (final item in rawMsgs) {
        if (item is Map) {
          final mText = (item['text'] ?? '').toString().trim();
          if (mText.isEmpty) continue;
          final mSender = (item['sender'] ?? sender).toString().trim();
          final mTsMs = (item['timestamp'] as num?)?.toInt();
          parsedItems.add(
            PhoneZaloMsgItem(
              sender: mSender.isNotEmpty ? mSender : title,
              text: mText,
              timestamp: mTsMs != null && mTsMs > 0
                  ? DateTime.fromMillisecondsSinceEpoch(mTsMs)
                  : baseTs,
            ),
          );
        }
      }
    }
    if (parsedItems.isEmpty && text.isNotEmpty) {
      parsedItems.add(
        PhoneZaloMsgItem(
          sender: sender.isNotEmpty ? sender : title,
          text: text,
          timestamp: baseTs,
        ),
      );
    }

    return PhoneZaloNotifEvent(
      key: (map['key'] ?? '').toString(),
      title: title,
      sender: sender,
      text: text,
      messages: parsedItems,
      hasReplyAction: map['hasReplyAction'] == true,
      handledByNative: map['handledByNative'] == true,
      isPendingWebReply: map['isPendingWebReply'] == true,
      apiName: (map['apiName'] ?? '').toString().trim(),
      timestamp: baseTs,
    );
  }
}

class PhoneZaloListenerService {
  PhoneZaloListenerService._();
  static final PhoneZaloListenerService instance = PhoneZaloListenerService._();

  static const MethodChannel _channel =
      MethodChannel('zalo_tools_dnt/zalo_notif');

  void Function(PhoneZaloNotifEvent event)? _onNotification;
  void Function(Map<String, bool> state)? _onQuickControlsChanged;
  void Function(String target)? _onOpenQuickTarget;
  void Function(Map<String, String> action)? _onNativeAlertAction;
  void Function(List<Map<String, dynamic>> items)? _onAccessibilityMessages;
  bool _initialized = false;

  Future<void> initialize({
    required void Function(PhoneZaloNotifEvent event) onNotification,
    void Function(Map<String, bool> state)? onQuickControlsChanged,
    void Function(String target)? onOpenQuickTarget,
    void Function(Map<String, String> action)? onNativeAlertAction,
    void Function(List<Map<String, dynamic>> items)? onAccessibilityMessages,
  }) async {
    _onNotification = onNotification;
    if (onQuickControlsChanged != null) {
      _onQuickControlsChanged = onQuickControlsChanged;
    }
    if (onOpenQuickTarget != null) {
      _onOpenQuickTarget = onOpenQuickTarget;
    }
    if (onNativeAlertAction != null) {
      _onNativeAlertAction = onNativeAlertAction;
    }
    if (onAccessibilityMessages != null) {
      _onAccessibilityMessages = onAccessibilityMessages;
    }
    if (!_initialized) {
      _initialized = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onZaloNotification' && call.arguments is Map) {
          final ev = PhoneZaloNotifEvent.fromMap(
            call.arguments as Map<dynamic, dynamic>,
          );
          if (ev.title.isNotEmpty &&
              (ev.text.isNotEmpty || ev.messages.isNotEmpty)) {
            _onNotification?.call(ev);
          }
        } else if (call.method == 'onQuickControlsChanged' &&
            call.arguments is Map) {
          final raw = call.arguments as Map<dynamic, dynamic>;
          _onQuickControlsChanged?.call({
            'notifMuted': raw['notifMuted'] == true,
            'voiceMuted': raw['voiceMuted'] == true,
            'autoReplyPaused': raw['autoReplyPaused'] == true,
          });
        } else if (call.method == 'openQuickTarget' &&
            call.arguments is String) {
          final target = (call.arguments as String).trim();
          if (target.isNotEmpty) {
            _onOpenQuickTarget?.call(target);
          }
        } else if (call.method == 'onNativeAlertAction' &&
            call.arguments is Map) {
          final raw = call.arguments as Map<dynamic, dynamic>;
          _onNativeAlertAction?.call({
            'action': (raw['action'] ?? '').toString(),
            'target': (raw['target'] ?? '').toString(),
            'title': (raw['title'] ?? '').toString(),
            'snippet': (raw['snippet'] ?? '').toString(),
          });
        } else if (call.method == 'onAccessibilityMessages' &&
            call.arguments is List) {
          final rawList = call.arguments as List<dynamic>;
          final parsed = <Map<String, dynamic>>[];
          for (final item in rawList) {
            if (item is Map) {
              parsed.add(Map<String, dynamic>.from(item));
            }
          }
          if (parsed.isNotEmpty) {
            _onAccessibilityMessages?.call(parsed);
          }
        }
        return null;
      });
    }
    try {
      final pending =
          await _channel.invokeMethod<List<dynamic>>('drainPendingNotifications');
      if (pending != null) {
        for (final item in pending) {
          if (item is Map) {
            final ev = PhoneZaloNotifEvent.fromMap(item);
            if (ev.title.isNotEmpty &&
                (ev.text.isNotEmpty || ev.messages.isNotEmpty)) {
              _onNotification?.call(ev);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('PhoneZaloListenerService.initialize warning: $e');
    }
  }

  Future<bool> showSimulatedBubble({
    required String targetName,
    required String incomingSummary,
    required String replyText,
    String usedApiName = 'Zalo Web',
    bool isGroup = false,
  }) async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('showSimulatedBubble', {
        'targetName': targetName,
        'incomingSummary': incomingSummary,
        'replyText': replyText,
        'usedApiName': usedApiName,
        'isGroup': isGroup,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> sendQuickReply({
    required String key,
    required String title,
    required String text,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('sendQuickReply', {
        'key': key,
        'title': title,
        'text': text,
      });
      return ok == true;
    } catch (e) {
      debugPrint('PhoneZaloListenerService.sendQuickReply warning: $e');
      return false;
    }
  }

  Future<bool> isNotificationsTempMuted() async {
    try {
      final muted = await _channel.invokeMethod<bool>('isNotificationsTempMuted');
      return muted == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> rebindNotificationListener() async {
    try {
      await _channel.invokeMethod('rebindNotificationListener');
    } catch (_) {}
  }

  Future<void> setNotificationsTempMuted(bool muted) async {
    try {
      await _channel.invokeMethod('setNotificationsTempMuted', {'muted': muted});
    } catch (_) {}
  }

  Future<bool> isVoiceTempMuted() async {
    try {
      final muted = await _channel.invokeMethod<bool>('isVoiceTempMuted');
      return muted == true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, bool>> getQuickControlsState() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getQuickControlsState',
      );
      if (raw != null) {
        return {
          'notifMuted': raw['notifMuted'] == true,
          'voiceMuted': raw['voiceMuted'] == true,
          'autoReplyPaused': raw['autoReplyPaused'] == true,
        };
      }
    } catch (_) {}
    return const {
      'notifMuted': false,
      'voiceMuted': false,
      'autoReplyPaused': false,
    };
  }

  Future<void> syncQuickControls({
    bool? notifMuted,
    bool? voiceMuted,
    bool? autoReplyPaused,
  }) async {
    try {
      final args = <String, dynamic>{};
      if (notifMuted != null) args['notifMuted'] = notifMuted;
      if (voiceMuted != null) args['voiceMuted'] = voiceMuted;
      if (autoReplyPaused != null) args['autoReplyPaused'] = autoReplyPaused;
      if (args.isNotEmpty) {
        await _channel.invokeMethod('syncQuickControls', args);
      }
    } catch (_) {}
  }

  Future<String?> consumePendingOpenTarget() async {
    try {
      final t =
          await _channel.invokeMethod<String>('consumePendingOpenTarget');
      return (t != null && t.trim().isNotEmpty) ? t.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> getActiveConversations() async {
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('getActiveZaloConversations');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
          .toList();
    } catch (e) {
      debugPrint('PhoneZaloListenerService.getActiveConversations warning: $e');
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> drainNativeReplyLogs() async {
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('drainNativeReplyLogs');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
          .toList();
    } catch (e) {
      debugPrint('PhoneZaloListenerService.drainNativeReplyLogs warning: $e');
      return const [];
    }
  }

  Future<bool> setKeepAliveService(bool enabled) async {
    try {
      final ok = await _channel.invokeMethod<bool>('setKeepAliveService', {
        'enabled': enabled,
      });
      return ok == true;
    } catch (e) {
      debugPrint('PhoneZaloListenerService.setKeepAliveService warning: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> getNotifDebugSnapshots() async {
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('getNotifDebugSnapshots');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
          .toList();
    } catch (e) {
      debugPrint('PhoneZaloListenerService.getNotifDebugSnapshots warning: $e');
      return const [];
    }
  }

  Future<void> clearNotifDebugSnapshots() async {
    try {
      await _channel.invokeMethod<bool>('clearNotifDebugSnapshots');
    } catch (e) {
      debugPrint('PhoneZaloListenerService.clearNotifDebugSnapshots warning: $e');
    }
  }

  Future<List<String>> getLearnedNotifChannels() async {
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('getLearnedNotifChannels');
      if (raw == null) return const [];
      return raw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
    } catch (e) {
      debugPrint('PhoneZaloListenerService.getLearnedNotifChannels warning: $e');
      return const [];
    }
  }

  Future<List<Map<String, String>>> consumePendingAlertActions() async {
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('consumePendingAlertActions');
      if (raw == null) return const [];
      final out = <Map<String, String>>[];
      for (final item in raw) {
        if (item is Map) {
          out.add({
            'action': (item['action'] ?? '').toString(),
            'target': (item['target'] ?? '').toString(),
            'title': (item['title'] ?? '').toString(),
            'snippet': (item['snippet'] ?? '').toString(),
          });
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> getAccessibilityStatus() async {
    try {
      final raw = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('getAccessibilityStatus');
      if (raw == null) return const {};
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return const {};
    }
  }

  Future<bool> openAccessibilitySettings() async {
    try {
      final ok = await _channel.invokeMethod<bool>('openAccessibilitySettings');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openZaloApp() async {
    try {
      final ok = await _channel.invokeMethod<bool>('openZaloApp');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setAccessibilityCaptureEnabled(bool enabled) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'setAccessibilityCaptureEnabled',
        {'enabled': enabled},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> drainAccessibilityMessages() async {
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('drainAccessibilityMessages');
      if (raw == null) return const [];
      final out = <Map<String, dynamic>>[];
      for (final item in raw) {
        if (item is Map) out.add(Map<String, dynamic>.from(item));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> scanLocalZaloFiles({
    int maxFiles = 120,
  }) async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'scanLocalZaloFiles',
        {'maxFiles': maxFiles},
      );
      if (raw == null) return const [];
      final out = <Map<String, dynamic>>[];
      for (final item in raw) {
        if (item is Map) out.add(Map<String, dynamic>.from(item));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
