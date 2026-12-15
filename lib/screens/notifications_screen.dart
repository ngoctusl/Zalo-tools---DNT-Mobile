import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/app_notification_log.dart';
import '../services/reminder_service.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

class NotificationsScreen extends StatefulWidget {
  final AppController controller;

  const NotificationsScreen({super.key, required this.controller});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String _filter = 'all'; // all | autoReply | error

  Future<void> _confirmClear() async {
    final onlyType = _filter == 'error'
        ? AppNotificationType.error
        : (_filter == 'autoReply' ? AppNotificationType.autoReply : null);
    final label = onlyType == AppNotificationType.error
        ? 'tất cả thông báo lỗi'
        : (onlyType == AppNotificationType.autoReply
            ? 'tất cả lịch sử tin đã trả lời'
            : 'toàn bộ thông báo');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa lịch sử thông báo'),
        content: Text('Bạn có chắc muốn xóa $label không?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.clearNotificationLogs(onlyType: onlyType);
    }
  }

  void _copyText(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final allLogs = c.notificationLogs;
    final replyCount = allLogs
        .where((n) => n.type == AppNotificationType.autoReply)
        .length;
    final errorCount =
        allLogs.where((n) => n.type == AppNotificationType.error).length;

    final filtered = allLogs.where((n) {
      if (_filter == 'autoReply') {
        return n.type == AppNotificationType.autoReply;
      }
      if (_filter == 'error') {
        return n.type == AppNotificationType.error;
      }
      return true;
    }).toList();

    final dateFmt = DateFormat('HH:mm dd/MM');

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Thông báo & Nhật ký'),
            Text(
              '$replyCount tin đã trả lời • $errorCount thông báo lỗi',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          if (c.unreadNotificationCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.tonalIcon(
                onPressed: () async {
                  await c.markAllNotificationsRead();
                  await ReminderService.instance.acknowledgeNotification();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Đã xác nhận đọc toàn bộ thông báo.'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primarySoft,
                  foregroundColor: AppTheme.primaryAdaptive,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 34),
                ),
                icon: const Icon(Icons.done_all_rounded, size: 16),
                label: const Text('Đã đọc', style: TextStyle(fontSize: 12)),
              ),
            ),
          if (filtered.isNotEmpty)
            IconButton(
              tooltip: 'Xóa lịch sử',
              icon: const Icon(Icons.delete_sweep_rounded),
              onPressed: _confirmClear,
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: AppTheme.border),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: 'all',
                    label: Text('Tất cả (${allLogs.length})',
                        style: const TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: 'autoReply',
                    icon: const Icon(Icons.mark_chat_read_rounded, size: 15),
                    label: Text('Đã trả lời ($replyCount)',
                        style: const TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: 'error',
                    icon: const Icon(Icons.error_outline_rounded, size: 15),
                    label: Text('Lỗi ($errorCount)',
                        style: const TextStyle(fontSize: 12)),
                  ),
                ],
                selected: {_filter},
                onSelectionChanged: (sel) {
                  if (sel.isNotEmpty) {
                    setState(() => _filter = sel.first);
                  }
                },
              ),
            ),
          ),
          if (filtered.isEmpty)
            Expanded(
              child: AppEmptyState(
                icon: _filter == 'error'
                    ? Icons.check_circle_outline_rounded
                    : Icons.notifications_none_rounded,
                title: _filter == 'error'
                    ? 'Không có thông báo lỗi nào'
                    : (_filter == 'autoReply'
                        ? 'Chưa có tin nhắn nào được tự trả lời'
                        : 'Chưa có thông báo nào'),
                message: _filter == 'error'
                    ? 'Hệ thống đang hoạt động ổn định. Mọi lỗi kết nối, tải file hoặc AI sẽ được ghi nhận tại đây.'
                    : 'Lịch sử các tin nhắn AI đã tự động trả lời và các thông báo lỗi sẽ xuất hiện đầy đủ tại đây.',
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final item = filtered[index];
                  final isError = item.type == AppNotificationType.error;
                  final accent =
                      isError ? AppTheme.danger : const Color(0xFF0F766E);
                  final softBg = isError
                      ? AppTheme.softTint(const Color(0xFFFEF2F2))
                      : AppTheme.softTint(const Color(0xFFF0FDFA));
                  final borderCol = isError
                      ? AppTheme.softTint(const Color(0xFFFECACA))
                      : const Color(0xFF99F6E4);

                  final jumpSnippets = <String>[
                    if (item.triggerSummary.trim().isNotEmpty)
                      item.triggerSummary.trim(),
                    if (!isError && item.content.trim().isNotEmpty)
                      item.content.trim(),
                  ];
                  void openInWeb() {
                    if (item.targetName.trim().isEmpty) return;
                    c.openTargetInWebView(
                      item.targetName,
                      highlightSnippets: jumpSnippets,
                    );
                  }

                  return Card(
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: item.isRead
                            ? AppTheme.border
                            : accent.withValues(alpha: 0.45),
                        width: item.isRead ? 1 : 1.3,
                      ),
                    ),
                    child: InkWell(
                      onTap: item.targetName.trim().isNotEmpty ? openInWeb : null,
                      child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: softBg,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: borderCol),
                                ),
                                child: Icon(
                                  isError
                                      ? Icons.error_rounded
                                      : Icons.mark_chat_read_rounded,
                                  color: accent,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.targetName.isNotEmpty
                                          ? item.targetName
                                          : item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        AppTagPill(
                                          label: isError
                                              ? item.title
                                              : 'AI đã trả lời',
                                          color: accent,
                                          icon: isError
                                              ? Icons.warning_amber_rounded
                                              : Icons.auto_awesome_rounded,
                                        ),
                                        if (item.usedApiName.isNotEmpty)
                                          AppTagPill(
                                            label: item.usedApiName,
                                            color: AppTheme.primaryAdaptive,
                                          ),
                                        Text(
                                          dateFmt.format(item.createdAt),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Xóa mục này',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                color: AppTheme.textSecondary,
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    c.deleteNotificationLog(item.id),
                              ),
                            ],
                          ),
                          if (item.triggerSummary.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.softTint(const Color(0xFFF8FAFC)),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: Text(
                                'Tin nhận: ${item.triggerSummary}',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: softBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: borderCol),
                            ),
                            child: Text(
                              isError ? item.content : 'Đã gửi: ${item.content}',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                fontWeight: isError
                                    ? FontWeight.w500
                                    : FontWeight.w600,
                                color: isError
                                    ? AppTheme.onSoftDanger
                                    : AppTheme.onSoftTeal,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton.icon(
                                onPressed: () => _copyText(
                                  item.content,
                                  isError
                                      ? 'Đã sao chép nội dung lỗi.'
                                      : 'Đã sao chép tin nhắn đã trả lời.',
                                ),
                                icon: const Icon(Icons.copy_rounded, size: 15),
                                label: const Text(
                                  'Sao chép',
                                  style: TextStyle(fontSize: 12),
                                ),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                              if (item.targetName.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                FilledButton.tonalIcon(
                                  onPressed: openInWeb,
                                  icon: const Icon(Icons.my_location_rounded,
                                      size: 14),
                                  label: const Text(
                                    'Xem trên Web',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppTheme.primarySoft,
                                    foregroundColor: AppTheme.primaryAdaptive,
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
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
