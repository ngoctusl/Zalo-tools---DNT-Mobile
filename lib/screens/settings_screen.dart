import 'package:flutter/material.dart';
import '../app_version.dart';
import '../models/app_settings.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  final AppController controller;

  const SettingsScreen({super.key, required this.controller});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _promptCtrl;
  late bool _autoFallback;
  late bool _desktopUa;
  late bool _autoScan;
  late int _scanInterval;
  late int _cooldown;
  late bool _autoScheduleReminders;
  late ReminderAlertMode _defaultReminderMode;
  late int _defaultLeadMinutes;
  late double _ttsSpeechRate;
  late bool _instantVoiceNotify;
  late bool _smartVoiceSummary;
  late bool _urgentRepeatThreeTimes;
  late int _urgentRepeatInterval;
  late bool _keepPhoneZaloNotif;
  late bool _autoOpenUnread;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _promptCtrl = TextEditingController(text: s.systemPrompt);
    _autoFallback = s.autoFallbackApi;
    _desktopUa = s.useDesktopUserAgent;
    _autoScan = s.autoScanEnabled;
    _scanInterval = s.scanIntervalSeconds;
    _cooldown = s.autoReplyCooldownSeconds;
    _autoScheduleReminders = s.autoScheduleReminders;
    _defaultReminderMode = s.defaultReminderMode;
    _defaultLeadMinutes = s.defaultLeadMinutes;
    _ttsSpeechRate = s.ttsSpeechRate;
    _instantVoiceNotify = s.instantVoiceNotifyEnabled;
    _smartVoiceSummary = s.smartVoiceSummaryEnabled;
    _urgentRepeatThreeTimes = s.urgentRepeatThreeTimes;
    _urgentRepeatInterval = s.urgentRepeatIntervalMinutes;
    _keepPhoneZaloNotif = s.keepPhoneZaloNotifications;
    _autoOpenUnread = s.autoOpenUnreadMonitored;
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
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

  Future<void> _saveGeneralSettings() async {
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
      instantVoiceNotifyEnabled: _instantVoiceNotify,
      smartVoiceSummaryEnabled: _smartVoiceSummary,
      urgentRepeatThreeTimes: _urgentRepeatThreeTimes,
      urgentRepeatIntervalMinutes: _urgentRepeatInterval,
      keepPhoneZaloNotifications: _keepPhoneZaloNotif,
      autoOpenUnreadMonitored: _autoOpenUnread,
    );
    await widget.controller.updateSettings(updated);
    if (mounted) {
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
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    color: AppTheme.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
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
    final activeId = c.settings.activeProfile?.id ?? c.settings.activeApiId;
    final grantedCount = 5 - p.missingCount;

    const leadPresets = [0, 5, 10, 15, 30, 60, 1440];
    const urgentIntervals = [1, 2, 5, 10];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cài đặt hệ thống'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _saveGeneralSettings,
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
          // 1. QUYỀN ỨNG DỤNG ANDROID
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSectionHeader(
                    icon: Icons.verified_user_rounded,
                    iconColor: grantedCount == 5
                        ? AppTheme.success
                        : AppTheme.warning,
                    title: 'Quyền ứng dụng Android',
                    subtitle: 'Đã cấp $grantedCount / 5 quyền cần thiết',
                    trailing: IconButton(
                      tooltip: 'Kiểm tra lại quyền',
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      onPressed: () => c.refreshPermissions(),
                    ),
                  ),
                  const SizedBox(height: 10),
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
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => c.requestAllPermissions(),
                          icon: const Icon(Icons.security_rounded, size: 17),
                          label: const Text('Yêu cầu tất cả quyền'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => c.requestSinglePermission('autostart'),
                        child: const Text('Tự khởi chạy'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          // 2. QUẢN LÝ NHIỀU AI API
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSectionHeader(
                    icon: Icons.hub_rounded,
                    title: 'Danh sách AI API',
                    subtitle: 'Hỗ trợ Gemini, Groq, ChatGPT & tự chuyển khi lỗi',
                    trailing: FilledButton.tonalIcon(
                      onPressed: () => _showApiEditorDialog(),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primarySoft,
                        foregroundColor: AppTheme.primary,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        minimumSize: const Size(0, 32),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Thêm', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (profiles.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: const Text(
                        'Chưa có API nào. Bấm "Thêm" để nhập key Google Gemini, Groq hoặc ChatGPT (hỗ trợ nhiều key dự phòng).',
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
                              : const Color(0xFFF8FAFC),
                          border: Border.all(
                            color: isActive ? AppTheme.primary : AppTheme.border,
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
                                    ? AppTheme.primary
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
                                    style: const TextStyle(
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
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Nếu API chính hết quota/lỗi mạng, tự động thử các API đang bật còn lại',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _autoFallback,
                    onChanged: (v) => setState(() => _autoFallback = v),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          // 3. BÁO THỨC, GIỌNG NÓI & THÔNG BÁO THÔNG MINH
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppSectionHeader(
                    icon: Icons.record_voice_over_rounded,
                    iconColor: Color(0xFF7C3AED),
                    title: 'Giọng nói & Báo thức thông minh',
                    subtitle: 'Nhắc tức thời, tóm tắt giọng Việt & nhắc 3 lần việc gấp',
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Thông báo tức thời bằng giọng nói',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Đọc ngay bằng giọng Tiếng Việt khi có tin nhắn/file hữu ích mới',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _instantVoiceNotify,
                    onChanged: (v) => setState(() => _instantVoiceNotify = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Tóm tắt thông minh nội dung mới bằng giọng nói',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'AI cô đọng ý chính tự nhiên, dễ nghe thay vì đọc nguyên văn',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _smartVoiceSummary,
                    onChanged: (v) => setState(() => _smartVoiceSummary = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Thông báo 3 lần cho việc gấp',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Nhắc 3 lần liên tiếp kèm chuông báo thức & giọng nói cho việc khẩn',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _urgentRepeatThreeTimes,
                    onChanged: (v) =>
                        setState(() => _urgentRepeatThreeTimes = v),
                  ),
                  if (_urgentRepeatThreeTimes) ...[
                    const SizedBox(height: 6),
                    DropdownButtonFormField<int>(
                      initialValue:
                          urgentIntervals.contains(_urgentRepeatInterval)
                              ? _urgentRepeatInterval
                              : 2,
                      decoration: const InputDecoration(
                        labelText: 'Khoảng cách giữa 3 lần nhắc việc gấp',
                        isDense: true,
                      ),
                      items: urgentIntervals
                          .map((m) => DropdownMenuItem(
                                value: m,
                                child: Text('Cách nhau $m phút (3 lần)'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _urgentRepeatInterval = v);
                        }
                      },
                    ),
                  ],
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Tự động đặt báo thức từ tin nhắn/file',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'AI tự trích xuất ngày giờ họp, hạn nộp từ nhóm theo dõi',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _autoScheduleReminders,
                    onChanged: (v) =>
                        setState(() => _autoScheduleReminders = v),
                  ),
                  const SizedBox(height: 8),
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
                      if (v != null) setState(() => _defaultReminderMode = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: leadPresets.contains(_defaultLeadMinutes)
                        ? _defaultLeadMinutes
                        : 15,
                    decoration: const InputDecoration(
                      labelText: 'Nhắc trước mặc định',
                      isDense: true,
                    ),
                    items: leadPresets
                        .map((m) => DropdownMenuItem(
                              value: m,
                              child: Text(m == 0
                                  ? 'Đúng giờ'
                                  : (m == 60
                                      ? 'Trước 1 giờ'
                                      : (m == 1440
                                          ? 'Trước 1 ngày'
                                          : 'Trước $m phút'))),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _defaultLeadMinutes = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tốc độ đọc giọng Tiếng Việt: ${(_ttsSpeechRate * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    ),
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
                            widget.controller.settings
                                .copyWith(ttsSpeechRate: _ttsSpeechRate),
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
            ),
          ),

          const SizedBox(height: 8),

          // 4. ZALO WEB & SYSTEM PROMPT
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppSectionHeader(
                    icon: Icons.tune_rounded,
                    iconColor: Color(0xFF0F766E),
                    title: 'Quét Zalo Web & Chỉ dẫn AI',
                    subtitle: 'Tùy chỉnh chu kỳ quét và phong cách phân tích',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _promptCtrl,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'System Prompt mặc định cho AI',
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Giả lập trình duyệt Desktop cho Zalo Web',
                      style:
                          TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Hiển thị đầy đủ chat.zalo.me (tải lại trang sau khi đổi)',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _desktopUa,
                    onChanged: (v) => setState(() => _desktopUa = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Giữ thông báo trên app Zalo điện thoại',
                      style:
                          TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Chặn Zalo Web tự đánh dấu Đã xem làm mất thông báo máy (tải lại Zalo Web sau khi đổi). Ngoài ra, trong app Zalo máy hãy bật: Cài đặt → Thông báo → Báo tin nhắn mới khi đang dùng Zalo PC/Web.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: _keepPhoneZaloNotif,
                    onChanged: (v) => setState(() => _keepPhoneZaloNotif = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Tự mở nhóm theo dõi có tin chưa đọc',
                      style:
                          TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Tự động chuyển sang nhóm được theo dõi khi phát hiện tin mới để đọc & tự trả lời',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: _autoOpenUnread,
                    onChanged: (v) => setState(() => _autoOpenUnread = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Tự động quét tin nhắn định kỳ',
                      style:
                          TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    value: _autoScan,
                    onChanged: (v) => setState(() => _autoScan = v),
                  ),
                  Text(
                    'Chu kỳ quét tự động: $_scanInterval giây',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  Slider(
                    min: 5,
                    max: 60,
                    divisions: 11,
                    value: _scanInterval.toDouble(),
                    onChanged: (v) => setState(() => _scanInterval = v.round()),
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
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: _saveGeneralSettings,
              icon: const Icon(Icons.save_rounded),
              label: const Text('Lưu toàn bộ cài đặt'),
            ),
          ),
          const SizedBox(height: 18),
          const Center(
            child: Text(
              'Zalo tools - DNT-Mobile • Phiên bản v$kAppVersion\nZalo: 0345511996',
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
}
