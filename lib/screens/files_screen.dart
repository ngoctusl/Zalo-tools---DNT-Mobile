import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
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
      final res = await _fileChannel.invokeMapMethod<String, dynamic>('pickFile');
      if (res == null) return;
      final name = (res['name'] as String?)?.trim();
      final bytes = res['bytes'] as Uint8List?;
      if (name == null || name.isEmpty || bytes == null || bytes.isEmpty) return;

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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Phân tích File & Tin nhắn'),
        actions: [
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
        child: Text('Chưa có tin nhắn nào được thu thập từ nhóm theo dõi.'),
      );
    }
    final reversed = c.messages.reversed.toList();
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: reversed.length,
      itemBuilder: (context, idx) {
        final m = reversed[idx];
        return Card(
          child: ListTile(
            title: Text(
              '${m.sender} (${m.targetName})',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (m.text.isNotEmpty) Text(m.text),
                if (m.attachments.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 6,
                      children: m.attachments
                          .map((a) => Chip(
                                avatar: const Icon(Icons.attach_file, size: 14),
                                label: Text(a.name,
                                    style: const TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                              ))
                          .toList(),
                    ),
                  ),
              ],
            ),
            trailing: Text(
              m.timeLabel,
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
        );
      },
    );
  }
}
