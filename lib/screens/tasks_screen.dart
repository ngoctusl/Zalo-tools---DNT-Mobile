import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/app_settings.dart';
import '../models/reminder_item.dart';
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

  String _leadLabel(int mins) {
    if (mins <= 0) return 'Đúng giờ';
    if (mins == 60) return 'Trước 1 giờ';
    if (mins == 1440) return 'Trước 1 ngày';
    return 'Trước $mins phút';
  }

  Future<void> _openReminderEditor({
    ReminderItem? existing,
    WorkTask? fromTask,
  }) async {
    final s = widget.controller.settings;
    final titleCtrl = TextEditingController(
      text: existing?.title ?? fromTask?.title ?? '',
    );
    final descCtrl = TextEditingController(
      text: existing?.description ?? fromTask?.description ?? '',
    );
    final spokenCtrl = TextEditingController(
      text: existing?.spokenMessage ?? '',
    );
    var scheduledAt = existing?.scheduledAt ??
        DateTime.now().add(const Duration(hours: 1));
    var leadMinutes = existing?.leadMinutes ?? s.defaultLeadMinutes;
    var alertMode = existing?.alertMode ?? s.defaultReminderMode;
    var repeat = existing?.repeat ?? ReminderRepeat.once;
    var enabled = existing?.enabled ?? true;
    final sourceTarget =
        existing?.sourceTarget ?? fromTask?.sourceTarget ?? 'Thủ công';

    const leadPresets = [0, 5, 10, 15, 30, 60, 1440];

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null
              ? 'Đặt lịch nhắc & báo thức'
              : 'Chỉnh sửa lịch nhắc'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên công việc / lịch hẹn',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú chi tiết',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today, size: 16),
                        label: Text(
                          DateFormat('dd/MM/yyyy').format(scheduledAt),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: scheduledAt,
                            firstDate: DateTime.now()
                                .subtract(const Duration(days: 1)),
                            lastDate:
                                DateTime.now().add(const Duration(days: 730)),
                          );
                          if (picked != null) {
                            setDlg(() {
                              scheduledAt = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                scheduledAt.hour,
                                scheduledAt.minute,
                              );
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.access_time, size: 16),
                        label: Text(DateFormat('HH:mm').format(scheduledAt)),
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: ctx,
                            initialTime: TimeOfDay.fromDateTime(scheduledAt),
                          );
                          if (picked != null) {
                            setDlg(() {
                              scheduledAt = DateTime(
                                scheduledAt.year,
                                scheduledAt.month,
                                scheduledAt.day,
                                picked.hour,
                                picked.minute,
                              );
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: leadPresets.contains(leadMinutes)
                      ? leadMinutes
                      : 15,
                  decoration: const InputDecoration(
                    labelText: 'Thời điểm nhắc trước',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: leadPresets
                      .map((m) => DropdownMenuItem(
                            value: m,
                            child: Text(_leadLabel(m)),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => leadMinutes = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<ReminderAlertMode>(
                  initialValue: alertMode,
                  decoration: const InputDecoration(
                    labelText: 'Cách nhắc nhở / báo thức',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: ReminderAlertMode.values
                      .map((m) => DropdownMenuItem(
                            value: m,
                            child: Text(m.displayName),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => alertMode = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<ReminderRepeat>(
                  initialValue: repeat,
                  decoration: const InputDecoration(
                    labelText: 'Lặp lại',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: ReminderRepeat.values
                      .map((r) => DropdownMenuItem(
                            value: r,
                            child: Text(r.displayName),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => repeat = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: spokenCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Câu đọc giọng nói Tiếng Việt (để trống để tự tạo)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bật báo thức này'),
                  value: enabled,
                  onChanged: (v) => setDlg(() => enabled = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Lưu lịch'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && titleCtrl.text.trim().isNotEmpty) {
      final id = existing?.id ??
          'rem_${DateTime.now().microsecondsSinceEpoch}_${titleCtrl.text.hashCode.abs()}';
      final notifId = existing?.notificationId ??
          (id.hashCode.abs() % 800000) + 20000;
      final item = ReminderItem(
        id: id,
        notificationId: notifId,
        title: titleCtrl.text.trim(),
        description: descCtrl.text.trim(),
        sourceTarget: sourceTarget,
        sender: existing?.sender ?? fromTask?.assignee ?? '',
        scheduledAt: scheduledAt,
        leadMinutes: leadMinutes,
        alertMode: alertMode,
        repeat: repeat,
        spokenMessage: spokenCtrl.text.trim(),
        enabled: enabled,
        isAutoExtracted: existing?.isAutoExtracted ?? false,
        createdAt: existing?.createdAt ?? DateTime.now(),
      );
      await widget.controller.addOrUpdateReminder(item);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đã đặt lịch "${item.title}" lúc ${DateFormat('HH:mm dd/MM').format(item.triggerAt)} (${item.alertMode.shortLabel}).',
            ),
          ),
        );
      }
    }
  }

  Widget _buildTasksTab(BuildContext context) {
    final c = widget.controller;
    final filtered = c.tasks.where((t) {
      if (_filter == 'pending') return !t.isCompleted;
      if (_filter == 'done') return t.isCompleted;
      if (_filter == 'high') {
        return t.priority == TaskPriority.high && !t.isCompleted;
      }
      return true;
    }).toList();

    return Column(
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
                                    avatar:
                                        const Icon(Icons.schedule, size: 14),
                                    label: Text(
                                      t.deadline,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                  ),
                                Text(
                                  DateFormat('dd/MM HH:mm').format(t.createdAt),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Đặt báo thức cho việc này',
                              icon: const Icon(Icons.alarm_add, size: 20),
                              onPressed: () =>
                                  _openReminderEditor(fromTask: t),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 20),
                              onPressed: () => c.deleteTask(t.id),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRemindersTab(BuildContext context) {
    final c = widget.controller;
    final items = c.reminders;

    return Scaffold(
      body: items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.alarm_on_outlined,
                        size: 56, color: Colors.grey),
                    const SizedBox(height: 12),
                    const Text(
                      'Chưa có lịch hẹn hay báo thức nào.\nAI sẽ tự động phát hiện lịch họp / hạn nộp trong nhóm đánh dấu, hoặc bạn có thể thêm thủ công.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _openReminderEditor(),
                      icon: const Icon(Icons.add_alarm),
                      label: const Text('Thêm lịch nhắc'),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 80),
              itemCount: items.length,
              itemBuilder: (context, idx) {
                final r = items[idx];
                final isPast = r.repeat == ReminderRepeat.once &&
                    r.triggerAt.isBefore(DateTime.now());
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              r.alertMode.usesVoice
                                  ? Icons.record_voice_over
                                  : Icons.alarm,
                              color: r.enabled
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.grey,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.title,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: isPast ? Colors.grey : null,
                                    ),
                                  ),
                                  Text(
                                    'Lịch: ${DateFormat('HH:mm dd/MM/yyyy').format(r.scheduledAt)} • Báo lúc ${DateFormat('HH:mm dd/MM').format(r.triggerAt)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: r.enabled,
                              onChanged: (v) =>
                                  c.toggleReminderEnabled(r.id, v),
                            ),
                          ],
                        ),
                        if (r.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(r.description, style: const TextStyle(fontSize: 13)),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Chip(
                              label: Text(r.alertMode.shortLabel,
                                  style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                            ),
                            Chip(
                              label: Text(_leadLabel(r.leadMinutes),
                                  style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                            ),
                            Chip(
                              label: Text(r.repeat.displayName,
                                  style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                            ),
                            Chip(
                              label: Text(
                                r.isAutoExtracted
                                    ? 'AI • ${r.sourceTarget}'
                                    : r.sourceTarget,
                                style: const TextStyle(fontSize: 11),
                              ),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: () => c.testReminder(r),
                              icon: const Icon(Icons.volume_up, size: 16),
                              label: const Text('Thử ngay'),
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  _openReminderEditor(existing: r),
                              icon: const Icon(Icons.edit, size: 16),
                              label: const Text('Sửa'),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 20),
                              onPressed: () => c.deleteReminder(r.id),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openReminderEditor(),
        icon: const Icon(Icons.add_alarm),
        label: const Text('Thêm lịch nhắc'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final activeRemindersCount = c.reminders.where((r) => r.enabled).length;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Công việc & Báo thức'),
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
          bottom: TabBar(
            tabs: [
              Tab(text: 'Công việc (${c.tasks.where((t) => !t.isCompleted).length})'),
              Tab(text: 'Lịch hẹn & Báo thức ($activeRemindersCount)'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildTasksTab(context),
            _buildRemindersTab(context),
          ],
        ),
      ),
    );
  }
}
