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
  String _filter = 'pending'; // pending | high | in_progress | done | all
  TaskCategory? _categoryFilter; // null = tất cả danh mục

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

  Color _statusColor(TaskStatus s) {
    switch (s) {
      case TaskStatus.todo:
        return Colors.blueGrey.shade600;
      case TaskStatus.inProgress:
        return Colors.blue.shade700;
      case TaskStatus.done:
        return Colors.green.shade700;
    }
  }

  TaskStatus _nextStatus(TaskStatus s) {
    switch (s) {
      case TaskStatus.todo:
        return TaskStatus.inProgress;
      case TaskStatus.inProgress:
        return TaskStatus.done;
      case TaskStatus.done:
        return TaskStatus.todo;
    }
  }

  IconData _categoryIcon(TaskCategory cat) {
    switch (cat) {
      case TaskCategory.meeting:
        return Icons.groups_outlined;
      case TaskCategory.submission:
        return Icons.assignment_turned_in_outlined;
      case TaskCategory.teaching:
        return Icons.menu_book_outlined;
      case TaskCategory.homeroom:
        return Icons.school_outlined;
      case TaskCategory.admin:
        return Icons.folder_open_outlined;
    }
  }

  String _leadLabel(int mins) {
    if (mins <= 0) return 'Đúng giờ';
    if (mins == 60) return 'Trước 1 giờ';
    if (mins == 1440) return 'Trước 1 ngày';
    return 'Trước $mins phút';
  }

  Future<void> _openTaskEditor({WorkTask? existing}) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final sourceCtrl =
        TextEditingController(text: existing?.sourceTarget ?? 'Thủ công');
    final assigneeCtrl = TextEditingController(text: existing?.assignee ?? '');
    final deadlineCtrl = TextEditingController(text: existing?.deadline ?? '');
    final locationCtrl = TextEditingController(text: existing?.location ?? '');
    final docsCtrl = TextEditingController(text: existing?.requiredDocs ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    var category = existing?.category ?? TaskCategory.admin;
    var priority = existing?.priority ?? TaskPriority.medium;
    var status = existing?.status ?? TaskStatus.todo;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
              existing == null ? 'Thêm công việc mới' : 'Chỉnh sửa công việc'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên công việc *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung chi tiết',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<TaskCategory>(
                  initialValue: category,
                  decoration: const InputDecoration(
                    labelText: 'Phân loại công việc',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: TaskCategory.values
                      .map((cat) => DropdownMenuItem(
                            value: cat,
                            child: Text(cat.displayName),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => category = v);
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<TaskPriority>(
                        initialValue: priority,
                        decoration: const InputDecoration(
                          labelText: 'Mức độ',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: TaskPriority.values
                            .map((p) => DropdownMenuItem(
                                  value: p,
                                  child: Text(_priorityLabel(p)),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDlg(() => priority = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<TaskStatus>(
                        initialValue: status,
                        decoration: const InputDecoration(
                          labelText: 'Trạng thái',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: TaskStatus.values
                            .map((st) => DropdownMenuItem(
                                  value: st,
                                  child: Text(st.displayName),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDlg(() => status = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: deadlineCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Hạn hoàn thành (VD: 15:00 ngày 12/12)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: locationCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Địa điểm / Phòng họp / Link',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: assigneeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Người giao / Phụ trách',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: docsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Hồ sơ / Tài liệu cần chuẩn bị',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: sourceCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nguồn (Nhóm Zalo / Cá nhân)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú bổ sung',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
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
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && titleCtrl.text.trim().isNotEmpty) {
      final task = WorkTask(
        id: existing?.id ?? 'task_${DateTime.now().microsecondsSinceEpoch}',
        title: titleCtrl.text.trim(),
        description: descCtrl.text.trim(),
        sourceTarget: sourceCtrl.text.trim().isEmpty
            ? 'Thủ công'
            : sourceCtrl.text.trim(),
        assignee: assigneeCtrl.text.trim(),
        deadline: deadlineCtrl.text.trim(),
        location: locationCtrl.text.trim(),
        requiredDocs: docsCtrl.text.trim(),
        notes: notesCtrl.text.trim(),
        category: category,
        priority: priority,
        status: status,
        createdAt: existing?.createdAt ?? DateTime.now(),
      );
      await widget.controller.addOrUpdateTask(task);
    }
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
    var scheduledAt =
        existing?.scheduledAt ?? DateTime.now().add(const Duration(hours: 1));
    var leadMinutes = existing?.leadMinutes ?? s.defaultLeadMinutes;
    var alertMode = existing?.alertMode ?? s.defaultReminderMode;
    var repeat = existing?.repeat ?? ReminderRepeat.once;
    var enabled = existing?.enabled ?? true;
    var isUrgent = existing?.isUrgent ?? (fromTask?.priority == TaskPriority.high);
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
                  initialValue:
                      leadPresets.contains(leadMinutes) ? leadMinutes : 15,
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
                    labelText:
                        'Câu đọc giọng nói Tiếng Việt (để trống để tự tạo)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Việc gấp (nhắc 3 lần liên tiếp)'),
                  subtitle: Text(
                    'Cách nhau ${s.urgentRepeatIntervalMinutes} phút/lần',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: isUrgent,
                  onChanged: (v) => setDlg(() => isUrgent = v),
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
          ((id.hashCode.abs() % 200000) + 5000) * 4;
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
        isUrgent: isUrgent,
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

  Widget _buildStatTile(String label, int count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.28)),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: color),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailLine(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: Colors.grey.shade700),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$label: $value',
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTasksTab(BuildContext context) {
    final c = widget.controller;
    final urgentCount = c.tasks
        .where((t) => t.priority == TaskPriority.high && !t.isCompleted)
        .length;
    final inProgressCount =
        c.tasks.where((t) => t.status == TaskStatus.inProgress).length;
    final todoCount = c.tasks.where((t) => t.status == TaskStatus.todo).length;
    final doneCount = c.tasks.where((t) => t.status == TaskStatus.done).length;

    final filtered = c.tasks.where((t) {
      if (_categoryFilter != null && t.category != _categoryFilter) {
        return false;
      }
      if (_filter == 'pending') return !t.isCompleted;
      if (_filter == 'in_progress') return t.status == TaskStatus.inProgress;
      if (_filter == 'done') return t.isCompleted;
      if (_filter == 'high') {
        return t.priority == TaskPriority.high && !t.isCompleted;
      }
      return true;
    }).toList();

    return Scaffold(
      body: Column(
        children: [
          // Thanh thống kê nhanh
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                _buildStatTile('Việc gấp', urgentCount, Colors.red.shade600),
                const SizedBox(width: 6),
                _buildStatTile(
                    'Đang làm', inProgressCount, Colors.blue.shade700),
                const SizedBox(width: 6),
                _buildStatTile('Chưa làm', todoCount, Colors.orange.shade800),
                const SizedBox(width: 6),
                _buildStatTile('Đã xong', doneCount, Colors.green.shade700),
              ],
            ),
          ),
          // Thanh nghe tóm tắt giọng Việt nhanh
          if (c.lastSmartVoiceSummary.isNotEmpty || c.dailySummary.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              padding: const EdgeInsets.all(10),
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
                  Row(
                    children: [
                      const Icon(Icons.record_voice_over, size: 18),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'Tóm tắt thông minh AI',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => c.speakLatestVoiceSummary(),
                        icon: const Icon(Icons.volume_up, size: 16),
                        label: const Text('Nghe'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Dừng đọc',
                        icon: const Icon(Icons.stop_circle_outlined, size: 18),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => c.stopSpeaking(),
                      ),
                    ],
                  ),
                  Text(
                    c.lastSmartVoiceSummary.isNotEmpty
                        ? c.lastSmartVoiceSummary
                        : c.dailySummary,
                    style: const TextStyle(fontSize: 12.5, height: 1.4),
                  ),
                ],
              ),
            ),
          // Bộ lọc trạng thái / mức độ
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Chưa xong'),
                  selected: _filter == 'pending',
                  onSelected: (_) => setState(() => _filter = 'pending'),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('Việc gấp'),
                  selected: _filter == 'high',
                  onSelected: (_) => setState(() => _filter = 'high'),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('Đang làm'),
                  selected: _filter == 'in_progress',
                  onSelected: (_) => setState(() => _filter = 'in_progress'),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('Đã xong'),
                  selected: _filter == 'done',
                  onSelected: (_) => setState(() => _filter = 'done'),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('Tất cả'),
                  selected: _filter == 'all',
                  onSelected: (_) => setState(() => _filter = 'all'),
                ),
              ],
            ),
          ),
          // Bộ lọc danh mục công việc
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('Mọi loại'),
                  selected: _categoryFilter == null,
                  onSelected: (_) => setState(() => _categoryFilter = null),
                  visualDensity: VisualDensity.compact,
                ),
                ...TaskCategory.values.map((cat) => Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: FilterChip(
                        avatar: Icon(_categoryIcon(cat), size: 15),
                        label: Text(cat.shortLabel),
                        selected: _categoryFilter == cat,
                        onSelected: (_) => setState(() => _categoryFilter =
                            _categoryFilter == cat ? null : cat),
                        visualDensity: VisualDensity.compact,
                      ),
                    )),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Chưa có đầu việc nào ở mục này.\nAI sẽ tự tổng hợp từ tin nhắn/file hữu ích hoặc bạn bấm "Thêm việc" ở góc dưới.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 80),
                    itemCount: filtered.length,
                    itemBuilder: (context, idx) {
                      final t = filtered[idx];
                      return Card(
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Checkbox(
                                    value: t.isCompleted,
                                    visualDensity: VisualDensity.compact,
                                    onChanged: (_) =>
                                        c.toggleTaskCompleted(t.id),
                                  ),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        t.title,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14.5,
                                          decoration: t.isCompleted
                                              ? TextDecoration.lineThrough
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (t.description.isNotEmpty)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(8, 2, 4, 4),
                                  child: Text(
                                    t.description,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (t.deadline.isNotEmpty)
                                      _buildDetailLine(
                                        Icons.schedule,
                                        'Hạn',
                                        t.deadline,
                                      ),
                                    if (t.location.isNotEmpty)
                                      _buildDetailLine(
                                        Icons.location_on_outlined,
                                        'Địa điểm',
                                        t.location,
                                      ),
                                    if (t.assignee.isNotEmpty)
                                      _buildDetailLine(
                                        Icons.person_outline,
                                        'Phụ trách',
                                        t.assignee,
                                      ),
                                    if (t.requiredDocs.isNotEmpty)
                                      _buildDetailLine(
                                        Icons.folder_copy_outlined,
                                        'Hồ sơ / Tài liệu',
                                        t.requiredDocs,
                                      ),
                                    if (t.notes.isNotEmpty)
                                      _buildDetailLine(
                                        Icons.sticky_note_2_outlined,
                                        'Ghi chú',
                                        t.notes,
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Chip(
                                    label: Text(
                                      _priorityLabel(t.priority),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.white,
                                      ),
                                    ),
                                    backgroundColor: _priorityColor(t.priority),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                  ),
                                  ActionChip(
                                    label: Text(
                                      t.status.displayName,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: _statusColor(t.status),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    side: BorderSide(
                                        color: _statusColor(t.status)),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    onPressed: () => c.updateTaskStatus(
                                      t.id,
                                      _nextStatus(t.status),
                                    ),
                                  ),
                                  Chip(
                                    avatar: Icon(_categoryIcon(t.category),
                                        size: 14),
                                    label: Text(
                                      t.category.shortLabel,
                                      style: const TextStyle(fontSize: 11),
                                    ),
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
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    DateFormat('dd/MM HH:mm')
                                        .format(t.createdAt),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    tooltip: 'Đọc công việc bằng giọng Việt',
                                    icon: const Icon(Icons.volume_up_outlined,
                                        size: 19),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => c.speakText(
                                        t.buildSpokenDescription()),
                                  ),
                                  IconButton(
                                    tooltip: 'Đặt báo thức cho việc này',
                                    icon: const Icon(Icons.alarm_add, size: 19),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () =>
                                        _openReminderEditor(fromTask: t),
                                  ),
                                  IconButton(
                                    tooltip: 'Sửa chi tiết',
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 19),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () =>
                                        _openTaskEditor(existing: t),
                                  ),
                                  IconButton(
                                    tooltip: 'Xóa',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 19),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => c.deleteTask(t.id),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openTaskEditor(),
        icon: const Icon(Icons.add_task),
        label: const Text('Thêm việc'),
      ),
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
                              color: r.isUrgent
                                  ? Colors.red.shade600
                                  : (r.enabled
                                      ? Theme.of(context).colorScheme.primary
                                      : Colors.grey),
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
                          Text(r.description,
                              style: const TextStyle(fontSize: 13)),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (r.isUrgent)
                              Chip(
                                label: const Text(
                                  'Gấp • Nhắc 3 lần',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.white,
                                  ),
                                ),
                                backgroundColor: Colors.red.shade600,
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                              ),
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
            IconButton(
              tooltip: 'Nghe tóm tắt thông minh bằng giọng Việt',
              icon: const Icon(Icons.record_voice_over),
              onPressed: () => c.speakLatestVoiceSummary(),
            ),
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
              Tab(
                  text:
                      'Công việc (${c.tasks.where((t) => !t.isCompleted).length})'),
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
