import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../app_version.dart';
import '../models/app_settings.dart';
import '../models/knowledge_file.dart';
import '../services/phone_zalo_listener_service.dart';
import '../state/app_controller.dart';
import '../services/app_update_service.dart';
import '../services/offline_stt_service.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  final AppController controller;

  const SettingsScreen({super.key, required this.controller});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  OfflineSttStatus _sttStatus = const OfflineSttStatus();
  bool _sttDownloading = false;
  double _sttProgress = 0;
  String _sttStage = '';
  bool _sttTranscribing = false;
  bool _checkingUpdate = false;
  bool _autoUpdateEnabled = true;
  String? _updateStatusText;
  AppUpdateInfo? _latestUpdateInfo;
  String? _downloadedUpdatePath;
  late TextEditingController _promptCtrl;
  late TextEditingController _userFullNameCtrl;
  late TextEditingController _userAliasesCtrl;
  late TextEditingController _userRolesCtrl;
  late TextEditingController _userOtherInfoCtrl;
  late bool _strictPersonalFilter;
  late bool _autoFallback;
  late bool _desktopUa;
  late bool _autoScan;
  late int _scanInterval;
  late int _cooldown;
  late bool _autoScheduleReminders;
  late ReminderAlertMode _defaultReminderMode;
  late int _defaultLeadMinutes;
  late double _ttsSpeechRate;
  late TtsAudioStream _ttsAudioStream;
  late int _ttsBoostDb;
  late bool _ttsMaxStreamVolume;
  late bool _instantVoiceNotify;
  late bool _smartVoiceSummary;
  late bool _urgentRepeatThreeTimes;
  late int _urgentRepeatCount;
  late int _urgentRepeatInterval;
  late bool _keepPhoneZaloNotif;
  late bool _autoOpenUnread;
  late bool _phoneNotifListener;
  late bool _lockScreenAutoReply;
  late bool _pauseZaloWeb;
  late bool _simulateZaloBubble;
  late AutoSaveZaloFileMode _autoSaveZaloFileMode;
  late MessageNotifyThreshold _minNotifyImportance;
  int _knowledgeSegment = 0; // 0 = Của bạn, 1 = Tự động tải
  bool _isBackingUp = false;

  @override
  void initState() {
    super.initState();
    OfflineSttService.instance.getStatus().then((st) {
      if (mounted) setState(() => _sttStatus = st);
    });
    AppUpdateService.instance.isAutoUpdateEnabled().then((enabled) {
      final cachedInfo = AppUpdateService.instance.lastCheckedInfo;
      final cachedPath = AppUpdateService.instance.lastDownloadedPath;
      if (mounted) {
        setState(() {
          _autoUpdateEnabled = enabled;
          if (cachedInfo != null) {
            _latestUpdateInfo = cachedInfo;
            _downloadedUpdatePath = cachedPath;
            if (cachedInfo.hasUpdate) {
              _updateStatusText = cachedPath != null
                  ? 'Đã tải sẵn bản v${cachedInfo.latestVersion} — ấn Cập nhật để cài đặt!'
                  : 'Đã tìm thấy phiên bản mới v${cachedInfo.latestVersion}!';
            }
          }
        });
      }
    });
    final s = widget.controller.settings;
    _promptCtrl = TextEditingController(text: s.systemPrompt);
    _userFullNameCtrl = TextEditingController(text: s.userFullName);
    _userAliasesCtrl = TextEditingController(text: s.userAliases);
    _userRolesCtrl = TextEditingController(text: s.userRoles);
    _userOtherInfoCtrl = TextEditingController(text: s.userOtherInfo);
    _strictPersonalFilter = s.strictPersonalFilter;
    _autoFallback = s.autoFallbackApi;
    _desktopUa = s.useDesktopUserAgent;
    _autoScan = s.autoScanEnabled;
    _scanInterval = s.scanIntervalSeconds;
    _cooldown = s.autoReplyCooldownSeconds;
    _autoScheduleReminders = s.autoScheduleReminders;
    _defaultReminderMode = s.defaultReminderMode;
    _defaultLeadMinutes = s.defaultLeadMinutes;
    _ttsSpeechRate = s.ttsSpeechRate;
    _ttsAudioStream = s.ttsAudioStream;
    _ttsBoostDb = s.ttsBoostDb;
    _ttsMaxStreamVolume = s.ttsMaxStreamVolume;
    _instantVoiceNotify = s.instantVoiceNotifyEnabled;
    _smartVoiceSummary = s.smartVoiceSummaryEnabled;
    _urgentRepeatThreeTimes = s.urgentRepeatThreeTimes;
    _urgentRepeatCount = s.urgentRepeatCount.clamp(1, 5);
    _urgentRepeatInterval = s.urgentRepeatIntervalMinutes;
    _keepPhoneZaloNotif = s.keepPhoneZaloNotifications;
    _autoOpenUnread = s.autoOpenUnreadMonitored;
    _phoneNotifListener = s.phoneNotifListenerEnabled;
    _lockScreenAutoReply = s.lockScreenAutoReplyEnabled;
    _pauseZaloWeb = s.pauseZaloWebForPhoneNotif;
    _simulateZaloBubble = s.simulateZaloBubbleAfterReply;
    _autoSaveZaloFileMode = s.autoSaveZaloFileMode;
    _minNotifyImportance = s.minNotifyImportance;
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _userFullNameCtrl.dispose();
    _userAliasesCtrl.dispose();
    _userRolesCtrl.dispose();
    _userOtherInfoCtrl.dispose();
    super.dispose();
  }

  Color _providerColor(AiProvider p) {
    switch (p) {
      case AiProvider.gemini:
        return const Color(0xFF2563EB);
      case AiProvider.groq:
        return const Color(0xFFEA580C);
      case AiProvider.openai:
        return const Color(0xFF059669);
      case AiProvider.custom:
        return const Color(0xFF7C3AED);
    }
  }

  Widget _buildApiSlotDropdown({
    required String label,
    required String currentId,
    required List<AiApiProfile> profiles,
    required ValueChanged<String> onChanged,
  }) {
    final validIds = profiles.map((p) => p.id).toSet();
    final safeVal = validIds.contains(currentId) ? currentId : '';
    return DropdownButtonFormField<String>(
      value: safeVal,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
      items: [
        const DropdownMenuItem<String>(
          value: '',
          child: Text('Dùng API chính mặc định', style: TextStyle(fontSize: 13)),
        ),
        ...profiles.map(
          (p) => DropdownMenuItem<String>(
            value: p.id,
            child: Text(
              '${p.name} (${p.provider.displayName})',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Future<void> _saveGeneralSettings({bool showToast = true}) async {
    final s = widget.controller.settings;
    final updated = s.copyWith(
      autoFallbackApi: _autoFallback,
      systemPrompt: _promptCtrl.text.trim(),
      useDesktopUserAgent: _desktopUa,
      autoScanEnabled: _autoScan,
      scanIntervalSeconds: _scanInterval,
      autoReplyCooldownSeconds: _cooldown,
      autoScheduleReminders: _autoScheduleReminders,
      defaultReminderMode: _defaultReminderMode,
      defaultLeadMinutes: _defaultLeadMinutes,
      ttsSpeechRate: _ttsSpeechRate,
      ttsAudioStream: _ttsAudioStream,
      ttsBoostDb: _ttsBoostDb,
      ttsMaxStreamVolume: _ttsMaxStreamVolume,
      instantVoiceNotifyEnabled: _instantVoiceNotify,
      smartVoiceSummaryEnabled: _smartVoiceSummary,
      urgentRepeatThreeTimes: _urgentRepeatThreeTimes,
      urgentRepeatCount: _urgentRepeatCount,
      urgentRepeatIntervalMinutes: _urgentRepeatInterval,
      keepPhoneZaloNotifications: _keepPhoneZaloNotif,
      autoOpenUnreadMonitored: _autoOpenUnread,
      userFullName: _userFullNameCtrl.text.trim(),
      userAliases: _userAliasesCtrl.text.trim(),
      userRoles: _userRolesCtrl.text.trim(),
      userOtherInfo: _userOtherInfoCtrl.text.trim(),
      strictPersonalFilter: _strictPersonalFilter,
      phoneNotifListenerEnabled: _phoneNotifListener,
      lockScreenAutoReplyEnabled: _lockScreenAutoReply,
      pauseZaloWebForPhoneNotif: _pauseZaloWeb,
      simulateZaloBubbleAfterReply: _simulateZaloBubble,
      autoSaveZaloFileMode: _autoSaveZaloFileMode,
      minNotifyImportance: _minNotifyImportance,
    );
    await widget.controller.updateSettings(updated);
    if (showToast && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã lưu cài đặt hệ thống & báo thức.')),
      );
    }
  }

  Future<void> _showApiEditorDialog({AiApiProfile? existing}) async {
    var provider = existing?.provider ?? AiProvider.gemini;
    final nameCtrl = TextEditingController(
      text: existing?.name ?? provider.displayName,
    );
    final keyCtrl = TextEditingController(text: existing?.apiKey ?? '');
    final modelCtrl = TextEditingController(
      text: existing?.model ?? provider.defaultModel,
    );
    final baseUrlCtrl = TextEditingController(
      text: existing?.baseUrl ?? provider.defaultBaseUrl,
    );
    var enabled = existing?.enabled ?? true;
    var obscure = true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Thêm AI API mới' : 'Sửa AI API'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<AiProvider>(
                  initialValue: provider,
                  decoration: const InputDecoration(
                    labelText: 'Nhà cung cấp',
                    isDense: true,
                  ),
                  items: AiProvider.values
                      .map((p) => DropdownMenuItem(
                            value: p,
                            child: Text(p.displayName),
                          ))
                      .toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    setDlg(() {
                      final oldDefaultName = provider.displayName;
                      provider = val;
                      if (nameCtrl.text.trim().isEmpty ||
                          nameCtrl.text.trim() == oldDefaultName) {
                        nameCtrl.text = val.displayName;
                      }
                      modelCtrl.text = val.defaultModel;
                      baseUrlCtrl.text = val.defaultBaseUrl;
                    });
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên gợi nhớ (VD: Groq Chính, ChatGPT Dự phòng)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: keyCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'API Key',
                    hintText: provider.keyHint,
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(
                          obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setDlg(() => obscure = !obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: modelCtrl,
                  decoration: InputDecoration(
                    labelText: 'Model',
                    hintText: provider.defaultModel,
                    isDense: true,
                  ),
                ),
                if (provider == AiProvider.custom ||
                    provider == AiProvider.groq ||
                    provider == AiProvider.openai) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: baseUrlCtrl,
                    decoration: InputDecoration(
                      labelText: 'Base URL',
                      hintText: provider.defaultBaseUrl,
                      isDense: true,
                    ),
                  ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Kích hoạt API này'),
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
                if (keyCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Lưu API'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && keyCtrl.text.trim().isNotEmpty) {
      final profile = AiApiProfile(
        id: existing?.id ?? 'api_${DateTime.now().microsecondsSinceEpoch}',
        name: nameCtrl.text.trim().isEmpty
            ? provider.displayName
            : nameCtrl.text.trim(),
        provider: provider,
        apiKey: keyCtrl.text.trim(),
        model: modelCtrl.text.trim().isEmpty
            ? provider.defaultModel
            : modelCtrl.text.trim(),
        baseUrl: baseUrlCtrl.text.trim().isEmpty
            ? provider.defaultBaseUrl
            : baseUrlCtrl.text.trim(),
        enabled: enabled,
      );
      await widget.controller.addOrUpdateApiProfile(profile);
    }
  }

  Future<void> _pickGlobalKnowledgeFile() async {
    final msg = await widget.controller.pickAndAddKnowledgeFile();
    if (msg.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    }
  }

  Future<void> _showAddGlobalKnowledgeNoteDialog() async {
    final titleCtrl = TextEditingController();
    final contentCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm vào Dữ liệu dùng chung'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên tài liệu / ghi chú',
                  hintText: 'VD: Lịch công tác, Quy định chung, SĐT liên hệ...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: contentCtrl,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'Nội dung dữ liệu chung cho AI',
                  hintText: 'Nhập hoặc dán dữ liệu dùng chung cho mọi nhóm chat...',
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
      );
    }
  }

  Future<void> _showEditGlobalKnowledgeDialog(
    KnowledgeFile file, {
    String? targetId,
  }) async {
    final nameCtrl = TextEditingController(text: file.name);
    final contentCtrl = TextEditingController(text: file.contentText);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          file.isAutoDownloaded
              ? 'Xem / Sửa dữ liệu tự động tải'
              : 'Xem / Sửa dữ liệu của bạn',
        ),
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
        targetId: targetId,
      );
    } else if (action == 'save' && contentCtrl.text.trim().isNotEmpty) {
      await widget.controller.updateKnowledgeFileContent(
        fileId: file.id,
        name: nameCtrl.text.trim(),
        content: contentCtrl.text.trim(),
        targetId: targetId,
      );
    }
  }

  Widget _buildCompactKnowledgeRow({
    required AppController c,
    required KnowledgeFile kf,
    String? targetId,
    String? groupLabel,
  }) {
    final isAuto = kf.isAutoDownloaded;
    final accent = isAuto ? const Color(0xFF2563EB) : const Color(0xFF059669);
    final bg = isAuto ? AppTheme.softTint(const Color(0xFFEFF6FF)) : AppTheme.softTint(const Color(0xFFECFDF5));
    final border = isAuto ? const Color(0xFFBFDBFE) : const Color(0xFFA7F3D0);
    final originLabel = isAuto
        ? (groupLabel != null && groupLabel.isNotEmpty
            ? 'Nhóm: $groupLabel'
            : (kf.sourceGroup.isNotEmpty
                ? 'Nhóm: ${kf.sourceGroup}'
                : 'Tự động tải'))
        : 'Bạn tải lên';

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          final opened = await c.openKnowledgeFile(kf);
          if (!opened && mounted) {
            _showEditGlobalKnowledgeDialog(kf, targetId: targetId);
          }
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
          child: Row(
            children: [
              Icon(
                isAuto
                    ? Icons.cloud_done_rounded
                    : Icons.description_rounded,
                color: accent,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kf.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    Text(
                      '$originLabel • ${kf.sizeLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: isAuto
                            ? AppTheme.onSoftInfo
                            : AppTheme.onSoftSuccess,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Sửa nội dung',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: Icon(
                  Icons.edit_outlined,
                  color: AppTheme.textSecondary,
                  size: 17,
                ),
                onPressed: () =>
                    _showEditGlobalKnowledgeDialog(kf, targetId: targetId),
              ),
              IconButton(
                tooltip: 'Xóa tài liệu',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppTheme.danger,
                  size: 18,
                ),
                onPressed: () => c.deleteKnowledgeFile(
                  fileId: kf.id,
                  targetId: targetId,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _syncFieldsFromSettings() {
    final s = widget.controller.settings;
    setState(() {
      _promptCtrl.text = s.systemPrompt;
      _userFullNameCtrl.text = s.userFullName;
      _userAliasesCtrl.text = s.userAliases;
      _userRolesCtrl.text = s.userRoles;
      _userOtherInfoCtrl.text = s.userOtherInfo;
      _strictPersonalFilter = s.strictPersonalFilter;
      _autoFallback = s.autoFallbackApi;
      _desktopUa = s.useDesktopUserAgent;
      _autoScan = s.autoScanEnabled;
      _scanInterval = s.scanIntervalSeconds;
      _cooldown = s.autoReplyCooldownSeconds;
      _autoScheduleReminders = s.autoScheduleReminders;
      _defaultReminderMode = s.defaultReminderMode;
      _defaultLeadMinutes = s.defaultLeadMinutes;
      _ttsSpeechRate = s.ttsSpeechRate;
      _ttsAudioStream = s.ttsAudioStream;
      _ttsBoostDb = s.ttsBoostDb;
      _ttsMaxStreamVolume = s.ttsMaxStreamVolume;
      _instantVoiceNotify = s.instantVoiceNotifyEnabled;
      _smartVoiceSummary = s.smartVoiceSummaryEnabled;
      _urgentRepeatThreeTimes = s.urgentRepeatThreeTimes;
      _urgentRepeatInterval = s.urgentRepeatIntervalMinutes;
      _keepPhoneZaloNotif = s.keepPhoneZaloNotifications;
      _autoOpenUnread = s.autoOpenUnreadMonitored;
      _phoneNotifListener = s.phoneNotifListenerEnabled;
      _lockScreenAutoReply = s.lockScreenAutoReplyEnabled;
      _pauseZaloWeb = s.pauseZaloWebForPhoneNotif;
      _simulateZaloBubble = s.simulateZaloBubbleAfterReply;
      _autoSaveZaloFileMode = s.autoSaveZaloFileMode;
      _minNotifyImportance = s.minNotifyImportance;
    });
  }

  Future<void> _handleExportBackup() async {
    await _saveGeneralSettings(showToast: false);
    setState(() => _isBackingUp = true);
    try {
      final msg = await widget.controller.exportBackupToFile();
      if (msg.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
        );
      }
    } finally {
      if (mounted) setState(() => _isBackingUp = false);
    }
  }

  Future<void> _handleRestoreBackup() async {
    setState(() => _isBackingUp = true);
    try {
      final info = await widget.controller.pickAndInspectBackupFile();
      if (info == null || !mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Xác nhận khôi phục dữ liệu'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tệp: ${info['fileName']}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if ((info['appVersion'] as String).isNotEmpty)
                Text('Phiên bản tạo: v${info['appVersion']}'),
              const SizedBox(height: 8),
              Text('• ${info['apiCount']} cấu hình AI API'),
              Text('• ${info['targetCount']} nhóm/người theo dõi (kèm phong cách AI tự học)'),
              Text('• ${info['globalKbCount']} tài liệu Dữ liệu dùng chung'),
              Text('• ${info['groupKbCount']} tài liệu Bộ não riêng từng nhóm'),
              Text('• ${info['taskCount']} đầu việc & ${info['reminderCount']} lịch hẹn'),
              const SizedBox(height: 10),
              const Text(
                'Dữ liệu hiện tại trên máy sẽ được thay thế bằng bản sao lưu này.',
                style: TextStyle(fontSize: 12, color: AppTheme.danger),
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
              child: const Text('Khôi phục ngay'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        final msg = await widget.controller.restoreFromBackupData(
          info['data'] as Map<String, dynamic>,
        );
        _syncFieldsFromSettings();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không khôi phục được: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isBackingUp = false);
    }
  }

  Widget _buildSubSectionHeader(IconData icon, String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppTheme.primaryAdaptive),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppTheme.primaryAdaptive,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionRow({
    required String title,
    required String subtitle,
    required bool granted,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            granted ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            color: granted ? AppTheme.success : AppTheme.warning,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    color: AppTheme.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (granted)
            const AppTagPill(label: 'Đã cấp', color: AppTheme.success)
          else
            OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Cấp quyền', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.permissions;
    final profiles = c.settings.apiProfiles;
    final activeProfile = c.settings.activeProfile;
    final activeId = activeProfile?.id ?? c.settings.activeApiId;
    final enabledApiCount =
        profiles.where((e) => e.enabled && e.apiKey.trim().isNotEmpty).length;
    final grantedCount = 6 - p.missingCount;

    const leadPresets = [0, 5, 10, 15, 30, 45, 60, 120, 180, 720, 1440];
    const urgentIntervals = [1, 2, 5, 10];

    final apiSubtitle = activeProfile != null
        ? 'Đang dùng: ${activeProfile.name} • $enabledApiCount/${profiles.length} API bật'
        : 'Chưa có API Key — chạm để thêm Gemini / Groq / ChatGPT';

    final alarmSummaryParts = <String>[
      _minNotifyImportance.shortLabel,
      if (_instantVoiceNotify) 'Giọng nói tức thời',
      if (_urgentRepeatThreeTimes) 'Nhắc gấp ${_urgentRepeatCount}x',
      if (_autoScheduleReminders)
        (_defaultLeadMinutes == 0
            ? 'Nhắc đúng giờ'
            : 'Nhắc trước $_defaultLeadMinutes phút'),
    ];
    final alarmSubtitle = alarmSummaryParts.isNotEmpty
        ? alarmSummaryParts.join(' • ')
        : 'Đang tắt nhắc nhở tự động';

    final zaloSummaryParts = <String>[
      _autoScan ? 'Quét mỗi ${_scanInterval}s' : 'Quét thủ công',
      if (_keepPhoneZaloNotif) 'Giữ thông báo máy',
      if (_autoOpenUnread) 'Tự mở nhóm mới',
    ];

    final hasProfile = _userFullNameCtrl.text.trim().isNotEmpty ||
        _userAliasesCtrl.text.trim().isNotEmpty ||
        _userRolesCtrl.text.trim().isNotEmpty ||
        _userOtherInfoCtrl.text.trim().isNotEmpty;
    final profileSubtitle = !hasProfile
        ? 'Chưa khai báo (AI sẽ gom toàn bộ việc trong nhóm)'
        : [
            if (_userFullNameCtrl.text.trim().isNotEmpty)
              _userFullNameCtrl.text.trim(),
            if (_userRolesCtrl.text.trim().isNotEmpty)
              _userRolesCtrl.text.trim(),
            if (_userOtherInfoCtrl.text.trim().isNotEmpty)
              _userOtherInfoCtrl.text.trim(),
            if (_strictPersonalFilter) 'Lọc riêng cho tôi',
          ].join(' • ');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cài đặt hệ thống'),
        actions: [
          IconButton(
            tooltip:
                'Đổi giao diện (${widget.controller.settings.themeMode.label})',
            icon: Icon(
              widget.controller.settings.themeMode == AppThemeMode.dark
                  ? Icons.dark_mode_rounded
                  : (widget.controller.settings.themeMode == AppThemeMode.light
                      ? Icons.light_mode_rounded
                      : Icons.brightness_auto_rounded),
            ),
            onPressed: () {
              final cur = widget.controller.settings.themeMode;
              final next = cur == AppThemeMode.system
                  ? AppThemeMode.dark
                  : (cur == AppThemeMode.dark
                      ? AppThemeMode.light
                      : AppThemeMode.system);
              widget.controller.setThemeMode(next);
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: () => _saveGeneralSettings(),
              icon: const Icon(Icons.check_rounded, size: 17),
              label: const Text('Lưu'),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: AppTheme.border),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        children: [
          // 0. GIAO DIỆN HIỂN THỊ (SÁNG / TỐI / HỆ THỐNG)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        AppTheme.isDark
                            ? Icons.dark_mode_rounded
                            : Icons.light_mode_rounded,
                        size: 20,
                        color: AppTheme.primaryAdaptive,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Giao diện hiển thị',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        widget.controller.settings.themeMode.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryAdaptive,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<AppThemeMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment<AppThemeMode>(
                          value: AppThemeMode.system,
                          icon: Icon(Icons.brightness_auto_rounded, size: 16),
                          label: Text('Hệ thống', style: TextStyle(fontSize: 12.5)),
                        ),
                        ButtonSegment<AppThemeMode>(
                          value: AppThemeMode.light,
                          icon: Icon(Icons.light_mode_rounded, size: 16),
                          label: Text('Sáng', style: TextStyle(fontSize: 12.5)),
                        ),
                        ButtonSegment<AppThemeMode>(
                          value: AppThemeMode.dark,
                          icon: Icon(Icons.dark_mode_rounded, size: 16),
                          label: Text('Tối', style: TextStyle(fontSize: 12.5)),
                        ),
                      ],
                      selected: {widget.controller.settings.themeMode},
                      onSelectionChanged: (sel) {
                        if (sel.isNotEmpty) {
                          widget.controller.setThemeMode(sel.first);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // 1. QUẢN LÝ AI API
          Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              initiallyExpanded: activeProfile == null,
              leading: Icon(
                Icons.hub_rounded,
                color: activeProfile == null
                    ? const Color(0xFFF37021)
                    : AppTheme.primaryAdaptive,
              ),
              title: const Text(
                'Quản lý AI API',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              subtitle: Text(
                apiSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: activeProfile == null
                      ? FontWeight.w600
                      : FontWeight.normal,
                  color: activeProfile == null
                      ? const Color(0xFFF37021)
                      : AppTheme.textSecondary,
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Hỗ trợ Gemini, Groq, ChatGPT & tự chuyển dự phòng',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          onPressed: () => _showApiEditorDialog(),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.primarySoft,
                            foregroundColor: AppTheme.primaryAdaptive,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            minimumSize: const Size(0, 32),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label:
                              const Text('Thêm', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (profiles.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.softTint(const Color(0xFFF8FAFC)),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Text(
                          'Chưa có API nào. Bấm "Thêm" để nhập key Google Gemini, Groq hoặc ChatGPT.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      )
                    else
                      ...profiles.map((api) {
                        final isActive = api.id == activeId;
                        final pColor = _providerColor(api.provider);
                        final masked = api.apiKey.length > 8
                            ? '${api.apiKey.substring(0, 4)}••••${api.apiKey.substring(api.apiKey.length - 4)}'
                            : '••••';
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.fromLTRB(6, 8, 8, 8),
                          decoration: BoxDecoration(
                            color: isActive
                                ? AppTheme.primarySoft.withValues(alpha: 0.45)
                                : AppTheme.softTint(const Color(0xFFF8FAFC)),
                            border: Border.all(
                              color:
                                  isActive ? AppTheme.primaryAdaptive : AppTheme.border,
                              width: isActive ? 1.4 : 1,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: 'Chọn làm API chính',
                                icon: Icon(
                                  isActive
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: isActive
                                      ? AppTheme.primaryAdaptive
                                      : AppTheme.textSecondary,
                                  size: 21,
                                ),
                                onPressed: () => c.setActiveApiProfile(api.id),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            api.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        AppTagPill(
                                          label: api.provider.displayName,
                                          color: pColor,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${api.effectiveModel} • $masked',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: api.enabled,
                                onChanged: (v) =>
                                    c.toggleApiProfileEnabled(api.id, v),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    _showApiEditorDialog(existing: api),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded,
                                    size: 18, color: AppTheme.danger),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => c.deleteApiProfile(api.id),
                              ),
                            ],
                          ),
                        );
                      }),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tự động chuyển API dự phòng khi lỗi',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Tự thử các API đang bật còn lại khi hết quota hoặc lỗi mạng',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _autoFallback,
                      onChanged: (v) => setState(() => _autoFallback = v),
                    ),
                    if (widget.controller.settings.orderedActiveProfiles.isNotEmpty) ...[
                      const Divider(height: 18),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Phân luồng API riêng theo chức năng (Tiết kiệm token)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryAdaptive,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Gắn API riêng (ví dụ Groq cho trả lời nhanh, Gemini cho đọc ảnh/PDF) để chia tải và giảm tối đa quota mỗi key.',
                          style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildApiSlotDropdown(
                        label: '1. Tự trả lời tin nhắn & Màn hình khóa',
                        currentId: widget.controller.settings.apiIdForAutoReply,
                        profiles: widget.controller.settings.orderedActiveProfiles,
                        onChanged: (val) => widget.controller.updateSettings(
                          widget.controller.settings.copyWith(apiIdForAutoReply: val),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildApiSlotDropdown(
                        label: '2. Phân tích tin, tóm tắt & đặt lịch hẹn',
                        currentId: widget.controller.settings.apiIdForMessageAnalysis,
                        profiles: widget.controller.settings.orderedActiveProfiles,
                        onChanged: (val) => widget.controller.updateSettings(
                          widget.controller.settings.copyWith(apiIdForMessageAnalysis: val),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildApiSlotDropdown(
                        label: '3. Đọc & phân tích tệp tài liệu / ảnh / PDF',
                        currentId: widget.controller.settings.apiIdForFileAnalysis,
                        profiles: widget.controller.settings.orderedActiveProfiles,
                        onChanged: (val) => widget.controller.updateSettings(
                          widget.controller.settings.copyWith(apiIdForFileAnalysis: val),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildApiSlotDropdown(
                        label: '4. Học kịch bản & Hỏi đáp AI thủ công',
                        currentId: widget.controller.settings.apiIdForPersonaAndChat,
                        profiles: widget.controller.settings.orderedActiveProfiles,
                        onChanged: (val) => widget.controller.updateSettings(
                          widget.controller.settings.copyWith(apiIdForPersonaAndChat: val),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // 2. HỒ SƠ CÁ NHÂN & LỌC VIỆC CỦA TÔI
          Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              initiallyExpanded: !hasProfile,
              leading: Icon(
                Icons.badge_rounded,
                color: !hasProfile ? const Color(0xFFF37021) : AppTheme.primaryAdaptive,
              ),
              title: const Text(
                'Hồ sơ cá nhân & Lọc việc của tôi',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              subtitle: Text(
                profileSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: !hasProfile ? FontWeight.w600 : FontWeight.normal,
                  color: !hasProfile
                      ? const Color(0xFFF37021)
                      : AppTheme.textSecondary,
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Áp dụng chung cho mọi nhóm để AI phân biệt đúng thông báo/lời nhắc dành cho bạn và bỏ qua việc giao riêng cho người khác.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _userFullNameCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Họ và tên',
                        hintText: 'VD: Dương Ngọc Tú',
                        prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _userAliasesCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Tên gọi / biệt danh / @tag trong nhóm',
                        hintText: 'VD: Tú, Thầy Tú, @Tu, DNT',
                        prefixIcon: Icon(Icons.alternate_email_rounded, size: 19),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _userRolesCtrl,
                      maxLines: 2,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Chức vụ, lớp phụ trách, môn dạy, tổ chuyên môn',
                        hintText: 'VD: GVCN lớp 7A, dạy Tin học, Tổ KHTN',
                        prefixIcon: Icon(Icons.work_outline_rounded, size: 19),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _userOtherInfoCtrl,
                      maxLines: 3,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Thông tin khác (kiêm nhiệm, ban/nhóm, ghi chú riêng)',
                        hintText:
                            'VD: Ban quản lý bán trú, phụ trách CNTT, Công đoàn, lịch trực thứ 4, lớp con đang học...',
                        prefixIcon: Icon(Icons.notes_rounded, size: 19),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'Chỉ báo việc & báo thức liên quan đến tôi',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Bỏ qua việc/lịch giao đích danh cho người, lớp hoặc tổ khác; vẫn giữ thông báo chung cả nhóm.',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _strictPersonalFilter,
                      onChanged: (v) =>
                          setState(() => _strictPersonalFilter = v),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // 2B. DỮ LIỆU DÙNG CHUNG (TÁCH BIỆT DỮ LIỆU NGƯỜI DÙNG & TỰ ĐỘNG TẢI)
          Builder(builder: (context) {
            final userFiles = c.settings.globalKnowledgeFiles
                .where((f) => !f.isAutoDownloaded)
                .toList();
            final autoEntries = <Map<String, dynamic>>[];
            final seenAutoIds = <String>{};
            for (final f in c.settings.globalKnowledgeFiles) {
              if (f.isAutoDownloaded && seenAutoIds.add(f.id)) {
                autoEntries.add({'file': f, 'targetId': null, 'group': f.sourceGroup});
              }
            }
            for (final t in c.targets) {
              for (final f in t.knowledgeFiles) {
                if (f.isAutoDownloaded && seenAutoIds.add(f.id)) {
                  autoEntries.add({'file': f, 'targetId': t.id, 'group': t.name});
                }
              }
            }
            final totalCount = userFiles.length + autoEntries.length;
            final summarySubtitle = totalCount == 0
                ? 'Tải file PDF, Word, Excel, TXT hoặc xem dữ liệu Zalo tự động tải'
                : '${userFiles.length} của bạn • ${autoEntries.length} tự động tải';

            return Card(
              clipBehavior: Clip.antiAlias,
              margin: EdgeInsets.zero,
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                leading: Icon(
                  Icons.psychology_rounded,
                  color: totalCount > 0
                      ? const Color(0xFF059669)
                      : AppTheme.primaryAdaptive,
                ),
                title: const Text(
                  'Dữ liệu dùng chung',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                subtitle: Text(
                  summarySubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSecondary,
                  ),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Thanh chuyển gọn 2 nhóm: Dữ liệu của bạn | Tự động tải
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: AppTheme.softTint(const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(() => _knowledgeSegment = 0),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 7, horizontal: 6),
                                  decoration: BoxDecoration(
                                    color: _knowledgeSegment == 0
                                        ? const Color(0xFF059669)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.person_rounded,
                                        size: 15,
                                        color: _knowledgeSegment == 0
                                            ? Colors.white
                                            : const Color(0xFF059669),
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          'Của bạn (${userFiles.length})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: _knowledgeSegment == 0
                                                ? Colors.white
                                                : AppTheme.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(() => _knowledgeSegment = 1),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 7, horizontal: 6),
                                  decoration: BoxDecoration(
                                    color: _knowledgeSegment == 1
                                        ? const Color(0xFF2563EB)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.cloud_download_rounded,
                                        size: 15,
                                        color: _knowledgeSegment == 1
                                            ? Colors.white
                                            : const Color(0xFF2563EB),
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          'Tự động tải (${autoEntries.length})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: _knowledgeSegment == 1
                                                ? Colors.white
                                                : AppTheme.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_knowledgeSegment == 0) ...[
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: c.isImportingKnowledge
                                    ? null
                                    : _pickGlobalKnowledgeFile,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.softTint(const Color(0xFFD1FAE5)),
                                  foregroundColor: AppTheme.onSoftSuccess,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                  minimumSize: const Size(0, 36),
                                ),
                                icon: c.isImportingKnowledge
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const Icon(Icons.upload_file_rounded,
                                        size: 17),
                                label: const Text('Tải file lên',
                                    style: TextStyle(fontSize: 12.5)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _showAddGlobalKnowledgeNoteDialog,
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                                minimumSize: const Size(0, 36),
                              ),
                              icon: const Icon(Icons.note_add_outlined,
                                  size: 16),
                              label: const Text('Ghi chú',
                                  style: TextStyle(fontSize: 12.5)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (userFiles.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppTheme.softTint(const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: Text(
                              'Chưa có tài liệu nào do bạn tải lên. Hỗ trợ PDF, Word, Excel, TXT, CSV, ảnh văn bản.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          )
                        else
                          ...userFiles.map((kf) => _buildCompactKnowledgeRow(
                                c: c,
                                kf: kf,
                              )),
                      ] else ...[
                        DropdownButtonFormField<AutoSaveZaloFileMode>(
                          initialValue: _autoSaveZaloFileMode,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Chế độ tự động lưu file từ Zalo',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 10, vertical: 9),
                          ),
                          items: AutoSaveZaloFileMode.values
                              .map((m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(
                                      m.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _autoSaveZaloFileMode = v);
                              widget.controller.updateSettings(
                                widget.controller.settings
                                    .copyWith(autoSaveZaloFileMode: v),
                              );
                            }
                          },
                        ),
                        if (autoEntries.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Chạm để mở file, bấm bút để sửa hoặc xóa:',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: AppTheme.danger,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () async {
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text(
                                          'Xóa toàn bộ dữ liệu tự động tải?'),
                                      content: const Text(
                                        'Chỉ xóa các file hệ thống tự tải từ Zalo. Dữ liệu do bạn tự tải lên vẫn được giữ nguyên.',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, false),
                                          child: const Text('Hủy'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, true),
                                          child: const Text('Xóa hết'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (ok == true) {
                                    final n = await c
                                        .clearAutoDownloadedKnowledgeFiles();
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                              'Đã xóa $n file tự động tải.'),
                                        ),
                                      );
                                    }
                                  }
                                },
                                child: const Text('Xóa hết',
                                    style: TextStyle(fontSize: 11.5)),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 6),
                        if (autoEntries.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppTheme.softTint(const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: Text(
                              'Chưa có file nào được tự động tải từ Zalo. Khi các nhóm hoặc người dùng theo dõi gửi tài liệu, công văn hoặc ảnh chụp phù hợp, file sẽ xuất hiện tại đây.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          )
                        else
                          ...autoEntries.map((entry) =>
                              _buildCompactKnowledgeRow(
                                c: c,
                                kf: entry['file'] as KnowledgeFile,
                                targetId: entry['targetId'] as String?,
                                groupLabel: entry['group'] as String?,
                              )),
                      ],
                    ],
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 10),

          // 2B+. KHO TIN NHẮN MÃ HÓA KHÔNG GIỚI HẠN (AES-256)
          Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              leading: const Icon(
                Icons.enhanced_encryption_rounded,
                color: Color(0xFF059669),
              ),
              title: const Text(
                'Kho tin nhắn mã hóa (AES-256)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              subtitle: Text(
                '${widget.controller.vaultStats.totalMessages} tin đã lưu • ${widget.controller.vaultStats.vaultSizeLabel} (${widget.controller.vaultStats.targetFileCount} hội thoại)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSecondary,
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mọi tin nhắn được nén Gzip & mã hóa phần cứng Android Keystore (AES-256-GCM) theo từng hội thoại, không bị cắt ở mốc 1.000 tin để AI tra cứu sâu cả năm học.\n'
                      '• Kho tin nhắn mã hóa: ${widget.controller.vaultStats.totalMessages} tin / ${widget.controller.vaultStats.vaultSizeLabel}\n'
                      '• Kho tệp gốc đã tải: ${widget.controller.vaultStats.cachedAttachmentCount} tệp / ${widget.controller.vaultStats.attachmentSizeLabel}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              await widget.controller.refreshVaultStats();
                              if (mounted) setState(() {});
                            },
                            icon: const Icon(Icons.refresh_rounded, size: 17),
                            label: const Text('Cập nhật số liệu',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: () async {
                              final msg = await widget.controller
                                  .cleanOldCachedFiles(olderThanDays: 30);
                              if (!mounted) return;
                              setState(() {});
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(msg)),
                              );
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.softTint(const Color(0xFFFEF3C7)),
                              foregroundColor: AppTheme.onSoftWarning,
                            ),
                            icon: const Icon(Icons.cleaning_services_rounded,
                                size: 17),
                            label: const Text('Dọn file > 30 ngày',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: widget.controller.vaultStats.totalMessages == 0
                            ? null
                            : () => _confirmAndDeleteAllVaultMessages(),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.softTint(const Color(0xFFFEE2E2)),
                          foregroundColor: AppTheme.onSoftDanger,
                        ),
                        icon: const Icon(Icons.lock_outline_rounded, size: 16),
                        label: const Text('Xóa toàn bộ tin đã lưu (cần khóa màn hình)',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ),
                    if (widget.controller.vaultStats.targetStats.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Thống kê tin nhắn theo hội thoại (xóa cần xác nhận khóa màn hình):',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 240),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceSubtle,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: widget.controller.vaultStats.targetStats.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: AppTheme.border,
                          ),
                          itemBuilder: (_, idx) {
                            final st = widget.controller.vaultStats.targetStats[idx];
                            final noSave = widget.controller
                                .isTargetStorageDisabled(st.targetName);
                            String rangeStr = '';
                            if (st.oldestAt != null && st.newestAt != null) {
                              String fmt(DateTime d) =>
                                  '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
                              rangeStr = ' • ${fmt(st.oldestAt!)} – ${fmt(st.newestAt!)}';
                            }
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 2,
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      st.targetName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (noSave)
                                    Container(
                                      margin: const EdgeInsets.only(left: 6),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: AppTheme.softTint(const Color(0xFFFEF3C7)),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'Không lưu',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.onSoftWarning,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Text(
                                '${st.messageCount} tin • ${st.sizeLabel}$rangeStr',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              trailing: IconButton(
                                tooltip: 'Xóa tin nhắn của hội thoại này',
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                  color: AppTheme.danger,
                                ),
                                onPressed: () =>
                                    _confirmAndDeleteTargetVaultMessages(st.targetName),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // 2B2. PHIÊN ÂM GIỌNG NÓI & VIDEO OFFLINE (0Đ)
          Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              leading: Icon(
                Icons.graphic_eq_rounded,
                color: _sttStatus.isReady
                    ? const Color(0xFF059669)
                    : AppTheme.primaryAdaptive,
              ),
              title: const Text(
                'Phiên âm Giọng nói & Video Offline (0đ)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              subtitle: Text(
                _sttStatus.isReady
                    ? 'Mô hình tiếng Việt sẵn sàng (${_sttStatus.sizeLabel}) • Tách âm từ mọi audio & video'
                    : 'Chưa tải mô hình tiếng Việt (~74 MB) • Chạy 100% trên máy, không tốn API',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSecondary,
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Dùng mô hình Zipformer tiếng Việt INT8 (sherpa-onnx) chạy thẳng trên chip điện thoại + Android MediaCodec tự tách âm thanh từ tin nhắn thoại (.m4a, .aac, .mp3, .ogg, .wav) và video (.mp4, .mkv, .mov, .webm).',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_sttDownloading || _sttTranscribing) ...[
                      LinearProgressIndicator(
                        value: _sttDownloading ? _sttProgress : null,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _sttStage.isNotEmpty
                            ? _sttStage
                            : 'Đang xử lý...',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.primaryAdaptive,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _sttDownloading || _sttTranscribing
                                ? null
                                : () async {
                                    setState(() {
                                      _sttDownloading = true;
                                      _sttProgress = 0.02;
                                      _sttStage = 'Đang chuẩn bị tải mô hình tiếng Việt...';
                                    });
                                    final res = await OfflineSttService.instance
                                        .downloadAndInstallModel(
                                      onProgress: (p, stg) {
                                        if (!mounted) return;
                                        setState(() {
                                          _sttProgress = p;
                                          _sttStage = stg;
                                        });
                                      },
                                    );
                                    final st = await OfflineSttService.instance.getStatus();
                                    if (!mounted) return;
                                    setState(() {
                                      _sttDownloading = false;
                                      _sttStatus = st;
                                      _sttStage = '';
                                    });
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(res.message)),
                                    );
                                  },
                            icon: Icon(
                              _sttStatus.isReady
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.download_rounded,
                              size: 17,
                            ),
                            label: Text(
                              _sttStatus.isReady
                                  ? 'Tải lại mô hình (${_sttStatus.sizeLabel})'
                                  : 'Tải mô hình tiếng Việt (~74 MB)',
                              style: const TextStyle(fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        if (_sttStatus.isReady) ...[
                          const SizedBox(width: 8),
                          IconButton.outlined(
                            tooltip: 'Xóa mô hình Offline để giải phóng bộ nhớ',
                            onPressed: _sttDownloading || _sttTranscribing
                                ? null
                                : () async {
                                    await OfflineSttService.instance.deleteModel();
                                    final st = await OfflineSttService.instance.getStatus();
                                    if (!mounted) return;
                                    setState(() => _sttStatus = st);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Đã xóa mô hình phiên âm Offline.'),
                                      ),
                                    );
                                  },
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: AppTheme.danger,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: (!_sttStatus.isReady || _sttDownloading || _sttTranscribing)
                            ? null
                            : () async {
                                setState(() {
                                  _sttTranscribing = true;
                                  _sttStage = 'Đang chọn tệp âm thanh / video...';
                                });
                                final res = await widget.controller
                                    .pickAndTranscribeMediaOffline(
                                  onStage: (stg) {
                                    if (mounted) setState(() => _sttStage = stg);
                                  },
                                );
                                if (!mounted) return;
                                setState(() {
                                  _sttTranscribing = false;
                                  _sttStage = '';
                                });
                                if (!res.ok) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(res.error)),
                                  );
                                  return;
                                }
                                await showDialog<void>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    scrollable: true,
                                    title: Text(
                                      'Kết quả trích xuất: ${res.fileName}',
                                      style: const TextStyle(fontSize: 15),
                                    ),
                                    content: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Thời lượng âm thanh: ${res.durationSec.toStringAsFixed(1)} giây${res.frames.isNotEmpty ? " • ${res.frames.length} khung hình video" : ""} (Offline 0đ)',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                        if (res.frames.isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          SizedBox(
                                            height: 76,
                                            child: ListView.separated(
                                              scrollDirection: Axis.horizontal,
                                              itemCount: res.frames.length,
                                              separatorBuilder: (_, __) =>
                                                  const SizedBox(width: 6),
                                              itemBuilder: (_, idx) => ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                child: Image.memory(
                                                  res.frames[idx],
                                                  height: 76,
                                                  width: 112,
                                                  fit: BoxFit.cover,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                        if (res.summary.isNotEmpty) ...[
                                          const SizedBox(height: 10),
                                          const Text(
                                            'Tổng hợp (Ảnh + Lời nói):',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          SelectableText(
                                            res.summary,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              height: 1.4,
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 10),
                                        const Text(
                                          'Văn bản trích xuất từ âm thanh:',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        SelectableText(
                                          res.text.isEmpty
                                              ? '(Không nhận diện được lời nói rõ ràng trong tệp này)'
                                              : res.text,
                                          style: const TextStyle(fontSize: 13.5, height: 1.45),
                                        ),
                                      ],
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Đóng'),
                                      ),
                                      if (res.text.isNotEmpty)
                                        FilledButton.icon(
                                          onPressed: () {
                                            Clipboard.setData(
                                              ClipboardData(text: res.text),
                                            );
                                            Navigator.pop(ctx);
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              const SnackBar(
                                                content: Text('Đã sao chép văn bản trích xuất.'),
                                              ),
                                            );
                                          },
                                          icon: const Icon(Icons.copy_rounded, size: 16),
                                          label: const Text('Sao chép'),
                                        ),
                                    ],
                                  ),
                                );
                              },
                        icon: const Icon(Icons.audio_file_rounded, size: 17),
                        label: const Text(
                          'Chọn file Âm thanh / Video để trích xuất chữ ngay',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tự động phiên âm tin nhắn thoại Zalo',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Tự dịch tin nhắn thoại Zalo Web sang chữ để tóm tắt, đặt lịch & trả lời',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                      ),
                      value: widget.controller.settings.offlineSttEnabled,
                      onChanged: (v) async {
                        await widget.controller.updateSettings(
                          widget.controller.settings
                              .copyWith(offlineSttEnabled: v),
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tự động tách âm & phiên âm Video Zalo',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Tự rút 3 khung hình + tách tiếng phiên âm từ video .mp4 gửi trong nhóm Zalo',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                      ),
                      value: widget.controller.settings.offlineSttAutoTranscribeVideos,
                      onChanged: (v) async {
                        await widget.controller.updateSettings(
                          widget.controller.settings
                              .copyWith(offlineSttAutoTranscribeVideos: v),
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tự động mở & phân tích đường link qua WebView',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Mở ngầm đường link trong tin nhắn Zalo để đọc nội dung trang hoặc chụp ảnh màn hình cho AI phân tích',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                      ),
                      value: widget.controller.settings.autoInspectLinks,
                      onChanged: (v) async {
                        await widget.controller.updateSettings(
                          widget.controller.settings
                              .copyWith(autoInspectLinks: v),
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // 2C. SAO LƯU & KHÔI PHỤC DỮ LIỆU
          Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              leading: const Icon(
                Icons.backup_rounded,
                color: Color(0xFF0284C7),
              ),
              title: const Text(
                'Sao lưu & Khôi phục dữ liệu',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              subtitle: Text(
                'Xuất/nhập file .json gồm API, Hồ sơ, Bộ não AI & Nhóm theo dõi',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSecondary,
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Lưu toàn bộ API Key, Hồ sơ cá nhân, Dữ liệu dùng chung/riêng từng nhóm, ghi chú phong cách AI tự học, công việc và lịch hẹn ra 1 file .json để chuyển máy hoặc khôi phục bất cứ lúc nào.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed:
                                _isBackingUp ? null : _handleExportBackup,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.primarySoft,
                              foregroundColor: AppTheme.primaryAdaptive,
                            ),
                            icon: _isBackingUp
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.save_alt_rounded, size: 18),
                            label: const Text('Sao lưu (.json)',
                                style: TextStyle(fontSize: 12.5)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                _isBackingUp ? null : _handleRestoreBackup,
                            icon: const Icon(Icons.restore_rounded, size: 18),
                            label: const Text('Khôi phục',
                                style: TextStyle(fontSize: 12.5)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // 3. BÁO THỨC & GIỌNG NÓI THÔNG MINH
          Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              leading: const Icon(Icons.alarm_on_rounded,
                  color: Color(0xFF7C3AED)),
              title: const Text(
                'Báo thức & Giọng nói tiếng Việt',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              subtitle: Text(
                alarmSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12.5, color: AppTheme.textSecondary),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSubSectionHeader(Icons.record_voice_over_rounded,
                        'Thông báo giọng nói & Việc gấp'),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<MessageNotifyThreshold>(
                      initialValue: _minNotifyImportance,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Thông báo theo mức độ quan trọng tin nhắn',
                        helperText:
                            'AI tự chấm mức độ (Thấp / Trung bình / Quan trọng) để lọc thông báo & giọng đọc',
                        helperMaxLines: 2,
                        isDense: true,
                      ),
                      items: MessageNotifyThreshold.values
                          .map((th) => DropdownMenuItem(
                                value: th,
                                child: Text(
                                  th.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _minNotifyImportance = v);
                        }
                      },
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Thông báo tức thời bằng giọng nói',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Đọc ngay bằng giọng Việt khi có tin nhắn/file hữu ích mới',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _instantVoiceNotify,
                      onChanged: (v) =>
                          setState(() => _instantVoiceNotify = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tóm tắt thông minh bằng giọng nói',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'AI cô đọng ý chính tự nhiên thay vì đọc nguyên văn',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _smartVoiceSummary,
                      onChanged: (v) => setState(() => _smartVoiceSummary = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Nhắc lặp nhiều lần cho việc gấp',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Tự nhắc lại theo số lần chọn (thẻ lần mới tự thay thẻ cũ, không chồng nhiều thẻ)',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _urgentRepeatThreeTimes,
                      onChanged: (v) =>
                          setState(() => _urgentRepeatThreeTimes = v),
                    ),
                    if (_urgentRepeatThreeTimes) ...[
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int>(
                        initialValue: _urgentRepeatCount.clamp(1, 5),
                        decoration: const InputDecoration(
                          labelText: 'Số lần nhắc việc gấp',
                          isDense: true,
                        ),
                        items: const [1, 2, 3, 4, 5]
                            .map((n) => DropdownMenuItem(
                                  value: n,
                                  child: Text(
                                    n == 1
                                        ? '1 lần (không lặp)'
                                        : '$n lần liên tiếp (tự thay thẻ cũ)',
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _urgentRepeatCount = v);
                          }
                        },
                      ),
                      if (_urgentRepeatCount > 1) ...[
                        const SizedBox(height: 8),
                        DropdownButtonFormField<int>(
                          initialValue:
                              urgentIntervals.contains(_urgentRepeatInterval)
                                  ? _urgentRepeatInterval
                                  : 2,
                          decoration: const InputDecoration(
                            labelText: 'Khoảng cách giữa các lần nhắc',
                            isDense: true,
                          ),
                          items: urgentIntervals
                              .map((m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(
                                      'Cách nhau $m phút ($_urgentRepeatCount lần)',
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _urgentRepeatInterval = v);
                            }
                          },
                        ),
                      ],
                    ],
                    const SizedBox(height: 8),
                    _buildSubSectionHeader(
                        Icons.event_available_rounded, 'Lịch hẹn & Chuông báo'),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tự động đặt báo thức từ tin nhắn/file',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'AI tự trích xuất ngày giờ họp, hạn nộp từ nhóm & người dùng theo dõi',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _autoScheduleReminders,
                      onChanged: (v) =>
                          setState(() => _autoScheduleReminders = v),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<ReminderAlertMode>(
                      initialValue: _defaultReminderMode,
                      decoration: const InputDecoration(
                        labelText: 'Cách nhắc nhở mặc định',
                        isDense: true,
                      ),
                      items: ReminderAlertMode.values
                          .map((m) => DropdownMenuItem(
                                value: m,
                                child: Text(m.displayName),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _defaultReminderMode = v);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      initialValue: leadPresets.contains(_defaultLeadMinutes)
                          ? _defaultLeadMinutes
                          : 15,
                      decoration: const InputDecoration(
                        labelText: 'Báo trước cuộc họp / lịch hẹn bao lâu',
                        isDense: true,
                      ),
                      items: leadPresets
                          .map((m) {
                            final String lbl;
                            if (m == 0) {
                              lbl = 'Đúng giờ';
                            } else if (m == 1440) {
                              lbl = 'Trước 1 ngày (24 giờ)';
                            } else if (m >= 60 && m % 60 == 0) {
                              lbl = 'Trước ${m ~/ 60} giờ';
                            } else {
                              lbl = 'Trước $m phút';
                            }
                            return DropdownMenuItem(value: m, child: Text(lbl));
                          })
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _defaultLeadMinutes = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<TtsAudioStream>(
                      initialValue: _ttsAudioStream,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Kênh âm lượng đọc thông báo (TTS)',
                        helperText:
                            'Mặc định dùng kênh Báo thức để giọng đọc luôn to, rõ kể cả khi giảm âm lượng Media',
                        helperMaxLines: 2,
                        isDense: true,
                      ),
                      items: TtsAudioStream.values
                          .map((st) => DropdownMenuItem(
                                value: st,
                                child: Text(
                                  st.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _ttsAudioStream = v);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      initialValue: const [0, 6, 10, 15].contains(_ttsBoostDb)
                          ? _ttsBoostDb
                          : 10,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Khuếch đại âm lượng đọc (Boost)',
                        helperText:
                            'Khuếch đại phần cứng Android (LoudnessEnhancer) giúp tiếng đọc to vượt mức 100% mà vẫn rõ',
                        helperMaxLines: 2,
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 0,
                          child: Text('Tắt (100% gốc)', style: TextStyle(fontSize: 12.5)),
                        ),
                        DropdownMenuItem(
                          value: 6,
                          child: Text('Vừa (+6 dB • ~150%)', style: TextStyle(fontSize: 12.5)),
                        ),
                        DropdownMenuItem(
                          value: 10,
                          child: Text('Mạnh (+10 dB • ~200% — mặc định)', style: TextStyle(fontSize: 12.5)),
                        ),
                        DropdownMenuItem(
                          value: 15,
                          child: Text('Cực đại (+15 dB • ~250%)', style: TextStyle(fontSize: 12.5)),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _ttsBoostDb = v);
                        }
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tạm đẩy âm lượng kênh lên tối đa khi đọc',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Tự tăng tối đa kênh đã chọn lúc đọc thông báo rồi trả lại mức cũ ngay khi đọc xong',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _ttsMaxStreamVolume,
                      onChanged: (v) =>
                          setState(() => _ttsMaxStreamVolume = v),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tốc độ đọc giọng Tiếng Việt: ${(_ttsSpeechRate * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    Slider(
                      min: 0.30,
                      max: 0.75,
                      divisions: 9,
                      value: _ttsSpeechRate.clamp(0.30, 0.75),
                      onChanged: (v) => setState(() => _ttsSpeechRate = v),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            await widget.controller.updateSettings(
                              widget.controller.settings.copyWith(
                                ttsSpeechRate: _ttsSpeechRate,
                                ttsAudioStream: _ttsAudioStream,
                                ttsBoostDb: _ttsBoostDb,
                                ttsMaxStreamVolume: _ttsMaxStreamVolume,
                              ),
                            );
                            await widget.controller.speakSampleVietnamese();
                          },
                          icon: const Icon(Icons.volume_up_rounded, size: 16),
                          label: const Text('Nghe thử giọng Việt'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            await widget.controller.updateSettings(
                              widget.controller.settings.copyWith(
                                ttsSpeechRate: _ttsSpeechRate,
                                ttsAudioStream: _ttsAudioStream,
                                ttsBoostDb: _ttsBoostDb,
                                ttsMaxStreamVolume: _ttsMaxStreamVolume,
                                urgentRepeatIntervalMinutes:
                                    _urgentRepeatInterval,
                              ),
                            );
                            await widget.controller.testUrgentThreeTimes();
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                AppTheme.danger.withValues(alpha: 0.12),
                            foregroundColor: AppTheme.danger,
                          ),
                          icon: const Icon(Icons.notifications_active_rounded,
                              size: 16),
                          label: const Text('Thử nhắc 3 lần'),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // 3. QUÉT ZALO WEB & CHỈ DẪN AI
          Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              leading:
                  const Icon(Icons.tune_rounded, color: Color(0xFF0F766E)),
              title: const Text(
                'Quét Zalo Web & Chỉ dẫn AI',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              subtitle: Text(
                zaloSummaryParts.join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12.5, color: AppTheme.textSecondary),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSubSectionHeader(
                        Icons.phonelink_lock_rounded,
                        'Zalo điện thoại & Màn hình khóa (Không chiếm thông báo)'),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tạm ngắt Zalo Web để không chiếm thông báo ĐT',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Ngắt kết nối Zalo Web hoàn toàn để app Zalo máy nhận 100% thông báo bình thường',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _pauseZaloWeb,
                      onChanged: (v) => setState(() => _pauseZaloWeb = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Bóng chat Zalo giả lập sau khi trả lời',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Sau khi AI đọc tin và trả lời xong, hiện bóng chat nổi trên ĐT (bấm mở thẳng Zalo)',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _simulateZaloBubble,
                      onChanged: (v) =>
                          setState(() => _simulateZaloBubble = v),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await widget.controller
                              .enableContinuousZaloWebWithBubbleMode();
                          if (!mounted) return;
                          setState(() {
                            _pauseZaloWeb = false;
                            _simulateZaloBubble = true;
                          });
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Đã bật Zalo Web liên tục + Bóng chat giả lập!',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.chat_bubble_outline_rounded,
                            size: 16),
                        label: const Text(
                          'Bật Zalo Web liên tục + Bóng chat giả lập',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Nhận thông báo từ Zalo máy (kể cả màn hình khóa)',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Đọc trực tiếp thông báo của app Zalo điện thoại mà không làm mất thông báo',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _phoneNotifListener,
                      onChanged: (v) =>
                          setState(() => _phoneNotifListener = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tự động trả lời AI (kể cả màn hình khóa)',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Bật/tắt nhanh tự trả lời qua Quick Reply của Zalo máy và Zalo Web',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _lockScreenAutoReply,
                      onChanged: (v) =>
                          setState(() => _lockScreenAutoReply = v),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _showNotifDebugInspectorDialog,
                        icon: const Icon(Icons.bug_report_outlined, size: 17),
                        label: const Text(
                          'Soi cấu trúc thông báo Zalo (Debug)',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    _buildSubSectionHeader(
                        Icons.web_rounded, 'Tùy chọn khi mở Zalo Web'),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Giữ thông báo trên app Zalo điện thoại',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Hạn chế Zalo Web cướp trạng thái đang xem. Trong app Zalo máy hãy bật thêm: Cài đặt → Thông báo → Báo tin nhắn mới khi đang dùng Zalo PC/Web.',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: _keepPhoneZaloNotif,
                      onChanged: (v) =>
                          setState(() => _keepPhoneZaloNotif = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tự mở hội thoại thiếu ID khi có tin mới',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Các hội thoại đã đồng bộ danh bạ sẽ đọc ngầm qua API (không mở chat, giữ nguyên bóng chat Zalo ĐT); chỉ mở dự phòng nếu thiếu zaloId.',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: _autoOpenUnread,
                      onChanged: (v) => setState(() => _autoOpenUnread = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Tự động quét tin nhắn định kỳ',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      value: _autoScan,
                      onChanged: (v) => setState(() => _autoScan = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Giả lập trình duyệt Desktop cho Zalo Web',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Hiển thị đầy đủ chat.zalo.me (tải lại trang sau khi đổi)',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: _desktopUa,
                      onChanged: (v) => setState(() => _desktopUa = v),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Chu kỳ quét dự phòng: $_scanInterval giây',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    Slider(
                      min: 5,
                      max: 60,
                      divisions: 11,
                      value: _scanInterval.toDouble(),
                      onChanged: (v) =>
                          setState(() => _scanInterval = v.round()),
                    ),
                    Text(
                      'Giãn cách tự động trả lời: $_cooldown giây',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    Slider(
                      min: 30,
                      max: 600,
                      divisions: 19,
                      value: _cooldown.toDouble(),
                      onChanged: (v) => setState(() => _cooldown = v.round()),
                    ),
                    Theme(
                      data: Theme.of(context)
                          .copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(top: 6),
                        title: Text(
                          'System Prompt mặc định cho AI (nâng cao)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryAdaptive,
                          ),
                        ),
                        children: [
                          TextField(
                            controller: _promptCtrl,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              labelText: 'Chỉ dẫn hệ thống cho AI',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // 4. QUYỀN HỆ THỐNG & CHẠY NỀN
          Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              initiallyExpanded: p.missingCount > 0,
              leading: Icon(
                p.missingCount == 0
                    ? Icons.verified_user_outlined
                    : Icons.shield_outlined,
                color: p.missingCount == 0
                    ? AppTheme.primaryAdaptive
                    : const Color(0xFFF37021),
              ),
              title: const Text(
                'Quyền hệ thống & Chạy nền',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              subtitle: Text(
                p.missingCount == 0
                    ? 'Đã cấp đủ $grantedCount/6 quyền'
                    : 'Còn thiếu ${p.missingCount} quyền — chạm để cấp',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight:
                      p.missingCount == 0 ? FontWeight.normal : FontWeight.w600,
                  color: p.missingCount == 0
                      ? const Color(0xFF16A34A)
                      : const Color(0xFFF37021),
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildPermissionRow(
                      title: 'Đọc thông báo Zalo (Màn hình khóa)',
                      subtitle:
                          'Đọc & tự trả lời tin nhắn trực tiếp từ app Zalo máy mà không chiếm thông báo',
                      granted: p.notificationListenerGranted,
                      onTap: () =>
                          c.requestSinglePermission('notification_listener'),
                    ),
                    _buildPermissionRow(
                      title: 'Thông báo nhắc việc',
                      subtitle: 'Hiển thị nhắc nhở và chuông báo lịch hẹn',
                      granted: p.notificationsGranted,
                      onTap: () => c.requestSinglePermission('notifications'),
                    ),
                    _buildPermissionRow(
                      title: 'Báo thức chính xác',
                      subtitle: 'Đổ chuông đúng phút kể cả khi tắt màn hình',
                      granted: p.canScheduleExactAlarms,
                      onTap: () => c.requestSinglePermission('exact_alarm'),
                    ),
                    _buildPermissionRow(
                      title: 'Chạy nền không bị tiết kiệm pin',
                      subtitle: 'Giữ lịch nhắc và đọc giọng nói ổn định',
                      granted: p.ignoringBatteryOptimizations,
                      onTap: () => c.requestSinglePermission('battery'),
                    ),
                    _buildPermissionRow(
                      title: 'Báo thức toàn màn hình',
                      subtitle: 'Bật sáng màn hình khi tới giờ họp / việc gấp',
                      granted: p.canUseFullScreenIntent,
                      onTap: () => c.requestSinglePermission('fullscreen'),
                    ),
                    _buildPermissionRow(
                      title: 'Đọc tệp & bộ nhớ',
                      subtitle: 'Chọn tài liệu PDF/Word/Excel để AI phân tích',
                      granted: p.storageGranted,
                      onTap: () => c.requestSinglePermission('storage'),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () => c.requestAllPermissions(),
                          icon: const Icon(Icons.security_rounded, size: 17),
                          label: const Text('Cấp tất cả quyền'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              c.requestSinglePermission('autostart'),
                          icon: const Icon(Icons.tune_rounded, size: 17),
                          label: const Text('Pin / Tự chạy'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              c.requestSinglePermission('lockscreen'),
                          icon: const Icon(Icons.lock_open_rounded, size: 17),
                          label: const Text('Màn hình khóa'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => c.refreshPermissions(),
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('Kiểm tra lại'),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: () => _saveGeneralSettings(),
              icon: const Icon(Icons.save_rounded),
              label: const Text('Lưu toàn bộ cài đặt'),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.system_update_rounded,
                      size: 20,
                      color: AppTheme.primaryAdaptive,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cập nhật ứng dụng',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppTheme.primarySoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'v$kAppVersion',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primaryAdaptive,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    'Tự động tải phiên bản mới',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Tự tải sẵn bản cập nhật ở nền và nhắc bạn ấn nút Cập nhật để cài đặt',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  value: _autoUpdateEnabled,
                  onChanged: (val) async {
                    setState(() => _autoUpdateEnabled = val);
                    await AppUpdateService.instance.setAutoUpdateEnabled(val);
                    if (val && mounted) {
                      setState(() {
                        _updateStatusText =
                            'Đã bật tự động tải ngầm. Đang kiểm tra bản mới...';
                      });
                      final ready = await AppUpdateService.instance
                          .checkAndAutoDownloadInBackground(force: true);
                      if (!mounted) return;
                      if (ready != null && ready.info.hasUpdate) {
                        setState(() {
                          _latestUpdateInfo = ready.info;
                          _downloadedUpdatePath = ready.downloadedApkPath;
                          _updateStatusText = ready.isDownloaded
                              ? 'Đã tải sẵn bản v${ready.info.latestVersion} — ấn Cập nhật để cài đặt!'
                              : 'Có phiên bản mới v${ready.info.latestVersion}!';
                        });
                        await AppUpdateService.showUpdateDialog(
                          context,
                          ready.info,
                          preDownloadedPath: ready.downloadedApkPath,
                        );
                      } else {
                        setState(() {
                          _updateStatusText =
                              'Bạn đang sử dụng phiên bản mới nhất (v$kAppVersion).';
                        });
                      }
                    }
                  },
                ),
                const SizedBox(height: 4),
                Text(
                  _updateStatusText ??
                      'Kiểm tra và tải bản cập nhật mới nhất trực tiếp ngay trong ứng dụng.',
                  style: TextStyle(
                    fontSize: 12,
                    color: _latestUpdateInfo?.hasUpdate == true
                        ? AppTheme.primaryAdaptive
                        : AppTheme.textSecondary,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _checkingUpdate ? null : _checkAppUpdateManual,
                      icon: _checkingUpdate
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded, size: 17),
                      label: Text(_checkingUpdate
                          ? 'Đang kiểm tra...'
                          : 'Kiểm tra phiên bản mới'),
                    ),
                    if (_latestUpdateInfo?.hasUpdate == true)
                      ValueListenableBuilder<AppUpdateDownloadState>(
                        valueListenable: AppUpdateService.instance.downloadState,
                        builder: (context, ds, _) {
                          final ver = _latestUpdateInfo!.latestVersion;
                          final isDl = ds.isDownloading && ds.version == ver;
                          final readyPath =
                              (ds.version == ver && ds.downloadedPath != null)
                                  ? ds.downloadedPath
                                  : _downloadedUpdatePath;
                          final pct = ds.percent;
                          return FilledButton.icon(
                            onPressed: () => AppUpdateService.showUpdateDialog(
                              context,
                              _latestUpdateInfo!,
                              preDownloadedPath: readyPath,
                            ),
                            icon: isDl
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    readyPath != null
                                        ? Icons.install_mobile_rounded
                                        : Icons.download_rounded,
                                    size: 17,
                                  ),
                            label: Text(
                              isDl
                                  ? (pct != null
                                      ? 'Đang tải nền v$ver ($pct%)'
                                      : 'Đang tải nền v$ver...')
                                  : (readyPath != null
                                      ? 'Cài đặt v$ver ngay'
                                      : 'Cập nhật v$ver'),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              'Zalo Tools - DNT • Phiên bản v$kAppVersion\nZalo: 0345511996',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppTheme.textSecondary,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Future<void> _checkAppUpdateManual() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateStatusText = 'Đang tìm kiếm phiên bản mới...';
    });
    final res = await AppUpdateService.instance.checkForUpdate();
    if (!mounted) return;
    if (!res.isSuccess || res.info == null) {
      setState(() {
        _checkingUpdate = false;
        _updateStatusText =
            res.errorMessage ?? 'Không thể kiểm tra cập nhật lúc này.';
      });
      return;
    }
    final info = res.info!;
    final readyPath = info.hasUpdate
        ? await AppUpdateService.instance.getDownloadedApkPath(
            info.latestVersion,
            expectedSize: info.apkSizeBytes,
            expectedSha256: info.apkSha256,
          )
        : null;
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _latestUpdateInfo = info;
      _downloadedUpdatePath = readyPath;
      _updateStatusText = info.hasUpdate
          ? (readyPath != null
              ? 'Đã tải sẵn bản v${info.latestVersion} — ấn Cập nhật để cài đặt!'
              : 'Đã tìm thấy phiên bản mới v${info.latestVersion}!')
          : 'Bạn đang sử dụng phiên bản mới nhất (v$kAppVersion).';
    });
    if (info.hasUpdate && mounted) {
      if (readyPath == null && info.hasApkAsset) {
        // Luôn tự động tải ngầm ngay khi phát hiện bản mới
        AppUpdateService.instance
            .startSharedDownload(info, notifyWhenDone: true);
      }
      await AppUpdateService.showUpdateDialog(
        context,
        info,
        preDownloadedPath: readyPath,
      );
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bạn đang sử dụng phiên bản mới nhất (v$kAppVersion).'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _showNotifDebugInspectorDialog() async {
    var snaps = await PhoneZaloListenerService.instance.getNotifDebugSnapshots();
    var learned = await PhoneZaloListenerService.instance.getLearnedNotifChannels();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final jsonDump = const JsonEncoder.withIndent('  ').convert({
            'learnedMessageChannels': learned,
            'snapshots': snaps,
          });
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.radar_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Cấu trúc thông báo Zalo (${snaps.length})',
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              height: 400,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withOpacity(0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      learned.isEmpty
                          ? 'Kênh tin nhắn tự học: Chưa có (sẽ tự học ngay khi có tin Zalo kèm QuickReply)'
                          : 'Kênh tin nhắn đã tự học (${learned.length}): ${learned.join(", ")}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Expanded(
                    child: snaps.isEmpty
                  ? const Center(
                      child: Text(
                        'Chưa ghi nhận thông báo Zalo nào từ lúc mở app.\nKhi có tin nhắn Zalo mới gửi tới máy, mở lại mục này để xem channelId, cờ nhóm và cấu trúc MessagingStyle.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5),
                      ),
                    )
                  : ListView.separated(
                      itemCount: snaps.length,
                      separatorBuilder: (_, __) => const Divider(height: 12),
                      itemBuilder: (_, idx) {
                        final item = snaps[idx];
                        final decision = (item['decision'] ?? '').toString();
                        final isAccepted = decision.startsWith('accepted');
                        final ch = (item['channelId'] ?? '').toString();
                        final cat = (item['category'] ?? '').toString();
                        final isGrp = item['isGroupConversation'] == true;
                        final cnt = item['extractedCount'] ?? 0;
                        final hasReply = item['hasReplyAction'] == true;
                        final title = (item['title'] ?? '').toString();
                        final keys = (item['extraKeys'] is List)
                            ? (item['extraKeys'] as List).join(', ')
                            : '';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  isAccepted
                                      ? Icons.check_circle_rounded
                                      : Icons.block_rounded,
                                  size: 15,
                                  color: isAccepted
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFEF4444),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    title.isEmpty ? '(Không tiêu đề)' : title,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text(
                                  decision,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: isAccepted
                                        ? const Color(0xFF059669)
                                        : const Color(0xFFDC2626),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'channel: ${ch.isEmpty ? "(trống)" : ch} • cat: ${cat.isEmpty ? "(trống)" : cat}\n'
                              'Nhóm: ${isGrp ? "Có" : "1-1"} • Tin tách được: $cnt • QuickReply: ${hasReply ? "Có" : "Không"}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            if (keys.isNotEmpty)
                              Text(
                                'keys: $keys',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Colors.grey,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await PhoneZaloListenerService.instance
                      .clearNotifDebugSnapshots();
                  setDlgState(() => snaps = []);
                },
                child: const Text('Xóa'),
              ),
              TextButton(
                onPressed: () async {
                  final fresh = await PhoneZaloListenerService.instance
                      .getNotifDebugSnapshots();
                  final freshLearned = await PhoneZaloListenerService.instance
                      .getLearnedNotifChannels();
                  setDlgState(() {
                    snaps = fresh;
                    learned = freshLearned;
                  });
                },
                child: const Text('Làm mới'),
              ),
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: jsonDump));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Đã sao chép JSON cấu trúc thông báo.'),
                      ),
                    );
                  }
                },
                child: const Text('Sao chép'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Đóng'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<bool> _verifyDeviceLockBeforeDelete({
    required String title,
    required String subtitle,
  }) async {
    final auth = await widget.controller.authenticateDeviceLock(
      title: title,
      subtitle: subtitle,
    );
    if (auth.ok) return true;
    if (!mounted) return false;
    if (auth.reason == 'no_lock') {
      final fallbackOk = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
        title: const Text('Thiết bị chưa cài khóa màn hình'),
          content: Text(
            'Điện thoại chưa bật mã PIN/mật khẩu/vân tay khóa màn hình.\n\nBạn vẫn chắc chắn muốn thực hiện: $subtitle?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Xác nhận xóa'),
            ),
          ],
        ),
      );
      return fallbackOk == true;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã hủy xóa do chưa xác thực khóa màn hình điện thoại.'),
      ),
    );
    return false;
  }

  Future<void> _confirmAndDeleteTargetVaultMessages(String targetName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Xóa tin nhắn đã lưu?'),
        content: Text(
          'Xóa toàn bộ tin nhắn và tóm tắt phiên đã lưu của \"$targetName\" khỏi Kho mã hóa và bộ nhớ tìm kiếm.\n\nBước tiếp theo sẽ yêu cầu xác nhận khóa màn hình điện thoại.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.lock_outline_rounded, size: 16),
            label: const Text('Tiếp tục'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await _verifyDeviceLockBeforeDelete(
      title: 'Xác nhận xóa tin nhắn',
      subtitle: 'Xóa toàn bộ tin nhắn đã lưu của "$targetName"',
    );
    if (!ok || !mounted) return;
    final msg = await widget.controller.deleteStoredMessagesForTarget(targetName);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _confirmAndDeleteAllVaultMessages() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Xóa toàn bộ kho tin nhắn?'),
        content: const Text(
          'Thao tác này sẽ xóa sạch toàn bộ tin nhắn đã lưu trong Kho mã hóa AES-256 và chỉ mục tìm kiếm của mọi hội thoại (không xóa API Key, Hồ sơ, Bộ não tài liệu hay Danh sách nhóm).\n\nBước tiếp theo sẽ yêu cầu xác nhận khóa màn hình điện thoại.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.lock_outline_rounded, size: 16),
            label: const Text('Tiếp tục'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await _verifyDeviceLockBeforeDelete(
      title: 'Xác nhận xóa toàn bộ tin nhắn',
      subtitle: 'Xác thực khóa màn hình để xóa sạch kho tin nhắn đã lưu',
    );
    if (!ok || !mounted) return;
    final msg = await widget.controller.deleteAllStoredMessages();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

}
