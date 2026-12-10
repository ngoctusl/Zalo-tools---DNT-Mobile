import 'package:flutter/material.dart';
import '../models/monitored_target.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

class TargetsScreen extends StatefulWidget {
  final AppController controller;

  const TargetsScreen({super.key, required this.controller});

  @override
  State<TargetsScreen> createState() => _TargetsScreenState();
}

class _TargetsScreenState extends State<TargetsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _filterMode = 'all'; // all | monitored | group | personal

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Color _alertLevelColor(MonitorAlertLevel level) {
    switch (level) {
      case MonitorAlertLevel.soundAndVoice:
        return AppTheme.danger;
      case MonitorAlertLevel.phoneNotification:
        return AppTheme.primary;
      case MonitorAlertLevel.scheduleOnly:
        return const Color(0xFF0F766E);
      case MonitorAlertLevel.watchOnly:
        return AppTheme.textSecondary;
    }
  }

  IconData _alertLevelIcon(MonitorAlertLevel level) {
    switch (level) {
      case MonitorAlertLevel.soundAndVoice:
        return Icons.record_voice_over_rounded;
      case MonitorAlertLevel.phoneNotification:
        return Icons.notifications_active_rounded;
      case MonitorAlertLevel.scheduleOnly:
        return Icons.event_available_rounded;
      case MonitorAlertLevel.watchOnly:
        return Icons.visibility_rounded;
    }
  }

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
                  hintText: 'VD: THCS MƯỜNG BÁM, Tổ Chuyên Môn...',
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
    final monitoredCount = c.targets.where((t) => t.isMonitored).length;

    final filtered = c.targets.where((t) {
      if (_filterMode == 'monitored' && !t.isMonitored) return false;
      if (_filterMode == 'group' && !t.isGroup) return false;
      if (_filterMode == 'personal' && t.isGroup) return false;
      if (_searchQuery.trim().isNotEmpty &&
          !t.name.toLowerCase().contains(_searchQuery.trim().toLowerCase())) {
        return false;
      }
      return true;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Nhóm & Người dùng theo dõi'),
            Text(
              'Đang theo dõi $monitoredCount / ${c.targets.length} hội thoại',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Quét lại danh sách từ Zalo Web',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => c.triggerScanNow(),
          ),
          IconButton(
            tooltip: 'Thêm thủ công',
            icon: const Icon(Icons.person_add_alt_1_rounded),
            onPressed: _showAddTargetDialog,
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
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                hintText: 'Tìm tên nhóm hoặc người dùng...',
                isDense: true,
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text('Tất cả (${c.targets.length})'),
                  selected: _filterMode == 'all',
                  onSelected: (_) => setState(() => _filterMode = 'all'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Đang theo dõi ($monitoredCount)'),
                  selected: _filterMode == 'monitored',
                  onSelected: (_) => setState(() => _filterMode = 'monitored'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Nhóm chat'),
                  selected: _filterMode == 'group',
                  onSelected: (_) => setState(() => _filterMode = 'group'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Cá nhân'),
                  selected: _filterMode == 'personal',
                  onSelected: (_) => setState(() => _filterMode = 'personal'),
                ),
              ],
            ),
          ),
          if (filtered.isEmpty)
            Expanded(
              child: AppEmptyState(
                icon: Icons.groups_rounded,
                title: 'Chưa có hội thoại nào phù hợp',
                message:
                    'Đăng nhập Zalo Web ở tab đầu tiên rồi bấm Quét (Radar), hoặc bấm nút thêm thủ công ở góc phải.',
                action: FilledButton.icon(
                  onPressed: () => c.setTabIndex(0),
                  icon: const Icon(Icons.chat_bubble_rounded, size: 18),
                  label: const Text('Mở Zalo Web'),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final t = filtered[index];
                  final levelColor = _alertLevelColor(t.alertLevel);
                  return Card(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: t.isMonitored
                            ? AppTheme.primary.withValues(alpha: 0.45)
                            : AppTheme.border,
                        width: t.isMonitored ? 1.3 : 1,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: t.isMonitored
                                          ? AppTheme.primary
                                          : const Color(0xFFE2E8F0),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Icon(
                                      t.isGroup
                                          ? Icons.groups_rounded
                                          : Icons.person_rounded,
                                      color: t.isMonitored
                                          ? Colors.white
                                          : AppTheme.textSecondary,
                                      size: 22,
                                    ),
                                  ),
                                  if (t.unreadCount > 0)
                                    Positioned(
                                      right: -4,
                                      top: -4,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppTheme.danger,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                              color: Colors.white, width: 1.5),
                                        ),
                                        child: Text(
                                          '${t.unreadCount}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      t.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    if (t.isMonitored) ...[
                                      const SizedBox(height: 3),
                                      AppTagPill(
                                        label: t.alertLevel.shortLabel,
                                        color: levelColor,
                                        icon: _alertLevelIcon(t.alertLevel),
                                      ),
                                    ] else if (t.lastMessagePreview.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        t.lastMessagePreview,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppTheme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonalIcon(
                                onPressed: () => c.openTargetInWebView(t.name),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.primarySoft,
                                  foregroundColor: AppTheme.primary,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  minimumSize: const Size(0, 32),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(Icons.open_in_new_rounded,
                                    size: 15),
                                label: const Text(
                                  'Mở',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: SwitchListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text(
                                      'Theo dõi',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    value: t.isMonitored,
                                    onChanged: (v) => c.toggleMonitor(t.id, v),
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 24,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  color: AppTheme.border,
                                ),
                                Expanded(
                                  child: SwitchListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text(
                                      'Tự trả lời',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    value: t.autoReplyEnabled,
                                    onChanged: t.isMonitored
                                        ? (v) => c.toggleAutoReply(t.id, v)
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (t.isMonitored) ...[
                            const SizedBox(height: 8),
                            DropdownButtonFormField<MonitorAlertLevel>(
                              initialValue: t.alertLevel,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Mức độ quan trọng & thông báo',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              items: MonitorAlertLevel.values
                                  .map((lvl) => DropdownMenuItem(
                                        value: lvl,
                                        child: Row(
                                          children: [
                                            Icon(
                                              _alertLevelIcon(lvl),
                                              size: 16,
                                              color: _alertLevelColor(lvl),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                lvl.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                    fontSize: 12.5),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  c.updateTargetAlertLevel(t.id, val);
                                }
                              },
                            ),
                          ],
                          if (t.autoReplyEnabled)
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _showEditPromptDialog(t),
                              child: Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 8),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primarySoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.auto_awesome_rounded,
                                      size: 16,
                                      color: AppTheme.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Kịch bản: ${t.autoReplyPrompt}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const Icon(
                                      Icons.edit_rounded,
                                      size: 15,
                                      color: AppTheme.primary,
                                    ),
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
