import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PermissionStatusSnapshot {
  final bool notificationsGranted;
  final bool ignoringBatteryOptimizations;
  final bool canScheduleExactAlarms;
  final bool canUseFullScreenIntent;
  final bool storageGranted;
  final bool notificationListenerGranted;
  final String manufacturer;

  const PermissionStatusSnapshot({
    this.notificationsGranted = false,
    this.ignoringBatteryOptimizations = false,
    this.canScheduleExactAlarms = false,
    this.canUseFullScreenIntent = false,
    this.storageGranted = true,
    this.notificationListenerGranted = false,
    this.manufacturer = '',
  });

  bool get allCriticalGranted =>
      notificationsGranted &&
      canScheduleExactAlarms &&
      ignoringBatteryOptimizations &&
      notificationListenerGranted;

  int get missingCount {
    var count = 0;
    if (!notificationsGranted) count++;
    if (!canScheduleExactAlarms) count++;
    if (!ignoringBatteryOptimizations) count++;
    if (!canUseFullScreenIntent) count++;
    if (!storageGranted) count++;
    if (!notificationListenerGranted) count++;
    return count;
  }

  factory PermissionStatusSnapshot.fromMap(Map<dynamic, dynamic> map) {
    return PermissionStatusSnapshot(
      notificationsGranted: map['notificationsGranted'] == true,
      ignoringBatteryOptimizations: map['ignoringBatteryOptimizations'] == true,
      canScheduleExactAlarms: map['canScheduleExactAlarms'] == true,
      canUseFullScreenIntent: map['canUseFullScreenIntent'] == true,
      storageGranted: map['storageGranted'] != false,
      notificationListenerGranted: map['notificationListenerGranted'] == true,
      manufacturer: (map['manufacturer'] ?? '').toString(),
    );
  }
}

class PermissionService {
  PermissionService._();
  static final PermissionService instance = PermissionService._();

  static const MethodChannel _channel =
      MethodChannel('zalo_tools_dnt/permissions');

  Future<PermissionStatusSnapshot> checkPermissions() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('checkPermissions');
      if (res is Map) {
        return PermissionStatusSnapshot.fromMap(res);
      }
    } catch (e) {
      debugPrint('PermissionService.checkPermissions warning: $e');
    }
    return const PermissionStatusSnapshot();
  }

  Future<bool> requestNotificationPermission() async {
    try {
      final ok =
          await _channel.invokeMethod<bool>('requestNotificationPermission');
      return ok == true;
    } catch (e) {
      debugPrint('requestNotificationPermission warning: $e');
      return false;
    }
  }

  Future<bool> requestNotificationListenerPermission() async {
    try {
      final ok = await _channel
          .invokeMethod<bool>('requestNotificationListenerPermission');
      return ok == true;
    } catch (e) {
      debugPrint('requestNotificationListenerPermission warning: $e');
      return false;
    }
  }

  Future<bool> openAppNotificationSettings() async {
    try {
      final ok =
          await _channel.invokeMethod<bool>('openAppNotificationSettings');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestExactAlarmPermission() async {
    try {
      final ok =
          await _channel.invokeMethod<bool>('requestExactAlarmPermission');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestIgnoreBatteryOptimizations() async {
    try {
      final ok = await _channel
          .invokeMethod<bool>('requestIgnoreBatteryOptimizations');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestFullScreenIntentPermission() async {
    try {
      final ok = await _channel
          .invokeMethod<bool>('requestFullScreenIntentPermission');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestStoragePermission() async {
    try {
      final ok = await _channel.invokeMethod<bool>('requestStoragePermission');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAppBatterySettings() async {
    try {
      final ok = await _channel.invokeMethod<bool>('openAppBatterySettings');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openLockScreenPermissionSettings() async {
    try {
      final ok =
          await _channel.invokeMethod<bool>('openLockScreenPermissionSettings');
      return ok == true;
    } catch (_) {
      return false;
    }
  }
}
