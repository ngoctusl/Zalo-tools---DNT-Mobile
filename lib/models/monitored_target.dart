enum MonitorAlertLevel {
  soundAndVoice,
  phoneNotification,
  scheduleOnly,
  watchOnly,
}

extension MonitorAlertLevelMeta on MonitorAlertLevel {
  String get label {
    switch (this) {
      case MonitorAlertLevel.soundAndVoice:
        return 'Thông báo âm thanh & giọng nói';
      case MonitorAlertLevel.phoneNotification:
        return 'Thông báo điện thoại';
      case MonitorAlertLevel.scheduleOnly:
        return 'Không thông báo, vẫn đặt lịch hẹn';
      case MonitorAlertLevel.watchOnly:
        return 'Chỉ theo dõi';
    }
  }

  String get shortLabel {
    switch (this) {
      case MonitorAlertLevel.soundAndVoice:
        return 'Âm thanh & Giọng nói';
      case MonitorAlertLevel.phoneNotification:
        return 'Thông báo máy';
      case MonitorAlertLevel.scheduleOnly:
        return 'Chỉ đặt lịch hẹn';
      case MonitorAlertLevel.watchOnly:
        return 'Chỉ theo dõi';
    }
  }

  bool get shouldAnalyzeAndSchedule => this != MonitorAlertLevel.watchOnly;
  bool get shouldNotify =>
      this == MonitorAlertLevel.soundAndVoice ||
      this == MonitorAlertLevel.phoneNotification;
  bool get shouldSpeakVoice => this == MonitorAlertLevel.soundAndVoice;
}

class MonitoredTarget {
  final String id;
  final String name;
  final bool isGroup;
  final bool isMonitored;
  final MonitorAlertLevel alertLevel;
  final bool autoReplyEnabled;
  final String autoReplyPrompt;
  final String lastMessagePreview;
  final int unreadCount;
  final DateTime? lastScannedAt;
  final DateTime? lastAutoReplyAt;

  const MonitoredTarget({
    required this.id,
    required this.name,
    this.isGroup = true,
    this.isMonitored = false,
    this.alertLevel = MonitorAlertLevel.soundAndVoice,
    this.autoReplyEnabled = false,
    this.autoReplyPrompt =
        'Trả lời lịch sự, ngắn gọn xác nhận đã nhận thông tin và sẽ xử lý sớm.',
    this.lastMessagePreview = '',
    this.unreadCount = 0,
    this.lastScannedAt,
    this.lastAutoReplyAt,
  });

  MonitoredTarget copyWith({
    String? id,
    String? name,
    bool? isGroup,
    bool? isMonitored,
    MonitorAlertLevel? alertLevel,
    bool? autoReplyEnabled,
    String? autoReplyPrompt,
    String? lastMessagePreview,
    int? unreadCount,
    DateTime? lastScannedAt,
    DateTime? lastAutoReplyAt,
  }) {
    return MonitoredTarget(
      id: id ?? this.id,
      name: name ?? this.name,
      isGroup: isGroup ?? this.isGroup,
      isMonitored: isMonitored ?? this.isMonitored,
      alertLevel: alertLevel ?? this.alertLevel,
      autoReplyEnabled: autoReplyEnabled ?? this.autoReplyEnabled,
      autoReplyPrompt: autoReplyPrompt ?? this.autoReplyPrompt,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      unreadCount: unreadCount ?? this.unreadCount,
      lastScannedAt: lastScannedAt ?? this.lastScannedAt,
      lastAutoReplyAt: lastAutoReplyAt ?? this.lastAutoReplyAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'isGroup': isGroup,
        'isMonitored': isMonitored,
        'alertLevel': alertLevel.name,
        'autoReplyEnabled': autoReplyEnabled,
        'autoReplyPrompt': autoReplyPrompt,
        'lastMessagePreview': lastMessagePreview,
        'unreadCount': unreadCount,
        'lastScannedAt': lastScannedAt?.toIso8601String(),
        'lastAutoReplyAt': lastAutoReplyAt?.toIso8601String(),
      };

  factory MonitoredTarget.fromJson(Map<String, dynamic> json) {
    final levelStr = (json['alertLevel'] as String? ?? '').trim();
    final level = MonitorAlertLevel.values.firstWhere(
      (e) => e.name == levelStr,
      orElse: () => MonitorAlertLevel.soundAndVoice,
    );
    return MonitoredTarget(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      isGroup: json['isGroup'] as bool? ?? true,
      isMonitored: json['isMonitored'] as bool? ?? false,
      alertLevel: level,
      autoReplyEnabled: json['autoReplyEnabled'] as bool? ?? false,
      autoReplyPrompt: json['autoReplyPrompt'] as String? ??
          'Trả lời lịch sự, ngắn gọn xác nhận đã nhận thông tin và sẽ xử lý sớm.',
      lastMessagePreview: json['lastMessagePreview'] as String? ?? '',
      unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
      lastScannedAt: json['lastScannedAt'] != null
          ? DateTime.tryParse(json['lastScannedAt'] as String)
          : null,
      lastAutoReplyAt: json['lastAutoReplyAt'] != null
          ? DateTime.tryParse(json['lastAutoReplyAt'] as String)
          : null,
    );
  }
}
