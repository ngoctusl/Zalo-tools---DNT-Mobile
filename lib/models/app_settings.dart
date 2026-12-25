import 'knowledge_file.dart';

enum AiProvider {
  gemini,
  groq,
  openai,
  custom,
}

extension AiProviderMeta on AiProvider {
  String get displayName {
    switch (this) {
      case AiProvider.gemini:
        return 'Google Gemini';
      case AiProvider.groq:
        return 'Groq (Siêu nhanh)';
      case AiProvider.openai:
        return 'ChatGPT (OpenAI)';
      case AiProvider.custom:
        return 'Custom OpenAI-Compatible';
    }
  }

  String get defaultModel {
    switch (this) {
      case AiProvider.gemini:
        return 'gemini-3.5-flash-lite';
      case AiProvider.groq:
        return 'llama-3.3-70b-versatile';
      case AiProvider.openai:
        return 'gpt-4o-mini';
      case AiProvider.custom:
        return 'gpt-4o-mini';
    }
  }

  String get defaultBaseUrl {
    switch (this) {
      case AiProvider.gemini:
        return 'https://generativelanguage.googleapis.com/v1beta';
      case AiProvider.groq:
        return 'https://api.groq.com/openai/v1';
      case AiProvider.openai:
        return 'https://api.openai.com/v1';
      case AiProvider.custom:
        return 'https://api.openai.com/v1';
    }
  }

  String get keyHint {
    switch (this) {
      case AiProvider.gemini:
        return 'AIza...';
      case AiProvider.groq:
        return 'gsk_...';
      case AiProvider.openai:
        return 'sk-...';
      case AiProvider.custom:
        return 'Nhập API Key...';
    }
  }
}

enum ReminderAlertMode {
  notification,
  soundVibrate,
  voiceVi,
  alarmFullScreenVoice,
}

extension ReminderAlertModeMeta on ReminderAlertMode {
  String get displayName {
    switch (this) {
      case ReminderAlertMode.notification:
        return 'Thông báo thường';
      case ReminderAlertMode.soundVibrate:
        return 'Chuông + Rung';
      case ReminderAlertMode.voiceVi:
        return 'Đọc giọng nói Tiếng Việt';
      case ReminderAlertMode.alarmFullScreenVoice:
        return 'Báo thức toàn màn hình + Giọng Tiếng Việt';
    }
  }

  String get shortLabel {
    switch (this) {
      case ReminderAlertMode.notification:
        return 'Thông báo';
      case ReminderAlertMode.soundVibrate:
        return 'Chuông + Rung';
      case ReminderAlertMode.voiceVi:
        return 'Giọng Việt';
      case ReminderAlertMode.alarmFullScreenVoice:
        return 'Báo thức + Giọng Việt';
    }
  }

  bool get usesVoice =>
      this == ReminderAlertMode.voiceVi ||
      this == ReminderAlertMode.alarmFullScreenVoice;

  bool get usesAlarmStream =>
      this == ReminderAlertMode.soundVibrate ||
      this == ReminderAlertMode.alarmFullScreenVoice;

  bool get usesFullScreen => this == ReminderAlertMode.alarmFullScreenVoice;
}

enum ReminderRepeat {
  once,
  daily,
  weekly,
}

extension ReminderRepeatMeta on ReminderRepeat {
  String get displayName {
    switch (this) {
      case ReminderRepeat.once:
        return 'Một lần';
      case ReminderRepeat.daily:
        return 'Hằng ngày';
      case ReminderRepeat.weekly:
        return 'Hằng tuần';
    }
  }
}

enum MessageImportance {
  low,
  medium,
  high,
}

extension MessageImportanceMeta on MessageImportance {
  String get label {
    switch (this) {
      case MessageImportance.low:
        return 'Thấp (Xã giao / trao đổi thường)';
      case MessageImportance.medium:
        return 'Trung bình (Thông báo / công việc)';
      case MessageImportance.high:
        return 'Quan trọng / Khẩn cấp';
    }
  }

  String get shortLabel {
    switch (this) {
      case MessageImportance.low:
        return 'Thấp';
      case MessageImportance.medium:
        return 'Trung bình';
      case MessageImportance.high:
        return 'Quan trọng';
    }
  }
}

enum MessageNotifyThreshold {
  all,
  mediumAndHigh,
  highOnly,
}

extension MessageNotifyThresholdMeta on MessageNotifyThreshold {
  String get label {
    switch (this) {
      case MessageNotifyThreshold.all:
        return 'Tất cả tin nhắn (Thấp, Trung bình & Quan trọng)';
      case MessageNotifyThreshold.mediumAndHigh:
        return 'Từ Trung bình trở lên (Bỏ qua tin xã giao)';
      case MessageNotifyThreshold.highOnly:
        return 'Chỉ tin Quan trọng / Khẩn cấp (Việc gấp, họp, chỉ đạo)';
    }
  }

  String get shortLabel {
    switch (this) {
      case MessageNotifyThreshold.all:
        return 'Mọi mức độ';
      case MessageNotifyThreshold.mediumAndHigh:
        return 'Từ Trung bình+';
      case MessageNotifyThreshold.highOnly:
        return 'Chỉ tin quan trọng';
    }
  }

  bool allows(MessageImportance importance) {
    switch (this) {
      case MessageNotifyThreshold.all:
        return true;
      case MessageNotifyThreshold.mediumAndHigh:
        return importance == MessageImportance.medium ||
            importance == MessageImportance.high;
      case MessageNotifyThreshold.highOnly:
        return importance == MessageImportance.high;
    }
  }
}

enum AutoSaveZaloFileMode {
  off,
  relevantOnly,
  relevantAndOfficialDocs,
  allFiles,
}

extension AutoSaveZaloFileModeMeta on AutoSaveZaloFileMode {
  String get label {
    switch (this) {
      case AutoSaveZaloFileMode.off:
        return 'Tắt tự động (chỉ lưu thủ công 1 chạm)';
      case AutoSaveZaloFileMode.relevantOnly:
        return 'Chỉ tự lưu file liên quan đến bạn';
      case AutoSaveZaloFileMode.relevantAndOfficialDocs:
        return 'File liên quan đến bạn + Công văn, văn bản, danh sách';
      case AutoSaveZaloFileMode.allFiles:
        return 'Tự lưu tất cả file nhận được từ hội thoại đang theo dõi';
    }
  }

  String get shortLabel {
    switch (this) {
      case AutoSaveZaloFileMode.off:
        return 'Lưu thủ công';
      case AutoSaveZaloFileMode.relevantOnly:
        return 'Chỉ file liên quan';
      case AutoSaveZaloFileMode.relevantAndOfficialDocs:
        return 'Liên quan + Công văn/Văn bản';
      case AutoSaveZaloFileMode.allFiles:
        return 'Tất cả file';
    }
  }
}

enum TtsAudioStream {
  alarm,
  notification,
  media,
}

extension TtsAudioStreamMeta on TtsAudioStream {
  String get label {
    switch (this) {
      case TtsAudioStream.alarm:
        return 'Báo thức (To, rõ nhất — mặc định)';
      case TtsAudioStream.notification:
        return 'Thông báo (Theo âm lượng chuông/thông báo)';
      case TtsAudioStream.media:
        return 'Đa phương tiện / Media (Theo âm lượng nhạc)';
    }
  }

  String get shortLabel {
    switch (this) {
      case TtsAudioStream.alarm:
        return 'Kênh Báo thức';
      case TtsAudioStream.notification:
        return 'Kênh Thông báo';
      case TtsAudioStream.media:
        return 'Kênh Media';
    }
  }
}

class AiApiProfile {
  final String id;
  final String name;
  final AiProvider provider;
  final String apiKey;
  final String model;
  final String baseUrl;
  final bool enabled;

  const AiApiProfile({
    required this.id,
    required this.name,
    required this.provider,
    required this.apiKey,
    required this.model,
    this.baseUrl = '',
    this.enabled = true,
  });

  static const Set<String> deprecatedGeminiModels = {
    'gemini-2.5-flash',
    'gemini-2.0-flash',
    'gemini-2.0-flash-exp',
    'gemini-2.0-flash-lite',
    'gemini-1.5-flash',
    'gemini-1.5-flash-latest',
    'gemini-1.5-pro',
  };

  static String normalizeGeminiModel(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('models/')) {
      cleaned = cleaned.substring('models/'.length).trim();
    }
    if (cleaned.isEmpty || deprecatedGeminiModels.contains(cleaned.toLowerCase())) {
      return AiProvider.gemini.defaultModel;
    }
    return cleaned;
  }

  String get effectiveModel {
    final trimmed = model.trim();
    if (provider == AiProvider.gemini) {
      return normalizeGeminiModel(trimmed);
    }
    return trimmed.isEmpty ? provider.defaultModel : trimmed;
  }

  String get effectiveBaseUrl {
    final raw =
        baseUrl.trim().isEmpty ? provider.defaultBaseUrl : baseUrl.trim();
    return raw.replaceAll(RegExp(r'/+$'), '');
  }

  AiApiProfile copyWith({
    String? name,
    AiProvider? provider,
    String? apiKey,
    String? model,
    String? baseUrl,
    bool? enabled,
  }) {
    return AiApiProfile(
      id: id,
      name: name ?? this.name,
      provider: provider ?? this.provider,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      baseUrl: baseUrl ?? this.baseUrl,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'provider': provider.name,
        'apiKey': apiKey,
        'model': model,
        'baseUrl': baseUrl,
        'enabled': enabled,
      };

  factory AiApiProfile.fromJson(Map<String, dynamic> json) {
    final pStr = json['provider'] as String? ?? 'gemini';
    final provider = AiProvider.values.firstWhere(
      (e) => e.name == pStr,
      orElse: () => AiProvider.gemini,
    );
    return AiApiProfile(
      id: json['id'] as String? ?? '${DateTime.now().microsecondsSinceEpoch}',
      name: json['name'] as String? ?? provider.displayName,
      provider: provider,
      apiKey: json['apiKey'] as String? ?? '',
      model: provider == AiProvider.gemini
          ? normalizeGeminiModel(json['model'] as String? ?? '')
          : (json['model'] as String? ?? provider.defaultModel),
      baseUrl: json['baseUrl'] as String? ?? provider.defaultBaseUrl,
      enabled: json['enabled'] as bool? ?? true,
    );
  }
}

enum AiTaskSlot {
  autoReply,
  messageAnalysis,
  fileAnalysis,
  personaAndChat,
}


enum AppThemeMode {
  system,
  light,
  dark,
}

extension AppThemeModeMeta on AppThemeMode {
  String get label {
    switch (this) {
      case AppThemeMode.system:
        return 'Hệ thống';
      case AppThemeMode.light:
        return 'Sáng';
      case AppThemeMode.dark:
        return 'Tối';
    }
  }
}

class AppSettings {
  final List<AiApiProfile> apiProfiles;
  final String activeApiId;
  final String apiIdForAutoReply;
  final String apiIdForMessageAnalysis;
  final String apiIdForFileAnalysis;
  final String apiIdForPersonaAndChat;
  final bool autoFallbackApi;
  final String systemPrompt;
  final bool useDesktopUserAgent;
  final bool autoScanEnabled;
  final int scanIntervalSeconds;
  final int autoReplyCooldownSeconds;
  final bool autoScheduleReminders;
  final ReminderAlertMode defaultReminderMode;
  final int defaultLeadMinutes;
  final double ttsSpeechRate;
  final TtsAudioStream ttsAudioStream;
  final int ttsBoostDb;
  final bool ttsMaxStreamVolume;
  final bool instantVoiceNotifyEnabled;
  final bool smartVoiceSummaryEnabled;
  final bool urgentRepeatThreeTimes;
  final int urgentRepeatCount;
  final bool offlineSttEnabled;
  final bool offlineSttAutoTranscribeVideos;
  final bool autoInspectLinks;
  final int urgentRepeatIntervalMinutes;
  final bool keepPhoneZaloNotifications;
  final bool autoOpenUnreadMonitored;
  final String userFullName;
  final String userAliases;
  final String userRoles;
  final String userOtherInfo;
  final bool strictPersonalFilter;
  final bool phoneNotifListenerEnabled;
  final bool lockScreenAutoReplyEnabled;
  final bool pauseZaloWebForPhoneNotif;
  final bool globalAutoReplyPaused;
  final bool autoPauseZaloWeb;
  final bool simulateZaloBubbleAfterReply;
  final List<KnowledgeFile> globalKnowledgeFiles;
  final AutoSaveZaloFileMode autoSaveZaloFileMode;
  final MessageNotifyThreshold minNotifyImportance;
  final AppThemeMode themeMode;

  const AppSettings({
    this.apiProfiles = const [],
    this.activeApiId = '',
    this.apiIdForAutoReply = '',
    this.apiIdForMessageAnalysis = '',
    this.apiIdForFileAnalysis = '',
    this.apiIdForPersonaAndChat = '',
    this.autoFallbackApi = true,
    this.systemPrompt =
        'Bạn là trợ lý AI chuyên đọc hiểu tin nhắn và tài liệu Zalo bằng tiếng Việt. '
            'Hãy tóm tắt ngắn gọn, phân loại rõ các đầu việc cần làm (Họp/Lịch hẹn, Nộp báo cáo, Chuyên môn, Chủ nhiệm, Hành chính), '
            'người phụ trách, địa điểm, tài liệu cần chuẩn bị, hạn chót và lịch hẹn cụ thể để đặt báo thức nhắc nhở. '
            'Khi được yêu cầu trả lời tự động, hãy trả lời lịch sự, súc tích, đúng trọng tâm.',
    this.useDesktopUserAgent = true,
    this.autoScanEnabled = true,
    this.scanIntervalSeconds = 15,
    this.autoReplyCooldownSeconds = 15,
    this.autoScheduleReminders = true,
    this.defaultReminderMode = ReminderAlertMode.alarmFullScreenVoice,
    this.defaultLeadMinutes = 15,
    this.ttsSpeechRate = 0.48,
    this.ttsAudioStream = TtsAudioStream.alarm,
    this.ttsBoostDb = 10,
    this.ttsMaxStreamVolume = true,
    this.instantVoiceNotifyEnabled = true,
    this.smartVoiceSummaryEnabled = true,
    this.urgentRepeatThreeTimes = false,
    this.urgentRepeatCount = 3,
    this.offlineSttEnabled = true,
    this.offlineSttAutoTranscribeVideos = false,
    this.autoInspectLinks = true,
    this.urgentRepeatIntervalMinutes = 2,
    this.keepPhoneZaloNotifications = true,
    this.autoOpenUnreadMonitored = true,
    this.userFullName = '',
    this.userAliases = '',
    this.userRoles = '',
    this.userOtherInfo = '',
    this.strictPersonalFilter = true,
    this.phoneNotifListenerEnabled = true,
    this.lockScreenAutoReplyEnabled = true,
    this.pauseZaloWebForPhoneNotif = true,
    this.globalAutoReplyPaused = false,
    this.autoPauseZaloWeb = true,
    this.simulateZaloBubbleAfterReply = true,
    this.globalKnowledgeFiles = const [],
    this.autoSaveZaloFileMode = AutoSaveZaloFileMode.relevantAndOfficialDocs,
    this.minNotifyImportance = MessageNotifyThreshold.mediumAndHigh,
    this.themeMode = AppThemeMode.system,
  });

  AiApiProfile? get activeProfile {
    final valid = apiProfiles
        .where((p) => p.enabled && p.apiKey.trim().isNotEmpty)
        .toList();
    if (valid.isEmpty) return null;
    for (final p in valid) {
      if (p.id == activeApiId) return p;
    }
    return valid.first;
  }

  List<AiApiProfile> get orderedActiveProfiles {
    final valid = apiProfiles
        .where((p) => p.enabled && p.apiKey.trim().isNotEmpty)
        .toList();
    if (valid.isEmpty) return const [];
    final primary = activeProfile;
    if (primary == null) return valid;
    if (!autoFallbackApi) return [primary];
    return [primary, ...valid.where((p) => p.id != primary.id)];
  }

  List<AiApiProfile> orderedProfilesForTask(AiTaskSlot slot) {
    final base = orderedActiveProfiles;
    if (base.isEmpty) return const [];
    String preferredId = '';
    switch (slot) {
      case AiTaskSlot.autoReply:
        preferredId = apiIdForAutoReply.trim();
        break;
      case AiTaskSlot.messageAnalysis:
        preferredId = apiIdForMessageAnalysis.trim();
        break;
      case AiTaskSlot.fileAnalysis:
        preferredId = apiIdForFileAnalysis.trim();
        break;
      case AiTaskSlot.personaAndChat:
        preferredId = apiIdForPersonaAndChat.trim();
        break;
    }
    if (preferredId.isEmpty) return base;
    AiApiProfile? chosen;
    for (final p in base) {
      if (p.id == preferredId) {
        chosen = p;
        break;
      }
    }
    if (chosen == null) return base;
    if (!autoFallbackApi) return [chosen];
    return [chosen, ...base.where((p) => p.id != chosen!.id)];
  }

  bool get hasConfiguredApi => orderedActiveProfiles.isNotEmpty;

  bool get hasUserProfile =>
      userFullName.trim().isNotEmpty ||
      userAliases.trim().isNotEmpty ||
      userRoles.trim().isNotEmpty ||
      userOtherInfo.trim().isNotEmpty;

  String get formattedUserProfile {
    final lines = <String>[];
    if (userFullName.trim().isNotEmpty) {
      lines.add('- Họ và tên: ${userFullName.trim()}');
    }
    if (userAliases.trim().isNotEmpty) {
      lines.add('- Tên gọi / biệt danh / @tag trong nhóm: ${userAliases.trim()}');
    }
    if (userRoles.trim().isNotEmpty) {
      lines.add('- Chức vụ, lớp phụ trách, môn dạy, tổ chuyên môn: ${userRoles.trim()}');
    }
    if (userOtherInfo.trim().isNotEmpty) {
      lines.add('- Thông tin khác (kiêm nhiệm, ban/nhóm, ghi chú riêng): ${userOtherInfo.trim()}');
    }
    return lines.join('\n');
  }

  AppSettings copyWith({
    List<AiApiProfile>? apiProfiles,
    String? activeApiId,
    String? apiIdForAutoReply,
    String? apiIdForMessageAnalysis,
    String? apiIdForFileAnalysis,
    String? apiIdForPersonaAndChat,
    bool? autoFallbackApi,
    String? systemPrompt,
    bool? useDesktopUserAgent,
    bool? autoScanEnabled,
    int? scanIntervalSeconds,
    int? autoReplyCooldownSeconds,
    bool? autoScheduleReminders,
    ReminderAlertMode? defaultReminderMode,
    int? defaultLeadMinutes,
    double? ttsSpeechRate,
    TtsAudioStream? ttsAudioStream,
    int? ttsBoostDb,
    bool? ttsMaxStreamVolume,
    bool? instantVoiceNotifyEnabled,
    bool? smartVoiceSummaryEnabled,
    bool? urgentRepeatThreeTimes,
    int? urgentRepeatCount,
    bool? offlineSttEnabled,
    bool? offlineSttAutoTranscribeVideos,
    bool? autoInspectLinks,
    int? urgentRepeatIntervalMinutes,
    bool? keepPhoneZaloNotifications,
    bool? autoOpenUnreadMonitored,
    String? userFullName,
    String? userAliases,
    String? userRoles,
    String? userOtherInfo,
    bool? strictPersonalFilter,
    bool? phoneNotifListenerEnabled,
    bool? lockScreenAutoReplyEnabled,
    bool? pauseZaloWebForPhoneNotif,
    bool? globalAutoReplyPaused,
    bool? autoPauseZaloWeb,
    bool? simulateZaloBubbleAfterReply,
    List<KnowledgeFile>? globalKnowledgeFiles,
    AutoSaveZaloFileMode? autoSaveZaloFileMode,
    MessageNotifyThreshold? minNotifyImportance,
    AppThemeMode? themeMode,
  }) {
    return AppSettings(
      apiProfiles: apiProfiles ?? this.apiProfiles,
      activeApiId: activeApiId ?? this.activeApiId,
      apiIdForAutoReply: apiIdForAutoReply ?? this.apiIdForAutoReply,
      apiIdForMessageAnalysis:
          apiIdForMessageAnalysis ?? this.apiIdForMessageAnalysis,
      apiIdForFileAnalysis:
          apiIdForFileAnalysis ?? this.apiIdForFileAnalysis,
      apiIdForPersonaAndChat:
          apiIdForPersonaAndChat ?? this.apiIdForPersonaAndChat,
      autoFallbackApi: autoFallbackApi ?? this.autoFallbackApi,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      useDesktopUserAgent: useDesktopUserAgent ?? this.useDesktopUserAgent,
      autoScanEnabled: autoScanEnabled ?? this.autoScanEnabled,
      scanIntervalSeconds: scanIntervalSeconds ?? this.scanIntervalSeconds,
      autoReplyCooldownSeconds:
          autoReplyCooldownSeconds ?? this.autoReplyCooldownSeconds,
      autoScheduleReminders:
          autoScheduleReminders ?? this.autoScheduleReminders,
      defaultReminderMode: defaultReminderMode ?? this.defaultReminderMode,
      defaultLeadMinutes: defaultLeadMinutes ?? this.defaultLeadMinutes,
      ttsSpeechRate: ttsSpeechRate ?? this.ttsSpeechRate,
      ttsAudioStream: ttsAudioStream ?? this.ttsAudioStream,
      ttsBoostDb: ttsBoostDb ?? this.ttsBoostDb,
      ttsMaxStreamVolume: ttsMaxStreamVolume ?? this.ttsMaxStreamVolume,
      instantVoiceNotifyEnabled:
          instantVoiceNotifyEnabled ?? this.instantVoiceNotifyEnabled,
      smartVoiceSummaryEnabled:
          smartVoiceSummaryEnabled ?? this.smartVoiceSummaryEnabled,
      urgentRepeatThreeTimes:
          urgentRepeatThreeTimes ?? this.urgentRepeatThreeTimes,
      urgentRepeatCount:
          (urgentRepeatCount ?? this.urgentRepeatCount).clamp(1, 5),
      offlineSttEnabled: offlineSttEnabled ?? this.offlineSttEnabled,
      offlineSttAutoTranscribeVideos:
          offlineSttAutoTranscribeVideos ?? this.offlineSttAutoTranscribeVideos,
      autoInspectLinks: autoInspectLinks ?? this.autoInspectLinks,
      urgentRepeatIntervalMinutes:
          urgentRepeatIntervalMinutes ?? this.urgentRepeatIntervalMinutes,
      keepPhoneZaloNotifications:
          keepPhoneZaloNotifications ?? this.keepPhoneZaloNotifications,
      autoOpenUnreadMonitored:
          autoOpenUnreadMonitored ?? this.autoOpenUnreadMonitored,
      userFullName: userFullName ?? this.userFullName,
      userAliases: userAliases ?? this.userAliases,
      userRoles: userRoles ?? this.userRoles,
      userOtherInfo: userOtherInfo ?? this.userOtherInfo,
      strictPersonalFilter: strictPersonalFilter ?? this.strictPersonalFilter,
      phoneNotifListenerEnabled:
          phoneNotifListenerEnabled ?? this.phoneNotifListenerEnabled,
      lockScreenAutoReplyEnabled:
          lockScreenAutoReplyEnabled ?? this.lockScreenAutoReplyEnabled,
      pauseZaloWebForPhoneNotif:
          pauseZaloWebForPhoneNotif ?? this.pauseZaloWebForPhoneNotif,
      globalAutoReplyPaused:
          globalAutoReplyPaused ?? this.globalAutoReplyPaused,
      autoPauseZaloWeb: autoPauseZaloWeb ?? this.autoPauseZaloWeb,
      simulateZaloBubbleAfterReply:
          simulateZaloBubbleAfterReply ?? this.simulateZaloBubbleAfterReply,
      globalKnowledgeFiles: globalKnowledgeFiles ?? this.globalKnowledgeFiles,
      autoSaveZaloFileMode: autoSaveZaloFileMode ?? this.autoSaveZaloFileMode,
      minNotifyImportance: minNotifyImportance ?? this.minNotifyImportance,
      themeMode: themeMode ?? this.themeMode,
    );
  }

  Map<String, dynamic> toJson() => {
        'apiProfiles': apiProfiles.map((e) => e.toJson()).toList(),
        'activeApiId': activeApiId,
        'apiIdForAutoReply': apiIdForAutoReply,
        'apiIdForMessageAnalysis': apiIdForMessageAnalysis,
        'apiIdForFileAnalysis': apiIdForFileAnalysis,
        'apiIdForPersonaAndChat': apiIdForPersonaAndChat,
        'autoFallbackApi': autoFallbackApi,
        'systemPrompt': systemPrompt,
        'useDesktopUserAgent': useDesktopUserAgent,
        'autoScanEnabled': autoScanEnabled,
        'scanIntervalSeconds': scanIntervalSeconds,
        'autoReplyCooldownSeconds': autoReplyCooldownSeconds,
        'autoScheduleReminders': autoScheduleReminders,
        'defaultReminderMode': defaultReminderMode.name,
        'defaultLeadMinutes': defaultLeadMinutes,
        'ttsSpeechRate': ttsSpeechRate,
        'ttsAudioStream': ttsAudioStream.name,
        'ttsBoostDb': ttsBoostDb,
        'ttsMaxStreamVolume': ttsMaxStreamVolume,
        'instantVoiceNotifyEnabled': instantVoiceNotifyEnabled,
        'smartVoiceSummaryEnabled': smartVoiceSummaryEnabled,
        'urgentRepeatThreeTimes': urgentRepeatThreeTimes,
        'urgentRepeatCount': urgentRepeatCount,
        'offlineSttEnabled': offlineSttEnabled,
        'offlineSttAutoTranscribeVideos': offlineSttAutoTranscribeVideos,
        'autoInspectLinks': autoInspectLinks,
        'urgentRepeatIntervalMinutes': urgentRepeatIntervalMinutes,
        'keepPhoneZaloNotifications': keepPhoneZaloNotifications,
        'autoOpenUnreadMonitored': autoOpenUnreadMonitored,
        'userFullName': userFullName,
        'userAliases': userAliases,
        'userRoles': userRoles,
        'userOtherInfo': userOtherInfo,
        'strictPersonalFilter': strictPersonalFilter,
        'phoneNotifListenerEnabled': phoneNotifListenerEnabled,
        'lockScreenAutoReplyEnabled': lockScreenAutoReplyEnabled,
        'pauseZaloWebForPhoneNotif': pauseZaloWebForPhoneNotif,
        'globalAutoReplyPaused': globalAutoReplyPaused,
        'autoPauseZaloWeb': autoPauseZaloWeb,
        'simulateZaloBubbleAfterReply': simulateZaloBubbleAfterReply,
        'globalKnowledgeFiles':
            globalKnowledgeFiles.map((e) => e.toJson()).toList(),
        'autoSaveZaloFileMode': autoSaveZaloFileMode.name,
        'minNotifyImportance': minNotifyImportance.name,
        'themeMode': themeMode.name,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    var profiles = <AiApiProfile>[];
    final rawProfiles = json['apiProfiles'];
    if (rawProfiles is List) {
      profiles = rawProfiles
          .whereType<Map<String, dynamic>>()
          .map(AiApiProfile.fromJson)
          .toList();
    }

    if (profiles.isEmpty &&
        (json['apiKey'] as String? ?? '').trim().isNotEmpty) {
      final pStr = json['provider'] as String? ?? 'gemini';
      final provider = AiProvider.values.firstWhere(
        (e) => e.name == pStr,
        orElse: () => AiProvider.gemini,
      );
      profiles = [
        AiApiProfile(
          id: 'migrated_default',
          name: '${provider.displayName} (Mặc định)',
          provider: provider,
          apiKey: (json['apiKey'] as String? ?? '').trim(),
          model: json['model'] as String? ?? provider.defaultModel,
          baseUrl: json['customBaseUrl'] as String? ?? provider.defaultBaseUrl,
        ),
      ];
    }

    final modeStr =
        json['defaultReminderMode'] as String? ?? 'alarmFullScreenVoice';
    final reminderMode = ReminderAlertMode.values.firstWhere(
      (e) => e.name == modeStr,
      orElse: () => ReminderAlertMode.alarmFullScreenVoice,
    );

    final activeId = json['activeApiId'] as String? ??
        (profiles.isNotEmpty ? profiles.first.id : '');

    return AppSettings(
      apiProfiles: profiles,
      activeApiId: activeId,
      apiIdForAutoReply: json['apiIdForAutoReply'] as String? ?? '',
      apiIdForMessageAnalysis:
          json['apiIdForMessageAnalysis'] as String? ?? '',
      apiIdForFileAnalysis: json['apiIdForFileAnalysis'] as String? ?? '',
      apiIdForPersonaAndChat: json['apiIdForPersonaAndChat'] as String? ?? '',
      autoFallbackApi: json['autoFallbackApi'] as bool? ?? true,
      systemPrompt:
          json['systemPrompt'] as String? ?? const AppSettings().systemPrompt,
      useDesktopUserAgent: json['useDesktopUserAgent'] as bool? ?? true,
      autoScanEnabled: json['autoScanEnabled'] as bool? ?? true,
      scanIntervalSeconds: (json['scanIntervalSeconds'] as num?)?.toInt() ?? 15,
      autoReplyCooldownSeconds:
          (json['autoReplyCooldownSeconds'] as num?)?.toInt() ?? 15,
      autoScheduleReminders: json['autoScheduleReminders'] as bool? ?? true,
      defaultReminderMode: reminderMode,
      defaultLeadMinutes: (json['defaultLeadMinutes'] as num?)?.toInt() ?? 15,
      ttsSpeechRate: ((json['ttsSpeechRate'] as num?)?.toDouble() ?? 0.48)
          .clamp(0.25, 0.85),
      ttsAudioStream: TtsAudioStream.values.firstWhere(
        (e) => e.name == (json['ttsAudioStream'] as String? ?? ''),
        orElse: () => TtsAudioStream.alarm,
      ),
      ttsBoostDb: ((json['ttsBoostDb'] as num?)?.toInt() ?? 10).clamp(0, 15),
      ttsMaxStreamVolume: json['ttsMaxStreamVolume'] as bool? ?? true,
      instantVoiceNotifyEnabled:
          json['instantVoiceNotifyEnabled'] as bool? ?? true,
      smartVoiceSummaryEnabled:
          json['smartVoiceSummaryEnabled'] as bool? ?? true,
      urgentRepeatThreeTimes: json['urgentRepeatThreeTimes'] as bool? ?? false,
      urgentRepeatCount:
          ((json['urgentRepeatCount'] as num?)?.toInt() ?? 3).clamp(1, 5),
      offlineSttEnabled: json['offlineSttEnabled'] as bool? ?? true,
      offlineSttAutoTranscribeVideos:
          json['offlineSttAutoTranscribeVideos'] as bool? ?? false,
      autoInspectLinks: json['autoInspectLinks'] as bool? ?? true,
      urgentRepeatIntervalMinutes:
          ((json['urgentRepeatIntervalMinutes'] as num?)?.toInt() ?? 2)
              .clamp(1, 30),
      keepPhoneZaloNotifications:
          json['keepPhoneZaloNotifications'] as bool? ?? true,
      autoOpenUnreadMonitored:
          json['autoOpenUnreadMonitored'] as bool? ?? true,
      userFullName: json['userFullName'] as String? ?? '',
      userAliases: json['userAliases'] as String? ?? '',
      userRoles: json['userRoles'] as String? ?? '',
      userOtherInfo: json['userOtherInfo'] as String? ?? '',
      strictPersonalFilter: json['strictPersonalFilter'] as bool? ?? true,
      phoneNotifListenerEnabled:
          json['phoneNotifListenerEnabled'] as bool? ?? true,
      lockScreenAutoReplyEnabled:
          json['lockScreenAutoReplyEnabled'] as bool? ?? true,
      pauseZaloWebForPhoneNotif:
          json['pauseZaloWebForPhoneNotif'] as bool? ?? true,
      globalAutoReplyPaused:
          json['globalAutoReplyPaused'] as bool? ?? false,
      autoPauseZaloWeb: json['autoPauseZaloWeb'] as bool? ?? true,
      simulateZaloBubbleAfterReply:
          json['simulateZaloBubbleAfterReply'] as bool? ?? true,
      autoSaveZaloFileMode: AutoSaveZaloFileMode.values.firstWhere(
        (e) => e.name == (json['autoSaveZaloFileMode'] as String? ?? ''),
        orElse: () => AutoSaveZaloFileMode.relevantAndOfficialDocs,
      ),
      minNotifyImportance: MessageNotifyThreshold.values.firstWhere(
        (e) => e.name == (json['minNotifyImportance'] as String? ?? ''),
        orElse: () => MessageNotifyThreshold.all,
      ),
      themeMode: AppThemeMode.values.firstWhere(
        (e) => e.name == (json['themeMode'] as String? ?? ''),
        orElse: () => AppThemeMode.system,
      ),
      globalKnowledgeFiles: (json['globalKnowledgeFiles'] is List)
          ? (json['globalKnowledgeFiles'] as List)
              .whereType<Map<String, dynamic>>()
              .map(KnowledgeFile.fromJson)
              .toList()
          : const [],
    );
  }
}
