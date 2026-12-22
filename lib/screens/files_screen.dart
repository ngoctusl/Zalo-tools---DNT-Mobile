import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/file_analysis.dart';
import '../models/zalo_message.dart';
import '../services/message_filter_service.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'ai_chat_screen.dart';

class FilesScreen extends StatefulWidget {
  final AppController controller;

  const FilesScreen({super.key, required this.controller});

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  static const _fileChannel = MethodChannel('zalo_tools_dnt/file_picker');
  int get _segment => widget.controller.filesSubTabIndex;
  final Set<String> _expandedGroups = {};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (widget.controller.currentTabIndex != 3 && _expandedGroups.isNotEmpty) {
      _expandedGroups.clear();
    }
  }

  Color _fileBadgeColor(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return const Color(0xFFDC2626);
    if (lower.endsWith('.doc') || lower.endsWith('.docx')) {
      return const Color(0xFF2563EB);
    }
    if (lower.endsWith('.xls') ||
        lower.endsWith('.xlsx') ||
        lower.endsWith('.csv')) {
      return const Color(0xFF16A34A);
    }
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp')) {
      return const Color(0xFF7C3AED);
    }
    return AppTheme.primaryAdaptive;
  }

  IconData _fileBadgeIcon(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return Icons.picture_as_pdf_rounded;
    if (lower.endsWith('.xls') ||
        lower.endsWith('.xlsx') ||
        lower.endsWith('.csv')) {
      return Icons.table_chart_rounded;
    }
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp')) {
      return Icons.image_rounded;
    }
    return Icons.description_rounded;
  }

  Future<void> _pickAndAnalyzeLocalFile() async {
    try {
      final res =
          await _fileChannel.invokeMapMethod<String, dynamic>('pickFile');
      if (res == null) return;
      final name = (res['name'] as String?)?.trim();
      final bytes = res['bytes'] as Uint8List?;
      if (name == null || name.isEmpty || bytes == null || bytes.isEmpty) {
        return;
      }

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

  Future<void> _handleOpenAttachment({
    required ZaloAttachment att,
    required String targetName,
    required String sender,
  }) async {
    final status = await widget.controller.openOrFetchAttachment(
      attachment: att,
      targetName: targetName,
      sender: sender,
    );
    if (!mounted) return;
    if (status == 'triggered' || status == 'fetched') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đang tải "${att.name}" từ Zalo Web để tóm tắt AI và mở xem...',
          ),
        ),
      );
    } else if (status == 'opened_chat') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đang mở nhóm "$targetName" trên Zalo Web để tải và mở "${att.name}".',
          ),
        ),
      );
    } else if (status == 'unavailable') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Hãy mở nhóm trên tab Zalo Web để tải và mở tệp này.',
          ),
        ),
      );
    }
  }

  Future<void> _handleOpenFileAnalysis(FileAnalysis f) async {
    final status = await widget.controller.openFileAnalysis(f);
    if (!mounted) return;
    if (status == 'opened') return;
    if (status == 'fetched' || status == 'triggered') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đang tải lại "${f.fileName}" để mở xem trực tiếp...'),
        ),
      );
      return;
    }
    if (status == 'opened_chat') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đang mở nhóm "${f.sourceTarget}" trên Zalo Web...'),
        ),
      );
      return;
    }
    final bodyText = f.extractedText.trim().isNotEmpty
        ? f.extractedText.trim()
        : [
            if (f.summary.trim().isNotEmpty) 'Tóm tắt:\n${f.summary.trim()}',
            if (f.keyPoints.isNotEmpty)
              'Ý chính:\n${f.keyPoints.map((e) => '• $e').join('\n')}',
            if (f.extractedTasks.isNotEmpty)
              'Đầu việc:\n${f.extractedTasks.map((e) => '✓ $e').join('\n')}',
          ].join('\n\n');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(_fileBadgeIcon(f.fileName),
                color: _fileBadgeColor(f.fileName), size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                f.fileName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15.5),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(
              bodyText.isNotEmpty
                  ? bodyText
                  : 'Tệp gốc không còn trong bộ nhớ máy và chưa có nội dung trích xuất.',
              style: const TextStyle(fontSize: 13.5, height: 1.48),
            ),
          ),
        ),
        actions: [
          if (bodyText.isNotEmpty)
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: bodyText));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Đã sao chép nội dung tài liệu.')),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('Sao chép'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Future<void> _triggerBackfillHistory() async {
    final c = widget.controller;
    if (c.isBackfillingHistory) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Đang kéo tin nhắn cũ & nạp lại tài liệu đúng nhóm (chỉ lưu dữ liệu, không tự trả lời)...',
        ),
      ),
    );
    final res = await c.syncOldMessagesAndFilesFromHistory();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.newFiles > 0
              ? 'Đã nạp lại ${res.newFiles} tài liệu cũ vào đúng nhóm!'
              : 'Đã đồng bộ xong (không có thêm tệp cũ mới nào cần tải).',
        ),
      ),
    );
  }

  Future<void> _confirmClearAllFiles() async {
    final c = widget.controller;
    final count = c.fileAnalyses.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa hết tài liệu để nạp lại?'),
        content: Text(
          'Xóa toàn bộ $count tài liệu đã phân tích và các công văn tự động lưu sai nhóm (giữ nguyên file do bạn tự tải lên). App sẽ đặt lại bộ nhớ đệm để tự động tải và phân loại lại đúng nhóm khi quét Zalo Web.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa hết & Nạp lại'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final removed = await c.clearAllFileAnalysesAndReload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đã xóa $removed tài liệu và đặt lại bộ nhớ nạp file.',
          ),
        ),
      );
    }
  }

  Future<void> _confirmClearMessages() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa danh sách tin nhắn?'),
        content: const Text(
          'Toàn bộ tin nhắn đã lưu ở mục này sẽ bị xóa. Công việc và lịch hẹn đã trích xuất vẫn được giữ nguyên.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa hết'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.clearAllMessages();
    }
  }

  void _toggleCollapseAll(Iterable<String> groupNames) {
    setState(() {
      if (_expandedGroups.isNotEmpty) {
        _expandedGroups.clear();
      } else {
        _expandedGroups.addAll(groupNames);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final activeGroupNames = _segment == 0
        ? c.fileAnalyses.map((f) => f.sourceTarget.isEmpty ? 'Khác' : f.sourceTarget).toSet()
        : (_segment == 1
            ? c.messages.map((m) => m.targetName.isEmpty ? 'Khác' : m.targetName).toSet()
            : <String>{});

    return Scaffold(
      appBar: AppBar(
        title: const Text('Phân tích & Hỏi đáp AI'),
        actions: [
          if (activeGroupNames.isNotEmpty)
            IconButton(
              tooltip: _expandedGroups.isEmpty
                  ? 'Mở tất cả các nhóm'
                  : 'Thu gọn tất cả các nhóm',
              icon: Icon(
                _expandedGroups.isEmpty
                    ? Icons.unfold_more_rounded
                    : Icons.unfold_less_rounded,
              ),
              onPressed: () => _toggleCollapseAll(activeGroupNames),
            ),
          if (_segment == 0)
            IconButton(
              tooltip: c.isBackfillingHistory
                  ? 'Dừng nạp dữ liệu cũ'
                  : 'Nạp lại tin & file cũ đúng nhóm',
              icon: Icon(
                c.isBackfillingHistory
                    ? Icons.stop_circle_outlined
                    : Icons.history_rounded,
              ),
              onPressed: () {
                if (c.isBackfillingHistory) {
                  c.stopHistoryBackfill();
                } else {
                  _triggerBackfillHistory();
                }
              },
            ),
          if (_segment == 0 && c.fileAnalyses.isNotEmpty)
            IconButton(
              tooltip: 'Xóa hết tài liệu & nạp lại',
              icon: const Icon(Icons.delete_sweep_rounded),
              onPressed: _confirmClearAllFiles,
            ),
          if (_segment == 1 && c.messages.isNotEmpty) ...[
            IconButton(
              tooltip: 'Lọc lại & dọn tin rác',
              icon: const Icon(Icons.cleaning_services_rounded),
              onPressed: () async {
                final removed = await c.cleanAndFilterMessages();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        removed > 0
                            ? 'Đã dọn $removed tin rác / trùng lặp.'
                            : 'Tất cả tin nhắn hiện tại đều gọn gàng và hữu ích.',
                      ),
                    ),
                  );
                }
              },
            ),
            IconButton(
              tooltip: 'Xóa tất cả tin nhắn đã lưu',
              icon: const Icon(Icons.delete_sweep_rounded),
              onPressed: _confirmClearMessages,
            ),
          ],
          if (_segment == 2 && c.aiChatMessages.isNotEmpty)
            IconButton(
              tooltip: 'Xóa lịch sử hỏi đáp AI',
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
                  await c.clearAiChatHistory();
                }
              },
            ),
          if (_segment != 2)
            IconButton(
              tooltip: 'Chọn file từ điện thoại để AI phân tích',
              icon: const Icon(Icons.upload_file_rounded),
              onPressed: c.isAnalyzing ? null : _pickAndAnalyzeLocalFile,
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
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  _buildSegmentTab(
                    index: 0,
                    icon: Icons.description_rounded,
                    label: 'Tài liệu (${c.fileAnalyses.length})',
                  ),
                  _buildSegmentTab(
                    index: 1,
                    icon: Icons.forum_rounded,
                    label: 'Tin (${c.messages.length})',
                  ),
                  _buildSegmentTab(
                    index: 2,
                    icon: Icons.auto_awesome_rounded,
                    label: 'Hỏi đáp AI',
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _segment == 0 ? _buildFilesList(c) : (_segment == 1 ? _buildMessagesList(c) : AiChatView(controller: c)),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentTab({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final selected = _segment == index;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => widget.controller.setFilesSubTabIndex(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primaryAdaptive : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : AppTheme.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _runRecheckFileLocations(
    AppController c, {
    FileAnalysis? onlyFile,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        content: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                onlyFile != null
                    ? 'Đang kiểm tra lại vị trí "${onlyFile.fileName}"...'
                    : 'Đang kiểm tra lại vị trí toàn bộ tài liệu...',
              ),
            ),
          ],
        ),
      ),
    );
    final msg = await c.recheckFileLocations(onlyFile: onlyFile);
    if (!mounted) return;
    messenger.clearSnackBars();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.fact_check_rounded, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Kết quả kiểm tra vị trí',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Text(
          msg,
          style: const TextStyle(fontSize: 13.5, height: 1.45),
        ),
        actions: [
          if (c.settings.pauseZaloWebForPhoneNotif)
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.of(ctx).pop();
                await c.setPauseZaloWebForPhoneNotif(false);
                c.setTabIndex(0);
              },
              icon: const Icon(Icons.public_rounded, size: 16),
              label: const Text('Mở Zalo Web'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Widget _buildBackfillBanner(AppController c) {
    if (!c.isBackfillingHistory) return const SizedBox.shrink();
    final progress = c.backfillFilesTotal > 0
        ? (c.backfillFilesDone / c.backfillFilesTotal).clamp(0.0, 1.0)
        : null;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.primaryAdaptive.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppTheme.primaryAdaptive,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  c.backfillStatusText.isNotEmpty
                      ? c.backfillStatusText
                      : 'Đang nạp lại tin nhắn & công văn cũ...',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              TextButton(
                onPressed: c.stopHistoryBackfill,
                child: const Text('Dừng', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }

  Widget _buildFilesList(AppController c) {
    if (c.fileAnalyses.isEmpty) {
      return Column(
        children: [
          _buildBackfillBanner(c),
          Expanded(
            child: AppEmptyState(
              icon: Icons.insert_drive_file_rounded,
              title: 'Chưa có tài liệu nào được phân tích',
              message:
                  'Bấm nút bên dưới để kéo lại tin nhắn & công văn cũ từ các nhóm đang theo dõi (chỉ nạp dữ liệu, không tự trả lời), hoặc chọn file có sẵn trên máy.',
              action: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton.icon(
                    onPressed:
                        c.isBackfillingHistory ? null : _triggerBackfillHistory,
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: Text(
                      c.isBackfillingHistory
                          ? 'Đang nạp lại file cũ...'
                          : 'Nạp lại tin & file cũ từ Zalo',
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _pickAndAnalyzeLocalFile,
                    icon: const Icon(Icons.upload_file_rounded, size: 18),
                    label: const Text('Chọn file từ máy để phân tích'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final grouped = <String, List<FileAnalysis>>{};
    for (final f in c.fileAnalyses) {
      final key = f.sourceTarget.trim().isEmpty ? 'Khác' : f.sourceTarget.trim();
      grouped.putIfAbsent(key, () => []).add(f);
    }
    final groupKeys = grouped.keys.toList();

    return Column(
      children: [
        _buildBackfillBanner(c),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${c.fileAnalyses.length} tài liệu • ${groupKeys.length} nhóm',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: c.isVerifyingFileLocations
                    ? null
                    : () => _runRecheckFileLocations(c),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: c.isVerifyingFileLocations
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.fact_check_outlined, size: 15),
                label: Text(
                  c.isVerifyingFileLocations
                      ? 'Đang kiểm tra...'
                      : 'Kiểm tra lại vị trí',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
      itemCount: groupKeys.length,
      itemBuilder: (context, gIdx) {
        final groupName = groupKeys[gIdx];
        final items = grouped[groupName]!;
        final isExpanded = _expandedGroups.contains(groupName);

        return Card(
          margin: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => setState(() {
                  if (isExpanded) {
                    _expandedGroups.remove(groupName);
                  } else {
                    _expandedGroups.add(groupName);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppTheme.primarySoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.folder_shared_rounded,
                            color: AppTheme.primaryAdaptive, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              groupName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            Text(
                              '${items.length} tài liệu đã phân tích',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        isExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: AppTheme.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              if (isExpanded)
                ...items.map((f) {
                  final badgeColor = _fileBadgeColor(f.fileName);
                  return Container(
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.softTint(const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _handleOpenFileAnalysis(f),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(_fileBadgeIcon(f.fileName),
                                    color: badgeColor, size: 21),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      f.fileName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '${f.sender.isNotEmpty ? "${f.sender} • " : ""}${DateFormat('dd/MM HH:mm').format(f.analyzedAt)}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              FilledButton.tonalIcon(
                                onPressed: () => _handleOpenFileAnalysis(f),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.primarySoft,
                                  foregroundColor: AppTheme.primaryAdaptive,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  minimumSize: const Size(0, 30),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.open_in_new_rounded,
                                    size: 14),
                                label: const Text('Mở',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          f.summary,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        if (f.keyPoints.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          ...f.keyPoints.map((kp) => Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  '• $kp',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.35,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              )),
                        ],
                        if (f.extractedTasks.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          ...f.extractedTasks.map((t) => Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  '✓ $t',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppTheme.success,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (f.isOfficialDocument)
                              const AppTagPill(
                                label: 'Công văn / Văn bản',
                                color: Color(0xFF0284C7),
                                icon: Icons.article_rounded,
                              ),
                            Builder(builder: (context) {
                              final saved = c.isFileInKnowledgeBase(f);
                              return FilledButton.tonalIcon(
                                onPressed: () async {
                                  final msg = await c
                                      .saveFileAnalysisToKnowledgeBase(f);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(msg)),
                                    );
                                  }
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: saved
                                      ? AppTheme.softTint(const Color(0xFFD1FAE5))
                                      : AppTheme.softTint(const Color(0xFFECFDF5)),
                                  foregroundColor: AppTheme.onSoftSuccess,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  minimumSize: const Size(0, 30),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: Icon(
                                  saved
                                      ? Icons.check_circle_rounded
                                      : Icons.psychology_rounded,
                                  size: 15,
                                ),
                                label: Text(
                                  saved
                                      ? 'Đã lưu Bộ não nhóm'
                                      : 'Lưu vào Bộ não nhóm',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              );
                            }),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final msg =
                                    await c.saveFileAnalysisToKnowledgeBase(
                                  f,
                                  toGlobal: true,
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(msg)),
                                  );
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 6),
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.public_rounded, size: 14),
                              label: const Text(
                                'Dữ liệu dùng chung',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: c.isVerifyingFileLocations
                                  ? null
                                  : () => _runRecheckFileLocations(
                                        c,
                                        onlyFile: f,
                                      ),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 6),
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.travel_explore_rounded,
                                  size: 14),
                              label: const Text(
                                'Kiểm tra lại',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                            if (f.localPath.trim().isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final msg = await c
                                      .shareFileAnalysisToZaloApp(f);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(msg)),
                                    );
                                  }
                                },
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 6),
                                  minimumSize: const Size(0, 30),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.share_rounded, size: 14),
                                label: const Text(
                                  'Gửi Zalo',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final groupNames = c.targets
                                    .where((t) => t.isMonitored)
                                    .map((t) => t.name)
                                    .toSet()
                                    .toList()
                                  ..sort();
                                if (groupNames.isEmpty) return;
                                final picked = await showModalBottomSheet<String>(
                                  context: context,
                                  showDragHandle: true,
                                  builder: (ctx) => SafeArea(
                                    child: ListView(
                                      shrinkWrap: true,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                              16, 4, 16, 8),
                                          child: Text(
                                            'Chuyển "${f.fileName}" sang nhóm đúng:',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                        ...groupNames.map((g) => ListTile(
                                              leading: Icon(
                                                g.toLowerCase() ==
                                                        f.sourceTarget
                                                            .toLowerCase()
                                                    ? Icons.check_circle_rounded
                                                    : Icons.folder_outlined,
                                                size: 20,
                                              ),
                                              title: Text(g),
                                              onTap: () =>
                                                  Navigator.pop(ctx, g),
                                            )),
                                      ],
                                    ),
                                  ),
                                );
                                if (picked != null && picked.isNotEmpty) {
                                  final msg = await c.moveFileAnalysisToTarget(
                                      f, picked);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(msg)),
                                    );
                                  }
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 6),
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.drive_file_move_outlined,
                                  size: 14),
                              label: const Text(
                                'Đổi nhóm',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final msg = await c.deleteFileAnalysis(f);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(msg)),
                                  );
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.redAccent,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 6),
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 14),
                              label: const Text(
                                'Xóa',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        );
      },
    ),
        ),
      ],
    );
  }

  Widget _buildMessagesList(AppController c) {
    if (c.messages.isEmpty) {
      return const AppEmptyState(
        icon: Icons.mark_chat_read_rounded,
        title: 'Chưa có tin nhắn hữu ích nào',
        message:
            'App tự động lọc bỏ tin nhắn rác/biểu cảm và chỉ giữ lại thông báo, công việc, lịch họp, file đính kèm và đường link.',
      );
    }

    final reversed = c.messages.reversed.toList();
    final grouped = <String, List<ZaloMessage>>{};
    for (final raw in reversed) {
      final key = raw.targetName.trim().isEmpty ? 'Khác' : raw.targetName.trim();
      grouped.putIfAbsent(key, () => []).add(raw);
    }
    final groupKeys = grouped.keys.toList();

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.primarySoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.verified_rounded, size: 16, color: AppTheme.primaryAdaptive),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Gom theo nhóm (chạm để ẩn/hiện). Chạm vào tệp đính kèm để mở xem & tóm tắt AI.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
            itemCount: groupKeys.length,
            itemBuilder: (context, gIdx) {
              final groupName = groupKeys[gIdx];
              final groupMsgs = grouped[groupName]!;
              final isExpanded = _expandedGroups.contains(groupName);
              final fileCount = groupMsgs.fold<int>(
                  0, (sum, m) => sum + m.attachments.length);

              return Card(
                margin: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    // Header nhóm gom lại (tên nhóm to ở trên, có thể ẩn/hiện)
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => setState(() {
                        if (isExpanded) {
                          _expandedGroups.remove(groupName);
                        } else {
                          _expandedGroups.add(groupName);
                        }
                      }),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: AppTheme.primaryAdaptive,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Center(
                                child: Text(
                                  (groupName.trim().isEmpty ? '?' : groupName.trim().characters.first.toUpperCase()),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    groupName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '${groupMsgs.length} tin hữu ích${fileCount > 0 ? " • $fileCount tệp" : ""}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              isExpanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              color: AppTheme.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isExpanded)
                      ...groupMsgs.map((rawMsg) {
                        final m = MessageFilterService.sanitizeMessage(rawMsg);
                        final timeText = m.timeLabel.isNotEmpty
                            ? m.timeLabel
                            : DateFormat('HH:mm').format(m.capturedAt);
                        final isAdmin = m.isGroupAdmin;
                        final senderColor = isAdmin
                            ? AppTheme.danger
                            : AppTheme.textSecondary;

                        return Container(
                          margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                          decoration: BoxDecoration(
                            color: AppTheme.softTint(const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isAdmin
                                  ? AppTheme.danger.withValues(alpha: 0.25)
                                  : AppTheme.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Tên nhóm to bên trên, tên người gửi nhỏ hơn bên dưới (đỏ nếu trưởng/phó nhóm)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          m.targetName.isNotEmpty
                                              ? m.targetName
                                              : groupName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 14.5,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Row(
                                          children: [
                                            if (isAdmin) ...[
                                              const Icon(
                                                Icons.vpn_key_rounded,
                                                size: 13,
                                                color: AppTheme.danger,
                                              ),
                                              const SizedBox(width: 4),
                                            ],
                                            Flexible(
                                              child: Text(
                                                m.senderRole.isNotEmpty
                                                    ? '${m.sender} (${m.senderRole})'
                                                    : m.sender,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: isAdmin
                                                      ? FontWeight.w700
                                                      : FontWeight.w600,
                                                  color: senderColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.surface,
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(color: AppTheme.border),
                                    ),
                                    child: Text(
                                      timeText,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textSecondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Xóa tin này',
                                    icon: Icon(Icons.close_rounded,
                                        size: 16,
                                        color: AppTheme.textSecondary),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 26,
                                      minHeight: 26,
                                    ),
                                    onPressed: () => c.deleteMessage(rawMsg.id),
                                  ),
                                ],
                              ),
                              if (m.text.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: double.infinity,
                                  child: Text(
                                    m.text,
                                    softWrap: true,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      height: 1.45,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                              if (m.attachments.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                ...m.attachments.map((att) {
                                  final fColor = _fileBadgeColor(att.name);
                                  final analysis = c.findFileAnalysis(
                                    att.name,
                                    targetName: m.targetName,
                                  );
                                  return Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(top: 6),
                                    decoration: BoxDecoration(
                                      color: AppTheme.surface,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: fColor.withValues(alpha: 0.30),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          onTap: () => _handleOpenAttachment(
                                            att: att,
                                            targetName: m.targetName,
                                            sender: m.sender,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 8,
                                            ),
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 30,
                                                  height: 30,
                                                  decoration: BoxDecoration(
                                                    color: fColor.withValues(
                                                        alpha: 0.12),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                  ),
                                                  child: Icon(
                                                    _fileBadgeIcon(att.name),
                                                    size: 17,
                                                    color: fColor,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        att.name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: AppTheme
                                                              .textPrimary,
                                                        ),
                                                      ),
                                                      Text(
                                                        analysis != null
                                                            ? 'Chạm để mở tệp'
                                                            : 'Chạm để tải, tóm tắt AI & mở tệp',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          color: fColor,
                                                          fontWeight:
                                                              FontWeight.w500,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Icon(
                                                  Icons.open_in_new_rounded,
                                                  size: 17,
                                                  color: fColor,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (analysis != null)
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.fromLTRB(
                                                10, 6, 10, 8),
                                            decoration: BoxDecoration(
                                              color: AppTheme.primarySoft
                                                  .withValues(alpha: 0.45),
                                              borderRadius:
                                                  const BorderRadius.vertical(
                                                bottom: Radius.circular(9),
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Tóm tắt nội dung file:',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppTheme.primaryAdaptive,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  analysis.summary,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    height: 1.4,
                                                    color: AppTheme.textPrimary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
