import 'package:flutter/material.dart';
import '../models/app_settings.dart';
import '../state/app_controller.dart';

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
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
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
                    border: OutlineInputBorder(),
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
                    border: OutlineInputBorder(),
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
                    border: const OutlineInputBorder(),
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
                    border: const OutlineInputBorder(),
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
                      border: const OutlineInputBorder(),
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
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        granted ? Icons.check_circle : Icons.warning_amber_rounded,
        color: granted ? Colors.green.shade600 : Colors.orange.shade700,
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      trailing: granted
          ? const Text('Đã cấp',
              style: TextStyle(color: Colors.green, fontSize: 12))
          : OutlinedButton(
              onPressed: onTap,
              child: const Text('Cấp quyền'),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.permissions;
    final profiles = c.settings.apiProfiles;
    final activeId = c.settings.activeProfile?.id ?? c.settings.activeApiId;

    const leadPresets = [0, 5, 10, 15, 30, 60, 1440];
    const urgentIntervals = [1, 2, 5, 10];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cài đặt API, Quyền & Báo thức'),
        actions: [
          FilledButton(
            onPressed: _saveGeneralSettings,
            child: const Text('Lưu'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. QUYỀN ỨNG DỤNG ANDROID
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.verified_user_outlined),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Quyền ứng dụng cần thiết',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Kiểm tra lại quyền',
                        icon: const Icon(Icons.refresh, size: 20),
                        onPressed: () => c.refreshPermissions(),
                      ),
                    ],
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
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => c.requestAllPermissions(),
                          icon: const Icon(Icons.security),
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

          const SizedBox(height: 16),

          // 2. QUẢN LÝ NHIỀU AI API
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.hub_outlined),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Danh sách AI API (Gemini, Groq, ChatGPT)',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => _showApiEditorDialog(),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Thêm API'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (profiles.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Chưa có API nào. Bấm "Thêm API" để thêm Google Gemini, Groq hoặc ChatGPT (có thể thêm nhiều key cùng lúc).',
                        style: TextStyle(fontSize: 13),
                      ),
                    )
                  else
                    ...profiles.map((api) {
                      final isActive = api.id == activeId;
                      final masked = api.apiKey.length > 8
                          ? '${api.apiKey.substring(0, 4)}••••${api.apiKey.substring(api.apiKey.length - 4)}'
                          : '••••';
                      return Container(
                        margin: const EdgeInsets.only(top: 8),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: isActive
                                ? Theme.of(context).colorScheme.primary
                                : Colors.grey.shade300,
                            width: isActive ? 1.5 : 1,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: IconButton(
                            tooltip: 'Chọn làm API chính',
                            icon: Icon(
                              isActive
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              color: isActive
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.grey,
                            ),
                            onPressed: () => c.setActiveApiProfile(api.id),
                          ),
                          title: Text(
                            api.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${api.provider.displayName} • ${api.effectiveModel} • $masked',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Switch(
                                value: api.enabled,
                                onChanged: (v) =>
                                    c.toggleApiProfileEnabled(api.id, v),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit, size: 18),
                                onPressed: () =>
                                    _showApiEditorDialog(existing: api),
                              ),
                              IconButton(
                                icon:
                                    const Icon(Icons.delete_outline, size: 18),
                                onPressed: () => c.deleteApiProfile(api.id),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tự động chuyển API dự phòng khi lỗi'),
                    subtitle: const Text(
                      'Nếu API chính hết quota/lỗi mạng, tự động thử lần lượt các API đang bật còn lại',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _autoFallback,
                    onChanged: (v) => setState(() => _autoFallback = v),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // 3. BÁO THỨC, GIỌNG NÓI & THÔNG BÁO THÔNG MINH
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.alarm_on),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Báo thức & Giọng nói Tiếng Việt thông minh',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Thông báo tức thời bằng giọng nói'),
                    subtitle: const Text(
                      'Đọc ngay bằng giọng Tiếng Việt khi có tin nhắn/file hữu ích mới từ nhóm theo dõi',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _instantVoiceNotify,
                    onChanged: (v) => setState(() => _instantVoiceNotify = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                        'Tóm tắt thông minh nội dung mới nhận bằng giọng nói'),
                    subtitle: const Text(
                      'AI cô đọng ý chính tự nhiên, dễ nghe thay vì đọc nguyên văn tin nhắn dài',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _smartVoiceSummary,
                    onChanged: (v) => setState(() => _smartVoiceSummary = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Thông báo 3 lần cho việc gấp'),
                    subtitle: const Text(
                      'Tự động nhắc 3 lần liên tiếp kèm chuông báo thức & giọng nói cho việc khẩn/hạn sát',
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
                        border: OutlineInputBorder(),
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
                    title: const Text('Tự động đặt báo thức từ tin nhắn/file'),
                    subtitle: const Text(
                      'AI tự trích xuất ngày giờ họp, hạn nộp từ nhóm đánh dấu để hẹn giờ nhắc nhở',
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
                      border: OutlineInputBorder(),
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
                      border: OutlineInputBorder(),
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
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        'Tốc độ đọc giọng Tiếng Việt: ${(_ttsSpeechRate * 100).round()}%'),
                    subtitle: Slider(
                      min: 0.30,
                      max: 0.75,
                      divisions: 9,
                      value: _ttsSpeechRate.clamp(0.30, 0.75),
                      onChanged: (v) => setState(() => _ttsSpeechRate = v),
                    ),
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
                        icon: const Icon(Icons.volume_up, size: 16),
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
                        icon: const Icon(Icons.notifications_active, size: 16),
                        label: const Text('Thử nhắc 3 lần'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // 4. ZALO WEB & SYSTEM PROMPT
          TextField(
            controller: _promptCtrl,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'System Prompt mặc định cho AI',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Giả lập trình duyệt Desktop cho Zalo Web'),
            subtitle: const Text(
                'Giúp chat.zalo.me hiển thị đầy đủ trên điện thoại (cần tải lại trang sau khi đổi)'),
            value: _desktopUa,
            onChanged: (v) => setState(() => _desktopUa = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tự động quét tin nhắn định kỳ'),
            value: _autoScan,
            onChanged: (v) => setState(() => _autoScan = v),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Chu kỳ quét tự động: $_scanInterval giây'),
            subtitle: Slider(
              min: 5,
              max: 60,
              divisions: 11,
              value: _scanInterval.toDouble(),
              onChanged: (v) => setState(() => _scanInterval = v.round()),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Giãn cách tự động trả lời: $_cooldown giây'),
            subtitle: Slider(
              min: 30,
              max: 600,
              divisions: 19,
              value: _cooldown.toDouble(),
              onChanged: (v) => setState(() => _cooldown = v.round()),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saveGeneralSettings,
            icon: const Icon(Icons.save),
            label: const Text('Lưu toàn bộ cài đặt'),
          ),
        ],
      ),
    );
  }
}
