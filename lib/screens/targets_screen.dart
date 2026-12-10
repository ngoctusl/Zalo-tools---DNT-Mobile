import 'package:flutter/material.dart';
import '../models/monitored_target.dart';
import '../state/app_controller.dart';

class TargetsScreen extends StatefulWidget {
  final AppController controller;

  const TargetsScreen({super.key, required this.controller});

  @override
  State<TargetsScreen> createState() => _TargetsScreenState();
}

class _TargetsScreenState extends State<TargetsScreen> {
  String _searchQuery = '';

  Future<void> _showAddTargetDialog() async {
    final textController = TextEditingController();
    var isGroup = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateDialog) => AlertDialog(
          title: const Text('Thêm nhóm / người dùng'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: textController,
                decoration: const InputDecoration(
                  labelText: 'Tên chính xác trên Zalo',
                  hintText: 'VD: Tổ Chuyên Môn, Nguyễn Văn A...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đây là nhóm chat'),
                value: isGroup,
                onChanged: (v) => setStateDialog(() => isGroup = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Thêm'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && textController.text.trim().isNotEmpty) {
      await widget.controller.addManualTarget(
        textController.text.trim(),
        isGroup: isGroup,
      );
    }
  }

  Future<void> _showEditPromptDialog(MonitoredTarget target) async {
    final promptController =
        TextEditingController(text: target.autoReplyPrompt);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Kịch bản trả lời: ${target.name}'),
        content: TextField(
          controller: promptController,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Hướng dẫn AI khi tự động trả lời',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await widget.controller
          .updateTargetPrompt(target.id, promptController.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final filtered = c.targets.where((t) {
      if (_searchQuery.trim().isEmpty) return true;
      return t.name.toLowerCase().contains(_searchQuery.trim().toLowerCase());
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Nhóm & Người dùng theo dõi'),
        actions: [
          IconButton(
            tooltip: 'Quét lại danh sách từ Zalo Web',
            icon: const Icon(Icons.refresh),
            onPressed: () => c.triggerScanNow(),
          ),
          IconButton(
            tooltip: 'Thêm thủ công',
            icon: const Icon(Icons.person_add_alt_1),
            onPressed: _showAddTargetDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Tìm tên nhóm hoặc người dùng...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
          if (filtered.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.groups_outlined,
                          size: 56, color: Colors.grey),
                      const SizedBox(height: 12),
                      const Text(
                        'Chưa phát hiện hội thoại nào.\nHãy đăng nhập Zalo Web ở tab đầu tiên rồi bấm nút Quét (Radar), hoặc thêm thủ công.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => c.setTabIndex(0),
                        icon: const Icon(Icons.chat),
                        label: const Text('Mở Zalo Web'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(8),
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final t = filtered[index];
                  return Card(
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: t.isMonitored
                                    ? Theme.of(context).colorScheme.primary
                                    : Colors.grey.shade300,
                                child: Icon(
                                  t.isGroup ? Icons.group : Icons.person,
                                  color: t.isMonitored
                                      ? Colors.white
                                      : Colors.black54,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      t.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                    if (t.lastMessagePreview.isNotEmpty)
                                      Text(
                                        t.lastMessagePreview,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade700,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Mở hội thoại này trên Zalo Web',
                                icon: const Icon(Icons.open_in_new, size: 20),
                                onPressed: () => c.openTargetInWebView(t.name),
                              ),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: SwitchListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Theo dõi',
                                      style: TextStyle(fontSize: 13)),
                                  value: t.isMonitored,
                                  onChanged: (v) => c.toggleMonitor(t.id, v),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SwitchListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Tự trả lời',
                                      style: TextStyle(fontSize: 13)),
                                  value: t.autoReplyEnabled,
                                  onChanged: t.isMonitored
                                      ? (v) => c.toggleAutoReply(t.id, v)
                                      : null,
                                ),
                              ),
                            ],
                          ),
                          if (t.autoReplyEnabled)
                            InkWell(
                              onTap: () => _showEditPromptDialog(t),
                              child: Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer
                                      .withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.auto_awesome, size: 16),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Kịch bản: ${t.autoReplyPrompt}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    const Icon(Icons.edit, size: 15),
                                  ],
                                ),
                              ),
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
    );
  }
}
