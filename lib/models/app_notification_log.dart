enum AppNotificationType {
  error,
  autoReply,
}

class AppNotificationLog {
  final String id;
  final AppNotificationType type;
  final String title;
  final String targetName;
  final String content;
  final String triggerSummary;
  final String usedApiName;
  final DateTime createdAt;
  final bool isRead;

  const AppNotificationLog({
    required this.id,
    required this.type,
    required this.title,
    this.targetName = '',
    required this.content,
    this.triggerSummary = '',
    this.usedApiName = '',
    required this.createdAt,
    this.isRead = false,
  });

  AppNotificationLog copyWith({
    String? id,
    AppNotificationType? type,
    String? title,
    String? targetName,
    String? content,
    String? triggerSummary,
    String? usedApiName,
    DateTime? createdAt,
    bool? isRead,
  }) {
    return AppNotificationLog(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      targetName: targetName ?? this.targetName,
      content: content ?? this.content,
      triggerSummary: triggerSummary ?? this.triggerSummary,
      usedApiName: usedApiName ?? this.usedApiName,
      createdAt: createdAt ?? this.createdAt,
      isRead: isRead ?? this.isRead,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'title': title,
        'targetName': targetName,
        'content': content,
        'triggerSummary': triggerSummary,
        'usedApiName': usedApiName,
        'createdAt': createdAt.toIso8601String(),
        'isRead': isRead,
      };

  factory AppNotificationLog.fromJson(Map<String, dynamic> json) {
    final typeStr = (json['type'] as String? ?? '').trim();
    final parsedType = AppNotificationType.values.firstWhere(
      (e) => e.name == typeStr,
      orElse: () => AppNotificationType.error,
    );
    return AppNotificationLog(
      id: json['id'] as String? ?? '',
      type: parsedType,
      title: json['title'] as String? ?? '',
      targetName: json['targetName'] as String? ?? '',
      content: json['content'] as String? ?? '',
      triggerSummary: json['triggerSummary'] as String? ?? '',
      usedApiName: json['usedApiName'] as String? ?? '',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      isRead: json['isRead'] as bool? ?? false,
    );
  }
}
