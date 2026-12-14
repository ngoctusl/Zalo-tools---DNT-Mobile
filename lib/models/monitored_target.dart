import 'app_settings.dart';
import 'knowledge_file.dart';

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

enum AutoReplyMode {
  whenNeeded,
  always,
}

extension AutoReplyModeMeta on AutoReplyMode {
  String get label {
    switch (this) {
      case AutoReplyMode.whenNeeded:
        return 'Chỉ trả lời khi cảm thấy cần thiết';
      case AutoReplyMode.always:
        return 'Luôn trả lời tin nhắn mới';
    }
  }

  String get shortLabel {
    switch (this) {
      case AutoReplyMode.whenNeeded:
        return 'Chỉ khi cần';
      case AutoReplyMode.always:
        return 'Luôn trả lời';
    }
  }
}

class MonitoredTarget {
  final String id;
  final String name;
  final String avatarUrl;
  final bool isGroup;
  final bool isMonitored;
  final MonitorAlertLevel alertLevel;
  final MessageNotifyThreshold? minNotifyImportance;
  final bool speakNotification;
  final double voiceVolume;
  final String myRoleNote;
  final String aiPersonaNotes;
  final DateTime? personaLearnedAt;
  final List<KnowledgeFile> knowledgeFiles;
  final int contextMessageCount;
  final bool autoReplyEnabled;
  final AutoReplyMode autoReplyMode;
  final String autoReplyPrompt;
  final String lastMessagePreview;
  final int unreadCount;
  final DateTime? lastScannedAt;
  final DateTime? lastAutoReplyAt;

  const MonitoredTarget({
    required this.id,
    required this.name,
    this.avatarUrl = '',
    this.isGroup = true,
    this.isMonitored = false,
    this.alertLevel = MonitorAlertLevel.phoneNotification,
    this.minNotifyImportance,
    this.speakNotification = false,
    this.voiceVolume = 0.8,
    this.myRoleNote = '',
    this.aiPersonaNotes = '',
    this.personaLearnedAt,
    this.knowledgeFiles = const [],
    this.contextMessageCount = 10,
    this.autoReplyEnabled = false,
    this.autoReplyMode = AutoReplyMode.whenNeeded,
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
    String? avatarUrl,
    bool? isGroup,
    bool? isMonitored,
    MonitorAlertLevel? alertLevel,
    MessageNotifyThreshold? minNotifyImportance,
    bool clearMinNotifyImportance = false,
    bool? speakNotification,
    double? voiceVolume,
    String? myRoleNote,
    String? aiPersonaNotes,
    DateTime? personaLearnedAt,
    bool clearPersonaLearnedAt = false,
    List<KnowledgeFile>? knowledgeFiles,
    int? contextMessageCount,
    bool? autoReplyEnabled,
    AutoReplyMode? autoReplyMode,
    String? autoReplyPrompt,
    String? lastMessagePreview,
    int? unreadCount,
    DateTime? lastScannedAt,
    DateTime? lastAutoReplyAt,
  }) {
    return MonitoredTarget(
      id: id ?? this.id,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isGroup: isGroup ?? this.isGroup,
      isMonitored: isMonitored ?? this.isMonitored,
      alertLevel: alertLevel ?? this.alertLevel,
      minNotifyImportance: clearMinNotifyImportance
          ? null
          : (minNotifyImportance ?? this.minNotifyImportance),
      speakNotification: speakNotification ?? this.speakNotification,
      voiceVolume: voiceVolume ?? this.voiceVolume,
      myRoleNote: myRoleNote ?? this.myRoleNote,
      aiPersonaNotes: aiPersonaNotes ?? this.aiPersonaNotes,
      personaLearnedAt: clearPersonaLearnedAt
          ? null
          : (personaLearnedAt ?? this.personaLearnedAt),
      knowledgeFiles: knowledgeFiles ?? this.knowledgeFiles,
      contextMessageCount: contextMessageCount ?? this.contextMessageCount,
      autoReplyEnabled: autoReplyEnabled ?? this.autoReplyEnabled,
      autoReplyMode: autoReplyMode ?? this.autoReplyMode,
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
        'avatarUrl': avatarUrl,
        'isGroup': isGroup,
        'isMonitored': isMonitored,
        'alertLevel': alertLevel.name,
        'minNotifyImportance': minNotifyImportance?.name,
        'speakNotification': speakNotification,
        'voiceVolume': voiceVolume,
        'myRoleNote': myRoleNote,
        'aiPersonaNotes': aiPersonaNotes,
        'personaLearnedAt': personaLearnedAt?.toIso8601String(),
        'knowledgeFiles': knowledgeFiles.map((e) => e.toJson()).toList(),
        'contextMessageCount': contextMessageCount,
        'autoReplyEnabled': autoReplyEnabled,
        'autoReplyMode': autoReplyMode.name,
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
    final modeStr = (json['autoReplyMode'] as String? ?? '').trim();
    final mode = AutoReplyMode.values.firstWhere(
      (e) => e.name == modeStr,
      orElse: () => AutoReplyMode.whenNeeded,
    );
    var kFiles = <KnowledgeFile>[];
    final rawKf = json['knowledgeFiles'];
    if (rawKf is List) {
      kFiles = rawKf
          .whereType<Map<String, dynamic>>()
          .map(KnowledgeFile.fromJson)
          .toList();
    }
    return MonitoredTarget(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      isGroup: json['isGroup'] as bool? ?? true,
      isMonitored: json['isMonitored'] as bool? ?? false,
      alertLevel: level,
      minNotifyImportance: (json['minNotifyImportance'] as String? ?? '').isNotEmpty
          ? MessageNotifyThreshold.values.firstWhere(
              (e) => e.name == json['minNotifyImportance'],
              orElse: () => MessageNotifyThreshold.all,
            )
          : null,
      speakNotification: json['speakNotification'] is bool
          ? json['speakNotification'] as bool
          : level == MonitorAlertLevel.soundAndVoice,
      voiceVolume: ((json['voiceVolume'] as num?)?.toDouble() ?? 0.8)
          .clamp(0.1, 1.0),
      myRoleNote: json['myRoleNote'] as String? ?? '',
      aiPersonaNotes: json['aiPersonaNotes'] as String? ?? '',
      personaLearnedAt: json['personaLearnedAt'] != null
          ? DateTime.tryParse(json['personaLearnedAt'] as String)
          : null,
      knowledgeFiles: kFiles,
      contextMessageCount: (json['contextMessageCount'] as num?)?.toInt() ?? 10,
      autoReplyEnabled: json['autoReplyEnabled'] as bool? ?? false,
      autoReplyMode: mode,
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
