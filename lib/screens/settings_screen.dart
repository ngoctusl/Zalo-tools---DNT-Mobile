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
  late AiProvider _provider;
  late TextEditingController _apiKeyCtrl;
  late TextEditingController _modelCtrl;
  late TextEditingController _baseUrlCtrl;
  late TextEditingController _promptCtrl;
  late bool _desktopUa;
  late bool _autoScan;
  late int _scanInterval;
  late int _cooldown;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _provider = s.provider;
    _apiKeyCtrl = TextEditingController(text: s.apiKey);
    _modelCtrl = TextEditingController(text: s.model);
    _baseUrlCtrl = TextEditingController(text: s.customBaseUrl);
    _promptCtrl = TextEditingController(text: s.systemPrompt);
    _desktopUa = s.useDesktopUserAgent;
    _autoScan = s.autoScanEnabled;
    _scanInterval = s.scanIntervalSeconds;
    _cooldown = s.autoReplyCooldownSeconds;
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _baseUrlCtrl.dispose();
    _promptCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final updated = AppSettings(
      provider: _provider,
      apiKey: _apiKeyCtrl.text.trim(),
      model: _modelCtrl.text.trim(),
      customBaseUrl: _baseUrlCtrl.text.trim(),
      systemPrompt: _promptCtrl.text.trim(),
      useDesktopUserAgent: _desktopUa,
      autoScanEnabled: _autoScan,
      scanIntervalSeconds: _scanInterval,
      autoReplyCooldownSeconds: _cooldown,
    );
    await widget.controller.updateSettings(updated);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã lưu cấu hình API & theo dõi.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cài đặt AI API & Zalo Web'),
        actions: [
          FilledButton(
            onPressed: _save,
            child: const Text('Lưu'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Nhà cung cấp AI API',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<AiProvider>(
            value: _provider,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(
                value: AiProvider.gemini,
                child: Text('Google Gemini API (Đọc tốt PDF, Ảnh, Text)'),
              ),
              DropdownMenuItem(
                value: AiProvider.openai,
                child: Text('OpenAI API (ChatGPT)'),
              ),
              DropdownMenuItem(
                value: AiProvider.custom,
                child: Text('Custom OpenAI-Compatible Endpoint'),
              ),
            ],
            onChanged: (val) {
              if (val == null) return;
              setState(() {
                _provider = val;
                if (val == AiProvider.gemini &&
                    _modelCtrl.text.startsWith('gpt')) {
                  _modelCtrl.text = 'gemini-2.5-flash';
                } else if (val == AiProvider.openai &&
                    _modelCtrl.text.startsWith('gemini')) {
                  _modelCtrl.text = 'gpt-4o-mini';
                }
              });
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _apiKeyCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'API Key',
              hintText: 'AIza... hoặc sk-...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _modelCtrl,
            decoration: const InputDecoration(
              labelText: 'Tên Model',
              hintText: 'gemini-2.5-flash hoặc gpt-4o-mini',
              border: OutlineInputBorder(),
            ),
          ),
          if (_provider == AiProvider.custom) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _baseUrlCtrl,
              decoration: const InputDecoration(
                labelText: 'Base URL',
                hintText: 'https://api.example.com/v1',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _promptCtrl,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'System Prompt mặc định',
              border: OutlineInputBorder(),
            ),
          ),
          const Divider(height: 28),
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
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Lưu toàn bộ cài đặt'),
          ),
        ],
      ),
    );
  }
}
