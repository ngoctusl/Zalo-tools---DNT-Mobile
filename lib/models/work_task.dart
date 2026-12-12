enum TaskPriority { high, medium, low }

enum TaskStatus { todo, inProgress, done, cancelled }

enum TaskCategory {
  meeting,
  submission,
  teaching,
  homeroom,
  admin,
}

extension TaskStatusMeta on TaskStatus {
  String get displayName => label;

  String get label {
    switch (this) {
      case TaskStatus.todo:
        return 'Chưa làm';
      case TaskStatus.inProgress:
        return 'Đang làm';
      case TaskStatus.done:
        return 'Đã xong';
      case TaskStatus.cancelled:
        return 'Đã hủy';
    }
  }
}

extension TaskCategoryMeta on TaskCategory {
  String get displayName => label;

  String get label {
    switch (this) {
      case TaskCategory.meeting:
        return 'Họp / Lịch hẹn';
      case TaskCategory.submission:
        return 'Nộp báo cáo / Hồ sơ';
      case TaskCategory.teaching:
        return 'Chuyên môn';
      case TaskCategory.homeroom:
        return 'Chủ nhiệm / HS';
      case TaskCategory.admin:
        return 'Hành chính / Khác';
    }
  }

  String get shortLabel {
    switch (this) {
      case TaskCategory.meeting:
        return 'Họp / Hẹn';
      case TaskCategory.submission:
        return 'Báo cáo';
      case TaskCategory.teaching:
        return 'Chuyên môn';
      case TaskCategory.homeroom:
        return 'Chủ nhiệm';
      case TaskCategory.admin:
        return 'Hành chính';
    }
  }
}

class WorkTask {
  final String id;
  final String title;
  final String description;
  final String sourceTarget;
  final String assignee;
  final String deadline;
  final String location;
  final String requiredDocs;
  final String notes;
  final TaskPriority priority;
  final TaskCategory category;
  final TaskStatus status;
  final bool isCompleted;
  final DateTime createdAt;

  const WorkTask({
    required this.id,
    required this.title,
    this.description = '',
    required this.sourceTarget,
    this.assignee = '',
    this.deadline = '',
    this.location = '',
    this.requiredDocs = '',
    this.notes = '',
    this.priority = TaskPriority.medium,
    this.category = TaskCategory.admin,
    this.status = TaskStatus.todo,
    this.isCompleted = false,
    required this.createdAt,
  });

  bool get isCancelled => status == TaskStatus.cancelled;

  bool get isClosed =>
      status == TaskStatus.done || status == TaskStatus.cancelled;

  String buildSpokenDescription() {
    final buf = StringBuffer();
    if (priority == TaskPriority.high) {
      buf.write('Công việc gấp: ');
    } else {
      buf.write('Công việc: ');
    }
    buf.write(title);
    if (sourceTarget.isNotEmpty) {
      buf.write(', từ nhóm $sourceTarget');
    }
    if (deadline.isNotEmpty) {
      buf.write(', hạn chót $deadline');
    }
    if (location.isNotEmpty) {
      buf.write(', địa điểm $location');
    }
    if (requiredDocs.isNotEmpty) {
      buf.write(', cần chuẩn bị $requiredDocs');
    }
    buf.write('.');
    return buf.toString();
  }

  WorkTask copyWith({
    String? title,
    String? description,
    String? sourceTarget,
    String? assignee,
    String? deadline,
    String? location,
    String? requiredDocs,
    String? notes,
    TaskPriority? priority,
    TaskCategory? category,
    TaskStatus? status,
    bool? isCompleted,
  }) {
    final resolvedStatus = status ??
        (isCompleted != null
            ? (isCompleted ? TaskStatus.done : TaskStatus.todo)
            : this.status);
    final resolvedCompleted =
        status != null ? (status == TaskStatus.done) : (isCompleted ?? (resolvedStatus == TaskStatus.done));
    return WorkTask(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      sourceTarget: sourceTarget ?? this.sourceTarget,
      assignee: assignee ?? this.assignee,
      deadline: deadline ?? this.deadline,
      location: location ?? this.location,
      requiredDocs: requiredDocs ?? this.requiredDocs,
      notes: notes ?? this.notes,
      priority: priority ?? this.priority,
      category: category ?? this.category,
      status: resolvedStatus,
      isCompleted: resolvedCompleted,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'sourceTarget': sourceTarget,
        'assignee': assignee,
        'deadline': deadline,
        'location': location,
        'requiredDocs': requiredDocs,
        'notes': notes,
        'priority': priority.name,
        'category': category.name,
        'status': status.name,
        'isCompleted': isCompleted,
        'createdAt': createdAt.toIso8601String(),
      };

  factory WorkTask.fromJson(Map<String, dynamic> json) {
    final pStr = (json['priority'] as String? ?? 'medium').toLowerCase();
    final priority = TaskPriority.values.firstWhere(
      (e) => e.name == pStr,
      orElse: () => TaskPriority.medium,
    );
    final cStr = (json['category'] as String? ?? 'admin').toLowerCase();
    final category = TaskCategory.values.firstWhere(
      (e) => e.name == cStr,
      orElse: () => TaskCategory.admin,
    );
    final completed = json['isCompleted'] as bool? ?? false;
    final sStr = (json['status'] as String? ?? '').toLowerCase();
    final status = TaskStatus.values.firstWhere(
      (e) => e.name.toLowerCase() == sStr,
      orElse: () => completed ? TaskStatus.done : TaskStatus.todo,
    );
    return WorkTask(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      sourceTarget: json['sourceTarget'] as String? ?? '',
      assignee: json['assignee'] as String? ?? '',
      deadline: json['deadline'] as String? ?? '',
      location: json['location'] as String? ?? '',
      requiredDocs: json['requiredDocs'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
      priority: priority,
      category: category,
      status: status,
      isCompleted: status == TaskStatus.done ||
          (completed && status != TaskStatus.cancelled),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
