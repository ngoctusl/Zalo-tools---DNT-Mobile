import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/app_settings.dart';
import '../models/knowledge_file.dart';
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
  final Set<String> _expandedTargetIds = {};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (widget.controller.currentTabIndex != 1 && _expandedTargetIds.isNotEmpty) {
      _expandedTargetIds.clear();
    }
  }

  void _toggleTargetExpanded(String id) {
    setState(() {
      if (_expandedTargetIds.contains(id)) {
        _expandedTargetIds.remove(id);
      } else {
        _expandedTargetIds.add(id);
      }
    });
  }

  static const List<Color> _zaloAvatarPalette = [
    Color(0xFF0068FF),
    Color(0xFF0EA5E9),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
    Color(0xFF14B8A6),
  ];

  bool _isDefaultZaloAvatarUrl(String url) {
    final low = url.trim().toLowerCase();
    if (low.isEmpty) return true;
    return low.contains('default_avatar') ||
        low.contains('default-avatar') ||
        low.contains('ava_default') ||
        low.contains('no-avatar') ||
        low.contains('no_avatar') ||
        low.contains('/0/0/0/');
  }

  String _initialsFromName(String rawName) {
    final words = rawName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final w = words.first;
      return w.length >= 2 ? w.substring(0, 2).toUpperCase() : w.toUpperCase();
    }
    final first = words.first.characters.first;
    final last = words.last.characters.first;
    return '$first$last'.toUpperCase();
  }

  Color _avatarColorForTarget(MonitoredTarget t) {
    final seed = (t.zaloId.trim().isNotEmpty ? t.zaloId : t.name).codeUnits;
    var hash = 0;
    for (final c in seed) {
      hash = ((hash * 31) + c) & 0x7FFFFFFF;
    }
    return _zaloAvatarPalette[hash % _zaloAvatarPalette.length];
  }

  Widget _buildFallbackAvatar(MonitoredTarget t) {
    final bgColor = _avatarColorForTarget(t);
    if (t.isGroup) {
      return Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: bgColor.withOpacity(0.16),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: bgColor.withOpacity(0.32), width: 1),
        ),
        child: Icon(
          Icons.groups_rounded,
          color: bgColor,
          size: 23,
        ),
      );
    }
    final initials = _initialsFromName(t.name);
    return Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [bgColor, bgColor.withOpacity(0.78)],
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        initials,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 16,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  Widget _buildMiniAvatarCell(String u) {
    return Image.network(
      u,
      fit: BoxFit.cover,
      cacheWidth: 64,
      headers: const {
        'Referer': 'https://chat.zalo.me/',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
      },
      errorBuilder: (_, __, ___) => Container(
        color: AppTheme.primarySoft,
        child: Icon(Icons.person_rounded, size: 12, color: AppTheme.primaryAdaptive),
      ),
    );
  }

  Widget _buildGroupCollageAvatar(List<String> urls) {
    final cells = urls.take(4).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 46,
        height: 46,
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _buildMiniAvatarCell(cells[0])),
                  const SizedBox(width: 1),
                  Expanded(child: _buildMiniAvatarCell(cells[1])),
                ],
              ),
            ),
            if (cells.length >= 3) ...[
              const SizedBox(height: 1),
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: _buildMiniAvatarCell(cells[2])),
                    if (cells.length >= 4) ...[
                      const SizedBox(width: 1),
                      Expanded(child: _buildMiniAvatarCell(cells[3])),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTargetAvatar(MonitoredTarget t) {
    final url = t.avatarUrl.trim();
    Widget imageWidget;
    if ((url.startsWith('http://') || url.startsWith('https://')) && !_isDefaultZaloAvatarUrl(url)) {
      imageWidget = ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.network(
          url,
          width: 46,
          height: 46,
          cacheWidth: 96,
          fit: BoxFit.cover,
          headers: const {
            'Referer': 'https://chat.zalo.me/',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
          },
          loadingBuilder: (ctx, child, progress) {
            if (progress == null) return child;
            return Container(
              width: 46,
              height: 46,
              color: AppTheme.primarySoft,
              alignment: Alignment.center,
              child: const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 1.8),
              ),
            );
          },
          errorBuilder: (_, __, ___) {
            widget.controller.requestRefreshTargetAvatar(t);
            return _buildFallbackAvatar(t);
          },
        ),
      );
    } else if (t.isGroup && t.avatarUrls.length >= 2) {
      imageWidget = _buildGroupCollageAvatar(t.avatarUrls);
    } else if (url.startsWith('data:image/')) {
      final commaIdx = url.indexOf(',');
      if (commaIdx > 0) {
        try {
          final bytes = base64Decode(url.substring(commaIdx + 1));
          imageWidget = ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.memory(
              bytes,
              width: 46,
              height: 46,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _buildFallbackAvatar(t),
            ),
          );
        } catch (_) {
          imageWidget = _buildFallbackAvatar(t);
        }
      } else {
        imageWidget = _buildFallbackAvatar(t);
      }
    } else {
      imageWidget = _buildFallbackAvatar(t);
    }

    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: t.isMonitored
              ? AppTheme.primaryAdaptive.withValues(alpha: 0.45)
              : AppTheme.border,
          width: t.isMonitored ? 1.4 : 1,
        ),
      ),
      child: imageWidget,
    );
  }

  String _buildCompactStatusLine(MonitoredTarget t) {
    if (!t.isMonitored) {
      if (t.lastMessagePreview.trim().isNotEmpty) {
        return t.lastMessagePreview.trim();
      }
      if (t.isGroup && t.memberCount > 0) {
        return 'Nhóm • ${t.memberCount} thành viên';
      }
      if (!t.isGroup && t.aliasName.trim().isNotEmpty) {
        return 'Tên Zalo: ${t.aliasName.trim()}';
      }
      return t.isGroup ? 'Nhóm chat' : 'Cá nhân';
    }
    final parts = <String>[t.alertLevel.shortLabel];
    if (t.minNotifyImportance != null) {
      parts.add(t.minNotifyImportance!.shortLabel);
    }
    if (t.speakNotification) {
      parts.add('Đọc ${(t.voiceVolume * 100).round()}%');
    }
    if (t.autoReplyEnabled) {
      parts.add('Tự trả lời');
    }
    if (t.aiPersonaNotes.trim().isNotEmpty) {
      parts.add('AI đã học');
    }
    if (t.isSharedSource) {
      parts.add('Nguồn chung');
    }
    if (t.canUseSharedSources) {
      parts.add('Dùng nguồn chung');
    }
    if (t.disableMessageStorage) {
      parts.add('Không lưu tin');
    }
    if (t.knowledgeFiles.isNotEmpty) {
      parts.add('${t.knowledgeFiles.length} file');
    }
    return parts.join(' • ');
  }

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
    widget.controller.removeListener(_onControllerChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  Color _alertLevelColor(MonitorAlertLevel level) {
    switch (level) {
      case MonitorAlertLevel.soundAndVoice:
        return AppTheme.danger;
      case MonitorAlertLevel.phoneNotification:
        return AppTheme.primaryAdaptive;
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
              Text(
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

  Future<void> _showEditCheckInTopicDialog(MonitoredTarget target) async {
    final ctrl = TextEditingController(text: target.proactiveCheckInTopic);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Gợi ý hỏi thăm: ${target.name}'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'VD: Hỏi ăn cơm, sức khỏe, công việc hôm nay thế nào... (để trống AI tự chọn theo giờ)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (res != null && mounted) {
      await widget.controller.updateTargetProactiveCheckIn(
            target.id,
            topic: res,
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
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: promptController,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Hướng dẫn AI khi tự động trả lời',
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  promptController.text = MonitoredTarget.defaultAutoReplyPrompt;
                },
                icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                label: const Text(
                  'Dùng mẫu hoàn thiện trực tiếp (tránh hứa hẹn)',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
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

  Future<void> _showMemberRuleEditorDialog(
    MonitoredTarget target, {
    MemberAddressingRule? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.memberName ?? '');
    final roleCtrl = TextEditingController(text: existing?.roleHint ?? '');
    final selfCtrl = TextEditingController(text: existing?.selfPronoun ?? '');
    final callCtrl = TextEditingController(text: existing?.callThem ?? '');
    final toneCtrl = TextEditingController(text: existing?.toneNote ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null
            ? 'Thêm xưng hô thành viên'
            : 'Sửa xưng hô: ${existing.memberName}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên thành viên trong nhóm *',
                  hintText: 'VD: Nguyễn Văn A, Cô Lan...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: roleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Chức vụ / vai vế (tùy chọn)',
                  hintText: 'VD: Hiệu trưởng, Tổ trưởng, Phụ huynh...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: selfCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tôi xưng',
                        hintText: 'em / mình / thầy',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: callCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Gọi họ',
                        hintText: 'thầy / anh / chị',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: toneCtrl,
                decoration: const InputDecoration(
                  labelText: 'Sắc thái / thói quen',
                  hintText: 'VD: Lịch sự, dùng "dạ/ạ" hoặc thân mật',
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
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (saved == true && nameCtrl.text.trim().isNotEmpty) {
      await widget.controller.upsertMemberAddressingRule(
        target.id,
        MemberAddressingRule(
          memberName: nameCtrl.text.trim(),
          roleHint: roleCtrl.text.trim(),
          selfPronoun: selfCtrl.text.trim(),
          callThem: callCtrl.text.trim(),
          toneNote: toneCtrl.text.trim(),
          sampleReply: existing?.sampleReply ?? '',
          isManual: true,
        ),
      );
    }
  }

  Future<void> _showEditPersonaDialog(MonitoredTarget target) async {
    final notesCtrl = TextEditingController(text: target.aiPersonaNotes);
    var holdUnknown = target.holdAutoReplyIfUnknownMember;
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final liveTarget = widget.controller.targets.firstWhere(
            (e) => e.id == target.id,
            orElse: () => target,
          );
          final memberRules = liveTarget.memberAddressingRules;
          return AlertDialog(
            title: Text('Hồ sơ giao tiếp: ${target.name}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AI tự học quy tắc chung của nhóm và tách riêng cách xưng hô theo từng thành viên khi bạn @tag hoặc trả lời trực tiếp.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'Quy tắc chung của nhóm / hội thoại',
                      hintText:
                          '- Vai trò nhóm/hội thoại: ...\n- Vai trò của tôi: ...\n- Cách xưng hô chung: ...\n- Kiểu nói chuyện: ...',
                    ),
                  ),
                  if (target.isGroup) ...[
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'Chỉ gợi ý khi chưa rõ xưng hô người nhắn',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'An toàn cho nhóm lớn: không tự gửi nếu người nhắn chưa có trong danh sách bên dưới và tên không rõ chức danh',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: holdUnknown,
                      onChanged: (v) async {
                        setDlgState(() => holdUnknown = v);
                        await widget.controller
                            .setHoldAutoReplyIfUnknownMember(target.id, v);
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Bản đồ xưng hô thành viên (${memberRules.length})',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            await _showMemberRuleEditorDialog(liveTarget);
                            setDlgState(() {});
                          },
                          icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                          label: const Text('Thêm', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    if (memberRules.isEmpty)
                      Text(
                        'Chưa có thành viên nào. Bấm "Tự học" hoặc "+ Thêm" để ghim xưng hô cho các đầu mối quan trọng (BGH, tổ trưởng, đồng nghiệp...).',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textSecondary,
                        ),
                      )
                    else
                      ...memberRules.map(
                        (r) => Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceSubtle,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.roleHint.isNotEmpty
                                          ? '${r.memberName} • ${r.roleHint}'
                                          : r.memberName,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        if (r.selfPronoun.isNotEmpty)
                                          'Xưng "${r.selfPronoun}"',
                                        if (r.callThem.isNotEmpty)
                                          'Gọi "${r.callThem}"',
                                        if (r.toneNote.isNotEmpty) r.toneNote,
                                      ].join(' • '),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                visualDensity: VisualDensity.compact,
                                onPressed: () async {
                                  await _showMemberRuleEditorDialog(
                                    liveTarget,
                                    existing: r,
                                  );
                                  setDlgState(() {});
                                },
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                  color: AppTheme.danger,
                                ),
                                visualDensity: VisualDensity.compact,
                                onPressed: () async {
                                  await widget.controller
                                      .deleteMemberAddressingRule(
                                    target.id,
                                    r.memberName,
                                  );
                                  setDlgState(() {});
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              if (target.aiPersonaNotes.trim().isNotEmpty)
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
                onPressed: () => Navigator.pop(ctx, notesCtrl.text.trim()),
                child: const Text('Lưu'),
              ),
            ],
          );
        },
      ),
    );
    if (res == '__CLEAR__') {
      await widget.controller.updateTargetPersonaNotes(target.id, '');
    } else if (res != null) {
      await widget.controller.updateTargetPersonaNotes(target.id, res);
    }
  }

  Future<void> _showAddKnowledgeNoteDialog(MonitoredTarget target) async {
    final titleCtrl = TextEditingController();
    final contentCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Thêm dữ liệu cho ${target.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên tài liệu / ghi chú',
                  hintText: 'VD: Thời khóa biểu 7A, Kế hoạch tuần...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: contentCtrl,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'Nội dung dữ liệu cho AI tra cứu',
                  hintText: 'Dán lịch học, quy định, danh sách, thông tin cần AI biết khi trả lời nhóm này...',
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
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (saved == true && contentCtrl.text.trim().isNotEmpty) {
      await widget.controller.addManualKnowledgeNote(
        title: titleCtrl.text.trim(),
        content: contentCtrl.text.trim(),
        targetId: target.id,
      );
    }
  }

  Future<void> _showEditKnowledgeFileDialog(
    MonitoredTarget target,
    KnowledgeFile file,
  ) async {
    final nameCtrl = TextEditingController(text: file.name);
    final contentCtrl = TextEditingController(text: file.contentText);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xem / Sửa tài liệu bộ não'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên tài liệu',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: contentCtrl,
                maxLines: 10,
                decoration: const InputDecoration(
                  labelText: 'Nội dung đã trích xuất cho AI',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
            child: const Text('Xóa'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (action == 'delete') {
      await widget.controller.deleteKnowledgeFile(
        fileId: file.id,
        targetId: target.id,
      );
    } else if (action == 'save' && contentCtrl.text.trim().isNotEmpty) {
      await widget.controller.updateKnowledgeFileContent(
        fileId: file.id,
        name: nameCtrl.text.trim(),
        content: contentCtrl.text.trim(),
        targetId: target.id,
      );
    }
  }

  Future<void> _pickKnowledgeForTarget(MonitoredTarget target) async {
    final msg = await widget.controller.pickAndAddKnowledgeFile(
      targetId: target.id,
    );
    if (msg.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final monitoredCount = c.targets.where((t) => t.isMonitored).length;
    final autoReplyCount =
        c.targets.where((t) => t.isMonitored && t.autoReplyEnabled).length;
    final alwaysReplyCount = c.targets
        .where((t) =>
            t.isMonitored &&
            t.autoReplyEnabled &&
            t.autoReplyMode == AutoReplyMode.always)
        .length;
    final voiceCount = c.targets
        .where((t) =>
            t.isMonitored &&
            (t.speakNotification ||
                t.alertLevel == MonitorAlertLevel.soundAndVoice))
        .length;
    final phoneNotifCount = c.targets
        .where((t) =>
            t.isMonitored &&
            t.alertLevel == MonitorAlertLevel.phoneNotification)
        .length;
    final groupCount = c.targets.where((t) => t.isGroup).length;
    final personalCount = c.targets.where((t) => !t.isGroup).length;
    final hasFilesCount =
        c.targets.where((t) => t.knowledgeFiles.isNotEmpty).length;
    final learnedCount =
        c.targets.where((t) => t.aiPersonaNotes.trim().isNotEmpty).length;
    final sharedSourceCount =
        c.targets.where((t) => t.isSharedSource).length;
    final usesSharedCount =
        c.targets.where((t) => t.canUseSharedSources).length;
    final allSharedSources =
        c.targets.where((t) => t.isSharedSource).toList();

    final filtered = c.targets.where((t) {
      switch (_filterMode) {
        case 'monitored':
          if (!t.isMonitored) return false;
          break;
        case 'group':
          if (!t.isGroup) return false;
          break;
        case 'personal':
          if (t.isGroup) return false;
          break;
        case 'auto_reply':
          if (!t.isMonitored || !t.autoReplyEnabled) return false;
          break;
        case 'always_reply':
          if (!t.isMonitored ||
              !t.autoReplyEnabled ||
              t.autoReplyMode != AutoReplyMode.always) {
            return false;
          }
          break;
        case 'voice':
          if (!t.isMonitored ||
              !(t.speakNotification ||
                  t.alertLevel == MonitorAlertLevel.soundAndVoice)) {
            return false;
          }
          break;
        case 'phone_notif':
          if (!t.isMonitored ||
              t.alertLevel != MonitorAlertLevel.phoneNotification) {
            return false;
          }
          break;
        case 'has_files':
          if (t.knowledgeFiles.isEmpty) return false;
          break;
        case 'learned':
          if (t.aiPersonaNotes.trim().isEmpty) return false;
          break;
        case 'shared_source':
          if (!t.isSharedSource) return false;
          break;
        case 'uses_shared':
          if (!t.canUseSharedSources) return false;
          break;
        default:
          break;
      }
      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty &&
          !t.name.toLowerCase().contains(q) &&
          !t.aliasName.toLowerCase().contains(q)) {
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
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          if (filtered.isNotEmpty)
            IconButton(
              tooltip: _expandedTargetIds.isEmpty
                  ? 'Mở tất cả thẻ hội thoại'
                  : 'Thu gọn tất cả',
              icon: Icon(
                _expandedTargetIds.isEmpty
                    ? Icons.unfold_more_rounded
                    : Icons.unfold_less_rounded,
              ),
              onPressed: () => setState(() {
                if (_expandedTargetIds.isNotEmpty) {
                  _expandedTargetIds.clear();
                } else {
                  _expandedTargetIds.addAll(filtered.map((t) => t.id));
                }
              }),
            ),
          IconButton(
            tooltip: c.settings.globalAutoReplyPaused
                ? 'Tự trả lời đang TẠM DỪNG — Bấm để bật lại'
                : 'Tạm dừng nhanh toàn bộ Tự trả lời',
            icon: Icon(
              c.settings.globalAutoReplyPaused
                  ? Icons.pause_circle_filled_rounded
                  : Icons.smart_toy_outlined,
              color: c.settings.globalAutoReplyPaused
                  ? const Color(0xFFD97706)
                  : null,
            ),
            onPressed: () async {
              await c.toggleGlobalAutoReplyPaused();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      c.settings.globalAutoReplyPaused
                          ? 'Đã TẠM DỪNG toàn bộ Tự trả lời.'
                          : 'Đã BẬT LẠI Tự trả lời.',
                    ),
                    duration: const Duration(seconds: 2),
                  ),
                );
              }
            },
          ),
          IconButton(
            tooltip: 'Đồng bộ nhanh danh sách & ảnh đại diện từ Zalo',
            icon: c.isSyncingTargets
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
            onPressed: c.isSyncingTargets ? null : () async {
              await c.syncTargetsNow();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Đang tự đồng bộ ngầm danh sách & ảnh đại diện (không cần chuyển tab)...',
                    ),
                    duration: Duration(seconds: 3),
                  ),
                );
              }
            },
          ),
          IconButton(
            tooltip: 'Tự học phong cách cho các mục trống',
            icon: c.isBatchLearningPersonas
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome_rounded),
            onPressed: c.isBatchLearningPersonas
                ? null
                : () async {
                    final emptyMonitored = c.targets
                        .where((t) =>
                            (t.isMonitored || t.autoReplyEnabled) &&
                            t.aiPersonaNotes.trim().isEmpty)
                        .length;
                    final count = await c.autoLearnMissingPersonas(
                      allTargets: emptyMonitored == 0,
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            count > 0
                                ? 'Đã tự học sẵn phong cách cho $count mục trống.'
                                : 'Tất cả các mục đã có sẵn phong cách giao tiếp.',
                          ),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 0, 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text('Tất cả (${c.targets.length})'),
                  selected: _filterMode == 'all',
                  onSelected: (_) => setState(() => _filterMode = 'all'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(right: 14),
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: Text('Đang theo dõi ($monitoredCount)'),
                          selected: _filterMode == 'monitored',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'monitored'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Nhóm chat ($groupCount)'),
                          selected: _filterMode == 'group',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'group'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Cá nhân ($personalCount)'),
                          selected: _filterMode == 'personal',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'personal'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Tự động trả lời ($autoReplyCount)'),
                          selected: _filterMode == 'auto_reply',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'auto_reply'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Luôn trả lời ($alwaysReplyCount)'),
                          selected: _filterMode == 'always_reply',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'always_reply'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Thông báo giọng nói ($voiceCount)'),
                          selected: _filterMode == 'voice',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'voice'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Thông báo máy ($phoneNotifCount)'),
                          selected: _filterMode == 'phone_notif',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'phone_notif'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Có tài liệu AI ($hasFilesCount)'),
                          selected: _filterMode == 'has_files',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'has_files'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('AI đã học ($learnedCount)'),
                          selected: _filterMode == 'learned',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'learned'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Nguồn tin chung ($sharedSourceCount)'),
                          selected: _filterMode == 'shared_source',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'shared_source'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Dùng nguồn chung ($usesSharedCount)'),
                          selected: _filterMode == 'uses_shared',
                          onSelected: (_) =>
                              setState(() => _filterMode = 'uses_shared'),
                        ),
                      ],
                    ),
                  ),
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
                cacheExtent: 600,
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
                            ? AppTheme.primaryAdaptive.withValues(alpha: 0.45)
                            : AppTheme.border,
                        width: t.isMonitored ? 1.3 : 1,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Tooltip(
                                message: 'Chạm vào ảnh đại diện để mở Zalo Web',
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () => c.openTargetInWebView(t.name),
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      _buildTargetAvatar(t),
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
                                                  color: Colors.white,
                                                  width: 1.5),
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
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => _toggleTargetExpanded(t.id),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 3, horizontal: 2),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                children: [
                                                  if (t.isPinned) ...[
                                                    Icon(
                                                      Icons.push_pin_rounded,
                                                      size: 13,
                                                      color: AppTheme.primaryAdaptive,
                                                    ),
                                                    const SizedBox(width: 4),
                                                  ],
                                                  Expanded(
                                                    child: Text(
                                                      t.name,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontWeight: FontWeight.w700,
                                                        fontSize: 15,
                                                        color: AppTheme.textPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 3),
                                              Row(
                                                children: [
                                                  if (t.isMonitored) ...[
                                                    Icon(
                                                      _alertLevelIcon(
                                                          t.alertLevel),
                                                      size: 13,
                                                      color: levelColor,
                                                    ),
                                                    const SizedBox(width: 4),
                                                  ],
                                                  Expanded(
                                                    child: Text(
                                                      _buildCompactStatusLine(
                                                          t),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight: t
                                                                .isMonitored
                                                            ? FontWeight.w600
                                                            : FontWeight.w400,
                                                        color: t.isMonitored
                                                            ? levelColor
                                                            : AppTheme
                                                                .textSecondary,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Icon(
                                          _expandedTargetIds.contains(t.id)
                                              ? Icons.keyboard_arrow_up_rounded
                                              : Icons
                                                  .keyboard_arrow_down_rounded,
                                          color: AppTheme.textSecondary,
                                          size: 20,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_expandedTargetIds.contains(t.id)) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.softTint(const Color(0xFFF8FAFC)),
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
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                            decoration: BoxDecoration(
                              color: AppTheme.softTint(const Color(0xFFF5F3FF)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppTheme.primaryAdaptive.withValues(alpha: 0.22),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: SwitchListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text(
                                          'Làm nguồn chung',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        value: t.isSharedSource,
                                        onChanged: (v) =>
                                            c.updateTargetSharedSource(t.id, v),
                                      ),
                                    ),
                                    Container(
                                      width: 1,
                                      height: 22,
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 6),
                                      color: AppTheme.border,
                                    ),
                                    Expanded(
                                      child: SwitchListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text(
                                          'Dùng nguồn chung',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        value: t.canUseSharedSources,
                                        onChanged: (v) => c
                                            .updateTargetCanUseSharedSources(
                                                t.id, v),
                                      ),
                                    ),
                                  ],
                                ),
                                Divider(height: 8, color: AppTheme.border),
                                SwitchListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text(
                                    'Không lưu tin nhắn',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Không lưu tin nhắn mới & tóm tắt phiên vào kho máy',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                  value: t.disableMessageStorage,
                                  onChanged: (v) =>
                                      c.setTargetDisableMessageStorage(t.id, v),
                                ),
                                if (t.canUseSharedSources) ...[
                                  SwitchListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text(
                                      'Cho phép gửi kèm file công văn, văn bản',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    subtitle: const Text(
                                      'Tự đính kèm file gốc từ nguồn chung khi cần thiết',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                    value: t.allowShareAttachments,
                                    onChanged: (v) => c
                                        .updateTargetAllowShareAttachments(
                                            t.id, v),
                                  ),
                                  const SizedBox(height: 4),
                                  Builder(
                                    builder: (_) {
                                      final available = allSharedSources
                                          .where((s) => s.id != t.id)
                                          .toList();
                                      if (available.isEmpty) {
                                        return Text(
                                          'Chưa có hội thoại nào bật "Làm nguồn chung". Hãy bật ở nhóm Trường / Chuyên môn trước.',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.textSecondary,
                                          ),
                                        );
                                      }
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            t.allowedSharedSourceIds.isEmpty
                                                ? 'Đang dùng tất cả nguồn chung (${available.length}). Chạm để chọn riêng:'
                                                : 'Chỉ chia sẻ từ ${t.allowedSharedSourceIds.length} nguồn đã chọn:',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: available.map((src) {
                                              final selected = t
                                                  .allowedSharedSourceIds
                                                  .contains(src.id);
                                              return FilterChip(
                                                label: Text(
                                                  src.name,
                                                  style: const TextStyle(
                                                      fontSize: 11.5),
                                                ),
                                                visualDensity:
                                                    VisualDensity.compact,
                                                selected: selected,
                                                onSelected: (_) => c
                                                    .toggleAllowedSharedSourceForTarget(
                                                        t.id, src.id),
                                              );
                                            }).toList(),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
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
                            DropdownButtonFormField<MessageNotifyThreshold?>(
                              initialValue: t.minNotifyImportance,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Lọc thông báo theo mức độ quan trọng tin',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              items: [
                                DropdownMenuItem<MessageNotifyThreshold?>(
                                  value: null,
                                  child: Text(
                                    'Theo cài đặt chung (${c.settings.minNotifyImportance.shortLabel})',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                                ...MessageNotifyThreshold.values.map(
                                  (th) => DropdownMenuItem<MessageNotifyThreshold?>(
                                    value: th,
                                    child: Text(
                                      th.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (val) =>
                                  c.updateTargetMinNotifyImportance(t.id, val),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                              decoration: BoxDecoration(
                                color: t.speakNotification
                                    ? AppTheme.softTint(const Color(0xFFF5F3FF))
                                    : AppTheme.softTint(const Color(0xFFF8FAFC)),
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
                                      ? AppTheme.softTint(const Color(0xFFF0FDFA))
                                      : AppTheme.softTint(const Color(0xFFF8FAFC)),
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
                                    Icon(
                                      Icons.auto_awesome_rounded,
                                      size: 16,
                                      color: AppTheme.primaryAdaptive,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Kịch bản: ${t.autoReplyPrompt}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.edit_rounded,
                                      size: 15,
                                      color: AppTheme.primaryAdaptive,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: t.proactiveCheckInEnabled
                                  ? AppTheme.softTint(const Color(0xFFECFDF5))
                                  : AppTheme.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: t.proactiveCheckInEnabled
                                    ? const Color(0xFF10B981).withOpacity(0.45)
                                    : AppTheme.border,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.favorite_outline_rounded,
                                      size: 16,
                                      color: t.proactiveCheckInEnabled
                                          ? const Color(0xFF059669)
                                          : AppTheme.textSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Hỏi thăm tự động định kỳ',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Switch.adaptive(
                                      value: t.proactiveCheckInEnabled,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      onChanged: (v) {
                                        c.updateTargetProactiveCheckIn(
                                          t.id,
                                          enabled: v,
                                        );
                                      },
                                    ),
                                  ],
                                ),
                                if (t.proactiveCheckInEnabled) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Tự gửi lời hỏi thăm tự nhiên (07:00–21:30) kể cả khi chưa rep:',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      for (final h in const [4, 6, 12, 24, 48])
                                        ChoiceChip(
                                          label: Text(
                                            h == 24
                                                ? 'Mỗi ngày'
                                                : (h == 48
                                                    ? '2 ngày'
                                                    : 'Mỗi ${h}h'),
                                            style: const TextStyle(fontSize: 11),
                                          ),
                                          selected:
                                              t.proactiveCheckInIntervalHours ==
                                                  h,
                                          visualDensity: VisualDensity.compact,
                                          onSelected: (_) {
                                            c.updateTargetProactiveCheckIn(
                                              t.id,
                                              intervalHours: h,
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: () =>
                                              _showEditCheckInTopicDialog(t),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppTheme.surface,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: AppTheme.border,
                                              ),
                                            ),
                                            child: Text(
                                              t.proactiveCheckInTopic
                                                      .trim()
                                                      .isEmpty
                                                  ? 'Chủ đề: Tự nhiên theo giờ & phong cách (chạm để sửa)'
                                                  : 'Chủ đề: ${t.proactiveCheckInTopic}',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: AppTheme.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                        ),
                                        onPressed: () async {
                                          final msg = await c
                                              .sendProactiveCheckInNow(t.id);
                                          if (mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              SnackBar(content: Text(msg)),
                                            );
                                          }
                                        },
                                        child: const Text(
                                          'Gửi thử',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                              decoration: BoxDecoration(
                                color: t.aiPersonaNotes.trim().isNotEmpty
                                    ? AppTheme.softTint(const Color(0xFFF0F9FF))
                                    : AppTheme.softTint(const Color(0xFFF8FAFC)),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: t.aiPersonaNotes.trim().isNotEmpty
                                      ? const Color(0xFFBAE6FD)
                                      : AppTheme.border,
                                ),
                              ),
                              child: Theme(
                                data: Theme.of(context)
                                    .copyWith(dividerColor: Colors.transparent),
                                child: ExpansionTile(
                                  tilePadding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 0),
                                  childrenPadding:
                                      const EdgeInsets.fromLTRB(10, 0, 10, 10),
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  leading: c.isLearningPersona(t.id)
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        )
                                      : Icon(
                                          Icons.record_voice_over_outlined,
                                          size: 18,
                                          color: t.aiPersonaNotes
                                                  .trim()
                                                  .isNotEmpty
                                              ? const Color(0xFF0284C7)
                                              : AppTheme.textSecondary,
                                        ),
                                  title: const Text(
                                    'Hồ sơ giao tiếp & phong cách (AI tự học)',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    c.isLearningPersona(t.id)
                                        ? 'Đang tải tin nhắn & phân tích cách xưng hô...'
                                        : (t.aiPersonaNotes.trim().isNotEmpty
                                            ? 'Đã ghi chú tự động • Chạm để xem/sửa'
                                            : 'Tự học vai trò, xưng hô & giọng điệu khi bật Tự trả lời'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  children: [
                                    if (t.aiPersonaNotes.trim().isNotEmpty)
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(10),
                                        margin:
                                            const EdgeInsets.only(bottom: 8),
                                        decoration: BoxDecoration(
                                          color: AppTheme.surface,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                              color: const Color(0xFFBAE6FD)),
                                        ),
                                        child: Text(
                                          t.aiPersonaNotes.trim(),
                                          style: TextStyle(
                                            fontSize: 12,
                                            height: 1.4,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                      )
                                    else
                                      Padding(
                                        padding: EdgeInsets.only(bottom: 8),
                                        child: Text(
                                          'Chưa có ghi chú tự học. Bấm "Tự học từ tin nhắn" để AI đọc lại tin nhắn của bạn và mọi người trong nhóm này.',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton.icon(
                                            onPressed: c.isLearningPersona(t.id)
                                                ? null
                                                : () => c
                                                    .learnTargetPersonaFromMessages(
                                                        t.id),
                                            style: OutlinedButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 6),
                                              minimumSize: const Size(0, 32),
                                            ),
                                            icon: const Icon(
                                                Icons.auto_fix_high_rounded,
                                                size: 15),
                                            label: Text(
                                              t.aiPersonaNotes.trim().isNotEmpty
                                                  ? 'Học lại'
                                                  : 'Tự học từ tin nhắn',
                                              style: const TextStyle(
                                                  fontSize: 11.5),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        FilledButton.tonalIcon(
                                          onPressed: () =>
                                              _showEditPersonaDialog(t),
                                          style: FilledButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 6),
                                            minimumSize: const Size(0, 32),
                                          ),
                                          icon: const Icon(Icons.edit_rounded,
                                              size: 15),
                                          label: const Text('Sửa',
                                              style: TextStyle(fontSize: 11.5)),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              decoration: BoxDecoration(
                                color: t.knowledgeFiles.isNotEmpty
                                    ? AppTheme.softTint(const Color(0xFFECFDF5))
                                    : AppTheme.softTint(const Color(0xFFF8FAFC)),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: t.knowledgeFiles.isNotEmpty
                                      ? const Color(0xFFA7F3D0)
                                      : AppTheme.border,
                                ),
                              ),
                              child: Theme(
                                data: Theme.of(context)
                                    .copyWith(dividerColor: Colors.transparent),
                                child: ExpansionTile(
                                  tilePadding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 0),
                                  childrenPadding:
                                      const EdgeInsets.fromLTRB(10, 0, 10, 10),
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  leading: Icon(
                                    Icons.psychology_rounded,
                                    size: 18,
                                    color: t.knowledgeFiles.isNotEmpty
                                        ? const Color(0xFF059669)
                                        : AppTheme.textSecondary,
                                  ),
                                  title: const Text(
                                    'Bộ não riêng của nhóm (Tài liệu AI)',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    t.knowledgeFiles.isEmpty
                                        ? 'Tải file riêng (PDF, Word, Excel, TXT) để AI trả lời nhóm này'
                                        : '${t.knowledgeFiles.length} tài liệu riêng đang kích hoạt',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: FilledButton.tonalIcon(
                                            onPressed: c.isImportingKnowledge
                                                ? null
                                                : () =>
                                                    _pickKnowledgeForTarget(t),
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  AppTheme.softTint(const Color(0xFFD1FAE5)),
                                              foregroundColor:
                                                  AppTheme.onSoftSuccess,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 6),
                                              minimumSize: const Size(0, 32),
                                            ),
                                            icon: c.isImportingKnowledge
                                                ? const SizedBox(
                                                    width: 14,
                                                    height: 14,
                                                    child:
                                                        CircularProgressIndicator(
                                                            strokeWidth: 2),
                                                  )
                                                : const Icon(
                                                    Icons.upload_file_rounded,
                                                    size: 15),
                                            label: const Text('Tải file lên',
                                                style:
                                                    TextStyle(fontSize: 11.5)),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              _showAddKnowledgeNoteDialog(t),
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 6),
                                            minimumSize: const Size(0, 32),
                                          ),
                                          icon: const Icon(
                                              Icons.note_add_outlined,
                                              size: 15),
                                          label: const Text('Ghi chú',
                                              style: TextStyle(fontSize: 11.5)),
                                        ),
                                      ],
                                    ),
                                    if (t.knowledgeFiles.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      ...t.knowledgeFiles.map((kf) => Container(
                                            margin: const EdgeInsets.only(
                                                bottom: 6),
                                            decoration: BoxDecoration(
                                              color: AppTheme.surface,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                  color:
                                                      const Color(0xFFA7F3D0)),
                                            ),
                                            child: ListTile(
                                              dense: true,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              contentPadding:
                                                  const EdgeInsets.fromLTRB(
                                                      10, 0, 4, 0),
                                              leading: Icon(
                                                kf.isAutoDownloaded
                                                    ? Icons.cloud_done_rounded
                                                    : Icons.description_outlined,
                                                size: 18,
                                                color: kf.isAutoDownloaded
                                                    ? const Color(0xFF2563EB)
                                                    : const Color(0xFF059669),
                                              ),
                                              title: Text(
                                                kf.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              subtitle: Text(
                                                '${kf.isAutoDownloaded ? "Tự tải" : "Bạn tải"} • ${kf.sizeLabel} • Chạm để mở',
                                                style: const TextStyle(
                                                    fontSize: 10.5),
                                              ),
                                              onTap: () async {
                                                final opened = await c
                                                    .openKnowledgeFile(kf);
                                                if (!opened && mounted) {
                                                  _showEditKnowledgeFileDialog(
                                                      t, kf);
                                                }
                                              },
                                              trailing: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  IconButton(
                                                    tooltip: 'Xem / sửa nội dung chữ',
                                                    icon: Icon(
                                                      Icons.edit_outlined,
                                                      size: 16,
                                                      color: AppTheme.textSecondary,
                                                    ),
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    onPressed: () =>
                                                        _showEditKnowledgeFileDialog(
                                                            t, kf),
                                                  ),
                                                  IconButton(
                                                    tooltip: 'Xóa tài liệu',
                                                    icon: const Icon(
                                                      Icons.delete_outline_rounded,
                                                      size: 17,
                                                      color: AppTheme.danger,
                                                    ),
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    onPressed: () =>
                                                        c.deleteKnowledgeFile(
                                                      fileId: kf.id,
                                                      targetId: t.id,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          )),
                                    ],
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
