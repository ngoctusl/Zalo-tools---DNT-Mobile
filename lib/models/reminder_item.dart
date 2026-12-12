import 'app_settings.dart';

enum ReminderStatus { active, completed, cancelled }

extension ReminderStatusMeta on ReminderStatus {
  String get label {
    switch (this) {
      case ReminderStatus.active:
        return 'Đang chờ';
      case ReminderStatus.completed:
        return 'Đã hoàn thành';
      case ReminderStatus.cancelled:
        return 'Đã hủy';
    }
  }
}

class ReminderItem {
  final String id;
  final int notificationId;
  final String title;
  final String description;
  final String sourceTarget;
  final String sender;
  final DateTime scheduledAt;
  final int leadMinutes;
  final ReminderAlertMode alertMode;
  final ReminderRepeat repeat;
  final String spokenMessage;
  final bool isUrgent;
  final bool enabled;
  final ReminderStatus status;
  final bool isAutoExtracted;
  final DateTime createdAt;

  const ReminderItem({
    required this.id,
    required this.notificationId,
    required this.title,
    this.description = '',
    this.sourceTarget = 'Thủ công',
    this.sender = '',
    required this.scheduledAt,
    this.leadMinutes = 15,
    this.alertMode = ReminderAlertMode.alarmFullScreenVoice,
    this.repeat = ReminderRepeat.once,
    this.spokenMessage = '',
    this.isUrgent = false,
    this.enabled = true,
    this.status = ReminderStatus.active,
    this.isAutoExtracted = false,
    required this.createdAt,
  });

  bool get isClosed => status != ReminderStatus.active;

  DateTime get triggerAt =>
      scheduledAt.subtract(Duration(minutes: leadMinutes.clamp(0, 10080)));

  String get effectiveSpokenMessage {
    if (spokenMessage.trim().isNotEmpty) return spokenMessage.trim();
    final hh = scheduledAt.hour.toString().padLeft(2, '0');
    final mm = scheduledAt.minute.toString().padLeft(2, '0');
    final prefix = isUrgent ? 'Thông báo khẩn cấp! ' : '';
    final leadText =
        leadMinutes > 0 ? 'Còn $leadMinutes phút nữa đến giờ ' : 'Đến giờ ';
    final groupText = sourceTarget.isNotEmpty && sourceTarget != 'Thủ công'
        ? ', từ nhóm $sourceTarget'
        : '';
    return '$prefix$leadText$title lúc $hh giờ $mm phút$groupText.';
  }

  ReminderItem copyWith({
    String? title,
    String? description,
    String? sourceTarget,
    String? sender,
    DateTime? scheduledAt,
    int? leadMinutes,
    ReminderAlertMode? alertMode,
    ReminderRepeat? repeat,
    String? spokenMessage,
    bool? isUrgent,
    bool? enabled,
    ReminderStatus? status,
  }) {
    final resolvedStatus = status ?? this.status;
    final resolvedEnabled =
        enabled ?? (resolvedStatus == ReminderStatus.active ? this.enabled : false);
    return ReminderItem(
      id: id,
      notificationId: notificationId,
      title: title ?? this.title,
      description: description ?? this.description,
      sourceTarget: sourceTarget ?? this.sourceTarget,
      sender: sender ?? this.sender,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      leadMinutes: leadMinutes ?? this.leadMinutes,
      alertMode: alertMode ?? this.alertMode,
      repeat: repeat ?? this.repeat,
      spokenMessage: spokenMessage ?? this.spokenMessage,
      isUrgent: isUrgent ?? this.isUrgent,
      enabled: resolvedEnabled,
      status: resolvedStatus,
      isAutoExtracted: isAutoExtracted,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'notificationId': notificationId,
        'title': title,
        'description': description,
        'sourceTarget': sourceTarget,
        'sender': sender,
        'scheduledAt': scheduledAt.toIso8601String(),
        'leadMinutes': leadMinutes,
        'alertMode': alertMode.name,
        'repeat': repeat.name,
        'spokenMessage': spokenMessage,
        'isUrgent': isUrgent,
        'enabled': enabled,
        'status': status.name,
        'isAutoExtracted': isAutoExtracted,
        'createdAt': createdAt.toIso8601String(),
      };

  factory ReminderItem.fromJson(Map<String, dynamic> json) {
    final modeStr = json['alertMode'] as String? ?? 'alarmFullScreenVoice';
    final alertMode = ReminderAlertMode.values.firstWhere(
      (e) => e.name == modeStr,
      orElse: () => ReminderAlertMode.alarmFullScreenVoice,
    );
    final repStr = json['repeat'] as String? ?? 'once';
    final repeat = ReminderRepeat.values.firstWhere(
      (e) => e.name == repStr,
      orElse: () => ReminderRepeat.once,
    );
    final stStr = (json['status'] as String? ?? 'active').toLowerCase();
    final status = ReminderStatus.values.firstWhere(
      (e) => e.name.toLowerCase() == stStr,
      orElse: () => ReminderStatus.active,
    );
    final id =
        json['id'] as String? ?? '${DateTime.now().microsecondsSinceEpoch}';
    final notifId = (json['notificationId'] as num?)?.toInt() ??
        (id.hashCode.abs() % 200000) * 4 + 10000;
    return ReminderItem(
      id: id,
      notificationId: notifId,
      title: json['title'] as String? ?? 'Nhắc nhở công việc',
      description: json['description'] as String? ?? '',
      sourceTarget: json['sourceTarget'] as String? ?? 'Zalo',
      sender: json['sender'] as String? ?? '',
      scheduledAt: DateTime.tryParse(json['scheduledAt'] as String? ?? '') ??
          DateTime.now(),
      leadMinutes: (json['leadMinutes'] as num?)?.toInt() ?? 15,
      alertMode: alertMode,
      repeat: repeat,
      spokenMessage: json['spokenMessage'] as String? ?? '',
      isUrgent: json['isUrgent'] as bool? ?? false,
      enabled: (json['enabled'] as bool? ?? true) &&
          status == ReminderStatus.active,
      status: status,
      isAutoExtracted: json['isAutoExtracted'] as bool? ?? false,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
