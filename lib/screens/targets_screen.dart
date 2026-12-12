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

  static const List<int> _contextCountOptions = [-1, 0, 5, 10, 15, 20, 30, 50];

  String _contextCountLabel(int count) {
    if (count < 0) return 'Tất cả nội dung quan trọng cũ (hiệu quả nhất)';
    if (count == 0) return 'Không tải thêm (chỉ tin mới)';
    return '$count nội dung quan trọng gần nhất';
  }

  static const List<String> _rolePresets = [
    'Giáo viên bộ môn',
    'GV Chủ nhiệm',
    'Tổ trưởng chuyên môn',
    'Ban Giám hiệu',
    'Cán bộ / Nhân viên',
    'Phụ huynh',
    'Thành viên',
  ];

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
    final roleController = TextEditingController();
    var isGroup = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateDialog) => AlertDialog(
          title: const Text('Thêm nhóm / người dùng'),
          content: SingleChildScrollView(
            child: Column(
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
                TextField(
                  controller: roleController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Vai trò của bạn trong nhóm (tùy chọn)',
                    hintText:
                        'VD: GV Tin học, xưng em với BGH, xưng thầy với phụ huynh',
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Đây là nhóm chat'),
                  value: isGroup,
                  onChanged: (v) => setStateDialog(() => isGroup = v),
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
        myRoleNote: roleController.text.trim(),
      );
    }
  }

  Future<void> _showEditRoleDialog(MonitoredTarget target) async {
    final roleController = TextEditingController(text: target.myRoleNote);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Vai trò của bạn: ${target.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'AI sẽ dựa vào chú thích này để xưng hô, chọn giọng điệu trả lời tự động và lọc công việc liên quan đến bạn cho chính xác.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSecondary,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _rolePresets.map((preset) {
                  return ActionChip(
                    label: Text(preset, style: const TextStyle(fontSize: 11.5)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      final cur = roleController.text.trim();
                      if (cur.isEmpty) {
                        roleController.text = preset;
                      } else if (!cur
                          .toLowerCase()
                          .contains(preset.toLowerCase())) {
                        roleController.text = '$cur, $preset';
                      }
                      roleController.selection = TextSelection.fromPosition(
                        TextPosition(offset: roleController.text.length),
                      );
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: roleController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Chú thích vai trò & cách xưng hô',
                  hintText:
                      'VD: Giáo viên Tin học, chủ nhiệm 7A — xưng em với BGH, xưng thầy với phụ huynh',
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (target.myRoleNote.trim().isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(ctx, '__CLEAR__'),
              style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
              child: const Text('Xóa'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, roleController.text.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (result == '__CLEAR__') {
      await widget.controller.updateTargetRoleNote(target.id, '');
    } else if (result != null) {
      await widget.controller.updateTargetRoleNote(target.id, result);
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
            tooltip: 'Đồng bộ nhanh danh sách từ Zalo ĐT & Zalo Web',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () async {
              final added = await c.syncTargetsFromPhoneNotifications();
              if (!c.settings.pauseZaloWebForPhoneNotif) {
                await c.triggerScanNow();
              } else if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      added > 0
                          ? 'Đã thêm nhanh $added hội thoại từ thông báo Zalo máy.'
                          : 'Zalo Web đang ngắt để giữ thông báo ĐT. Bấm "Tải từ Web" nếu muốn lấy toàn bộ danh sách.',
                    ),
                    action: SnackBarAction(
                      label: 'Tải từ Web',
                      onPressed: () => c.syncTargetsNow(openWebIfPaused: true),
                    ),
                    duration: const Duration(seconds: 4),
                  ),
                );
              }
            },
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
                  final hasRole = t.myRoleNote.trim().isNotEmpty;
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
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          AppTagPill(
                                            label: t.alertLevel.shortLabel,
                                            color: levelColor,
                                            icon: _alertLevelIcon(t.alertLevel),
                                          ),
                                          if (t.speakNotification)
                                            AppTagPill(
                                              label:
                                                  'Đọc ${(t.voiceVolume * 100).round()}%',
                                              color: const Color(0xFF7C3AED),
                                              icon: Icons.volume_up_rounded,
                                            ),
                                          if (hasRole)
                                            AppTagPill(
                                              label: t.myRoleNote.trim(),
                                              color: const Color(0xFF0F766E),
                                              icon: Icons.badge_rounded,
                                            ),
                                        ],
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
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                              decoration: BoxDecoration(
                                color: t.speakNotification
                                    ? const Color(0xFFF5F3FF)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: t.speakNotification
                                      ? const Color(0xFFDDD6FE)
                                      : AppTheme.border,
                                ),
                              ),
                              child: Column(
                                children: [
                                  SwitchListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    secondary: Icon(
                                      t.speakNotification
                                          ? Icons.record_voice_over_rounded
                                          : Icons.volume_off_rounded,
                                      size: 19,
                                      color: t.speakNotification
                                          ? const Color(0xFF7C3AED)
                                          : AppTheme.textSecondary,
                                    ),
                                    title: const Text(
                                      'Đọc thông báo bằng giọng nói',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      t.speakNotification
                                          ? 'Sẽ đọc lên khi có tin mới từ nhóm/người này'
                                          : 'Đang tắt — chỉ hiện thông báo chữ, không đọc lên',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    value: t.speakNotification,
                                    onChanged: (v) =>
                                        c.updateTargetVoiceSettings(
                                      t.id,
                                      speakNotification: v,
                                    ),
                                  ),
                                  if (t.speakNotification) ...[
                                    const SizedBox(height: 2),
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.volume_down_rounded,
                                          size: 16,
                                          color: Color(0xFF7C3AED),
                                        ),
                                        Expanded(
                                          child: SliderTheme(
                                            data: SliderTheme.of(context)
                                                .copyWith(
                                              trackHeight: 3,
                                              thumbShape:
                                                  const RoundSliderThumbShape(
                                                enabledThumbRadius: 7,
                                              ),
                                              overlayShape:
                                                  const RoundSliderOverlayShape(
                                                overlayRadius: 14,
                                              ),
                                            ),
                                            child: Slider(
                                              value:
                                                  t.voiceVolume.clamp(0.1, 1.0),
                                              min: 0.1,
                                              max: 1.0,
                                              divisions: 9,
                                              activeColor:
                                                  const Color(0xFF7C3AED),
                                              label:
                                                  '${(t.voiceVolume * 100).round()}%',
                                              onChanged: (val) =>
                                                  c.updateTargetVoiceSettings(
                                                t.id,
                                                voiceVolume: val,
                                              ),
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 38,
                                          child: Text(
                                            '${(t.voiceVolume * 100).round()}%',
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF6D28D9),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Nghe thử mức âm lượng',
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 32,
                                            minHeight: 32,
                                          ),
                                          icon: const Icon(
                                            Icons.play_circle_fill_rounded,
                                            size: 22,
                                            color: Color(0xFF7C3AED),
                                          ),
                                          onPressed: () =>
                                              c.testTargetVoiceVolume(
                                            t.name,
                                            t.voiceVolume,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<int>(
                              initialValue: _contextCountOptions
                                      .contains(t.contextMessageCount)
                                  ? t.contextMessageCount
                                  : 10,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Tải lại ngữ cảnh quan trọng cho AI',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              items: _contextCountOptions
                                  .map((cnt) => DropdownMenuItem(
                                        value: cnt,
                                        child: Row(
                                          children: [
                                            Icon(
                                              cnt < 0
                                                  ? Icons.all_inclusive_rounded
                                                  : (cnt == 0
                                                      ? Icons.bolt_rounded
                                                      : Icons.history_rounded),
                                              size: 16,
                                              color: cnt < 0
                                                  ? const Color(0xFF0F766E)
                                                  : (cnt == 0
                                                      ? AppTheme.textSecondary
                                                      : AppTheme.primary),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                _contextCountLabel(cnt),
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
                                  c.updateTargetContextCount(t.id, val);
                                }
                              },
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _showEditRoleDialog(t),
                              child: Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 8),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: hasRole
                                      ? const Color(0xFFF0FDFA)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: hasRole
                                        ? const Color(0xFF99F6E4)
                                        : AppTheme.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.badge_rounded,
                                      size: 16,
                                      color: hasRole
                                          ? const Color(0xFF0F766E)
                                          : AppTheme.textSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        hasRole
                                            ? 'Vai trò của bạn: ${t.myRoleNote.trim()}'
                                            : 'Chú thích vai trò của bạn trong nhóm (để AI xưng hô & trả lời đúng)...',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: hasRole
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                          color: hasRole
                                              ? const Color(0xFF115E59)
                                              : AppTheme.textSecondary,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.edit_rounded,
                                      size: 15,
                                      color: hasRole
                                          ? const Color(0xFF0F766E)
                                          : AppTheme.textSecondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (t.autoReplyEnabled) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<AutoReplyMode>(
                                showSelectedIcon: false,
                                style: ButtonStyle(
                                  visualDensity: VisualDensity.compact,
                                  textStyle: WidgetStateProperty.all(
                                    const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                segments: const [
                                  ButtonSegment(
                                    value: AutoReplyMode.whenNeeded,
                                    icon: Icon(Icons.psychology_alt_rounded,
                                        size: 15),
                                    label: Text('Chỉ khi cần thiết'),
                                  ),
                                  ButtonSegment(
                                    value: AutoReplyMode.always,
                                    icon: Icon(Icons.mark_chat_read_rounded,
                                        size: 15),
                                    label: Text('Luôn trả lời'),
                                  ),
                                ],
                                selected: {t.autoReplyMode},
                                onSelectionChanged: (sel) {
                                  if (sel.isNotEmpty) {
                                    c.updateTargetAutoReplyMode(
                                        t.id, sel.first);
                                  }
                                },
                              ),
                            ),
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
