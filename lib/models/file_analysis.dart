class FileAnalysis {
  final String id;
  final String fileName;
  final String mimeType;
  final String sourceTarget;
  final String sender;
  final String summary;
  final List<String> keyPoints;
  final List<String> extractedTasks;
  final String extractedText;
  final bool isRelevantToUser;
  final bool isOfficialDocument;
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
    this.extractedText = '',
    this.isRelevantToUser = true,
    this.isOfficialDocument = false,
    this.localPath = '',
    required this.analyzedAt,
  });

  FileAnalysis copyWith({
    String? sourceTarget,
    String? sender,
    String? localPath,
    String? extractedText,
    bool? isRelevantToUser,
    bool? isOfficialDocument,
  }) {
    return FileAnalysis(
      id: id,
      fileName: fileName,
      mimeType: mimeType,
      sourceTarget: sourceTarget ?? this.sourceTarget,
      sender: sender ?? this.sender,
      summary: summary,
      keyPoints: keyPoints,
      extractedTasks: extractedTasks,
      extractedText: extractedText ?? this.extractedText,
      isRelevantToUser: isRelevantToUser ?? this.isRelevantToUser,
      isOfficialDocument: isOfficialDocument ?? this.isOfficialDocument,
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
        'extractedText': extractedText,
        'isRelevantToUser': isRelevantToUser,
        'isOfficialDocument': isOfficialDocument,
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
      extractedText: json['extractedText'] as String? ?? '',
      isRelevantToUser: json['isRelevantToUser'] as bool? ?? true,
      isOfficialDocument: json['isOfficialDocument'] as bool? ?? false,
      localPath: json['localPath'] as String? ?? '',
      analyzedAt: DateTime.tryParse(json['analyzedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
