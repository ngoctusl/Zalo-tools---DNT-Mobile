class AiChatMessage {
  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final String scopeLabel;
  final List<String> sources;
  final String usedApiName;
  final bool isError;

  const AiChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.scopeLabel = 'Tất cả dữ liệu',
    this.sources = const [],
    this.usedApiName = '',
    this.isError = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'isUser': isUser,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
        'scopeLabel': scopeLabel,
        'sources': sources,
        'usedApiName': usedApiName,
        'isError': isError,
      };

  factory AiChatMessage.fromJson(Map<String, dynamic> json) {
    final rawSources = json['sources'] as List<dynamic>? ?? const [];
    return AiChatMessage(
      id: json['id'] as String? ?? '${DateTime.now().microsecondsSinceEpoch}',
      isUser: json['isUser'] as bool? ?? false,
      text: json['text'] as String? ?? '',
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
      scopeLabel: json['scopeLabel'] as String? ?? 'Tất cả dữ liệu',
      sources: rawSources.map((e) => e.toString()).toList(),
      usedApiName: json['usedApiName'] as String? ?? '',
      isError: json['isError'] as bool? ?? false,
    );
  }
}
