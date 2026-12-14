class KnowledgeFile {
  final String id;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final String contentText;
  final String localPath;
  final bool isAutoDownloaded;
  final String sourceGroup;
  final DateTime addedAt;

  const KnowledgeFile({
    required this.id,
    required this.name,
    this.mimeType = 'text/plain',
    this.sizeBytes = 0,
    required this.contentText,
    this.localPath = '',
    this.isAutoDownloaded = false,
    this.sourceGroup = '',
    required this.addedAt,
  });

  String get sizeLabel {
    if (sizeBytes <= 0) {
      return '${contentText.length} ký tự';
    }
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  KnowledgeFile copyWith({
    String? id,
    String? name,
    String? mimeType,
    int? sizeBytes,
    String? contentText,
    String? localPath,
    bool? isAutoDownloaded,
    String? sourceGroup,
    DateTime? addedAt,
  }) {
    return KnowledgeFile(
      id: id ?? this.id,
      name: name ?? this.name,
      mimeType: mimeType ?? this.mimeType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      contentText: contentText ?? this.contentText,
      localPath: localPath ?? this.localPath,
      isAutoDownloaded: isAutoDownloaded ?? this.isAutoDownloaded,
      sourceGroup: sourceGroup ?? this.sourceGroup,
      addedAt: addedAt ?? this.addedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mimeType': mimeType,
        'sizeBytes': sizeBytes,
        'contentText': contentText,
        'localPath': localPath,
        'isAutoDownloaded': isAutoDownloaded,
        'sourceGroup': sourceGroup,
        'addedAt': addedAt.toIso8601String(),
      };

  factory KnowledgeFile.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '${DateTime.now().microsecondsSinceEpoch}';
    final isAuto = json['isAutoDownloaded'] is bool
        ? json['isAutoDownloaded'] as bool
        : id.startsWith('kb_zalo_');
    return KnowledgeFile(
      id: id,
      name: json['name'] as String? ?? 'Tài liệu',
      mimeType: json['mimeType'] as String? ?? 'text/plain',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      contentText: json['contentText'] as String? ?? '',
      localPath: json['localPath'] as String? ?? '',
      isAutoDownloaded: isAuto,
      sourceGroup: json['sourceGroup'] as String? ?? '',
      addedAt: json['addedAt'] != null
          ? (DateTime.tryParse(json['addedAt'] as String) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}
