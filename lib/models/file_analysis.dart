class FileAnalysis {
  final String id;
  final String fileName;
  final String mimeType;
  final String sourceTarget;
  final String sender;
  final String summary;
  final List<String> keyPoints;
  final List<String> extractedTasks;
  final String localPath;
  final DateTime analyzedAt;

  const FileAnalysis({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.sourceTarget,
    this.sender = '',
    required this.summary,
    this.keyPoints = const [],
    this.extractedTasks = const [],
    this.localPath = '',
    required this.analyzedAt,
  });

  FileAnalysis copyWith({
    String? localPath,
  }) {
    return FileAnalysis(
      id: id,
      fileName: fileName,
      mimeType: mimeType,
      sourceTarget: sourceTarget,
      sender: sender,
      summary: summary,
      keyPoints: keyPoints,
      extractedTasks: extractedTasks,
      localPath: localPath ?? this.localPath,
      analyzedAt: analyzedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'fileName': fileName,
        'mimeType': mimeType,
        'sourceTarget': sourceTarget,
        'sender': sender,
        'summary': summary,
        'keyPoints': keyPoints,
        'extractedTasks': extractedTasks,
        'localPath': localPath,
        'analyzedAt': analyzedAt.toIso8601String(),
      };

  factory FileAnalysis.fromJson(Map<String, dynamic> json) {
    return FileAnalysis(
      id: json['id'] as String? ?? '',
      fileName: json['fileName'] as String? ?? '',
      mimeType: json['mimeType'] as String? ?? '',
      sourceTarget: json['sourceTarget'] as String? ?? '',
      sender: json['sender'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      keyPoints: (json['keyPoints'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      extractedTasks: (json['extractedTasks'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      localPath: json['localPath'] as String? ?? '',
      analyzedAt: DateTime.tryParse(json['analyzedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
