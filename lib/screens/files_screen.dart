import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../services/message_filter_service.dart';
import '../state/app_controller.dart';

class FilesScreen extends StatefulWidget {
  final AppController controller;

  const FilesScreen({super.key, required this.controller});

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  static const _fileChannel = MethodChannel('zalo_tools_dnt/file_picker');
  int _segment = 0; // 0 = Files, 1 = Messages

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
              icon: const Icon(Icons.cleaning_services_outlined),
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
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _confirmClearMessages,
            ),
          ],
          IconButton(
            tooltip: 'Chọn file từ điện thoại để AI phân tích',
            icon: const Icon(Icons.upload_file),
            onPressed: c.isAnalyzing ? null : _pickAndAnalyzeLocalFile,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: SegmentedButton<int>(
              segments: [
                ButtonSegment(
                  value: 0,
                  icon: const Icon(Icons.description_outlined),
                  label: Text('File (${c.fileAnalyses.length})'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: const Icon(Icons.forum_outlined),
                  label: Text('Tin nhắn (${c.messages.length})'),
                ),
              ],
              selected: {_segment},
              onSelectionChanged: (val) => setState(() => _segment = val.first),
            ),
          ),
          Expanded(
            child: _segment == 0 ? _buildFilesList(c) : _buildMessagesList(c),
          ),
        ],
      ),
    );
  }

  Widget _buildFilesList(AppController c) {
    if (c.fileAnalyses.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.insert_drive_file_outlined,
                  size: 52, color: Colors.grey),
              const SizedBox(height: 12),
              const Text(
                'Chưa có file nào được phân tích.\nKhi nhóm theo dõi gửi PDF, Word, Excel hoặc Ảnh, app sẽ tự động đọc và tóm tắt tại đây.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _pickAndAnalyzeLocalFile,
                icon: const Icon(Icons.upload_file),
                label: const Text('Thử phân tích file từ máy'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: c.fileAnalyses.length,
      itemBuilder: (context, idx) {
        final f = c.fileAnalyses[idx];
        return Card(
          margin: const EdgeInsets.symmetric(vertical: 5),
          child: ExpansionTile(
            leading: const Icon(Icons.description, color: Color(0xFF0068FF)),
            title: Text(
              f.fileName,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              '${f.sourceTarget} • ${DateFormat('dd/MM HH:mm').format(f.analyzedAt)}',
              style: const TextStyle(fontSize: 12),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Tóm tắt:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(f.summary),
                    if (f.keyPoints.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text('Ý chính:',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      ...f.keyPoints.map((kp) => Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text('• $kp'),
                          )),
                    ],
                    if (f.extractedTasks.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text('Công việc trích xuất:',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      ...f.extractedTasks.map((t) => Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text('✓ $t',
                                style: const TextStyle(color: Colors.teal)),
                          )),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMessagesList(AppController c) {
    if (c.messages.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Chưa có tin nhắn hữu ích nào được lưu.\nApp sẽ tự động lọc bỏ tin nhắn rác/cảm xúc và chỉ giữ lại thông báo, công việc, lịch họp, file & đường link.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final reversed = c.messages.reversed.toList();
    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .primaryContainer
                .withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Row(
            children: [
              Icon(Icons.filter_alt_outlined, size: 16),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Chỉ lưu thông tin hữu ích (công việc, lịch hẹn, thông báo, file, link).',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 16),
            itemCount: reversed.length,
            itemBuilder: (context, idx) {
              final rawMsg = reversed[idx];
              final m = MessageFilterService.sanitizeMessage(rawMsg);
              final timeText = m.timeLabel.isNotEmpty
                  ? m.timeLabel
                  : DateFormat('HH:mm').format(m.capturedAt);

              return Card(
                margin: const EdgeInsets.symmetric(vertical: 5),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header: Người gửi + Nhóm + Giờ (không bao giờ ép chữ theo chiều dọc)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              m.sender,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              timeText,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey.shade700,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Xóa tin này',
                            icon: const Icon(Icons.close, size: 17),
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
                      if (m.targetName.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          m.targetName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (m.text.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: Text(
                            m.text,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                      if (m.attachments.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: m.attachments.map((a) {
                            return Container(
                              constraints: const BoxConstraints(maxWidth: 280),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .secondaryContainer
                                    .withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.attach_file, size: 15),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      a.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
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
