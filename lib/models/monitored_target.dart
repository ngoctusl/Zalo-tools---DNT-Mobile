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


class MemberAddressingRule {
  final String memberName;
  final String roleHint;
  final String selfPronoun;
  final String callThem;
  final String toneNote;
  final String sampleReply;
  final bool isManual;

  const MemberAddressingRule({
    required this.memberName,
    this.roleHint = '',
    this.selfPronoun = '',
    this.callThem = '',
    this.toneNote = '',
    this.sampleReply = '',
    this.isManual = false,
  });

  MemberAddressingRule copyWith({
    String? memberName,
    String? roleHint,
    String? selfPronoun,
    String? callThem,
    String? toneNote,
    String? sampleReply,
    bool? isManual,
  }) {
    return MemberAddressingRule(
      memberName: memberName ?? this.memberName,
      roleHint: roleHint ?? this.roleHint,
      selfPronoun: selfPronoun ?? this.selfPronoun,
      callThem: callThem ?? this.callThem,
      toneNote: toneNote ?? this.toneNote,
      sampleReply: sampleReply ?? this.sampleReply,
      isManual: isManual ?? this.isManual,
    );
  }

  String toPromptLine() {
    final parts = <String>[];
    if (roleHint.trim().isNotEmpty) parts.add('vai trò: ${roleHint.trim()}');
    if (selfPronoun.trim().isNotEmpty || callThem.trim().isNotEmpty) {
      final s = selfPronoun.trim().isNotEmpty ? 'xưng "${selfPronoun.trim()}"' : '';
      final c = callThem.trim().isNotEmpty ? 'gọi "${callThem.trim()}"' : '';
      parts.add([s, c].where((e) => e.isNotEmpty).join(' - '));
    }
    if (toneNote.trim().isNotEmpty) parts.add(toneNote.trim());
    if (sampleReply.trim().isNotEmpty) {
      parts.add('VD thực tế của Tôi: "${sampleReply.trim()}"');
    }
    return '${memberName.trim()}: ${parts.join('; ')}';
  }

  Map<String, dynamic> toJson() => {
        'memberName': memberName,
        'roleHint': roleHint,
        'selfPronoun': selfPronoun,
        'callThem': callThem,
        'toneNote': toneNote,
        'sampleReply': sampleReply,
        'isManual': isManual,
      };

  factory MemberAddressingRule.fromJson(Map<String, dynamic> json) {
    return MemberAddressingRule(
      memberName: (json['memberName'] ?? '').toString().trim(),
      roleHint: (json['roleHint'] ?? '').toString().trim(),
      selfPronoun: (json['selfPronoun'] ?? '').toString().trim(),
      callThem: (json['callThem'] ?? '').toString().trim(),
      toneNote: (json['toneNote'] ?? '').toString().trim(),
      sampleReply: (json['sampleReply'] ?? '').toString().trim(),
      isManual: json['isManual'] == true,
    );
  }
}

class MonitoredTarget {
  static const String legacyDefaultAutoReplyPrompt =
      'Trả lời lịch sự, ngắn gọn xác nhận đã nhận thông tin và sẽ xử lý sớm.';
  static const String defaultAutoReplyPrompt =
      'Trả lời trực tiếp, cố gắng hoàn thiện đúng yêu cầu dựa trên dữ liệu, tài liệu và ngữ cảnh hiện có; hạn chế tối đa câu hứa hẹn chung chung ("để kiểm tra lại", "sẽ xử lý sớm").';

  final String id;
  final String zaloId;
  final String name;
  final String aliasName;
  final String avatarUrl;
  final List<String> avatarUrls;
  final int memberCount;
  final List<String> memberIds;
  final bool isPinned;
  final bool isGroup;
  final bool isSharedSource;
  final bool canUseSharedSources;
  final List<String> allowedSharedSourceIds;
  final bool allowShareAttachments;
  final bool isMonitored;
  final MonitorAlertLevel alertLevel;
  final MessageNotifyThreshold? minNotifyImportance;
  final bool speakNotification;
  final double voiceVolume;
  final String myRoleNote;
  final String aiPersonaNotes;
  final DateTime? personaLearnedAt;
  final List<MemberAddressingRule> memberAddressingRules;
  final bool holdAutoReplyIfUnknownMember;
  final bool disableMessageStorage;
  final List<KnowledgeFile> knowledgeFiles;
  final int contextMessageCount;
  final bool autoReplyEnabled;
  final AutoReplyMode autoReplyMode;
  final String autoReplyPrompt;
  final String lastMessagePreview;
  final int unreadCount;
  final DateTime? lastScannedAt;
  final DateTime? lastAutoReplyAt;
  final bool proactiveCheckInEnabled;
  final int proactiveCheckInIntervalHours;
  final String proactiveCheckInTopic;
  final DateTime? lastProactiveCheckInAt;

  const MonitoredTarget({
    required this.id,
    this.zaloId = '',
    required this.name,
    this.aliasName = '',
    this.avatarUrl = '',
    this.avatarUrls = const [],
    this.memberCount = 0,
    this.memberIds = const [],
    this.isPinned = false,
    this.isGroup = true,
    this.isSharedSource = false,
    this.canUseSharedSources = false,
    this.allowedSharedSourceIds = const [],
    this.allowShareAttachments = true,
    this.isMonitored = false,
    this.alertLevel = MonitorAlertLevel.phoneNotification,
    this.minNotifyImportance,
    this.speakNotification = false,
    this.voiceVolume = 0.8,
    this.myRoleNote = '',
    this.aiPersonaNotes = '',
    this.personaLearnedAt,
    this.memberAddressingRules = const [],
    this.holdAutoReplyIfUnknownMember = false,
    this.disableMessageStorage = false,
    this.knowledgeFiles = const [],
    this.contextMessageCount = 10,
    this.autoReplyEnabled = false,
    this.autoReplyMode = AutoReplyMode.whenNeeded,
    this.autoReplyPrompt = defaultAutoReplyPrompt,
    this.lastMessagePreview = '',
    this.unreadCount = 0,
    this.lastScannedAt,
    this.lastAutoReplyAt,
    this.proactiveCheckInEnabled = false,
    this.proactiveCheckInIntervalHours = 24,
    this.proactiveCheckInTopic = '',
    this.lastProactiveCheckInAt,
  });

  MonitoredTarget copyWith({
    String? id,
    String? zaloId,
    String? name,
    String? aliasName,
    String? avatarUrl,
    List<String>? avatarUrls,
    int? memberCount,
    List<String>? memberIds,
    bool? isPinned,
    bool? isGroup,
    bool? isSharedSource,
    bool? canUseSharedSources,
    List<String>? allowedSharedSourceIds,
    bool? allowShareAttachments,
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
    List<MemberAddressingRule>? memberAddressingRules,
    bool? holdAutoReplyIfUnknownMember,
    bool? disableMessageStorage,
    List<KnowledgeFile>? knowledgeFiles,
    int? contextMessageCount,
    bool? autoReplyEnabled,
    AutoReplyMode? autoReplyMode,
    String? autoReplyPrompt,
    String? lastMessagePreview,
    int? unreadCount,
    DateTime? lastScannedAt,
    DateTime? lastAutoReplyAt,
    bool? proactiveCheckInEnabled,
    int? proactiveCheckInIntervalHours,
    String? proactiveCheckInTopic,
    DateTime? lastProactiveCheckInAt,
  }) {
    return MonitoredTarget(
      id: id ?? this.id,
      zaloId: zaloId ?? this.zaloId,
      name: name ?? this.name,
      aliasName: aliasName ?? this.aliasName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      avatarUrls: avatarUrls ?? this.avatarUrls,
      memberCount: memberCount ?? this.memberCount,
      memberIds: memberIds ?? this.memberIds,
      isPinned: isPinned ?? this.isPinned,
      isGroup: isGroup ?? this.isGroup,
      isSharedSource: isSharedSource ?? this.isSharedSource,
      canUseSharedSources: canUseSharedSources ?? this.canUseSharedSources,
      allowedSharedSourceIds:
          allowedSharedSourceIds ?? this.allowedSharedSourceIds,
      allowShareAttachments:
          allowShareAttachments ?? this.allowShareAttachments,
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
      memberAddressingRules:
          memberAddressingRules ?? this.memberAddressingRules,
      holdAutoReplyIfUnknownMember:
          holdAutoReplyIfUnknownMember ?? this.holdAutoReplyIfUnknownMember,
      disableMessageStorage:
          disableMessageStorage ?? this.disableMessageStorage,
      knowledgeFiles: knowledgeFiles ?? this.knowledgeFiles,
      contextMessageCount: contextMessageCount ?? this.contextMessageCount,
      autoReplyEnabled: autoReplyEnabled ?? this.autoReplyEnabled,
      autoReplyMode: autoReplyMode ?? this.autoReplyMode,
      autoReplyPrompt: autoReplyPrompt ?? this.autoReplyPrompt,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      unreadCount: unreadCount ?? this.unreadCount,
      lastScannedAt: lastScannedAt ?? this.lastScannedAt,
      lastAutoReplyAt: lastAutoReplyAt ?? this.lastAutoReplyAt,
      proactiveCheckInEnabled:
          proactiveCheckInEnabled ?? this.proactiveCheckInEnabled,
      proactiveCheckInIntervalHours:
          proactiveCheckInIntervalHours ?? this.proactiveCheckInIntervalHours,
      proactiveCheckInTopic:
          proactiveCheckInTopic ?? this.proactiveCheckInTopic,
      lastProactiveCheckInAt:
          lastProactiveCheckInAt ?? this.lastProactiveCheckInAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'zaloId': zaloId,
        'name': name,
        'aliasName': aliasName,
        'avatarUrl': avatarUrl,
        'avatarUrls': avatarUrls,
        'memberCount': memberCount,
        'memberIds': memberIds,
        'isPinned': isPinned,
        'isGroup': isGroup,
        'isSharedSource': isSharedSource,
        'canUseSharedSources': canUseSharedSources,
        'allowedSharedSourceIds': allowedSharedSourceIds,
        'allowShareAttachments': allowShareAttachments,
        'isMonitored': isMonitored,
        'alertLevel': alertLevel.name,
        'minNotifyImportance': minNotifyImportance?.name,
        'speakNotification': speakNotification,
        'voiceVolume': voiceVolume,
        'myRoleNote': myRoleNote,
        'aiPersonaNotes': aiPersonaNotes,
        'personaLearnedAt': personaLearnedAt?.toIso8601String(),
        'memberAddressingRules':
            memberAddressingRules.map((e) => e.toJson()).toList(),
        'holdAutoReplyIfUnknownMember': holdAutoReplyIfUnknownMember,
        'disableMessageStorage': disableMessageStorage,
        'knowledgeFiles': knowledgeFiles.map((e) => e.toJson()).toList(),
        'contextMessageCount': contextMessageCount,
        'autoReplyEnabled': autoReplyEnabled,
        'autoReplyMode': autoReplyMode.name,
        'autoReplyPrompt': autoReplyPrompt,
        'lastMessagePreview': lastMessagePreview,
        'unreadCount': unreadCount,
        'lastScannedAt': lastScannedAt?.toIso8601String(),
        'lastAutoReplyAt': lastAutoReplyAt?.toIso8601String(),
        'proactiveCheckInEnabled': proactiveCheckInEnabled,
        'proactiveCheckInIntervalHours': proactiveCheckInIntervalHours,
        'proactiveCheckInTopic': proactiveCheckInTopic,
        'lastProactiveCheckInAt': lastProactiveCheckInAt?.toIso8601String(),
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
    final rawAvatarUrls = json['avatarUrls'];
    final parsedAvatarUrls = rawAvatarUrls is List
        ? rawAvatarUrls.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    return MonitoredTarget(
      id: json['id'] as String? ?? '',
      zaloId: json['zaloId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      aliasName: json['aliasName'] as String? ?? '',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      avatarUrls: parsedAvatarUrls,
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 0,
      memberIds: json['memberIds'] is List
          ? (json['memberIds'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
          : const <String>[],
      isPinned: json['isPinned'] as bool? ?? false,
      isGroup: json['isGroup'] as bool? ?? true,
      isSharedSource: json['isSharedSource'] as bool? ?? false,
      canUseSharedSources: json['canUseSharedSources'] as bool? ?? false,
      allowedSharedSourceIds: json['allowedSharedSourceIds'] is List
          ? (json['allowedSharedSourceIds'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
          : const <String>[],
      allowShareAttachments: json['allowShareAttachments'] as bool? ?? true,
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
      memberAddressingRules: (json['memberAddressingRules'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MemberAddressingRule.fromJson)
          .where((r) => r.memberName.isNotEmpty)
          .toList(),
      holdAutoReplyIfUnknownMember:
          json['holdAutoReplyIfUnknownMember'] == true,
      disableMessageStorage: json['disableMessageStorage'] == true,
      knowledgeFiles: kFiles,
      contextMessageCount: (json['contextMessageCount'] as num?)?.toInt() ?? 10,
      autoReplyEnabled: json['autoReplyEnabled'] as bool? ?? false,
      autoReplyMode: mode,
      autoReplyPrompt: (() {
        final raw = (json['autoReplyPrompt'] as String? ?? '').trim();
        if (raw.isEmpty || raw == legacyDefaultAutoReplyPrompt) {
          return defaultAutoReplyPrompt;
        }
        return raw;
      })(),
      lastMessagePreview: json['lastMessagePreview'] as String? ?? '',
      unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
      lastScannedAt: json['lastScannedAt'] != null
          ? DateTime.tryParse(json['lastScannedAt'] as String)
          : null,
      lastAutoReplyAt: json['lastAutoReplyAt'] != null
          ? DateTime.tryParse(json['lastAutoReplyAt'] as String)
          : null,
      proactiveCheckInEnabled:
          json['proactiveCheckInEnabled'] as bool? ?? false,
      proactiveCheckInIntervalHours:
          ((json['proactiveCheckInIntervalHours'] as num?)?.toInt() ?? 24)
              .clamp(1, 168),
      proactiveCheckInTopic: json['proactiveCheckInTopic'] as String? ?? '',
      lastProactiveCheckInAt: json['lastProactiveCheckInAt'] != null
          ? DateTime.tryParse(json['lastProactiveCheckInAt'] as String)
          : null,
    );
  }

  MemberAddressingRule? findMemberRule(String senderName) {
    final norm = senderName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (norm.isEmpty || memberAddressingRules.isEmpty) return null;
    for (final r in memberAddressingRules) {
      final rn = r.memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (rn.isNotEmpty && rn == norm) return r;
    }
    for (final r in memberAddressingRules) {
      final rn = r.memberName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (rn.length >= 3 && (norm.contains(rn) || rn.contains(norm))) return r;
    }
    return null;
  }

  static bool hasClearRolePrefix(String senderName) {
    final low = senderName.trim().toLowerCase();
    if (low.isEmpty) return false;
    return RegExp(
      r'^(thầy|cô|anh|chị|em|chú|bác|bgh|hiệu trưởng|pht|phó hiệu trưởng|tổ trưởng|phhs|phụ huynh|gvcn|sếp|giám đốc)\b',
      caseSensitive: false,
    ).hasMatch(low);
  }
}
