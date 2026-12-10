class MonitoredTarget {
  final String id;
  final String name;
  final bool isGroup;
  final bool isMonitored;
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
        'autoReplyEnabled': autoReplyEnabled,
        'autoReplyPrompt': autoReplyPrompt,
        'lastMessagePreview': lastMessagePreview,
        'unreadCount': unreadCount,
        'lastScannedAt': lastScannedAt?.toIso8601String(),
        'lastAutoReplyAt': lastAutoReplyAt?.toIso8601String(),
      };

  factory MonitoredTarget.fromJson(Map<String, dynamic> json) {
    return MonitoredTarget(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      isGroup: json['isGroup'] as bool? ?? true,
      isMonitored: json['isMonitored'] as bool? ?? false,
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
