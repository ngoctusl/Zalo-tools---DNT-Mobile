import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../services/message_filter_service.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

class FilesScreen extends StatefulWidget {
  final AppController controller;

  const FilesScreen({super.key, required this.controller});

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  static const _fileChannel = MethodChannel('zalo_tools_dnt/file_picker');
  int _segment = 0; // 0 = Files, 1 = Messages

  Color _fileBadgeColor(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return const Color(0xFFDC2626);
    if (lower.endsWith('.doc') || lower.endsWith('.docx')) {
      return const Color(0xFF2563EB);
    }
    if (lower.endsWith('.xls') ||
        lower.endsWith('.xlsx') ||
        lower.endsWith('.csv')) {
      return const Color(0xFF16A34A);
    }
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp')) {
      return const Color(0xFF7C3AED);
    }
    return AppTheme.primary;
  }

  IconData _fileBadgeIcon(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return Icons.picture_as_pdf_rounded;
    if (lower.endsWith('.xls') ||
        lower.endsWith('.xlsx') ||
        lower.endsWith('.csv')) {
      return Icons.table_chart_rounded;
    }
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp')) {
      return Icons.image_rounded;
    }
    return Icons.description_rounded;
  }

  Future<void> _pickAndAnalyzeLocalFile() async {
    try {
      final res =
          await _fileChannel.invokeMapMethod<String, dynamic>('pickFile');
      if (res == null) return;
      final name = (res['name'] as String?)?.trim();
      final bytes = res['bytes'] as Uint8List?;
      if (name == null || name.isEmpty || bytes == null || bytes.isEmpty) {
        return;
      }

      await widget.controller.analyzeFileBytes(
        fileName: name,
        bytes: bytes,
        targetName: 'Phân tích thủ công',
        sender: 'Bạn',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không chọn được file: $e')),
        );
      }
    }
  }

  Future<void> _confirmClearMessages() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa danh sách tin nhắn?'),
        content: const Text(
          'Toàn bộ tin nhắn đã lưu ở mục này sẽ bị xóa. Công việc và lịch hẹn đã trích xuất vẫn được giữ nguyên.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa hết'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.clearAllMessages();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Phân tích File & Tin nhắn'),
        actions: [
          if (_segment == 1 && c.messages.isNotEmpty) ...[
            IconButton(
              tooltip: 'Lọc lại & dọn tin rác',
              icon: const Icon(Icons.cleaning_services_rounded),
              onPressed: () async {
                final removed = await c.cleanAndFilterMessages();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        removed > 0
                            ? 'Đã dọn $removed tin rác / trùng lặp.'
                            : 'Tất cả tin nhắn hiện tại đều gọn gàng và hữu ích.',
                      ),
                    ),
                  );
                }
              },
            ),
            IconButton(
              tooltip: 'Xóa tất cả tin nhắn đã lưu',
              icon: const Icon(Icons.delete_sweep_rounded),
              onPressed: _confirmClearMessages,
            ),
          ],
          IconButton(
            tooltip: 'Chọn file từ điện thoại để AI phân tích',
            icon: const Icon(Icons.upload_file_rounded),
            onPressed: c.isAnalyzing ? null : _pickAndAnalyzeLocalFile,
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
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  _buildSegmentTab(
                    index: 0,
                    icon: Icons.description_rounded,
                    label: 'Tài liệu (${c.fileAnalyses.length})',
                  ),
                  _buildSegmentTab(
                    index: 1,
                    icon: Icons.forum_rounded,
                    label: 'Tin hữu ích (${c.messages.length})',
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _segment == 0 ? _buildFilesList(c) : _buildMessagesList(c),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentTab({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final selected = _segment == index;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _segment = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : AppTheme.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilesList(AppController c) {
    if (c.fileAnalyses.isEmpty) {
      return AppEmptyState(
        icon: Icons.insert_drive_file_rounded,
        title: 'Chưa có tài liệu nào được phân tích',
        message:
            'Khi nhóm theo dõi gửi PDF, Word, Excel hoặc Ảnh, AI sẽ tự động đọc và tóm tắt nội dung tại đây.',
        action: FilledButton.icon(
          onPressed: _pickAndAnalyzeLocalFile,
          icon: const Icon(Icons.upload_file_rounded, size: 18),
          label: const Text('Chọn file từ máy để phân tích'),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
      itemCount: c.fileAnalyses.length,
      itemBuilder: (context, idx) {
        final f = c.fileAnalyses[idx];
        final badgeColor = _fileBadgeColor(f.fileName);
        return Card(
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(_fileBadgeIcon(f.fileName),
                    color: badgeColor, size: 22),
              ),
              title: Text(
                f.fileName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppTheme.textPrimary,
                ),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${f.sourceTarget} • ${DateFormat('dd/MM HH:mm').format(f.analyzedAt)}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Tóm tắt nội dung',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          f.summary,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        if (f.keyPoints.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          const Text(
                            'Ý chính',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          ...f.keyPoints.map((kp) => Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '• $kp',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    height: 1.4,
                                  ),
                                ),
                              )),
                        ],
                        if (f.extractedTasks.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          const Text(
                            'Công việc trích xuất',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: AppTheme.success,
                            ),
                          ),
                          ...f.extractedTasks.map((t) => Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '✓ $t',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppTheme.success,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              )),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMessagesList(AppController c) {
    if (c.messages.isEmpty) {
      return const AppEmptyState(
        icon: Icons.mark_chat_read_rounded,
        title: 'Chưa có tin nhắn hữu ích nào',
        message:
            'App tự động lọc bỏ tin nhắn rác/biểu cảm và chỉ giữ lại thông báo, công việc, lịch họp, file đính kèm và đường link.',
      );
    }

    final reversed = c.messages.reversed.toList();
    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.primarySoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Row(
            children: [
              Icon(Icons.verified_rounded, size: 16, color: AppTheme.primary),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Chỉ lưu thông tin hữu ích: công việc, lịch hẹn, thông báo, file & link.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
            itemCount: reversed.length,
            itemBuilder: (context, idx) {
              final rawMsg = reversed[idx];
              final m = MessageFilterService.sanitizeMessage(rawMsg);
              final timeText = m.timeLabel.isNotEmpty
                  ? m.timeLabel
                  : DateFormat('HH:mm').format(m.capturedAt);
              final initial = m.sender.isNotEmpty
                  ? m.sender.trim().substring(0, 1).toUpperCase()
                  : 'Z';

              return Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          CircleAvatar(
                            radius: 17,
                            backgroundColor: AppTheme.primarySoft,
                            child: Text(
                              initial,
                              style: const TextStyle(
                                color: AppTheme.primary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.sender,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                if (m.targetName.isNotEmpty)
                                  Text(
                                    m.targetName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              timeText,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppTheme.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Xóa tin này',
                            icon: const Icon(Icons.close_rounded,
                                size: 17, color: AppTheme.textSecondary),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            onPressed: () => c.deleteMessage(rawMsg.id),
                          ),
                        ],
                      ),
                      if (m.text.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: Text(
                            m.text,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                      ],
                      if (m.attachments.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: m.attachments.map((a) {
                            final fColor = _fileBadgeColor(a.name);
                            return Container(
                              constraints: const BoxConstraints(maxWidth: 280),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: fColor.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: fColor.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(_fileBadgeIcon(a.name),
                                      size: 16, color: fColor),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      a.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ],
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
}
