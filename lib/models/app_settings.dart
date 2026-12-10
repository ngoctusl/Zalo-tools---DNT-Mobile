enum AiProvider {
  gemini,
  openai,
  custom,
}

class AppSettings {
  final AiProvider provider;
  final String apiKey;
  final String model;
  final String customBaseUrl;
  final String systemPrompt;
  final bool useDesktopUserAgent;
  final bool autoScanEnabled;
  final int scanIntervalSeconds;
  final int autoReplyCooldownSeconds;

  const AppSettings({
    this.provider = AiProvider.gemini,
    this.apiKey = '',
    this.model = 'gemini-2.5-flash',
    this.customBaseUrl = 'https://api.openai.com/v1',
    this.systemPrompt =
        'Bạn là trợ lý AI chuyên đọc hiểu tin nhắn và tài liệu Zalo bằng tiếng Việt. '
            'Hãy tóm tắt ngắn gọn, trích xuất chính xác các đầu việc cần làm, người phụ trách, hạn chót (nếu có). '
            'Khi được yêu cầu trả lời tự động, hãy trả lời lịch sự, súc tích, đúng trọng tâm.',
    this.useDesktopUserAgent = true,
    this.autoScanEnabled = true,
    this.scanIntervalSeconds = 15,
    this.autoReplyCooldownSeconds = 120,
  });

  AppSettings copyWith({
    AiProvider? provider,
    String? apiKey,
    String? model,
    String? customBaseUrl,
    String? systemPrompt,
    bool? useDesktopUserAgent,
    bool? autoScanEnabled,
    int? scanIntervalSeconds,
    int? autoReplyCooldownSeconds,
  }) {
    return AppSettings(
      provider: provider ?? this.provider,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      customBaseUrl: customBaseUrl ?? this.customBaseUrl,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      useDesktopUserAgent: useDesktopUserAgent ?? this.useDesktopUserAgent,
      autoScanEnabled: autoScanEnabled ?? this.autoScanEnabled,
      scanIntervalSeconds: scanIntervalSeconds ?? this.scanIntervalSeconds,
      autoReplyCooldownSeconds:
          autoReplyCooldownSeconds ?? this.autoReplyCooldownSeconds,
    );
  }

  Map<String, dynamic> toJson() => {
        'provider': provider.name,
        'apiKey': apiKey,
        'model': model,
        'customBaseUrl': customBaseUrl,
        'systemPrompt': systemPrompt,
        'useDesktopUserAgent': useDesktopUserAgent,
        'autoScanEnabled': autoScanEnabled,
        'scanIntervalSeconds': scanIntervalSeconds,
        'autoReplyCooldownSeconds': autoReplyCooldownSeconds,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final providerStr = json['provider'] as String? ?? 'gemini';
    final provider = AiProvider.values.firstWhere(
      (e) => e.name == providerStr,
      orElse: () => AiProvider.gemini,
    );
    return AppSettings(
      provider: provider,
      apiKey: json['apiKey'] as String? ?? '',
      model: json['model'] as String? ?? 'gemini-2.5-flash',
      customBaseUrl:
          json['customBaseUrl'] as String? ?? 'https://api.openai.com/v1',
      systemPrompt: json['systemPrompt'] as String? ??
          const AppSettings().systemPrompt,
      useDesktopUserAgent: json['useDesktopUserAgent'] as bool? ?? true,
      autoScanEnabled: json['autoScanEnabled'] as bool? ?? true,
      scanIntervalSeconds: (json['scanIntervalSeconds'] as num?)?.toInt() ?? 15,
      autoReplyCooldownSeconds:
          (json['autoReplyCooldownSeconds'] as num?)?.toInt() ?? 120,
    );
  }
}
