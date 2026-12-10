enum TaskPriority { high, medium, low }

class WorkTask {
  final String id;
  final String title;
  final String description;
  final String sourceTarget;
  final String assignee;
  final String deadline;
  final TaskPriority priority;
  final bool isCompleted;
  final DateTime createdAt;

  const WorkTask({
    required this.id,
    required this.title,
    this.description = '',
    required this.sourceTarget,
    this.assignee = '',
    this.deadline = '',
    this.priority = TaskPriority.medium,
    this.isCompleted = false,
    required this.createdAt,
  });

  WorkTask copyWith({
    bool? isCompleted,
    TaskPriority? priority,
    String? deadline,
  }) {
    return WorkTask(
      id: id,
      title: title,
      description: description,
      sourceTarget: sourceTarget,
      assignee: assignee,
      deadline: deadline ?? this.deadline,
      priority: priority ?? this.priority,
      isCompleted: isCompleted ?? this.isCompleted,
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
        'priority': priority.name,
        'isCompleted': isCompleted,
        'createdAt': createdAt.toIso8601String(),
      };

  factory WorkTask.fromJson(Map<String, dynamic> json) {
    final pStr = (json['priority'] as String? ?? 'medium').toLowerCase();
    final priority = TaskPriority.values.firstWhere(
      (e) => e.name == pStr,
      orElse: () => TaskPriority.medium,
    );
    return WorkTask(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      sourceTarget: json['sourceTarget'] as String? ?? '',
      assignee: json['assignee'] as String? ?? '',
      deadline: json['deadline'] as String? ?? '',
      priority: priority,
      isCompleted: json['isCompleted'] as bool? ?? false,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
