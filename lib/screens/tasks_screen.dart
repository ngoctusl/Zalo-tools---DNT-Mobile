import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/work_task.dart';
import '../state/app_controller.dart';

class TasksScreen extends StatefulWidget {
  final AppController controller;

  const TasksScreen({super.key, required this.controller});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  String _filter = 'pending'; // all | pending | done | high

  Color _priorityColor(TaskPriority p) {
    switch (p) {
      case TaskPriority.high:
        return Colors.red.shade600;
      case TaskPriority.medium:
        return Colors.orange.shade700;
      case TaskPriority.low:
        return Colors.green.shade700;
    }
  }

  String _priorityLabel(TaskPriority p) {
    switch (p) {
      case TaskPriority.high:
        return 'Gấp';
      case TaskPriority.medium:
        return 'Trung bình';
      case TaskPriority.low:
        return 'Thấp';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final filtered = c.tasks.where((t) {
      if (_filter == 'pending') return !t.isCompleted;
      if (_filter == 'done') return t.isCompleted;
      if (_filter == 'high') return t.priority == TaskPriority.high && !t.isCompleted;
      return true;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tổng hợp công việc'),
        actions: [
          TextButton.icon(
            onPressed: c.isAnalyzing ? null : () => c.refreshDailySummary(),
            icon: c.isAnalyzing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            label: const Text('Tóm tắt AI'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (c.dailySummary.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .secondaryContainer
                    .withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.summarize, size: 18),
                      SizedBox(width: 6),
                      Text(
                        'Bản tóm tắt công việc AI',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    c.dailySummary,
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ],
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Chưa xong'),
                  selected: _filter == 'pending',
                  onSelected: (_) => setState(() => _filter = 'pending'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Việc gấp'),
                  selected: _filter == 'high',
                  onSelected: (_) => setState(() => _filter = 'high'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Đã xong'),
                  selected: _filter == 'done',
                  onSelected: (_) => setState(() => _filter = 'done'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Tất cả'),
                  selected: _filter == 'all',
                  onSelected: (_) => setState(() => _filter = 'all'),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Chưa có đầu việc nào ở mục này.\nKhi có tin nhắn hoặc file mới từ nhóm theo dõi, AI sẽ tự động tổng hợp vào đây.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(8),
                    itemCount: filtered.length,
                    itemBuilder: (context, idx) {
                      final t = filtered[idx];
                      return Card(
                        child: ListTile(
                          leading: Checkbox(
                            value: t.isCompleted,
                            onChanged: (_) => c.toggleTaskCompleted(t.id),
                          ),
                          title: Text(
                            t.title,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              decoration: t.isCompleted
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (t.description.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(t.description),
                                ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Chip(
                                    label: Text(
                                      _priorityLabel(t.priority),
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.white),
                                    ),
                                    backgroundColor: _priorityColor(t.priority),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                  ),
                                  Chip(
                                    label: Text(
                                      t.sourceTarget,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                  ),
                                  if (t.deadline.isNotEmpty)
                                    Chip(
                                      avatar: const Icon(Icons.schedule, size: 14),
                                      label: Text(
                                        t.deadline,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                    ),
                                  Text(
                                    DateFormat('dd/MM HH:mm')
                                        .format(t.createdAt),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () => c.deleteTask(t.id),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
