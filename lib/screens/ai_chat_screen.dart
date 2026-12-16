import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/ai_chat_message.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

class AiChatScreen extends StatelessWidget {
  final AppController controller;
  final String? initialScopeTarget;

  const AiChatScreen({
    super.key,
    required this.controller,
    this.initialScopeTarget,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Hỏi đáp AI trực tiếp'),
            actions: [
              if (controller.aiChatMessages.isNotEmpty)
                IconButton(
                  tooltip: 'Xóa lịch sử hỏi đáp',
                  icon: const Icon(Icons.delete_sweep_rounded),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Xóa lịch sử hỏi đáp?'),
                        content: const Text(
                          'Toàn bộ đoạn hội thoại hỏi đáp AI sẽ được làm mới (không ảnh hưởng đến Bộ não, tài liệu hay công việc).',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Hủy'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Xóa lịch sử'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await controller.clearAiChatHistory();
                    }
                  },
                ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Container(height: 1, color: AppTheme.border),
            ),
          ),
          body: AiChatView(
            controller: controller,
            initialScopeTarget: initialScopeTarget,
          ),
        );
      },
    );
  }
}

class AiChatView extends StatefulWidget {
  final AppController controller;
  final String? initialScopeTarget;

  const AiChatView({
    super.key,
    required this.controller,
    this.initialScopeTarget,
  });

  @override
  State<AiChatView> createState() => _AiChatViewState();
}

class _AiChatViewState extends State<AiChatView> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  String? _selectedScope; // null = Tất cả dữ liệu
  int _lastMsgCount = 0;

  static const List<String> _quickPrompts = [
    'Hôm nay có việc gì gấp và lịch hẹn nào?',
    'Tóm tắt các công văn và tài liệu mới nhất',
    'Tra cứu thông tin trong Bộ não của tôi',
    'Có tin nhắn quan trọng nào gần đây không?',
  ];

  @override
  void initState() {
    super.initState();
    _selectedScope = widget.initialScopeTarget?.trim().isNotEmpty == true
        ? widget.initialScopeTarget!.trim()
        : null;
    _lastMsgCount = widget.controller.aiChatMessages.length;
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _inputCtrl.text).trim();
    if (text.isEmpty || widget.controller.isAskingAi) return;
    if (preset == null) {
      _inputCtrl.clear();
    }
    _scrollToBottom();
    await widget.controller.askAiDirect(
      question: text,
      scopeTargetName: _selectedScope,
    );
    _scrollToBottom();
  }

  Widget _buildBubble(AppController c, AiChatMessage msg) {
    final isUser = msg.isUser;
    final timeStr = DateFormat('HH:mm dd/MM').format(msg.timestamp);

    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.82,
          ),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.primaryAdaptive,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                msg.text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${msg.scopeLabel} • $timeStr',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.78),
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.90,
        ),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(13, 11, 13, 8),
        decoration: BoxDecoration(
          color: msg.isError ? AppTheme.softTint(const Color(0xFFFEF2F2)) : AppTheme.surface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(4),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(16),
          ),
          border: Border.all(
            color: msg.isError
                ? AppTheme.danger.withValues(alpha: 0.4)
                : AppTheme.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  msg.isError
                      ? Icons.error_outline_rounded
                      : Icons.auto_awesome_rounded,
                  size: 15,
                  color: msg.isError ? AppTheme.danger : AppTheme.primaryAdaptive,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    msg.usedApiName.isNotEmpty
                        ? 'Trợ lý AI • ${msg.usedApiName}'
                        : 'Trợ lý AI',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: msg.isError ? AppTheme.danger : AppTheme.primaryAdaptive,
                    ),
                  ),
                ),
                Text(
                  timeStr,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText(
              msg.text,
              style: TextStyle(
                fontSize: 13.8,
                height: 1.48,
                color: msg.isError ? AppTheme.danger : AppTheme.textPrimary,
              ),
            ),
            if (msg.sources.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: msg.sources.map((s) {
                  final isFileSource = s.startsWith('Tài liệu:') ||
                      s.startsWith('Dữ liệu dùng chung:') ||
                      s.startsWith('Bộ não');
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: isFileSource
                        ? () async {
                            final res = await c.openSourceByLabel(s);
                            if (!mounted || res == null) return;
                            final st = res['status'] ?? '';
                            if (st == 'opened') return;
                            if (st == 'fetched' || st == 'triggered') {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Đang tải "${res['title']}" để mở xem trực tiếp...',
                                  ),
                                ),
                              );
                              return;
                            }
                            if (st == 'view_text') {
                              final title = res['title'] ?? s;
                              final body = res['text'] ?? '';
                              await showDialog<void>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 15.5),
                                  ),
                                  content: SizedBox(
                                    width: double.maxFinite,
                                    child: SingleChildScrollView(
                                      child: SelectableText(
                                        body.isNotEmpty
                                            ? body
                                            : 'Không có nội dung văn bản.',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          height: 1.48,
                                        ),
                                      ),
                                    ),
                                  ),
                                  actions: [
                                    FilledButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: const Text('Đóng'),
                                    ),
                                  ],
                                ),
                              );
                            }
                          }
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppTheme.primarySoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isFileSource) ...[
                            Icon(
                              Icons.open_in_new_rounded,
                              size: 11,
                              color: AppTheme.primaryAdaptive,
                            ),
                            const SizedBox(width: 3),
                          ],
                          Flexible(
                            child: Text(
                              s,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryAdaptive,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            if (!msg.isError) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: msg.text));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Đã sao chép câu trả lời.'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 14),
                    label: const Text('Chép', style: TextStyle(fontSize: 11.5)),
                  ),
                  const SizedBox(width: 4),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => c.speakText(msg.text),
                    icon: const Icon(Icons.volume_up_rounded, size: 14),
                    label: const Text('Đọc', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (c.aiChatMessages.length != _lastMsgCount) {
      _lastMsgCount = c.aiChatMessages.length;
      _scrollToBottom();
    }

    final globalBrainCount = c.settings.globalKnowledgeFiles.length;
    final groupBrainCount = c.targets.fold<int>(
      0,
      (sum, t) =>
          (_selectedScope == null ||
                  t.name.toLowerCase() == _selectedScope!.toLowerCase())
              ? sum + t.knowledgeFiles.length
              : sum,
    );
    final totalBrainCount = globalBrainCount + groupBrainCount;
    final scopedTaskCount = c.tasks
        .where((t) =>
            !t.isClosed &&
            (_selectedScope == null ||
                t.sourceTarget.toLowerCase() == _selectedScope!.toLowerCase()))
        .length;
    final scopedMsgCount = c.messages
        .where((m) =>
            _selectedScope == null ||
            m.targetName.toLowerCase() == _selectedScope!.toLowerCase())
        .length;

    final scopeTargets = c.targets
        .where((t) =>
            t.isMonitored ||
            t.knowledgeFiles.isNotEmpty ||
            t.autoReplyEnabled)
        .toList();

    return Column(
      children: [
        // Thanh chọn phạm vi tra cứu
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            border: Border(bottom: BorderSide(color: AppTheme.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      avatar: const Icon(Icons.public_rounded, size: 15),
                      label: const Text('Tất cả dữ liệu'),
                      selected: _selectedScope == null,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _selectedScope = null),
                    ),
                    ...scopeTargets.map((t) {
                      final active = _selectedScope != null &&
                          _selectedScope!.toLowerCase() == t.name.toLowerCase();
                      final badge = t.knowledgeFiles.isNotEmpty
                          ? ' (${t.knowledgeFiles.length} file)'
                          : '';
                      return Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          avatar: const Icon(Icons.groups_rounded, size: 15),
                          label: Text('${t.name}$badge'),
                          selected: active,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setState(() => _selectedScope = t.name),
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    Icons.psychology_rounded,
                    size: 14,
                    color: AppTheme.primaryAdaptive,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Đang kết nối: $totalBrainCount file Bộ não • ${c.fileAnalyses.length} tài liệu • $scopedTaskCount việc • $scopedMsgCount tin nhắn',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Nội dung chat
        Expanded(
          child: c.aiChatMessages.isEmpty
              ? SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
                  child: Column(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: AppTheme.primarySoft,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Icon(
                          Icons.auto_awesome_rounded,
                          color: AppTheme.primaryAdaptive,
                          size: 30,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Hỏi đáp trực tiếp với Bộ não & Zalo',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Hỏi nhanh số liệu từ file Excel/Word/PDF trong Bộ não, tìm công văn cũ, kiểm tra việc gấp hoặc hỏi đáp mọi vấn đề trực tiếp với AI.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: _quickPrompts
                            .map(
                              (q) => ActionChip(
                                avatar: Icon(
                                  Icons.bolt_rounded,
                                  size: 15,
                                  color: AppTheme.primaryAdaptive,
                                ),
                                label: Text(
                                  q,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                onPressed: c.isAskingAi ? null : () => _send(q),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  itemCount:
                      c.aiChatMessages.length + (c.isAskingAi ? 1 : 0),
                  itemBuilder: (context, idx) {
                    if (idx >= c.aiChatMessages.length) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 9),
                              Text(
                                'AI đang tra cứu Bộ não và trả lời...',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return _buildBubble(c, c.aiChatMessages[idx]);
                  },
                ),
        ),

        // Thanh nhập câu hỏi
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            border: Border(top: BorderSide(color: AppTheme.border)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: _selectedScope == null
                          ? 'Hỏi AI về Bộ não, công văn, lịch hẹn...'
                          : 'Hỏi AI trong phạm vi "$_selectedScope"...',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide(color: AppTheme.border),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    shape: const CircleBorder(),
                    padding: const EdgeInsets.all(12),
                  ),
                  onPressed: c.isAskingAi ? null : () => _send(),
                  child: const Icon(Icons.send_rounded, size: 20),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
