import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/app_settings.dart';
import '../models/file_analysis.dart';
import '../models/reminder_item.dart';
import '../models/work_task.dart';
import '../services/ai_service.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'ai_chat_screen.dart';

class TasksScreen extends StatefulWidget {
  final AppController controller;

  const TasksScreen({super.key, required this.controller});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  String _filter = 'pending'; // pending | high | in_progress | done | cancelled | all
  String _reminderFilter = 'active'; // active | completed | cancelled | all
  TaskCategory? _categoryFilter; // null = tất cả danh mục
  final Set<String> _expandedTaskGroups = {};
  final Set<String> _expandedReminderGroups = {};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (widget.controller.currentTabIndex != 2 &&
        (_expandedTaskGroups.isNotEmpty || _expandedReminderGroups.isNotEmpty)) {
      _expandedTaskGroups.clear();
      _expandedReminderGroups.clear();
    }
  }

  Color _priorityColor(TaskPriority p) {
    switch (p) {
      case TaskPriority.high:
        return AppTheme.danger;
      case TaskPriority.medium:
        return AppTheme.warning;
      case TaskPriority.low:
        return AppTheme.success;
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
        return AppTheme.textSecondary;
      case TaskStatus.inProgress:
        return AppTheme.primaryAdaptive;
      case TaskStatus.done:
        return AppTheme.success;
      case TaskStatus.cancelled:
        return AppTheme.danger;
    }
  }

  TaskStatus _nextStatus(TaskStatus s) {
    switch (s) {
      case TaskStatus.todo:
        return TaskStatus.inProgress;
      case TaskStatus.inProgress:
        return TaskStatus.done;
      case TaskStatus.done:
      case TaskStatus.cancelled:
        return TaskStatus.todo;
    }
  }

  IconData _categoryIcon(TaskCategory cat) {
    switch (cat) {
      case TaskCategory.meeting:
        return Icons.groups_rounded;
      case TaskCategory.submission:
        return Icons.assignment_turned_in_rounded;
      case TaskCategory.teaching:
        return Icons.menu_book_rounded;
      case TaskCategory.homeroom:
        return Icons.school_rounded;
      case TaskCategory.admin:
        return Icons.folder_open_rounded;
    }
  }

  String _leadLabel(int mins) {
    if (mins <= 0) return 'Đúng giờ';
    if (mins == 1440) return 'Trước 1 ngày';
    if (mins >= 60 && mins % 60 == 0) return 'Trước ${mins ~/ 60} giờ';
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
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung chi tiết',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<TaskCategory>(
                  initialValue: category,
                  decoration: const InputDecoration(
                    labelText: 'Phân loại công việc',
                    isDense: true,
                  ),
                  items: TaskCategory.values
                      .map((cat) => DropdownMenuItem(
                            value: cat,
                            child: Text(cat.label),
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
                          isDense: true,
                        ),
                        items: TaskStatus.values
                            .map((st) => DropdownMenuItem(
                                  value: st,
                                  child: Text(st.label),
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
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: locationCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Địa điểm / Phòng họp / Link',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: assigneeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Người giao / Phụ trách',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: docsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Hồ sơ / Tài liệu cần chuẩn bị',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: sourceCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nguồn (Nhóm Zalo / Cá nhân)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú bổ sung',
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
        isCompleted: status == TaskStatus.done,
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
      text: existing?.spokenMessage ??
          (fromTask != null ? AiService.buildSpokenReminderForTask(fromTask) : ''),
    );
    final parsedTaskDt = fromTask != null
        ? AiService.tryParseFlexibleDateTime(fromTask.deadline)
        : null;
    var scheduledAt = existing?.scheduledAt ??
        parsedTaskDt ??
        DateTime.now().add(const Duration(hours: 1));
    var leadMinutes = existing?.leadMinutes ?? s.defaultLeadMinutes;
    var alertMode = existing?.alertMode ?? s.defaultReminderMode;
    var repeat = existing?.repeat ?? ReminderRepeat.once;
    var enabled = existing?.enabled ?? true;
    var isUrgent =
        existing?.isUrgent ?? (fromTask?.priority == TaskPriority.high);
    final sourceTarget =
        existing?.sourceTarget ?? fromTask?.sourceTarget ?? 'Thủ công';

    const leadPresets = [0, 5, 10, 15, 30, 45, 60, 120, 180, 720, 1440];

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
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú chi tiết',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today, size: 15),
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
                        icon: const Icon(Icons.access_time, size: 15),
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
                    labelText: 'Báo trước bao lâu',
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

  Widget _buildStatTile({
    required String label,
    required int count,
    required Color color,
    required IconData icon,
    required String filterKey,
  }) {
    final active = _filter == filterKey;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _filter = filterKey),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            color: active ? color : AppTheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? color : AppTheme.border,
              width: active ? 1.4 : 1,
            ),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 13, color: active ? Colors.white : color),
                  const SizedBox(width: 3),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: active ? Colors.white : AppTheme.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: active ? Colors.white : AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailLine(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: AppTheme.textSecondary),
          const SizedBox(width: 6),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppTheme.textPrimary,
                ),
                children: [
                  TextSpan(
                    text: '$label: ',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  TextSpan(text: value),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String confirmLabel,
    required Color confirmColor,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: confirmColor),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _confirmAndClearAllReminders(AppController c) async {
    if (c.reminders.isEmpty) return;
    final ok = await _confirmAction(
      title: 'Xóa toàn bộ nhắc nhở?',
      message:
          'Bạn có chắc chắn muốn xóa toàn bộ ${c.reminders.length} lịch hẹn & báo thức (kể cả đang chờ, đã xong và đã hủy) không? Hành động này không thể hoàn tác.',
      confirmLabel: 'Xóa toàn bộ',
      confirmColor: AppTheme.danger,
    );
    if (!ok || !mounted) return;
    await c.clearAllReminders();
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã xóa toàn bộ lịch hẹn & báo thức.')),
    );
  }

  void _showUndoSnackBar({
    required String message,
    required VoidCallback onUndo,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> ctrl;
    ctrl = messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        dismissDirection: DismissDirection.horizontal,
        content: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0).abs() > 80) {
              ctrl.close();
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(message),
          ),
        ),
        action: SnackBarAction(
          label: 'Hoàn tác',
          onPressed: onUndo,
        ),
      ),
    );
    Future.delayed(const Duration(seconds: 6), () {
      if (mounted) {
        try {
          ctrl.close();
        } catch (_) {}
      }
    });
  }

  void _setTaskStatusWithUndo(
    AppController c,
    WorkTask t,
    TaskStatus newStatus,
    String actionMsg,
  ) {
    final prevStatus = t.status;
    c.updateTaskStatus(t.id, newStatus);
    _showUndoSnackBar(
      message: actionMsg,
      onUndo: () => c.updateTaskStatus(t.id, prevStatus),
    );
  }

  Future<void> _confirmSetTaskStatus(
    AppController c,
    WorkTask t,
    TaskStatus newStatus,
  ) async {
    final isCancel = newStatus == TaskStatus.cancelled;
    final ok = await _confirmAction(
      title: isCancel ? 'Xác nhận hủy công việc?' : 'Xác nhận hoàn thành?',
      message: isCancel
          ? 'Bạn có chắc chắn muốn hủy công việc "${t.title}" không?'
          : 'Đánh dấu công việc "${t.title}" là đã hoàn thành?',
      confirmLabel: isCancel ? 'Xác nhận hủy' : 'Hoàn thành',
      confirmColor: isCancel ? AppTheme.danger : AppTheme.success,
    );
    if (!ok || !mounted) return;
    _setTaskStatusWithUndo(
      c,
      t,
      newStatus,
      isCancel
          ? 'Đã hủy công việc "${t.title}".'
          : 'Đã hoàn thành "${t.title}".',
    );
  }

  Future<void> _confirmSetReminderStatus(
    AppController c,
    ReminderItem r,
    ReminderStatus newStatus,
  ) async {
    final isCancel = newStatus == ReminderStatus.cancelled;
    final ok = await _confirmAction(
      title: isCancel ? 'Xác nhận hủy lịch hẹn?' : 'Xác nhận hoàn thành?',
      message: isCancel
          ? 'Bạn có chắc chắn muốn hủy lịch hẹn "${r.title}" không? Báo thức này sẽ được tắt.'
          : 'Đánh dấu lịch hẹn "${r.title}" là đã hoàn thành?',
      confirmLabel: isCancel ? 'Xác nhận hủy' : 'Hoàn thành',
      confirmColor: isCancel ? AppTheme.danger : AppTheme.success,
    );
    if (!ok || !mounted) return;
    final prevStatus = r.status;
    await c.updateReminderStatus(r.id, newStatus);
    if (!mounted) return;
    _showUndoSnackBar(
      message: isCancel
          ? 'Đã hủy lịch hẹn "${r.title}".'
          : 'Đã hoàn thành lịch hẹn "${r.title}".',
      onUndo: () => c.updateReminderStatus(r.id, prevStatus),
    );
  }

  Future<void> _confirmCancelGroupTasks(
    AppController c,
    String groupName,
    List<WorkTask> groupTasks,
  ) async {
    final openTasks = groupTasks.where((t) => !t.isClosed).toList();
    if (openTasks.isEmpty) return;
    final ok = await _confirmAction(
      title: 'Hủy tất cả công việc?',
      message:
          'Bạn có chắc chắn muốn hủy tất cả ${openTasks.length} công việc chưa xong trong mục "$groupName" không?',
      confirmLabel: 'Hủy tất cả',
      confirmColor: AppTheme.danger,
    );
    if (!ok || !mounted) return;
    for (final t in openTasks) {
      await c.updateTaskStatus(t.id, TaskStatus.cancelled);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Đã hủy ${openTasks.length} công việc trong mục "$groupName".',
        ),
      ),
    );
  }

  Future<void> _confirmCancelGroupReminders(
    AppController c,
    String groupName,
    List<ReminderItem> groupRems,
  ) async {
    final openRems = groupRems.where((r) => !r.isClosed).toList();
    if (openRems.isEmpty) return;
    final ok = await _confirmAction(
      title: 'Hủy tất cả lịch hẹn?',
      message:
          'Bạn có chắc chắn muốn hủy tất cả ${openRems.length} lịch hẹn đang mở trong mục "$groupName" không? Các báo thức này sẽ được tắt.',
      confirmLabel: 'Hủy tất cả',
      confirmColor: AppTheme.danger,
    );
    if (!ok || !mounted) return;
    for (final r in openRems) {
      await c.updateReminderStatus(r.id, ReminderStatus.cancelled);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Đã hủy ${openRems.length} lịch hẹn trong mục "$groupName".',
        ),
      ),
    );
  }

  Future<void> _showTaskDocSummarySheet(
    AppController c,
    WorkTask t,
    FileAnalysis? analysis, {
    String fallbackTitle = '',
    String fallbackText = '',
  }) async {
    final title = analysis?.fileName ??
        (fallbackTitle.isNotEmpty ? fallbackTitle : t.requiredDocs.trim());
    final summary = analysis?.summary.trim() ?? '';
    final keyPoints = analysis?.keyPoints ?? const <String>[];
    final extractedTasks = analysis?.extractedTasks ?? const <String>[];
    final fullText = (analysis?.extractedText.trim().isNotEmpty == true)
        ? analysis!.extractedText.trim()
        : fallbackText.trim();

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.68,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        builder: (ctx, scrollCtrl) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.description_rounded,
                      color: AppTheme.primaryAdaptive, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title.isNotEmpty ? title : 'Tài liệu đính kèm',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _openTaskDocumentAction(c, t, openSheetFallback: false);
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Mở tệp gốc',
                        style: TextStyle(fontSize: 12.5)),
                  ),
                  if (summary.isNotEmpty || keyPoints.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () {
                        final spoken = [
                          'Tóm tắt tài liệu $title.',
                          if (summary.isNotEmpty) summary,
                          if (keyPoints.isNotEmpty)
                            'Các ý chính: ${keyPoints.take(3).join(". ")}.',
                        ].join(' ');
                        c.speakText(spoken);
                      },
                      icon: const Icon(Icons.volume_up_rounded, size: 16),
                      label: const Text('Đọc tóm tắt',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  children: [
                    if (summary.isNotEmpty) ...[
                      Text(
                        'Tóm tắt nội dung',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: AppTheme.primaryAdaptive,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.softTint(const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: SelectableText(
                          summary,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (keyPoints.isNotEmpty) ...[
                      Text(
                        'Ý chính cần lưu ý',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: AppTheme.primaryAdaptive,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ...keyPoints.map((kp) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '• $kp',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          )),
                      const SizedBox(height: 12),
                    ],
                    if (extractedTasks.isNotEmpty) ...[
                      Text(
                        'Đầu việc liên quan',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: AppTheme.primaryAdaptive,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ...extractedTasks.map((tk) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '✓ $tk',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          )),
                      const SizedBox(height: 12),
                    ],
                    if (fullText.isNotEmpty) ...[
                      Text(
                        'Nội dung trích xuất',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        fullText,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                    if (summary.isEmpty &&
                        keyPoints.isEmpty &&
                        extractedTasks.isEmpty &&
                        fullText.isEmpty)
                      Text(
                        'Chưa có bản tóm tắt lưu sẵn cho tài liệu này. Hãy ấn "Mở tệp gốc" hoặc mở lại tệp trong tab Tệp / Zalo để AI phân tích.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openTaskDocumentAction(
    AppController c,
    WorkTask t, {
    bool openSheetFallback = true,
  }) async {
    final res = await c.openTaskDocument(t);
    if (!mounted) return;
    final st = res['status'] ?? 'unavailable';
    if (st == 'opened') return;
    if (st == 'downloading') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đang tải tài liệu "${res['title'] ?? t.requiredDocs}" từ Zalo...',
          ),
        ),
      );
      return;
    }
    if (st == 'opened_chat') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Chưa có bản lưu cục bộ — đã mở nhóm "${t.sourceTarget}" trên Zalo để bạn xem tệp.',
          ),
        ),
      );
      return;
    }
    if (st == 'view_text' && openSheetFallback) {
      final analysis = c.findFileAnalysisForTask(t);
      await _showTaskDocSummarySheet(
        c,
        t,
        analysis,
        fallbackTitle: res['title'] ?? '',
        fallbackText: res['text'] ?? '',
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Không mở được tệp gốc "${res['title'] ?? t.requiredDocs}". Hãy thử mở trong tab Tệp hoặc Zalo.',
        ),
      ),
    );
  }

  Widget _buildTaskDocSection(AppController c, WorkTask t) {
    final analysis = c.findFileAnalysisForTask(t);
    final docTitle = t.requiredDocs.trim().isNotEmpty
        ? t.requiredDocs.trim()
        : (analysis?.fileName ?? '');
    if (docTitle.isEmpty) return const SizedBox.shrink();
    final summary = analysis?.summary.trim() ?? '';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppTheme.softTint(const Color(0xFFEFF6FF)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppTheme.primaryAdaptive.withValues(alpha: 0.32),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _openTaskDocumentAction(c, t),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(Icons.description_rounded,
                    size: 16, color: AppTheme.primaryAdaptive),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    docTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryAdaptive,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.open_in_new_rounded,
                    size: 15, color: AppTheme.primaryAdaptive),
              ],
            ),
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              'Tóm tắt: $summary',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.38,
                color: AppTheme.textPrimary,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.primaryAdaptive,
                  side: BorderSide(
                    color: AppTheme.primaryAdaptive.withValues(alpha: 0.45),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _openTaskDocumentAction(c, t),
                icon: const Icon(Icons.visibility_outlined, size: 14),
                label: const Text('Mở tài liệu',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.onSoftTeal,
                  side: BorderSide(
                    color: AppTheme.onSoftTeal.withValues(alpha: 0.45),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _showTaskDocSummarySheet(c, t, analysis),
                icon: const Icon(Icons.summarize_outlined, size: 14),
                label: const Text('Xem tóm tắt',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTaskItemCard(AppController c, WorkTask t) {
    final prioColor = _priorityColor(t.priority);
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppTheme.softTint(const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: prioColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: t.isClosed
                            ? AppTheme.textSecondary
                            : AppTheme.textPrimary,
                        decoration:
                            t.isClosed ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    if (t.description.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 2),
                        child: Text(
                          t.description,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    if (t.deadline.isNotEmpty ||
                        t.location.isNotEmpty ||
                        t.assignee.isNotEmpty ||
                        t.notes.isNotEmpty)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (t.deadline.isNotEmpty)
                              _buildDetailLine(
                                  Icons.schedule_rounded, 'Hạn', t.deadline),
                            if (t.location.isNotEmpty)
                              _buildDetailLine(Icons.location_on_outlined,
                                  'Địa điểm', t.location),
                            if (t.assignee.isNotEmpty)
                              _buildDetailLine(Icons.person_outline_rounded,
                                  'Phụ trách', t.assignee),
                            if (t.notes.isNotEmpty)
                              _buildDetailLine(Icons.sticky_note_2_outlined,
                                  'Ghi chú', t.notes),
                          ],
                        ),
                      ),
                    _buildTaskDocSection(c, t),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AppTagPill(
                          label: _priorityLabel(t.priority),
                          color: prioColor,
                          filled: true,
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            final next = _nextStatus(t.status);
                            if (next == TaskStatus.done) {
                              _confirmSetTaskStatus(c, t, TaskStatus.done);
                            } else {
                              c.updateTaskStatus(t.id, next);
                            }
                          },
                          child: AppTagPill(
                            label: t.status.label,
                            color: _statusColor(t.status),
                            icon: Icons.sync_rounded,
                          ),
                        ),
                        AppTagPill(
                          label: t.category.shortLabel,
                          color: AppTheme.primaryAdaptive,
                          icon: _categoryIcon(t.category),
                        ),
                        if (c.isTaskNotificationMuted(t))
                          AppTagPill(
                            label: 'Đã tắt TB',
                            color: AppTheme.danger,
                            icon: Icons.notifications_off_rounded,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          DateFormat('dd/MM HH:mm').format(t.createdAt),
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        Builder(
                          builder: (btnCtx) {
                            final isMuted = c.isTaskNotificationMuted(t);
                            return IconButton(
                              tooltip: isMuted
                                  ? 'Đã tắt thông báo tin này (bấm để bật lại)'
                                  : 'Tắt thông báo cho tin này',
                              icon: Icon(
                                isMuted
                                    ? Icons.notifications_off_rounded
                                    : Icons.notifications_active_outlined,
                                size: 18,
                                color: isMuted ? AppTheme.danger : null,
                              ),
                              visualDensity: VisualDensity.compact,
                              onPressed: () async {
                                final mutedNow =
                                    await c.toggleTaskNotificationMuted(t);
                                if (!btnCtx.mounted) return;
                                ScaffoldMessenger.of(btnCtx).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      mutedNow
                                          ? '🔕 Đã tắt thông báo cho tin này'
                                          : '🔔 Đã bật lại thông báo cho tin này',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'Đọc công việc bằng giọng Việt',
                          icon: const Icon(Icons.volume_up_rounded, size: 18),
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              c.speakText(t.buildSpokenDescription()),
                        ),
                        IconButton(
                          tooltip: 'Đặt báo thức',
                          icon: const Icon(Icons.alarm_add_rounded, size: 18),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _openReminderEditor(fromTask: t),
                        ),
                        IconButton(
                          tooltip: 'Sửa chi tiết',
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _openTaskEditor(existing: t),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (!t.isClosed) ...[
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.danger,
                              side: BorderSide(
                                color: AppTheme.danger.withValues(alpha: 0.45),
                              ),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => _confirmSetTaskStatus(
                              c,
                              t,
                              TaskStatus.cancelled,
                            ),
                            icon: const Icon(Icons.cancel_outlined, size: 15),
                            label: const Text('Hủy',
                                style: TextStyle(fontSize: 12)),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  AppTheme.success.withValues(alpha: 0.14),
                              foregroundColor: AppTheme.success,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => _confirmSetTaskStatus(
                              c,
                              t,
                              TaskStatus.done,
                            ),
                            icon: const Icon(
                                Icons.check_circle_outline_rounded,
                                size: 15),
                            label: const Text('Hoàn thành',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ] else ...[
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.primaryAdaptive,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => _setTaskStatusWithUndo(
                              c,
                              t,
                              TaskStatus.todo,
                              'Đã mở lại "${t.title}".',
                            ),
                            icon: const Icon(Icons.restore_rounded, size: 15),
                            label: const Text('Mở lại',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTasksTab(BuildContext context) {
    final c = widget.controller;
    final urgentCount = c.tasks
        .where((t) => t.priority == TaskPriority.high && !t.isClosed)
        .length;
    final inProgressCount =
        c.tasks.where((t) => t.status == TaskStatus.inProgress).length;
    final pendingCount = c.tasks.where((t) => !t.isClosed).length;
    final doneCount = c.tasks.where((t) => t.status == TaskStatus.done).length;
    final cancelledCount =
        c.tasks.where((t) => t.status == TaskStatus.cancelled).length;

    final filtered = c.tasks.where((t) {
      if (_categoryFilter != null && t.category != _categoryFilter) {
        return false;
      }
      if (_filter == 'pending') return !t.isClosed;
      if (_filter == 'in_progress') return t.status == TaskStatus.inProgress;
      if (_filter == 'done') return t.status == TaskStatus.done;
      if (_filter == 'cancelled') return t.status == TaskStatus.cancelled;
      if (_filter == 'high') {
        return t.priority == TaskPriority.high && !t.isClosed;
      }
      return true;
    }).toList();

    final grouped = <String, List<WorkTask>>{};
    for (final t in filtered) {
      final key =
          t.sourceTarget.trim().isEmpty ? 'Thủ công' : t.sourceTarget.trim();
      grouped.putIfAbsent(key, () => []).add(t);
    }
    final groupKeys = grouped.keys.toList();

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Row(
              children: [
                _buildStatTile(
                  label: 'Gấp',
                  count: urgentCount,
                  color: AppTheme.danger,
                  icon: Icons.priority_high_rounded,
                  filterKey: 'high',
                ),
                const SizedBox(width: 5),
                _buildStatTile(
                  label: 'Đang làm',
                  count: inProgressCount,
                  color: AppTheme.primaryAdaptive,
                  icon: Icons.timelapse_rounded,
                  filterKey: 'in_progress',
                ),
                const SizedBox(width: 5),
                _buildStatTile(
                  label: 'Chưa xong',
                  count: pendingCount,
                  color: AppTheme.warning,
                  icon: Icons.pending_actions_rounded,
                  filterKey: 'pending',
                ),
                const SizedBox(width: 5),
                _buildStatTile(
                  label: 'Đã xong',
                  count: doneCount,
                  color: AppTheme.success,
                  icon: Icons.check_circle_rounded,
                  filterKey: 'done',
                ),
                const SizedBox(width: 5),
                _buildStatTile(
                  label: 'Đã hủy',
                  count: cancelledCount,
                  color: AppTheme.textSecondary,
                  icon: Icons.cancel_rounded,
                  filterKey: 'cancelled',
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('Tất cả'),
                  selected: _filter == 'all' && _categoryFilter == null,
                  onSelected: (_) => setState(() {
                    _filter = 'all';
                    _categoryFilter = null;
                  }),
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            avatar: const Icon(Icons.cancel_outlined,
                                size: 14, color: AppTheme.danger),
                            label: Text('Đã hủy ($cancelledCount)'),
                            selected: _filter == 'cancelled',
                            onSelected: (_) => setState(() => _filter =
                                _filter == 'cancelled' ? 'pending' : 'cancelled'),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                        ...TaskCategory.values.map((cat) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilterChip(
                                avatar: Icon(_categoryIcon(cat), size: 14),
                                label: Text(cat.shortLabel),
                                selected: _categoryFilter == cat,
                                onSelected: (_) => setState(() =>
                                    _categoryFilter =
                                        _categoryFilter == cat ? null : cat),
                                visualDensity: VisualDensity.compact,
                              ),
                            )),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: groupKeys.isEmpty
                ? AppEmptyState(
                    icon: Icons.task_alt_rounded,
                    title: 'Không có công việc nào ở mục này',
                    message:
                        'AI sẽ tự động tổng hợp công việc từ tin nhắn/file hữu ích theo từng nhóm, hoặc bạn có thể thêm thủ công ngay.',
                    action: FilledButton.icon(
                      onPressed: () => _openTaskEditor(),
                      icon: const Icon(Icons.add_task_rounded, size: 18),
                      label: const Text('Thêm công việc'),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 84),
                    itemCount: groupKeys.length,
                    itemBuilder: (context, gIdx) {
                      final groupName = groupKeys[gIdx];
                      final groupTasks = grouped[groupName]!;
                      final isExpanded =
                          _expandedTaskGroups.contains(groupName);
                      final gUrgent = groupTasks
                          .where((t) =>
                              t.priority == TaskPriority.high && !t.isClosed)
                          .length;

                      return Card(
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => setState(() {
                                if (isExpanded) {
                                  _expandedTaskGroups.remove(groupName);
                                } else {
                                  _expandedTaskGroups.add(groupName);
                                }
                              }),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 12, 12, 12),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: AppTheme.primarySoft,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        Icons.groups_rounded,
                                        color: AppTheme.primaryAdaptive,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            groupName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppTheme.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            '${groupTasks.length} công việc${gUrgent > 0 ? " • $gUrgent gấp" : ""}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: gUrgent > 0
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: gUrgent > 0
                                                  ? AppTheme.danger
                                                  : AppTheme.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (groupTasks.any((t) => !t.isClosed)) ...[
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: AppTheme.danger,
                                          side: BorderSide(
                                            color: AppTheme.danger
                                                .withValues(alpha: 0.45),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 4),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: () =>
                                            _confirmCancelGroupTasks(
                                          c,
                                          groupName,
                                          groupTasks,
                                        ),
                                        icon: const Icon(
                                            Icons.cancel_outlined,
                                            size: 13),
                                        label: const Text(
                                          'Hủy tất cả',
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Icon(
                                      isExpanded
                                          ? Icons.keyboard_arrow_up_rounded
                                          : Icons.keyboard_arrow_down_rounded,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (isExpanded)
                              ...groupTasks
                                  .map((t) => _buildTaskItemCard(c, t)),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openTaskEditor(),
        icon: const Icon(Icons.add_task_rounded),
        label: const Text('Thêm việc'),
      ),
    );
  }

  Widget _buildReminderItemCard(AppController c, ReminderItem r) {
    final isPast =
        r.repeat == ReminderRepeat.once && r.triggerAt.isBefore(DateTime.now());
    final accent = r.isUrgent
        ? AppTheme.danger
        : (r.enabled ? AppTheme.primaryAdaptive : AppTheme.textSecondary);

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.softTint(const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Text(
                      DateFormat('HH:mm').format(r.scheduledAt),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                    Text(
                      DateFormat('dd/MM').format(r.scheduledAt),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: isPast
                            ? AppTheme.textSecondary
                            : AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Báo lúc ${DateFormat('HH:mm dd/MM').format(r.triggerAt)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!r.isClosed)
                Switch(
                  value: r.enabled,
                  onChanged: (v) => c.toggleReminderEnabled(r.id, v),
                )
              else
                AppTagPill(
                  label: r.status.label,
                  color: r.status == ReminderStatus.completed
                      ? AppTheme.success
                      : AppTheme.danger,
                  filled: true,
                ),
            ],
          ),
          if (r.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              r.description,
              style: TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (r.isUrgent)
                const AppTagPill(
                  label: 'Gấp • Nhắc 3 lần',
                  color: AppTheme.danger,
                  icon: Icons.notifications_active_rounded,
                  filled: true,
                ),
              AppTagPill(
                label: r.alertMode.shortLabel,
                color: AppTheme.primaryAdaptive,
                icon: r.alertMode.usesVoice
                    ? Icons.record_voice_over_rounded
                    : Icons.alarm_rounded,
              ),
              AppTagPill(
                label: _leadLabel(r.leadMinutes),
                color: AppTheme.textSecondary,
              ),
              AppTagPill(
                label: r.repeat.displayName,
                color: AppTheme.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => c.testReminder(r),
                icon: const Icon(Icons.volume_up_rounded, size: 15),
                label: const Text('Thử', style: TextStyle(fontSize: 12)),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _openReminderEditor(existing: r),
                icon: const Icon(Icons.edit_rounded, size: 15),
                label: const Text('Sửa', style: TextStyle(fontSize: 12)),
              ),
              if (!r.isClosed) ...[
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.danger,
                    side: BorderSide(
                      color: AppTheme.danger.withValues(alpha: 0.45),
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => _confirmSetReminderStatus(
                    c,
                    r,
                    ReminderStatus.cancelled,
                  ),
                  icon: const Icon(Icons.cancel_outlined, size: 14),
                  label: const Text('Hủy', style: TextStyle(fontSize: 12)),
                ),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.success.withValues(alpha: 0.14),
                    foregroundColor: AppTheme.success,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => _confirmSetReminderStatus(
                    c,
                    r,
                    ReminderStatus.completed,
                  ),
                  icon: const Icon(Icons.check_circle_outline_rounded,
                      size: 14),
                  label: const Text('Hoàn thành',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ] else ...[
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primaryAdaptive,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () =>
                      c.updateReminderStatus(r.id, ReminderStatus.active),
                  icon: const Icon(Icons.restore_rounded, size: 14),
                  label: const Text('Mở lại', style: TextStyle(fontSize: 12)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRemindersTab(BuildContext context) {
    final c = widget.controller;
    final activeRemCount =
        c.reminders.where((r) => r.status == ReminderStatus.active).length;
    final doneRemCount =
        c.reminders.where((r) => r.status == ReminderStatus.completed).length;
    final cancelledRemCount =
        c.reminders.where((r) => r.status == ReminderStatus.cancelled).length;

    final items = c.reminders.where((r) {
      if (_reminderFilter == 'active') return r.status == ReminderStatus.active;
      if (_reminderFilter == 'completed') {
        return r.status == ReminderStatus.completed;
      }
      if (_reminderFilter == 'cancelled') {
        return r.status == ReminderStatus.cancelled;
      }
      return true;
    }).toList();

    final grouped = <String, List<ReminderItem>>{};
    for (final r in items) {
      final key =
          r.sourceTarget.trim().isEmpty ? 'Thủ công' : r.sourceTarget.trim();
      grouped.putIfAbsent(key, () => []).add(r);
    }
    final groupKeys = grouped.keys.toList();

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                FilterChip(
                  label: Text('Tất cả (${c.reminders.length})'),
                  selected: _reminderFilter == 'all',
                  onSelected: (_) => setState(() => _reminderFilter = 'all'),
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          label: Text('Đang chờ ($activeRemCount)'),
                          selected: _reminderFilter == 'active',
                          onSelected: (_) =>
                              setState(() => _reminderFilter = 'active'),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(width: 6),
                        FilterChip(
                          label: Text('Đã xong ($doneRemCount)'),
                          selected: _reminderFilter == 'completed',
                          onSelected: (_) =>
                              setState(() => _reminderFilter = 'completed'),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(width: 6),
                        FilterChip(
                          label: Text('Đã hủy ($cancelledRemCount)'),
                          selected: _reminderFilter == 'cancelled',
                          onSelected: (_) =>
                              setState(() => _reminderFilter = 'cancelled'),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  ),
                ),
                if (c.reminders.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Xóa toàn bộ nhắc nhở',
                    icon: const Icon(
                      Icons.delete_sweep_rounded,
                      color: AppTheme.danger,
                      size: 22,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _confirmAndClearAllReminders(c),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: groupKeys.isEmpty
          ? AppEmptyState(
              icon: Icons.alarm_on_rounded,
              title: 'Chưa có lịch hẹn hay báo thức nào',
              message:
                  'AI sẽ tự động phát hiện lịch họp, hạn nộp từ nhóm đánh dấu và gom theo từng nhóm tại đây.',
              action: FilledButton.icon(
                onPressed: () => _openReminderEditor(),
                icon: const Icon(Icons.add_alarm_rounded, size: 18),
                label: const Text('Thêm lịch nhắc'),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
              itemCount: groupKeys.length,
              itemBuilder: (context, gIdx) {
                final groupName = groupKeys[gIdx];
                final groupRems = grouped[groupName]!;
                final isExpanded =
                    _expandedReminderGroups.contains(groupName);
                final activeInGroup = groupRems.where((r) => r.enabled).length;

                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => setState(() {
                          if (isExpanded) {
                            _expandedReminderGroups.remove(groupName);
                          } else {
                            _expandedReminderGroups.add(groupName);
                          }
                        }),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: AppTheme.primarySoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.alarm_on_rounded,
                                  color: AppTheme.primaryAdaptive,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      groupName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '${groupRems.length} lịch hẹn • $activeInGroup đang bật',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (groupRems.any((r) => !r.isClosed)) ...[
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppTheme.danger,
                                    side: BorderSide(
                                      color: AppTheme.danger
                                          .withValues(alpha: 0.45),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () =>
                                      _confirmCancelGroupReminders(
                                    c,
                                    groupName,
                                    groupRems,
                                  ),
                                  icon: const Icon(Icons.cancel_outlined,
                                      size: 13),
                                  label: const Text(
                                    'Hủy tất cả',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              Icon(
                                isExpanded
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                color: AppTheme.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (isExpanded)
                        ...groupRems.map((r) => _buildReminderItemCard(c, r)),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openReminderEditor(),
        icon: const Icon(Icons.add_alarm_rounded),
        label: const Text('Thêm lịch nhắc'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final activeRemindersCount = c.reminders
        .where((r) => r.status == ReminderStatus.active && r.enabled)
        .length;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Công việc & Báo thức'),
          actions: [
            IconButton(
              tooltip: (_expandedTaskGroups.isEmpty &&
                      _expandedReminderGroups.isEmpty)
                  ? 'Mở tất cả các nhóm'
                  : 'Thu gọn tất cả các nhóm',
              icon: Icon(
                (_expandedTaskGroups.isEmpty &&
                        _expandedReminderGroups.isEmpty)
                    ? Icons.unfold_more_rounded
                    : Icons.unfold_less_rounded,
              ),
              onPressed: () => setState(() {
                if (_expandedTaskGroups.isNotEmpty ||
                    _expandedReminderGroups.isNotEmpty) {
                  _expandedTaskGroups.clear();
                  _expandedReminderGroups.clear();
                } else {
                  _expandedTaskGroups.addAll(
                    c.tasks.map((t) =>
                        t.sourceTarget.trim().isEmpty ? 'Thủ công' : t.sourceTarget.trim()),
                  );
                  _expandedReminderGroups.addAll(
                    c.reminders.map((r) =>
                        r.sourceTarget.trim().isEmpty ? 'Thủ công' : r.sourceTarget.trim()),
                  );
                }
              }),
            ),
            TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AiChatScreen(controller: c),
                ),
              ),
              icon: const Icon(Icons.auto_awesome_rounded, size: 17),
              label: const Text(
                'Hỏi AI',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
          bottom: TabBar(
            labelColor: AppTheme.primaryAdaptive,
            unselectedLabelColor: AppTheme.textSecondary,
            indicatorColor: AppTheme.primaryAdaptive,
            indicatorWeight: 2.5,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
            tabs: [
              Tab(
                  text:
                      'Công việc (${c.tasks.where((t) => !t.isClosed).length})'),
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
