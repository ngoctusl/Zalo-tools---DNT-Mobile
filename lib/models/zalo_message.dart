class ZaloAttachment {
  final String name;
  final String url;
  final String mimeType;
  final String sizeLabel;
  final String localPath;

  const ZaloAttachment({
    required this.name,
    required this.url,
    this.mimeType = '',
    this.sizeLabel = '',
    this.localPath = '',
  });

  ZaloAttachment copyWith({
    String? url,
    String? mimeType,
    String? sizeLabel,
    String? localPath,
  }) {
    return ZaloAttachment(
      name: name,
      url: url ?? this.url,
      mimeType: mimeType ?? this.mimeType,
      sizeLabel: sizeLabel ?? this.sizeLabel,
      localPath: localPath ?? this.localPath,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'url': url,
        'mimeType': mimeType,
        'sizeLabel': sizeLabel,
        'localPath': localPath,
      };

  factory ZaloAttachment.fromJson(Map<String, dynamic> json) {
    return ZaloAttachment(
      name: json['name'] as String? ?? 'file',
      url: json['url'] as String? ?? '',
      mimeType: json['mimeType'] as String? ?? '',
      sizeLabel: json['sizeLabel'] as String? ?? '',
      localPath: json['localPath'] as String? ?? '',
    );
  }
}

class ZaloMessage {
  final String id;
  final String targetName;
  final String sender;
  final String text;
  final String timeLabel;
  final bool isSelf;
  final bool isGroupAdmin;
  final String senderRole;
  final String replyToSender;
  final List<ZaloAttachment> attachments;
  final DateTime capturedAt;
  final bool analyzed;

  const ZaloMessage({
    required this.id,
    required this.targetName,
    required this.sender,
    required this.text,
    this.timeLabel = '',
    this.isSelf = false,
    this.isGroupAdmin = false,
    this.senderRole = '',
    this.replyToSender = '',
    this.attachments = const [],
    required this.capturedAt,
    this.analyzed = false,
  });

  ZaloMessage copyWith({
    bool? analyzed,
    bool? isGroupAdmin,
    String? senderRole,
    List<ZaloAttachment>? attachments,
  }) {
    return ZaloMessage(
      id: id,
      targetName: targetName,
      sender: sender,
      text: text,
      timeLabel: timeLabel,
      isSelf: isSelf,
      isGroupAdmin: isGroupAdmin ?? this.isGroupAdmin,
      senderRole: senderRole ?? this.senderRole,
      attachments: attachments ?? this.attachments,
      capturedAt: capturedAt,
      analyzed: analyzed ?? this.analyzed,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'targetName': targetName,
        'sender': sender,
        'text': text,
        'timeLabel': timeLabel,
        'isSelf': isSelf,
        'isGroupAdmin': isGroupAdmin,
        'senderRole': senderRole,
        'replyToSender': replyToSender,
        'attachments': attachments.map((e) => e.toJson()).toList(),
        'capturedAt': capturedAt.toIso8601String(),
        'analyzed': analyzed,
      };

  factory ZaloMessage.fromJson(Map<String, dynamic> json) {
    final rawAttachments = json['attachments'] as List<dynamic>? ?? [];
    return ZaloMessage(
      id: json['id'] as String? ?? '',
      targetName: json['targetName'] as String? ?? '',
      sender: json['sender'] as String? ?? 'Không rõ',
      text: json['text'] as String? ?? '',
      timeLabel: json['timeLabel'] as String? ?? '',
      isSelf: json['isSelf'] as bool? ?? false,
      isGroupAdmin: json['isGroupAdmin'] as bool? ?? false,
      senderRole: json['senderRole'] as String? ?? '',
      replyToSender: json['replyToSender'] as String? ?? '',
      attachments: rawAttachments
          .whereType<Map<String, dynamic>>()
          .map(ZaloAttachment.fromJson)
          .toList(),
      capturedAt: DateTime.tryParse(json['capturedAt'] as String? ?? '') ??
          DateTime.now(),
      analyzed: json['analyzed'] as bool? ?? false,
    );
  }
}
