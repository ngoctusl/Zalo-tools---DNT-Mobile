import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PhoneZaloNotifEvent {
  final String key;
  final String title;
  final String sender;
  final String text;
  final bool hasReplyAction;
  final DateTime timestamp;

  const PhoneZaloNotifEvent({
    required this.key,
    required this.title,
    required this.sender,
    required this.text,
    required this.hasReplyAction,
    required this.timestamp,
  });

  factory PhoneZaloNotifEvent.fromMap(Map<dynamic, dynamic> map) {
    final tsMs = (map['timestamp'] as num?)?.toInt();
    return PhoneZaloNotifEvent(
      key: (map['key'] ?? '').toString(),
      title: (map['title'] ?? '').toString().trim(),
      sender: (map['sender'] ?? '').toString().trim(),
      text: (map['text'] ?? '').toString().trim(),
      hasReplyAction: map['hasReplyAction'] == true,
      timestamp: tsMs != null && tsMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(tsMs)
          : DateTime.now(),
    );
  }
}

class PhoneZaloListenerService {
  PhoneZaloListenerService._();
  static final PhoneZaloListenerService instance = PhoneZaloListenerService._();

  static const MethodChannel _channel =
      MethodChannel('zalo_tools_dnt/zalo_notif');

  void Function(PhoneZaloNotifEvent event)? _onNotification;
  bool _initialized = false;

  Future<void> initialize({
    required void Function(PhoneZaloNotifEvent event) onNotification,
  }) async {
    _onNotification = onNotification;
    if (!_initialized) {
      _initialized = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onZaloNotification' && call.arguments is Map) {
          final ev =
              PhoneZaloNotifEvent.fromMap(call.arguments as Map<dynamic, dynamic>);
          if (ev.title.isNotEmpty && ev.text.isNotEmpty) {
            _onNotification?.call(ev);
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
            if (ev.title.isNotEmpty && ev.text.isNotEmpty) {
              _onNotification?.call(ev);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('PhoneZaloListenerService.initialize warning: $e');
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
}
